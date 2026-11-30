#if os(macOS)
import AppKit

@main
enum PATMain {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}
#else
import Glibc

@main
enum PATMain {
    static func main() {
        fputs("PAT is a macOS application. Build it on macOS 13 or later.\n", stderr)
        exit(1)
    }
}
#endif
