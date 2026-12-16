import AppKit
import SwiftUI

struct DeskView: View {
    @EnvironmentObject private var desk: Desk
    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                if let problem = desk.problem { banner(problem) }
                if let pair = desk.current {
                    HSplitView {
                        Conversation(pair: pair, lane: .code)
                        if desk.showTwin { Conversation(pair: pair, lane: .learn) }
                    }
                    .id(pair.id)
                    .navigationTitle(pair.title)
                    .navigationSubtitle(pair.folder)
                } else {
                    WelcomeView().navigationTitle("TwinDesk")
                }
            }
            .toolbar {
                ToolbarItem {
                    Button { desk.chooseFolder() } label: { Label("New session", systemImage: "plus") }
                        .disabled(!desk.ready).help("Start a paired session in a folder (⌘N)")
                }
                ToolbarItem {
                    Toggle(isOn: $desk.showTwin) {
                        Label("Learning twin", systemImage: twinUnread > 0 ? "graduationcap.fill" : "graduationcap")
                    }
                    .help(desk.showTwin ? "Hide Learn (⇧⌘L). Lessons keep coming." :
                          twinUnread > 0 ? "\(twinUnread) new from the twin. Show Learn (⇧⌘L)" : "Show Learn (⇧⌘L)")
                    .disabled(desk.current == nil)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 520)
    }

    private var twinUnread: Int { desk.current.map(desk.unread) ?? 0 }

    private var sidebar: some View {
        List(selection: $desk.selected) {
            Section("Sessions") {
                if desk.sorted.isEmpty {
                    Text("No sessions yet").foregroundStyle(.secondary).font(.callout)
                }
                ForEach(desk.sorted) { pair in
                    SessionRow(pair: pair).tag(pair.id)
                        .contextMenu {
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: pair.root)])
                            }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 7) {
                Circle().fill(desk.ready ? Color.green : desk.problem == nil ? Color.yellow : Color.red)
                    .frame(width: 7, height: 7)
                Text(desk.ready ? "Copilot connected" : desk.problem == nil ? "Connecting…" : "Copilot unavailable")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    private func banner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).textSelection(.enabled).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if desk.ready { Button("Dismiss") { withAnimation { desk.problem = nil } }.controlSize(.small) }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Color.orange.opacity(0.12))
    }
}

struct SessionRow: View {
    @EnvironmentObject private var desk: Desk
    let pair: PairState
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(pair.title).lineLimit(1).font(.body.weight(.medium)).help(pair.prompt)
                HStack(spacing: 4) {
                    Image(systemName: "folder").imageScale(.small)
                    Text(pair.folder).lineLimit(1)
                    Text("·")
                    Text(pair.createdDate.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            status
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder private var status: some View {
        if desk.approvals.contains(where: { $0.pairID == pair.id }) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange).help("Code is waiting for your permission")
        } else if pair.codeBusy {
            ProgressView().controlSize(.small).help("Code is working")
        } else if desk.unread(pair) > 0 {
            Circle().fill(Color.teal).frame(width: 8, height: 8).help("New from the learning twin")
        } else if pair.allowAll {
            Image(systemName: "lock.open.fill").imageScale(.small).foregroundStyle(.orange).help("Allow all is on")
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var desk: Desk
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                VStack(spacing: 9) {
                    Text("Code with Copilot. Learn from every turn.").font(.system(size: 26, weight: .bold))
                        .multilineTextAlignment(.center)
                    Text("Each workspace gets two conversations: one that builds, and a private twin that explains what changed and why.")
                        .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
                }
                HStack(alignment: .center, spacing: 12) {
                    feature(.code, "Code builds",
                            "Edits files and runs commands in your folder, asking first unless you allow all.")
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.right").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                        Text("one-way").font(.caption2).foregroundStyle(.tertiary)
                    }
                    feature(.learn, "Learn explains",
                            "Choices, tradeoffs and what-ifs from what actually happened. Code never sees your questions.")
                }
                VStack(spacing: 10) {
                    Button { desk.chooseFolder() } label: {
                        Label("Choose Workspace…", systemImage: "folder.badge.plus").padding(.horizontal, 10).padding(.vertical, 3)
                    }
                    .buttonStyle(.borderedProminent).tint(.indigo).controlSize(.large).disabled(!desk.ready)
                    if desk.ready {
                        Text("Tip: start with a project you don't mind changing.").font(.caption).foregroundStyle(.tertiary)
                    } else if desk.problem == nil {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Connecting to Copilot…") }
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func feature(_ lane: Lane, _ title: String, _ body: String) -> some View {
        let tint = Palette.tint(lane)
        return VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient)
                Image(systemName: Palette.icon(lane)).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            Text(title).font(.headline)
            Text(body).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 250, alignment: .leading)
        .frame(minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.2)))
    }
}
