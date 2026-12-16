import AppKit
import SwiftUI

enum Palette {
    static func tint(_ lane: Lane) -> Color { lane == .learn ? .teal : .indigo }
    static func icon(_ lane: Lane) -> String { lane == .learn ? "graduationcap.fill" : "chevron.left.forwardslash.chevron.right" }
}

enum Tools {
    static func icon(_ name: String) -> String {
        switch name {
        case "view": "doc.text"
        case "glob": "folder"
        case "grep", "rg": "magnifyingglass"
        case "edit", "apply_patch": "pencil"
        case "create": "doc.badge.plus"
        case "bash": "terminal"
        case "read_bash": "text.alignleft"
        case "stop_bash": "stop.circle"
        default: "wrench.and.screwdriver"
        }
    }

    static func verb(_ name: String) -> String {
        switch name {
        case "view": "Read"
        case "glob": "Listed"
        case "grep", "rg": "Searched"
        case "edit", "apply_patch": "Edited"
        case "create": "Created"
        case "bash": "Ran"
        case "read_bash": "Read command output"
        case "stop_bash": "Stopped a command"
        default: "Used \(name)"
        }
    }

    static func phrase(_ entry: Entry) -> String {
        guard let detail = entry.detail, !detail.isEmpty else { return verb(entry.text) }
        return "\(verb(entry.text)) \(detail)"
    }

    static func category(_ name: String) -> (label: String, icon: String) {
        switch name {
        case "view", "read_bash": ("Read", "doc.text")
        case "glob", "grep", "rg": ("Searched", "magnifyingglass")
        case "edit", "apply_patch", "create": ("Edited", "pencil")
        case "bash", "stop_bash": ("Ran", "terminal")
        default: ("Other", "wrench.and.screwdriver")
        }
    }
}

private enum Item: Identifiable {
    case turn(Int)
    case entry(Entry)
    case tools([Entry])
    var id: String {
        switch self {
        case .turn(let n): "turn-\(n)"
        case .entry(let e): e.id
        case .tools(let list): "tools-\(list[0].id)"
        }
    }
}

private let starters = [
    ("map", "Give me a tour of this project's structure and how the pieces fit together."),
    ("wand.and.stars", "Find one small, safe improvement in this project and make it, with a test if there is a test setup."),
    ("play.circle", "Explain how the main entry point works, then suggest what I should read next."),
]

private let learnPrompts = [
    ("Why this way?", "questionmark.bubble", "Why did Code take this approach in the latest turn? Separate what the evidence shows from what you're inferring."),
    ("Alternatives", "arrow.triangle.branch", "What are two reasonable alternatives to the latest change, and when would each be the better choice?"),
    ("Walk me through it", "list.number", "Walk me through the code changed in the latest turn step by step, citing files and lines."),
    ("Quiz me", "checkmark.seal", "Ask me one question that checks whether I understood the latest change. Wait for my answer before revealing yours."),
]

struct Conversation: View {
    @EnvironmentObject private var desk: Desk
    let pair: PairState
    let lane: Lane
    @State private var confirmingAll = false
    @State private var approvalToken: String?
    @State private var following = true
    @State private var highlighted: Int?
    @FocusState private var composing: Bool

    private var learning: Bool { lane == .learn }
    private var tint: Color { Palette.tint(lane) }
    private var key: String { pair.id + "/" + lane.rawValue }
    private var entries: [Entry] { pair.messages.filter { $0.lane == lane.rawValue } }
    private var currentTurn: Int { pair.messages.filter { $0.lane == "code" }.map(\.turn).max() ?? 0 }
    private var approval: Approval? { learning ? nil : desk.approvals.first { $0.pairID == pair.id } }
    private var draft: Binding<String> {
        Binding(get: { desk.drafts[key] ?? "" }, set: { desk.drafts[key] = $0 })
    }
    private var canSend: Bool {
        desk.ready && (learning || (!pair.codeBusy && !pair.changingToolMode)) &&
            !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var items: [Item] {
        var out: [Item] = [], tools: [Entry] = []
        var lastTurn = 0
        func flushTools() { if !tools.isEmpty { out.append(.tools(tools)); tools = [] } }
        for entry in entries {
            if !learning, entry.turn > 0, entry.turn != lastTurn {
                flushTools(); out.append(.turn(entry.turn)); lastTurn = entry.turn
            }
            if entry.role == "tool" { tools.append(entry) } else { flushTools(); out.append(.entry(entry)) }
        }
        flushTools()
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !learning && pair.allowAll { allowAllBanner }
            Divider().opacity(0.7)
            transcript
            footer
        }
        .background(background)
        .frame(minWidth: 330, idealWidth: learning ? 420 : 560, maxWidth: .infinity, maxHeight: .infinity)
        .alert("Allow all Code tools for this session?", isPresented: $confirmingAll) {
            Button("Cancel", role: .cancel) {}
            Button("Allow all for this session", role: .destructive) {
                desk.setCodeMode(pair.id, allowAll: true, approving: approvalToken)
            }
        } message: {
            Text((approvalToken == nil ? "" : "This also approves the displayed request. ") +
                 "Code can edit files and run shell commands without asking. This applies only to this coding session, including after reopening it. Switch back to Ask first at any time.")
        }
        .onAppear { takeFocus(desk.focusRequest) }
        .onChange(of: desk.focusRequest) { _, request in takeFocus(request) }
    }

    @ViewBuilder private var background: some View {
        if learning {
            ZStack { Color(nsColor: .textBackgroundColor); Color.teal.opacity(0.045) }
        } else {
            Color(nsColor: .textBackgroundColor)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.gradient)
                Image(systemName: Palette.icon(lane)).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(learning ? "Learn" : "Code").font(.headline)
                if learning {
                    Label("Private · read-only", systemImage: "lock.fill").labelStyle(.titleAndIcon)
                        .font(.caption).foregroundStyle(.secondary)
                        .help("Learn can read the workspace and Code's turns. Code never sees this conversation.")
                } else {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: pair.root)]) } label: {
                        Label(pair.folder, systemImage: "folder").font(.caption).lineLimit(1)
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("\(pair.root)\nReveal in Finder")
                }
            }
            Spacer()
            if !learning { permissionMenu }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var permissionMenu: some View {
        Menu {
            Button { desk.setCodeMode(pair.id, allowAll: false) } label: {
                Label("Ask first", systemImage: pair.allowAll ? "lock" : "checkmark")
            }.disabled(!pair.allowAll)
            Button("Allow all for this session…") { confirmAll(approval?.id) }.disabled(pair.allowAll)
        } label: {
            Label(pair.allowAll ? "Allow all" : "Ask first", systemImage: pair.allowAll ? "lock.open.fill" : "lock.fill")
                .font(.caption.weight(.medium))
        }
        .menuStyle(.button).buttonStyle(.bordered).controlSize(.small)
        .tint(pair.allowAll ? .orange : nil)
        .fixedSize()
        .disabled(!desk.ready || pair.changingToolMode)
        .help("Tool permissions for this coding session")
    }

    private var allowAllBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.open.fill").foregroundStyle(.orange)
            Text("Allow all is on. Code edits files and runs commands without asking.")
                .font(.caption).lineLimit(2)
            Spacer(minLength: 8)
            Button("Ask first") { desk.setCodeMode(pair.id, allowAll: false) }
                .controlSize(.small).disabled(!desk.ready || pair.changingToolMode)
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(Color.orange.opacity(0.1))
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { reader in
            GeometryReader { viewport in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if entries.isEmpty { emptyState }
                    ForEach(items) { item in row(item).id(item.id) }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 18).padding(.vertical, 16)
                .frame(minHeight: viewport.size.height, alignment: .top)
            }
            .defaultScrollAnchor(.bottom)
            .overlay(alignment: .bottom) {
                if !following {
                    Button {
                        following = true
                        withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo("bottom", anchor: .bottom) }
                    } label: {
                        Label("Latest", systemImage: "arrow.down").font(.caption.weight(.semibold))
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(Capsule().fill(.regularMaterial))
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
                            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain).padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onAppear {
                reader.scrollTo("bottom", anchor: .bottom)
                handle(desk.jump, reader)
            }
            .onChange(of: entries.count) { _, _ in
                if following { withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo("bottom", anchor: .bottom) } }
            }
            .onChange(of: desk.jump) { _, jump in handle(jump, reader) }
            }
        }
    }

    private func handle(_ jump: Jump?, _ reader: ScrollViewProxy) {
        guard let jump, jump.pairID == pair.id, jump.lane == lane else { return }
        desk.jump = nil
        let target = learning ? (pair.lesson(for: jump.turn)?.id ?? entries.first { $0.turn == jump.turn }?.id) : "turn-\(jump.turn)"
        guard let target else { return }
        withAnimation(.easeOut(duration: 0.2)) { following = false }
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.35)) { reader.scrollTo(target, anchor: .top) }
        }
        withAnimation(.easeIn(duration: 0.15)) { highlighted = jump.turn }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if highlighted == jump.turn { withAnimation(.easeOut(duration: 0.6)) { highlighted = nil } }
        }
    }

    @ViewBuilder private func row(_ item: Item) -> some View {
        switch item {
        case .turn(let n): turnDivider(n)
        case .tools(let list): ToolActivity(tools: list, live: pair.codeBusy && list.last?.turn == currentTurn)
        case .entry(let entry): EntryRow(entry: entry, pair: pair, lane: lane, highlighted: highlighted == entry.turn && entry.role == "lesson")
        }
    }

    private func turnDivider(_ n: Int) -> some View {
        let finished = entries.contains { $0.turn == n && ($0.role == "assistant" || $0.role == "error") }
        return HStack(spacing: 10) {
            Text("Turn \(n)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            if pair.lesson(for: n) != nil {
                Button { desk.show(turn: n, in: .learn, of: pair.id) } label: {
                    Label("Lesson", systemImage: "graduationcap").font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless).foregroundStyle(.teal).help("Show what the twin learned from this turn")
            } else if finished && !pair.missing.contains(n) {
                HStack(spacing: 5) { ProgressView().controlSize(.mini); Text("Lesson coming") }
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.indigo.opacity(highlighted == n ? 0.14 : 0)))
        .padding(.top, n == 1 ? 0 : 8)
    }

    @ViewBuilder private var emptyState: some View {
        if learning {
            VStack(alignment: .leading, spacing: 12) {
                Text("Lessons appear here after each coding turn.").font(.headline)
                VStack(alignment: .leading, spacing: 9) {
                    hint("sparkle.magnifyingglass", "What changed, grounded in the actual tool calls")
                    hint("arrow.triangle.branch", "One decision and the tradeoff behind it")
                    hint("questionmark.bubble", "A what-if question to test your understanding")
                    hint("lock.fill", "Ask anything. Code never sees this conversation.")
                }
            }
            .padding(.top, 4)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("What should we work on?").font(.title3.bold())
                Text("Code works directly in **\(pair.folder)**. It asks before editing files or running commands unless you allow all.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(starters, id: \.1) { icon, prompt in
                        Button { draft.wrappedValue = prompt; composing = true } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                Image(systemName: icon).foregroundStyle(.indigo).frame(width: 16)
                                Text(prompt).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.indigo.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.indigo.opacity(0.14)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Put this prompt in the composer")
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func hint(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(.teal).frame(width: 18)
            Text(text).foregroundStyle(.secondary)
        }
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        if let approval {
            PermissionCard(approval: approval, root: pair.root, busy: pair.changingToolMode || !desk.ready, allowAll: pair.allowAll,
                           decide: { desk.decide(approval, allow: $0) }, allowAllAction: { confirmAll(approval.id) })
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        if learning, let missing = pair.missing.first {
            HStack(spacing: 9) {
                Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(.orange)
                Text("No lesson yet for turn \(missing)").font(.callout)
                Spacer()
                Button("Generate lesson") { desk.send(["op": "retry", "id": pair.id, "turn": missing]) }
                    .controlSize(.small).disabled(!desk.ready)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.09)))
            .padding(.horizontal, 14).padding(.bottom, 6)
        }
        if learning ? pair.learnCount > 0 : pair.codeBusy { working }
        if learning && pair.finishedTurns > 0 { quickPrompts }
        composer
    }

    private var working: some View {
        HStack(spacing: 8) {
            Image(systemName: "ellipsis").symbolEffect(.variableColor.iterative, options: .repeating).foregroundStyle(tint)
            if learning {
                Text(pair.learnCount > 1 ? "Twin is thinking · \(pair.learnCount - 1) queued" : "Twin is thinking…")
            } else {
                Text("Working").fontWeight(.medium)
                if let last = entries.last(where: { $0.role == "tool" && $0.turn == currentTurn }) {
                    Text(Tools.phrase(last)).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if desk.showTwin {
                    Button("Ask Learn meanwhile") { desk.focus(.learn) }.buttonStyle(.link).font(.caption)
                }
            }
            if learning { Spacer(minLength: 0) }
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 6)
    }

    private var quickPrompts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(learnPrompts, id: \.0) { title, icon, prompt in
                    Button {
                        following = true
                        desk.send(["op": "learn", "id": pair.id, "text": prompt])
                    } label: {
                        Label(title, systemImage: icon).font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill(Color.teal.opacity(0.1)))
                            .overlay(Capsule().strokeBorder(Color.teal.opacity(0.25)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain).foregroundStyle(.teal).disabled(!desk.ready)
                    .help(prompt)
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 2)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(placeholder, text: draft, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...8)
                    .focused($composing)
                    .onSubmit { submit() }
                    .padding(.vertical, 4)
                Button { submit() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(canSend ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.secondary.opacity(0.3))))
                }
                .buttonStyle(.plain).disabled(!canSend)
                .accessibilityLabel(learning ? "Send to Learn" : "Send to Code")
            }
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(composing ? tint.opacity(0.55) : Color.primary.opacity(0.12), lineWidth: composing ? 1.5 : 1))
            .animation(.easeOut(duration: 0.15), value: composing)
            HStack(spacing: 4) {
                if learning { Image(systemName: "lock.fill"); Text("Code never sees this conversation ·") }
                Text("↩ send · ⌥↩ new line")
            }
            .font(.caption2).foregroundStyle(.tertiary).padding(.leading, 6)
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10)
    }

    private var placeholder: String {
        if learning { return "Ask about any decision, file or alternative…" }
        return pair.codeBusy ? "Code is working. Draft your next request…" : "Ask Code to build, fix or explain…"
    }

    private func submit() {
        guard canSend else { return }
        if desk.send(["op": lane.rawValue, "id": pair.id, "text": draft.wrappedValue]) {
            draft.wrappedValue = ""
            following = true
        }
    }

    private func confirmAll(_ token: String? = nil) {
        approvalToken = token
        confirmingAll = true
    }

    private func takeFocus(_ request: FocusRequest?) {
        guard request?.lane == lane else { return }
        composing = true
        desk.focusRequest = nil
    }
}

struct EntryRow: View {
    @EnvironmentObject private var desk: Desk
    let entry: Entry
    let pair: PairState
    let lane: Lane
    let highlighted: Bool

    var body: some View {
        switch entry.role {
        case "user":
            HStack {
                Spacer(minLength: 56)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(Markdown.inline(entry.text)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.tint(lane).opacity(0.13)))
                    if lane == .learn && entry.turn > 0 {
                        Text("After turn \(entry.turn)").font(.caption2).foregroundStyle(.tertiary).padding(.trailing, 4)
                    }
                }
            }
        case "lesson":
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.teal)
                    Text("Lesson").font(.subheadline.weight(.semibold))
                    Text("Turn \(entry.turn)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { desk.show(turn: entry.turn, in: .code, of: pair.id) } label: {
                        Label("Show in Code", systemImage: "arrow.uturn.left").font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless).foregroundStyle(.teal).help("Scroll Code to this turn")
                }
                MarkdownView(text: entry.text)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.teal.opacity(highlighted ? 0.17 : 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.teal.opacity(highlighted ? 0.5 : 0.22)))
        case "error":
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Couldn't finish").font(.subheadline.weight(.semibold))
                    Text(entry.text).textSelection(.enabled).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.08)))
        default:
            MarkdownView(text: entry.text)
        }
    }
}

struct ToolActivity: View {
    let tools: [Entry]
    let live: Bool
    @State private var expanded = false
    private var failures: Int { tools.filter { $0.ok == false }.count }
    private var running: Bool { live && tools.last?.ok == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.22)) { expanded.toggle() } } label: { header.contentShape(Rectangle()) }
                .buttonStyle(.plain).help(expanded ? "Hide tool calls" : "Show each tool call")
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(tools) { tool in
                        HStack(spacing: 8) {
                            Image(systemName: Tools.icon(tool.text)).frame(width: 16).foregroundStyle(.secondary)
                            Text(Tools.verb(tool.text)).foregroundStyle(.secondary)
                            if let detail = tool.detail {
                                Text(detail).font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            status(tool)
                        }
                        .font(.caption)
                    }
                }
                .textSelection(.enabled)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
                .padding(.leading, 17)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width: 10)
            if tools.count == 1, let tool = tools.first {
                Image(systemName: Tools.icon(tool.text)).foregroundStyle(.secondary)
                Text(Tools.verb(tool.text)).foregroundStyle(.secondary)
                if let detail = tool.detail {
                    Text(detail).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            } else {
                ForEach(categories, id: \.label) { item in
                    Label("\(item.label) \(item.count)", systemImage: item.icon)
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
            }
            if failures > 0 {
                Label("\(failures) failed", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
            if running { ProgressView().controlSize(.mini) }
            Spacer(minLength: 0)
        }
        .font(.callout)
    }

    private var categories: [(label: String, icon: String, count: Int)] {
        var order: [String] = []
        var found: [String: (icon: String, count: Int)] = [:]
        for tool in tools {
            let c = Tools.category(tool.text)
            if found[c.label] == nil { order.append(c.label); found[c.label] = (c.icon, 0) }
            found[c.label]!.count += 1
        }
        return order.map { ($0, found[$0]!.icon, found[$0]!.count) }
    }

    @ViewBuilder private func status(_ tool: Entry) -> some View {
        switch tool.ok {
        case .some(true): Image(systemName: "checkmark").foregroundStyle(.green).help("Succeeded")
        case .some(false): Image(systemName: "xmark").foregroundStyle(.orange).help("Failed")
        case .none:
            if live { ProgressView().controlSize(.mini) } else { Image(systemName: "minus").foregroundStyle(.tertiary) }
        }
    }
}

struct PermissionCard: View {
    let approval: Approval
    let root: String
    let busy: Bool
    let allowAll: Bool
    let decide: (Bool) -> Void
    let allowAllAction: () -> Void
    @State private var showDetails = false

    private struct Info { var icon: String; var title: String; var label = ""; var subject: String?; var diff = false }

    private var request: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(approval.detail.utf8))) as? [String: Any] ?? [:]
    }

    private func relative(_ path: String) -> String {
        let base = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }

    private var info: Info {
        let r = request
        let s = { (key: String) in r[key] as? String }
        switch s("kind") {
        case "shell": return Info(icon: "terminal", title: "Run a command", label: "shell", subject: s("fullCommandText"))
        case "write":
            let file = relative(s("fileName") ?? "a file")
            let diff = s("diff").flatMap { $0.isEmpty ? nil : $0 }
            return Info(icon: "pencil", title: "Edit \(file)", label: diff == nil ? file : "diff", subject: diff ?? s("fileName"), diff: diff != nil)
        case "read": return Info(icon: "doc.text.magnifyingglass", title: "Read outside the workspace", label: "path", subject: s("path"))
        case "url": return Info(icon: "globe", title: "Open a web address", label: "url", subject: s("url"))
        case "mcp": return Info(icon: "puzzlepiece.extension", title: "Use \(s("toolTitle") ?? s("toolName") ?? "an MCP tool")", label: "server", subject: s("serverDisplayName") ?? s("serverName"))
        case "memory": return Info(icon: "brain", title: "Remember a fact", label: "fact", subject: s("fact"))
        case "custom-tool": return Info(icon: "wrench.and.screwdriver", title: "Use \(s("toolName") ?? "a tool")", label: "tool", subject: s("toolDescription"))
        case let kind?: return Info(icon: "hand.raised", title: "Allow \(kind)?")
        case nil: return Info(icon: "hand.raised", title: "Code needs permission")
        }
    }

    var body: some View {
        let info = info
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: info.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.orange)
                    .frame(width: 30, height: 30).background(Circle().fill(Color.orange.opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title).font(.headline).lineLimit(2)
                    if let why = request["intention"] as? String, !why.isEmpty {
                        Text(why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            if let subject = info.subject {
                if info.diff {
                    ScrollView { CodeBlock(language: info.label, code: subject) }.frame(maxHeight: 190).fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        Text(verbatim: subject).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
                    }
                    .frame(maxHeight: 96).fixedSize(horizontal: false, vertical: true)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                }
            }
            if let warning = request["warning"] as? String, !warning.isEmpty {
                Label(warning, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
            DisclosureGroup("Request details", isExpanded: $showDetails) {
                ScrollView {
                    Text(verbatim: approval.detail).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if !allowAll {
                    Button("Allow all for this session…", action: allowAllAction).buttonStyle(.link).font(.callout)
                }
                Spacer()
                Button("Deny") { decide(false) }
                Button("Allow once") { decide(true) }.buttonStyle(.borderedProminent).tint(.indigo)
            }
            .disabled(busy)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.5)))
        .shadow(color: .black.opacity(0.1), radius: 12, y: 3)
        .padding(.horizontal, 12).padding(.bottom, 8)
    }
}
