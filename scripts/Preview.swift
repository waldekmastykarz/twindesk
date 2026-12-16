import AppKit
import SwiftUI

// Dev-only: renders DeskView with sample sessions to PNGs for visual review.
// Usage: swiftc macos/{Desk,Conversation,Markdown,TwinDesk}.swift scripts/Preview.swift -o dist/Preview && dist/Preview <out-dir> [AppIcon.icns]

private func entry(_ lane: String, _ role: String, _ turn: Int, _ text: String, detail: String? = nil, ok: Bool? = nil) -> Entry {
    Entry(id: UUID().uuidString, lane: lane, role: role, turn: turn, text: text, detail: detail, ok: ok)
}

private let answer1 = """
Added a small memoizing cache in front of `fetchUser`, and a test that proves the second call is served from memory.

- `src/users.ts` keeps a module-level `Map<string, Promise<User>>`.
- Concurrent callers share the **same in-flight promise**, so two calls arriving together still trigger one request.
- A rejected request is evicted, so a transient error isn't cached forever.

```ts
const cache = new Map<string, Promise<User>>();

export function fetchUser(id: string): Promise<User> {
  let pending = cache.get(id);
  if (!pending) {
    pending = load(id).catch(err => { cache.delete(id); throw err; });
    cache.set(id, pending);
  }
  return pending;
}
```

The first test run failed because the test reused a module-level cache between cases; I added `clearUserCache()` for tests. All 14 tests pass now.
"""

private let lesson1 = """
**What changed.** `fetchUser` now caches the *promise*, not the resolved user. That one choice is what makes it safe for concurrent callers.

| Option | Concurrent calls | Failed requests |
|---|---|---|
| Cache the value | Both miss and both fetch | Nothing cached |
| Cache the promise (chosen) | Share one fetch | Must evict on reject |

**Tradeoff.** There's no expiry or size limit, so a long-running process keeps every user it has ever seen. That's fine for a CLI, risky for a server.

**What if…** two calls arrive, and the first request fails? Look at the `.catch` in `src/users.ts` and predict what the *second* caller receives.
"""

private let answer2 = """
A `Map` keeps any string as a key without colliding with inherited properties, and its `size` makes eviction policies easy later. With a plain object, an id like `"constructor"` would read `Object.prototype.constructor` on a miss:

```ts
const cache: Record<string, Promise<User>> = {};
cache["constructor"] // → [Function: Object], not undefined
```

So the `Map` here is about correctness for untrusted keys, not speed.
"""

@MainActor private func sampleDesk(allowAll: Bool, approval: Bool) -> Desk {
    let desk = Desk()
    var messages = [
        entry("code", "user", 1, "Add a small in-memory cache to `fetchUser`, and test that repeated calls reuse the result."),
        entry("code", "tool", 1, "view", detail: "src/users.ts", ok: true),
        entry("code", "tool", 1, "grep", detail: "fetchUser", ok: true),
        entry("code", "tool", 1, "edit", detail: "src/users.ts", ok: true),
        entry("code", "tool", 1, "create", detail: "test/users.test.ts", ok: true),
        entry("code", "tool", 1, "bash", detail: "npm test", ok: false),
        entry("code", "tool", 1, "edit", detail: "test/users.test.ts", ok: true),
        entry("code", "tool", 1, "bash", detail: "npm test", ok: true),
        entry("code", "assistant", 1, answer1),
        entry("learn", "lesson", 1, lesson1),
        entry("learn", "user", 1, "Why a Map instead of a plain object?"),
        entry("learn", "assistant", 1, answer2),
        entry("code", "user", 2, "Make cached users expire after five minutes."),
        entry("code", "tool", 2, "view", detail: "src/users.ts", ok: true),
    ]
    if !approval { messages.append(entry("code", "tool", 2, "edit", detail: "src/users.ts")) }
    let pair = PairState(id: "A", root: "/Users/dev/projects/user-service", created: (Date().timeIntervalSince1970 - 3600 * 3) * 1000,
                         messages: messages, missing: [], codeBusy: true, allowAll: allowAll, changingToolMode: false, learnCount: 0)
    let other = PairState(id: "B", root: "/Users/dev/projects/blog", created: (Date().timeIntervalSince1970 - 86400 * 2) * 1000,
                          messages: [entry("code", "user", 1, "Explain how the RSS feed is generated")], missing: [],
                          codeBusy: false, allowAll: false, changingToolMode: false, learnCount: 0)
    desk.pairs = ["A": pair, "B": other]
    desk.selected = "A"
    desk.ready = true
    if approval {
        let request: [String: Any] = [
            "kind": "shell", "fullCommandText": "npm test -- --run test/users.test.ts",
            "intention": "Run the user cache tests after adding expiry", "canOfferSessionApproval": true,
        ]
        let data = try! JSONSerialization.data(withJSONObject: request, options: [.prettyPrinted, .sortedKeys])
        desk.approvals = [Approval(id: "t", pairID: "A", detail: String(decoding: data, as: UTF8.self))]
    }
    return desk
}

@MainActor private func render(_ desk: Desk, dark: Bool, to url: URL) {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 840),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    let host = NSHostingView(rootView: DeskView().environmentObject(desk))
    host.sceneBridgingOptions = [.toolbars, .title]
    window.contentView = host
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
    let frame = window.contentView!.superview!
    let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
    frame.cacheDisplay(in: frame.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    window.orderOut(nil)
    print("Rendered \(url.lastPathComponent)")
}

@main
struct Preview {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if CommandLine.arguments.count > 2, let icon = NSImage(contentsOfFile: CommandLine.arguments[2]) {
            app.applicationIconImage = icon
        }
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let welcome = Desk()
        welcome.ready = true
        render(welcome, dark: false, to: out.appendingPathComponent("welcome.png"))
        render(sampleDesk(allowAll: false, approval: true), dark: false, to: out.appendingPathComponent("session-light.png"))
        render(sampleDesk(allowAll: true, approval: false), dark: true, to: out.appendingPathComponent("session-dark.png"))
        let waiting = sampleDesk(allowAll: false, approval: true), busy = sampleDesk(allowAll: true, approval: false)
        let rows = HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) { ForEach(waiting.sorted) { SessionRow(pair: $0) } }.environmentObject(waiting).frame(width: 240)
            VStack(alignment: .leading, spacing: 10) { ForEach(busy.sorted) { SessionRow(pair: $0) } }.environmentObject(busy).frame(width: 240)
        }
        .padding(16).background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: rows)
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 120)
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("sidebar-rows.png"))
        print("Rendered sidebar-rows.png")
    }
}
