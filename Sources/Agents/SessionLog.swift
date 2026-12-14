import Foundation

/// Reads Claude Code's own session log (~/.claude/projects/*/<session-id>.jsonl) and turns it
/// into a readable transcript. It is complete even though the live view uses the alternate screen.
enum SessionLog {
    static func file(for sessionId: String) -> URL? {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.lazy.map { $0.appendingPathComponent("\(sessionId).jsonl") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func render(_ url: URL) -> String? {
        guard let data = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var out: [String] = []
        for line in data.split(separator: "\n") {
            guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let type = o["type"] as? String, type == "user" || type == "assistant",
                  (o["isSidechain"] as? Bool) != true, (o["isMeta"] as? Bool) != true,
                  let msg = o["message"] as? [String: Any] else { continue }
            if let text = msg["content"] as? String {
                if type == "user", !text.hasPrefix("<") { out.append("❯ " + text) }
                else if type == "assistant" { out.append("● " + text) }
                continue
            }
            for block in msg["content"] as? [[String: Any]] ?? [] {
                switch block["type"] as? String {
                case "text":
                    if let t = block["text"] as? String, !t.isEmpty {
                        if type == "assistant" { out.append("● " + t) }
                        else if !t.hasPrefix("<") { out.append("❯ " + t) }
                    }
                case "tool_use":
                    let name = block["name"] as? String ?? "Tool"
                    out.append("● \(name)(\(summary(block["input"] as? [String: Any] ?? [:])))")
                case "tool_result":
                    var r = ""
                    if let s = block["content"] as? String { r = s }
                    else if let arr = block["content"] as? [[String: Any]] {
                        r = arr.compactMap { $0["text"] as? String }.joined(separator: "\n")
                    }
                    let lines = r.split(separator: "\n", omittingEmptySubsequences: true)
                    if let first = lines.first {
                        var s = "  ⎿ " + first.trimmingCharacters(in: .whitespaces)
                        if lines.count > 1 { s += "  (+\(lines.count - 1) lines)" }
                        if let last = out.popLast() { out.append(last + "\n" + s) } else { out.append(s) }
                    }
                default: break
                }
            }
        }
        return out.isEmpty ? nil : out.joined(separator: "\n\n")
    }

    private static func summary(_ input: [String: Any]) -> String {
        for k in ["command", "file_path", "path", "pattern", "url", "query", "description", "prompt"] {
            if let v = input[k] as? String, !v.isEmpty {
                let one = v.replacingOccurrences(of: "\n", with: " ")
                return one.count > 120 ? String(one.prefix(117)) + "…" : one
            }
        }
        return ""
    }
}
