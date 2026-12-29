import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)

if CommandLine.arguments.contains("--preview") {
    let vc = MainViewController()
    let win = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 420, height: 560),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    win.contentViewController = vc
    vc.configureForPreview()
    win.displayIfNeeded()

    let v = win.contentView!
    if let bmp = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
        v.cacheDisplay(in: v.bounds, to: bmp)
        if let data = bmp.representation(using: .png, properties: [:]) {
            try? FileManager.default.createDirectory(
                atPath: "/tmp/mandarin-ux-r3",
                withIntermediateDirectories: true)
            try? data.write(to: URL(fileURLWithPath: "/tmp/mandarin-ux-r3/preview.png"))
        }
    }
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()
