import Foundation

enum AgentStatus: String, Codable {
    case working, waiting, done, stopped
    var label: String {
        switch self {
        case .working: return "Working"
        case .waiting: return "Waiting for you"
        case .done: return "Done"
        case .stopped: return "Stopped"
        }
    }
}

struct AgentRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var cwd: String
    var prompt: String
    var extraArgs: [String] = []
    var startedAt = Date()
    var endedAt: Date?
    var status: AgentStatus = .working
    /// Claude session id, assigned up front with --session-id so the agent can be resumed.
    var sessionId = UUID().uuidString.lowercased()
}

/// A launch request dropped by another session (requests/*.json or --request <file>).
struct LaunchRequest: Decodable {
    var name: String?
    var cwd: String?
    var prompt: String?
    var args: [String]?
    /// Optional: send `text` to an existing agent (by id or name) instead of starting one.
    var send: String?
    var text: String?
    /// Optional: stop an existing agent (by id or name).
    var stop: String?
    /// Optional: remove a finished agent (by id or name) from the list.
    var remove: String?
}

enum Paths {
    static let support: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Agents", isDirectory: true)
        return u
    }()
    static let requests = support.appendingPathComponent("requests", isDirectory: true)
    static let failed = requests.appendingPathComponent("failed", isDirectory: true)
    static let transcripts = support.appendingPathComponent("transcripts", isDirectory: true)
    static let events = support.appendingPathComponent("events", isDirectory: true)
    static let store = support.appendingPathComponent("agents.json")
    static let hook = support.appendingPathComponent("hook.sh")

    static func ensure() {
        for d in [support, requests, failed, transcripts, events] {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
    }
    static func transcript(_ id: UUID) -> URL { transcripts.appendingPathComponent("\(id.uuidString).txt") }
    static func events(_ id: UUID) -> URL { events.appendingPathComponent("\(id.uuidString).log") }
    static func tilde(_ path: String) -> String {
        let h = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(h) ? "~" + path.dropFirst(h.count) : path
    }
}
