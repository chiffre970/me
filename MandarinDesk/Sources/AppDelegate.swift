import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var mainVC: MainViewController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        mainVC = MainViewController()
        let contentRect = NSRect(x: 0, y: 0, width: 420, height: 530)
        window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.backgroundColor = Win95.face
        window.minSize = NSSize(width: 380, height: 480)
        window.contentViewController = mainVC
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        mainVC?.saveState()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit Mandarin Desk",
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let practiceItem = NSMenuItem(title: "Practice", action: nil, keyEquivalent: "")
        let practiceMenu = NSMenu(title: "Practice")
        for mode in PracticeMode.allCases {
            let item = NSMenuItem(title: mode.rawValue,
                                  action: #selector(MainViewController.setPracticeMode(_:)),
                                  keyEquivalent: "")
            if mode == .mixed { item.state = .on }
            practiceMenu.addItem(item)
        }
        practiceItem.submenu = practiceMenu
        mainMenu.addItem(practiceItem)

        let cardsItem = NSMenuItem(title: "Cards", action: nil, keyEquivalent: "")
        let cardsMenu = NSMenu(title: "Cards")
        cardsMenu.addItem(NSMenuItem(title: "Show Statistics",
                                     action: #selector(MainViewController.showStats),
                                     keyEquivalent: "i"))
        cardsMenu.addItem(NSMenuItem.separator())
        cardsMenu.addItem(NSMenuItem(title: "Reported Words\u{2026}",
                                     action: #selector(MainViewController.showReportedWords),
                                     keyEquivalent: ""))
        cardsItem.submenu = cardsMenu
        mainMenu.addItem(cardsItem)

        let speechItem = NSMenuItem(title: "Speech", action: nil, keyEquivalent: "")
        let speechMenu = NSMenu(title: "Speech")
        let cloudItem = NSMenuItem(title: "Use Cloud Recognition",
                                   action: #selector(MainViewController.toggleCloudRecognition(_:)),
                                   keyEquivalent: "")
        speechMenu.addItem(cloudItem)
        speechItem.submenu = speechMenu
        mainMenu.addItem(speechItem)

        NSApp.mainMenu = mainMenu
    }
}
