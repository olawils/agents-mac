import SwiftUI
import UserNotifications

@main
struct AgentsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        Window("Agents", id: "main") {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .frame(minWidth: 860, minHeight: 540)
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Agent…") { store.showNew = true }.keyboardShortcut("n")
            }
            CommandGroup(after: .toolbar) {
                Button("Bigger Text") { store.zoom(1) }.keyboardShortcut("+")
                Button("Smaller Text") { store.zoom(-1) }.keyboardShortcut("-")
                Button("Actual Size") { store.zoom(0) }.keyboardShortcut("0")
                Divider()
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        UNUserNotificationCenter.current().delegate = self
        MainActor.assumeIsolated { Store.shared.boot(arguments: CommandLine.arguments) }
        // Cmd-= (the unshifted plus key) also makes text bigger.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == .command, e.charactersIgnoringModifiers == "=" {
                MainActor.assumeIsolated { Store.shared.zoom(1) }
                return nil
            }
            return e
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let store = Store.shared
            let n = store.runningCount
            if n > 0 {
                let alert = NSAlert()
                alert.messageText = n == 1 ? "1 agent is still running" : "\(n) agents are still running"
                alert.informativeText = "Quitting stops them. Their transcripts stay in the list, and you can resume them later."
                alert.addButton(withTitle: "Stop and Quit")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
            }
            store.stopAllForQuit()
            return .terminateNow
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let s = response.notification.request.content.userInfo["agent"] as? String, let id = UUID(uuidString: s) {
            DispatchQueue.main.async { Store.shared.selection = id }
        }
        completionHandler()
    }
}
