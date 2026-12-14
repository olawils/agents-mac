import AppKit
import SwiftUI
import SwiftTerm

/// One live `claude` process in its own terminal view. The view outlives selection
/// changes, so switching agents in the sidebar never interrupts a session.
@MainActor
final class AgentSession: NSObject, LocalProcessTerminalViewDelegate {
    let agentID: UUID
    let terminal: AgentTerminalView
    /// Last time the process printed anything.
    private(set) var lastOutput = Date()
    private(set) var isRunning = false
    var userStopped = false
    var onExit: ((Int32?) -> Void)?

    init(agentID: UUID, fontSize: CGFloat) {
        self.agentID = agentID
        terminal = AgentTerminalView(frame: NSRect(x: 0, y: 0, width: 980, height: 640))
        super.init()
        Theme.style(terminal, size: fontSize)
        terminal.processDelegate = self
        terminal.onOutput = { [weak self] in self?.lastOutput = Date() }
    }

    func start(executable: String, args: [String], env: [String: String], cwd: String) {
        terminal.startProcess(executable: executable, args: args,
                              environment: env.map { "\($0.key)=\($0.value)" },
                              execName: nil, currentDirectory: cwd)
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        userStopped = true
        terminal.terminate()
    }

    /// Types text into the session as if from the keyboard, then presses Return.
    func send(_ text: String) {
        guard isRunning else { return }
        terminal.send(data: ArraySlice(Array(text.utf8)))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.terminal.send(data: ArraySlice([13]))
        }
    }

    /// SwiftTerm's exit callback is not always delivered, so the store also polls here.
    func checkExited() {
        guard isRunning, let pid = terminal.process?.shellPid, pid > 0 else { return }
        var st: Int32 = 0
        let r = waitpid(pid, &st, WNOHANG)
        guard r == pid || (r == -1 && errno == ECHILD) else { return }
        isRunning = false
        let code: Int32? = r == pid ? ((st & 0x7f) == 0 ? (st >> 8) & 0xff : 128 + (st & 0x7f)) : nil
        onExit?(code)
    }

    func setFont(_ size: CGFloat) {
        terminal.font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Plain text of the scrollback plus screen, trailing blank lines removed.
    func transcript() -> String {
        let raw = String(decoding: terminal.getTerminal().getBufferAsData(kind: .active), as: UTF8.self)
        var lines = raw.components(separatedBy: "\n")
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    func focus() { terminal.window?.makeFirstResponder(terminal) }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in
            guard self.isRunning else { return }
            self.isRunning = false
            self.onExit?(exitCode)
        }
    }
}

/// Notes when the process prints, so a silent session can be told apart from a busy one.
final class AgentTerminalView: LocalProcessTerminalView {
    var onOutput: (() -> Void)?
    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        onOutput?()
    }
}

/// Puts a session's terminal view into the SwiftUI hierarchy.
struct TerminalHost: NSViewRepresentable {
    let session: AgentSession
    func makeNSView(context: Context) -> NSView {
        let wrap = NSView()
        let t = session.terminal
        t.removeFromSuperview()
        t.frame = wrap.bounds
        t.autoresizingMask = [.width, .height]
        wrap.addSubview(t)
        DispatchQueue.main.async { session.focus() }
        return wrap
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
