#if os(macOS)
import AppKit
import PATCore

enum StatusMenu {
    static func rebuild(
        _ menu: NSMenu,
        model: PetModel,
        cipherVersion: String,
        target: PetController
    ) {
        menu.removeAllItems()
        let status = NSMenuItem(title: statusTitle(model), action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        if model.isCapturing {
            let capturing = NSMenuItem(title: "Pebble can see the screen", action: nil, keyEquivalent: "")
            capturing.isEnabled = false
            menu.addItem(capturing)
        }

        menu.addItem(.separator())

        let hideTitle = model.state == .hidden ? "Show Pebble" : "Hide Pebble"
        menu.addItem(item(hideTitle, #selector(PetController.toggleHidden(_:)), target))

        let pause = item(
            model.state == .paused ? "Resume" : "Pause",
            #selector(PetController.togglePause(_:)),
            target
        )
        pause.state = model.state == .paused ? .on : .off
        menu.addItem(pause)

        let presenting = item("Presenting", #selector(PetController.togglePresenting(_:)), target)
        presenting.state = model.presenting ? .on : .off
        menu.addItem(presenting)

        let sharing = item(
            "Hide While Screen Sharing",
            #selector(PetController.toggleHideWhileSharing(_:)),
            target
        )
        sharing.state = model.hideWhileScreenSharing ? .on : .off
        menu.addItem(sharing)

        if model.isConcealed, model.shareConceals, !model.presenting, !model.fullscreen, let explanation = model.share.explanation {
            let hidden = NSMenuItem(title: "Hidden: \(explanation)", action: nil, keyEquivalent: "")
            hidden.isEnabled = false
            menu.addItem(hidden)
            menu.addItem(item(text("הצג בכל זאת", "Show anyway"), #selector(PetController.showAnyway(_:)), target))
        } else if model.share.detectionLimited {
            let limited = NSMenuItem(title: text("זיהוי השיתוף מוגבל", "share detection limited"), action: nil, keyEquivalent: "")
            limited.isEnabled = false
            menu.addItem(limited)
        } else if let explanation = model.share.explanation, model.share.badge {
            let badge = NSMenuItem(title: explanation, action: nil, keyEquivalent: "")
            badge.isEnabled = false
            menu.addItem(badge)
        } else {
            let detected = NSMenuItem(title: "Screen sharing: Not detected", action: nil, keyEquivalent: "")
            detected.isEnabled = false
            menu.addItem(detected)
        }

        let look = item(text("הסתכל על המסך", "Look at screen"), #selector(PetController.lookAtScreen(_:)), target)
        look.isEnabled = RingGate.canOpen(
            cardsCollapsed: model.cardsCollapsed,
            concealed: model.isConcealed,
            actionsLocked: !model.bundleSealed,
            entry: .menu
        )
        menu.addItem(look)

        menu.addItem(.separator())
        let updatesItem = item(text("בדוק עדכונים", "Check for Updates"), #selector(PetController.checkForUpdates(_:)), target)
        updatesItem.isEnabled = model.bundleSealed
        menu.addItem(updatesItem)
        let checks = item(text("בדוק עדכונים אוטומטית", "Check for updates automatically"), #selector(PetController.toggleAutomaticChecks(_:)), target)
        checks.state = model.automaticUpdateChecks ? .on : .off
        checks.isEnabled = model.bundleSealed
        menu.addItem(checks)
        if let status = model.updateStatus, !status.isEmpty {
            let line = NSMenuItem(title: status, action: nil, keyEquivalent: "")
            line.isEnabled = false
            menu.addItem(line)
        }

        menu.addItem(.separator())
        menu.addItem(aiMenu())
        let database = NSMenuItem(title: databaseTitle(model, cipherVersion: cipherVersion), action: nil, keyEquivalent: "")
        database.isEnabled = false
        menu.addItem(database)

        #if DEBUG
        menu.addItem(.separator())
        let debug = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
        let debugMenu = NSMenu()
        debugMenu.autoenablesItems = false
        debugMenu.addItem(item("Cycle State", #selector(PetController.cycleState(_:)), target))
        debugMenu.addItem(.separator())
        for state in PebbleState.allCases {
            let entry = item(state.menuTitle, #selector(PetController.pickState(_:)), target)
            entry.representedObject = state.rawValue
            entry.state = model.state == state ? .on : .off
            debugMenu.addItem(entry)
        }
        debugMenu.addItem(.separator())
        let capture = item("Toggle Capture Indicator", #selector(PetController.toggleCapturing(_:)), target)
        capture.state = model.isCapturing ? .on : .off
        debugMenu.addItem(capture)
        debugMenu.addItem(item("Preview Approval Card", #selector(PetController.previewApproval(_:)), target))
        debug.submenu = debugMenu
        menu.addItem(debug)
        #endif

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit PAT", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private static func statusTitle(_ model: PetModel) -> String {
        if model.presenting && model.isConcealed { return "Pebble is off-screen (Presenting)" }
        if model.fullscreen && model.isConcealed { return "Pebble is off-screen (full screen)" }
        if model.shareConceals && model.isConcealed {
            return "Pebble is off-screen (\(model.share.explanation ?? "screen sharing"))"
        }
        return "Pebble: \(model.state.menuTitle)"
    }

    private static func databaseTitle(_ model: PetModel, cipherVersion: String) -> String {
        guard model.databaseAvailable else { return "Database unavailable" }
        if cipherVersion.isEmpty { return "Database: SQLCipher" }
        return "Database: SQLCipher \(cipherVersion)"
    }

    private static func aiMenu() -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for provider in [ClaudeProvider(), GeminiProvider(), OllamaProvider()] as [any AIProvider] {
            let item = NSMenuItem(
                title: "\(provider.displayName) — not connected",
                action: nil,
                keyEquivalent: ""
            )
            item.isEnabled = false
            menu.addItem(item)
        }
        let parent = NSMenuItem(title: "AI", action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }

    private static func text(_ hebrew: String, _ english: String) -> String {
        Locale.preferredLanguages.first?.hasPrefix("he") == true ? hebrew : english
    }

    private static func item(_ title: String, _ action: Selector, _ target: AnyObject) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        return item
    }
}
#endif
