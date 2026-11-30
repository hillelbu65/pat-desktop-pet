#if os(macOS)
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = PetController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
#endif
