import AppKit
import SwiftUI

@main
struct TwinDeskApp: App {
    @StateObject private var desk = Desk()
    var body: some Scene {
        Window("TwinDesk", id: "desk") {
            DeskView()
                .environmentObject(desk)
                .onAppear { desk.start() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in desk.stop() }
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Session…") { desk.chooseFolder() }
                    .keyboardShortcut("n")
                    .disabled(!desk.ready)
            }
            CommandGroup(after: .sidebar) {
                Button(desk.showTwin ? "Hide Learning Twin" : "Show Learning Twin") { desk.showTwin.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button("Message Code") { desk.focus(.code) }
                    .keyboardShortcut("1").disabled(desk.current == nil)
                Button("Ask the Twin") { desk.focus(.learn) }
                    .keyboardShortcut("2").disabled(desk.current == nil)
                Divider()
            }
        }
    }
}
