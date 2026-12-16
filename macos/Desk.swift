import AppKit
import Foundation
import SwiftUI

enum Lane: String { case code, learn }

struct Entry: Decodable, Identifiable {
    let id: String
    let lane: String
    let role: String
    let turn: Int
    let text: String
    let detail: String?
    let ok: Bool?
}

struct PairState: Decodable, Identifiable {
    let id: String
    let root: String
    let created: Double
    let messages: [Entry]
    let missing: [Int]
    let codeBusy: Bool
    let allowAll: Bool
    let changingToolMode: Bool
    let learnCount: Int
    var folder: String { URL(fileURLWithPath: root).lastPathComponent }
    var prompt: String { messages.first { $0.lane == "code" && $0.role == "user" }?.text ?? "New coding session" }
    var title: String {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        let plain = line.replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "**", with: "")
        return plain.count > 64 ? plain.prefix(63).trimmingCharacters(in: .whitespaces) + "…" : plain
    }
    var createdDate: Date { Date(timeIntervalSince1970: created / 1000) }
    var replies: Int { messages.filter { $0.lane == "learn" && ($0.role == "lesson" || $0.role == "assistant") }.count }
    var finishedTurns: Int { messages.filter { $0.lane == "code" && ($0.role == "assistant" || $0.role == "error") }.map(\.turn).max() ?? 0 }
    func lesson(for turn: Int) -> Entry? { messages.first { $0.lane == "learn" && $0.role == "lesson" && $0.turn == turn } }
}

struct Approval: Identifiable {
    let id: String
    let pairID: String
    let detail: String
}

struct Jump: Equatable {
    let pairID: String
    let lane: Lane
    let turn: Int
    let nonce = UUID()
}

struct FocusRequest: Equatable {
    let lane: Lane
    let nonce = UUID()
}

private struct Notice: Decodable {
    let type: String
    let pair: PairState?
    let id: String?
    let token: String?
    let detail: String?
    let text: String?
}

@MainActor
final class Desk: ObservableObject {
    @Published var pairs: [String: PairState] = [:]
    @Published var selected: String? { didSet { markSeen() } }
    @Published var ready = false
    @Published var problem: String?
    @Published var approvals: [Approval] = []
    @Published var drafts: [String: String] = [:]
    @Published var showTwin = true { didSet { markSeen() } }
    @Published var jump: Jump?
    @Published var focusRequest: FocusRequest?
    @Published private var seen: [String: Int] = [:]
    var sorted: [PairState] { pairs.values.sorted { $0.created > $1.created } }
    var current: PairState? { selected.flatMap { pairs[$0] } }
    private var worker: Process?
    private var writer: FileHandle?
    private var stopping = false

    func unread(_ pair: PairState) -> Int { max(0, pair.replies - (seen[pair.id] ?? pair.replies)) }

    private func markSeen() {
        guard showTwin, let id = selected, let pair = pairs[id] else { return }
        if seen[id] != pair.replies { seen[id] = pair.replies }
    }

    func show(turn: Int, in lane: Lane, of pairID: String) {
        if lane == .learn { showTwin = true }
        jump = Jump(pairID: pairID, lane: lane, turn: turn)
    }

    func focus(_ lane: Lane) {
        if lane == .learn { showTwin = true }
        focusRequest = FocusRequest(lane: lane)
    }

    func start(resources: URL? = Bundle.main.resourceURL) {
        guard worker == nil else { return }
        do {
            guard let resources else { throw CocoaError(.fileNoSuchFile) }
            let p = Process(), input = Pipe(), output = Pipe()
            let node = resources.appendingPathComponent("node")
            p.executableURL = node
            p.arguments = [resources.appendingPathComponent("bridge/worker.mjs").path]
            p.currentDirectoryURL = resources
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = [resources.path, env["PATH"] ?? "/usr/bin:/bin", "/opt/homebrew/bin", "/usr/local/bin"].joined(separator: ":")
            p.environment = env
            p.standardInput = input
            p.standardOutput = output
            p.standardError = FileHandle.standardError
            try p.run()
            worker = p
            writer = input.fileHandleForWriting
            try output.fileHandleForWriting.close()
            let reader = output.fileHandleForReading
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var buffer = Data()
                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let i = buffer.firstIndex(of: 10) {
                        let line = Data(buffer[..<i])
                        buffer.removeSubrange(...i)
                        DispatchQueue.main.async { [weak self] in self?.receive(line) }
                    }
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.stopping else { return }
                    self.ready = false
                    self.approvals = []
                    if self.problem == nil { self.problem = "The Copilot runtime disconnected. Quit and reopen TwinDesk to resume." }
                }
            }
        } catch { problem = "Couldn't launch the bundled runtime: \(error.localizedDescription)" }
    }

    private func receive(_ line: Data) {
        do {
            let e = try JSONDecoder().decode(Notice.self, from: line)
            switch e.type {
            case "pair":
                if let p = e.pair {
                    if seen[p.id] == nil { seen[p.id] = p.replies }
                    pairs[p.id] = p
                    if selected == nil { selected = p.id }
                    markSeen()
                }
            case "select": selected = e.id
            case "ready": ready = true
            case "approval":
                if let id = e.id, let token = e.token, let detail = e.detail {
                    approvals.append(Approval(id: token, pairID: id, detail: detail))
                }
            case "approvalClosed": approvals.removeAll { $0.id == e.token }
            case "error", "startupError": problem = e.text
            default: problem = "Unrecognized Copilot bridge event: \(e.type)"
            }
        } catch { problem = "The Copilot bridge sent an unreadable event: \(error.localizedDescription)" }
    }

    @discardableResult
    func send(_ command: [String: Any]) -> Bool {
        do {
            guard let writer, ready else { throw CocoaError(.fileWriteUnknown) }
            var data = try JSONSerialization.data(withJSONObject: command)
            data.append(10)
            try writer.write(contentsOf: data)
            return true
        } catch { problem = "Couldn't deliver the request: \(error.localizedDescription)"; return false }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Start session"
        panel.message = "Code can edit this folder. Learn can only inspect it. Both use your Copilot account."
        if panel.runModal() == .OK, let url = panel.url { send(["op": "create", "folder": url.path]) }
    }

    func decide(_ approval: Approval, allow: Bool) {
        send(["op": "permission", "id": approval.pairID, "token": approval.id, "allow": allow])
    }

    func setCodeMode(_ id: String, allowAll: Bool, approving token: String? = nil) {
        var command: [String: Any] = ["op": "toolMode", "id": id, "allowAll": allowAll]
        if let token { command["token"] = token }
        send(command)
    }

    func stop() {
        stopping = true
        try? writer?.close()
        writer = nil
    }
}
