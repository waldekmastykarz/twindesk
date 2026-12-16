import Foundation

@main
struct BridgeCheck {
    @MainActor static func main() async throws {
        let desk = Desk()
        defer { desk.stop() }
        desk.start(resources: URL(fileURLWithPath: CommandLine.arguments[1]))
        for _ in 0..<300 {
            if desk.ready { print("Swift desktop model received ready from its bundled SDK worker."); return }
            if let error = desk.problem { throw NSError(domain: "BridgeCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: error]) }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw NSError(domain: "BridgeCheck", code: 2, userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for the packaged worker."])
    }
}
