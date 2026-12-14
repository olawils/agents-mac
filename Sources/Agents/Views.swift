import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 380)
        } detail: {
            if let id = store.selection, let agent = store.agents.first(where: { $0.id == id }) {
                AgentDetail(agent: agent).id(agent.id)
            } else {
                EmptyState()
            }
        }
        .background(Color(nsColor: Theme.canvas))
        .sheet(isPresented: $store.showNew) { NewAgentSheet() }
        .tint(Theme.accent)
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let live = store.agents.filter { store.isLive($0.id) }
        let past = store.agents.filter { !store.isLive($0.id) }
        List(selection: $store.selection) {
            if !live.isEmpty {
                Section("Running") { ForEach(live) { AgentRow(agent: $0).tag($0.id) } }
            }
            if !past.isEmpty {
                Section("Finished") { ForEach(past) { AgentRow(agent: $0).tag($0.id) } }
            }
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItem {
                Button { store.showNew = true } label: { Label("New Agent", systemImage: "plus") }
                    .help("New agent (⌘N)")
            }
        }
        .overlay {
            if store.agents.isEmpty {
                Text("No agents yet").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }
}

struct AgentRow: View {
    @EnvironmentObject var store: Store
    let agent: AgentRecord

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(Theme.color(for: agent.status)).frame(width: 8, height: 8).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text((agent.cwd as NSString).lastPathComponent)
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Text("\(agent.status.label) · \(started)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if agent.status == .waiting {
                Text("Input")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.accent))
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Reveal Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: agent.cwd)]) }
            if store.isLive(agent.id) {
                Button("Stop") { store.stop(agent.id) }
            } else {
                Button("Resume") { store.resume(agent.id) }
                Button("Remove") { store.remove(agent.id) }
            }
        }
    }

    private var started: String {
        let cal = Calendar.current
        if cal.isDateInToday(agent.startedAt) { return agent.startedAt.formatted(date: .omitted, time: .shortened) }
        return agent.startedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

struct AgentDetail: View {
    @EnvironmentObject var store: Store
    let agent: AgentRecord

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            if let s = store.sessions[agent.id] {
                TerminalHost(session: s)
                    .padding(.horizontal, 20).padding(.vertical, 16)
            } else {
                TranscriptView(text: store.transcript(agent.id), fontSize: store.fontSize)
            }
        }
        .background(Color(nsColor: Theme.canvas))
        .navigationTitle("Agents")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(agent.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(agent.status.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.color(for: agent.status))
                }
                Text(Paths.tilde(agent.cwd)).font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button("Reveal Folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: agent.cwd)])
            }
            if store.isLive(agent.id) {
                Button("Stop") { store.stop(agent.id) }
            } else {
                Button("Resume") { store.resume(agent.id) }
                Button("Remove") { store.remove(agent.id) }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
}

struct TranscriptView: View {
    let text: String
    let fontSize: CGFloat

    var body: some View {
        if text.isEmpty {
            Text("No transcript saved.").font(.system(size: 13)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                Text(String(text.suffix(200_000)))
                    .font(.system(size: fontSize, design: .monospaced))
                    .foregroundStyle(Color(nsColor: Theme.text))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .defaultScrollAnchor(.bottom)
        }
    }
}

struct EmptyState: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No agent selected").font(.system(size: 17, weight: .semibold))
            Text("Start one with ⌘N, or let another session drop a request into the requests folder.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            Button("New Agent") { store.showNew = true }.controlSize(.large)
        }
        .frame(maxWidth: 420, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: Theme.canvas))
    }
}

struct NewAgentSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastFolder") private var folder = ""
    @State private var task = ""
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New agent").font(.system(size: 17, weight: .semibold))
            field("Project folder") {
                HStack(spacing: 8) {
                    Text(folder.isEmpty ? "None chosen" : Paths.tilde(folder))
                        .font(.system(size: 13)).foregroundStyle(folder.isEmpty ? .secondary : .primary)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Choose…", action: pick)
                }
            }
            field("Task") {
                TextEditor(text: $task)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 120)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
            }
            field("Name (optional)") {
                TextField("", text: $name, prompt: Text("Defaults to the first words of the task"))
                    .textFieldStyle(.roundedBorder)
            }
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Start") { start() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(folder.isEmpty || task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 520)
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            content()
        }
    }

    private func pick() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        if !folder.isEmpty { p.directoryURL = URL(fileURLWithPath: folder) }
        if p.runModal() == .OK, let u = p.url { folder = u.path }
    }

    private func start() {
        let t = task.trimmingCharacters(in: .whitespacesAndNewlines)
        if store.startAgent(name: name, cwd: folder, prompt: t, select: true) == nil {
            error = "That folder no longer exists."
        } else { dismiss() }
    }
}
