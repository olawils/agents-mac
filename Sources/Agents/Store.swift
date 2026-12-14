import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var agents: [AgentRecord] = []
    @Published var selection: UUID?
    @Published var showNew = false
    @Published private(set) var fontSize: CGFloat
    @Published private(set) var tick = 0

    private(set) var sessions: [UUID: AgentSession] = [:]
    private var eventOffsets: [UUID: UInt64] = [:]
    private var watcher: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var loginPath = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    private var claudePath = "claude"

    private init() {
        let saved = UserDefaults.standard.double(forKey: "fontSize")
        fontSize = saved > 0 ? CGFloat(saved) : Theme.defaultFont
    }

    // MARK: Boot

    func boot(arguments: [String]) {
        Paths.ensure()
        writeHook()
        load()
        resolveShellEnvironment()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        if let i = arguments.firstIndex(of: "--request"), i + 1 < arguments.count {
            handleRequestFile(URL(fileURLWithPath: arguments[i + 1]), deleteAfter: false)
        }
        scanRequests()
        watchRequests()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in Store.shared.pulse() }
        }
        updateBadge()
    }

    private func load() {
        guard let data = try? Data(contentsOf: Paths.store),
              let list = try? JSONDecoder.iso.decode([AgentRecord].self, from: data) else { return }
        // Sessions don't survive a restart: anything that was still busy is now stopped.
        agents = list.map { var a = $0
            if a.status == .working || a.status == .waiting { a.status = .stopped; a.endedAt = a.endedAt ?? Date() }
            return a }
        selection = agents.first?.id
        save()
    }

    func save() {
        if let data = try? JSONEncoder.iso.encode(agents) {
            try? data.write(to: Paths.store, options: .atomic)
        }
    }

    /// Claude's hooks append one line per event to $AGENTS_EVENTS_FILE: "<event>\t<json>".
    private func writeHook() {
        let script = """
        #!/bin/sh
        # Written by Agents.app. Records Claude Code hook events for the app.
        f="$AGENTS_EVENTS_FILE"; ev="$1"
        if [ "$ev" = Notification ]; then p=$(tr -d '\\n\\r'); else cat >/dev/null; p='{}'; fi
        [ -n "$f" ] && printf '%s\\t%s\\n' "$ev" "$p" >> "$f"
        exit 0

        """
        try? script.write(to: Paths.hook, atomically: true, encoding: .utf8)
        chmod(Paths.hook.path, 0o755)
    }

    private var hookSettings: String {
        let cmd = { (ev: String) in "'\(Paths.hook.path)' \(ev)" }
        func entry(_ ev: String, matcher: Bool = false) -> [[String: Any]] {
            var e: [String: Any] = ["hooks": [["type": "command", "command": cmd(ev)]]]
            if matcher { e["matcher"] = "*" }
            return [e]
        }
        let hooks: [String: Any] = [
            "UserPromptSubmit": entry("UserPromptSubmit"),
            "PostToolUse": entry("PostToolUse", matcher: true),
            "Stop": entry("Stop"),
            "Notification": entry("Notification"),
        ]
        let data = try! JSONSerialization.data(withJSONObject: ["hooks": hooks])
        return String(decoding: data, as: UTF8.self)
    }

    /// The app is started from the Dock with a bare PATH; borrow the login shell's.
    private func resolveShellEnvironment() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lic", "print -r -- \"__P__$PATH\"; print -r -- \"__C__$(command -v claude)\""]
        let out = Pipe()
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return }
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning { p.terminate(); return }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("__P__"), line.count > 5 { loginPath = String(line.dropFirst(5)) }
            if line.hasPrefix("__C__"), line.count > 5 { claudePath = String(line.dropFirst(5)) }
        }
        if !claudePath.hasPrefix("/") {
            let local = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/claude").path
            if FileManager.default.isExecutableFile(atPath: local) { claudePath = local }
        }
    }

    // MARK: Agents

    @discardableResult
    func startAgent(name: String?, cwd: String, prompt: String, extraArgs: [String] = [], select: Bool) -> UUID? {
        var isDir: ObjCBool = false
        let dir = (cwd as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else { return nil }
        var rec = AgentRecord(name: Self.cleanName(name, prompt: prompt, cwd: dir), cwd: dir,
                              prompt: prompt, extraArgs: extraArgs)
        var args = [String]()
        if !prompt.isEmpty { args.append(prompt) }
        args += ["--permission-mode", "auto", "--session-id", rec.sessionId]
        args += extraArgs
        rec.status = prompt.isEmpty ? .done : .working
        agents.insert(rec, at: 0)
        launch(rec, claudeArgs: args)
        if select || selection == nil { selection = rec.id }
        save()
        return rec.id
    }

    func resume(_ id: UUID) {
        guard let i = agents.firstIndex(where: { $0.id == id }), sessions[id]?.isRunning != true else { return }
        agents[i].status = .done
        agents[i].endedAt = nil
        launch(agents[i], claudeArgs: ["--resume", agents[i].sessionId, "--permission-mode", "auto"] + agents[i].extraArgs)
        save()
    }

    private func launch(_ rec: AgentRecord, claudeArgs: [String]) {
        let s = AgentSession(agentID: rec.id, fontSize: fontSize)
        let id = rec.id
        s.onExit = { [weak self] code in self?.sessionEnded(id, exitCode: code) }
        let events = Paths.events(id)
        FileManager.default.createFile(atPath: events.path, contents: nil)
        eventOffsets[id] = 0
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "CLAUDECODE")
        env["PATH"] = loginPath
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["AGENTS_EVENTS_FILE"] = events.path
        env["AGENTS_AGENT_ID"] = id.uuidString
        sessions[id] = s
        s.start(executable: claudePath, args: claudeArgs + ["--settings", hookSettings], env: env, cwd: rec.cwd)
        tick += 1
    }

    private func sessionEnded(_ id: UUID, exitCode: Int32?) {
        guard let i = agents.firstIndex(where: { $0.id == id }), let s = sessions[id] else { return }
        readEvents(id)
        saveTranscript(id)
        let stopped = s.userStopped || (exitCode ?? 0) != 0
        let was = agents[i].status
        agents[i].status = stopped ? .stopped : .done
        agents[i].endedAt = Date()
        if !stopped && was != .done { notify(agents[i], title: "\(agents[i].name) finished") }
        save(); updateBadge(); tick += 1
    }

    func stop(_ id: UUID) { sessions[id]?.stop() }

    func remove(_ id: UUID) {
        guard sessions[id]?.isRunning != true else { return }
        sessions[id] = nil
        agents.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Paths.transcript(id))
        try? FileManager.default.removeItem(at: Paths.events(id))
        if selection == id { selection = agents.first?.id }
        save(); updateBadge()
    }

    func isLive(_ id: UUID) -> Bool { sessions[id]?.isRunning == true }
    var runningCount: Int { sessions.values.filter(\.isRunning).count }

    private var logCache: [UUID: (Date, String)] = [:]

    /// Prefers Claude's own session log; falls back to the saved screen text.
    func transcript(_ id: UUID) -> String {
        if let a = agents.first(where: { $0.id == id }), let url = SessionLog.file(for: a.sessionId) {
            let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if let c = logCache[id], c.0 == m { return c.1 }
            if let text = SessionLog.render(url) { logCache[id] = (m, text); return text }
        }
        return (try? String(contentsOf: Paths.transcript(id), encoding: .utf8)) ?? ""
    }

    /// Claude clears its screen on exit, so a final snapshot can be nearly empty.
    /// Never let a much shorter snapshot replace a longer one; append it instead.
    private func saveTranscript(_ id: UUID) {
        guard let s = sessions[id] else { return }
        var text = s.transcript()
        if text.isEmpty { return }
        let old = (try? String(contentsOf: Paths.transcript(id), encoding: .utf8)) ?? ""
        if text.count < old.count / 2 { text = old + "\n\n" + text }
        try? text.write(to: Paths.transcript(id), atomically: true, encoding: .utf8)
    }

    func stopAllForQuit() {
        for (id, s) in sessions where s.isRunning {
            saveTranscript(id)
            s.onExit = nil
            s.stop()
            if let i = agents.firstIndex(where: { $0.id == id }) {
                agents[i].status = .stopped; agents[i].endedAt = Date()
            }
        }
        save()
    }

    // MARK: Text size

    func zoom(_ step: Int) {
        let size = step == 0 ? Theme.defaultFont : min(Theme.maxFont, max(Theme.minFont, fontSize + CGFloat(step)))
        fontSize = size
        UserDefaults.standard.set(Double(size), forKey: "fontSize")
        sessions.values.forEach { $0.setFont(size) }
    }

    // MARK: Status from hook events

    private var pulses = 0
    private func pulse() {
        for s in sessions.values { s.checkExited() }
        for (id, s) in sessions where s.isRunning {
            readEvents(id)
            // Claude animates while it works; 15s of silence means it is sitting on a prompt
            // that fires no hook (e.g. the folder-trust question).
            if Date().timeIntervalSince(s.lastOutput) > 15,
               let a = agents.first(where: { $0.id == id }), a.status == .working {
                setStatus(id, .waiting)
            }
        }
        pulses += 1
        if pulses % 5 == 0 { for (id, s) in sessions where s.isRunning { saveTranscript(id) } }
    }

    private func readEvents(_ id: UUID) {
        guard let h = try? FileHandle(forReadingFrom: Paths.events(id)) else { return }
        defer { try? h.close() }
        let off = eventOffsets[id] ?? 0
        try? h.seek(toOffset: off)
        guard let data = try? h.readToEnd(), !data.isEmpty,
              let nl = data.lastIndex(of: 10) else { return }
        let complete = data[data.startIndex...nl]
        eventOffsets[id] = off + UInt64(complete.count)
        for line in String(decoding: complete, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard let ev = parts.first else { continue }
            apply(event: ev, payload: parts.count > 1 ? parts[1] : "{}", to: id)
        }
    }

    private func apply(event: String, payload: String, to id: UUID) {
        guard let i = agents.firstIndex(where: { $0.id == id }) else { return }
        let old = agents[i].status
        var new = old
        switch event {
        case "UserPromptSubmit", "PostToolUse": new = .working
        case "Stop": new = .done; saveTranscript(id)
        case "Notification":
            let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] ?? [:]
            let type = obj["notification_type"] as? String ?? ""
            let msg = (obj["message"] as? String ?? "").lowercased()
            if type == "auth_success" { break }
            if type == "idle_prompt" || msg.contains("waiting for your input") {
                if old != .done { new = .waiting }
            } else { new = .waiting }
        default: break
        }
        setStatus(id, new)
    }

    private func setStatus(_ id: UUID, _ new: AgentStatus) {
        guard let i = agents.firstIndex(where: { $0.id == id }), agents[i].status != new else { return }
        agents[i].status = new
        if new == .waiting { notify(agents[i], title: "\(agents[i].name) is waiting for you") }
        if new == .done { notify(agents[i], title: "\(agents[i].name) finished") }
        save(); updateBadge()
    }

    // MARK: Notifications and badge

    private func notify(_ a: AgentRecord, title: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = Paths.tilde(a.cwd)
        c.sound = .default
        c.userInfo = ["agent": a.id.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    func updateBadge() {
        let n = agents.filter { $0.status == .waiting }.count
        NSApp.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
    }

    // MARK: Request folder

    private func watchRequests() {
        let fd = open(Paths.requests.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        src.setEventHandler { Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            Store.shared.scanRequests()
        } }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    func scanRequests() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Paths.requests, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let json = files.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        for f in json { handleRequestFile(f, deleteAfter: true) }
    }

    private func handleRequestFile(_ url: URL, deleteAfter: Bool) {
        guard let data = try? Data(contentsOf: url) else { return }
        var ok = false
        if let r = try? JSONDecoder().decode(LaunchRequest.self, from: data) {
            if let target = r.send, let text = r.text {
                if let s = liveSession(target) { s.send(text); ok = true }
            } else if let target = r.stop {
                if let s = liveSession(target) { s.stop(); ok = true }
            } else if let target = r.remove {
                let gone = agents.filter { ($0.name == target || $0.id.uuidString.caseInsensitiveCompare(target) == .orderedSame) && !isLive($0.id) }
                gone.forEach { remove($0.id) }
                ok = !gone.isEmpty
            } else if let cwd = r.cwd {
                ok = startAgent(name: r.name, cwd: cwd, prompt: r.prompt ?? "", extraArgs: r.args ?? [], select: false) != nil
            }
        }
        if deleteAfter {
            if ok { try? FileManager.default.removeItem(at: url) }
            else { try? FileManager.default.moveItem(at: url, to: Paths.failed.appendingPathComponent(url.lastPathComponent)) }
        }
    }

    private func liveSession(_ target: String) -> AgentSession? {
        let match = agents.first { $0.id.uuidString.caseInsensitiveCompare(target) == .orderedSame && isLive($0.id) }
            ?? agents.first { $0.name == target && isLive($0.id) }
        return match.flatMap { sessions[$0.id] }
    }

    static func cleanName(_ name: String?, prompt: String, cwd: String) -> String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        let words = prompt.split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
        return words.isEmpty ? (cwd as NSString).lastPathComponent : words
    }
}

private extension URL {
    var creationDate: Date? { (try? resourceValues(forKeys: [.creationDateKey]))?.creationDate }
}

extension JSONDecoder {
    static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
extension JSONEncoder {
    static let iso: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .prettyPrinted; return e }()
}
