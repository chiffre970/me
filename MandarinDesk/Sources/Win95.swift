import AppKit

// MARK: - Win95 Design Tokens

enum Win95 {
    static let face      = NSColor(red: 0.757, green: 0.750, blue: 0.737, alpha: 1)
    static let navy      = NSColor(red: 0.000, green: 0.000, blue: 0.502, alpha: 1)
    static let teal      = NSColor(red: 0.000, green: 0.502, blue: 0.502, alpha: 1)
    static let white     = NSColor.white
    static let black     = NSColor.black
    static let light     = NSColor(white: 0.878, alpha: 1)
    static let shadow    = NSColor(white: 0.502, alpha: 1)
    static let dark      = NSColor(white: 0.251, alpha: 1)
    static let warmIvory = NSColor(red: 0.980, green: 0.962, blue: 0.902, alpha: 1)

    static let buttonFont      = NSFont.systemFont(ofSize: 11, weight: .regular)
    static let labelFont       = NSFont.systemFont(ofSize: 11)
    static let boldFont        = NSFont.boldSystemFont(ofSize: 11)
    static let titleFont       = NSFont.boldSystemFont(ofSize: 11)
    static let hanziFont       = NSFont.systemFont(ofSize: 48, weight: .light)
    static let traditionalFont = NSFont.systemFont(ofSize: 14, weight: .light)
    static let pinyinFont      = NSFont.systemFont(ofSize: 14, weight: .regular)
    static let meaningFont     = NSFont.boldSystemFont(ofSize: 13)
    static let detailsFont     = NSFont.systemFont(ofSize: 11)
    static let feedbackFont    = NSFont.boldSystemFont(ofSize: 22)
    static let smallFont       = NSFont.systemFont(ofSize: 10)

    static func drawBevel(in rect: NSRect, raised: Bool) {
        let w = rect.width, h = rect.height
        let x = rect.origin.x, y = rect.origin.y
        let outerTL:  NSColor = raised ? white  : dark
        let innerTL:  NSColor = raised ? light  : shadow
        let innerBR:  NSColor = raised ? shadow : light
        let outerBR:  NSColor = raised ? dark   : white

        outerTL.setFill()
        NSRect(x: x,     y: y,       width: w,   height: 1).fill()
        NSRect(x: x,     y: y,       width: 1,   height: h).fill()
        innerTL.setFill()
        NSRect(x: x+1,   y: y+1,     width: w-2, height: 1).fill()
        NSRect(x: x+1,   y: y+1,     width: 1,   height: h-2).fill()
        innerBR.setFill()
        NSRect(x: x+1,   y: y+h-2,   width: w-2, height: 1).fill()
        NSRect(x: x+w-2, y: y+1,     width: 1,   height: h-2).fill()
        outerBR.setFill()
        NSRect(x: x,     y: y+h-1,   width: w,   height: 1).fill()
        NSRect(x: x+w-1, y: y,       width: 1,   height: h).fill()
    }

    static func drawGroove(in rect: NSRect) {
        let w = rect.width, h = rect.height
        let x = rect.origin.x, y = rect.origin.y
        shadow.setFill()
        NSRect(x: x, y: y,   width: w, height: 1).fill()
        NSRect(x: x, y: y,   width: 1, height: h).fill()
        white.setFill()
        NSRect(x: x, y: y+1, width: w, height: 1).fill()
        NSRect(x: x+1, y: y, width: 1, height: h).fill()
    }

    static func makeBookIcon(size: CGFloat = 32) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        defer { img.unlockFocus() }
        let s = size / 32.0
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: x*s, y: y*s, width: w*s, height: h*s)
        }
        NSColor(red: 0.95, green: 0.93, blue: 0.85, alpha: 1).setFill()
        r(2, 4, 12, 24).fill(); r(18, 4, 12, 24).fill()
        NSColor(red: 0.2, green: 0.1, blue: 0.0, alpha: 1).setFill()
        r(2, 4, 12, 1).fill(); r(2, 4, 1, 24).fill()
        r(2, 27, 12, 1).fill(); r(13, 4, 1, 24).fill()
        r(18, 4, 12, 1).fill(); r(18, 4, 1, 24).fill()
        r(18, 27, 12, 1).fill(); r(29, 4, 1, 24).fill()
        NSColor(red: 0.4, green: 0.2, blue: 0.05, alpha: 1).setFill()
        r(14, 3, 4, 26).fill()
        NSColor(red: 0.6, green: 0.35, blue: 0.1, alpha: 1).setFill()
        r(15, 3, 1, 26).fill()
        NSColor(red: 0.7, green: 0.75, blue: 0.9, alpha: 0.8).setFill()
        for row in stride(from: 8.0, through: 24.0, by: 4.0) { r(4, row, 8, 1).fill() }
        NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1).setFill()
        r(21, 8, 8, 1).fill(); r(24, 8, 1, 8).fill()
        r(20, 14, 10, 1).fill(); r(20, 17, 4, 1).fill()
        r(26, 17, 4, 1).fill(); r(21, 20, 8, 1).fill()
        img.isTemplate = false
        return img
    }
}

// MARK: - Win95 Panel

class Win95Panel: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill()
        bounds.fill()
        Win95.drawBevel(in: bounds, raised: true)
    }
}

// MARK: - Caption Button (close / min / max)

class Win95CaptionButton: NSView {
    enum Symbol { case close, minimize, maximize }
    let symbol: Symbol
    var action: (() -> Void)?
    private var isPressed = false
    override var isFlipped: Bool { true }

    init(symbol: Symbol) {
        self.symbol = symbol
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill()
        bounds.fill()
        Win95.drawBevel(in: bounds, raised: !isPressed)
        let off: CGFloat = isPressed ? 1 : 0
        let cx = bounds.midX + off, cy = bounds.midY + off
        NSColor.black.setStroke()
        NSColor.black.setFill()
        switch symbol {
        case .close:
            let p = NSBezierPath()
            p.lineWidth = 1.5
            p.move(to: NSPoint(x: cx - 3, y: cy - 3))
            p.line(to: NSPoint(x: cx + 3, y: cy + 3))
            p.move(to: NSPoint(x: cx + 3, y: cy - 3))
            p.line(to: NSPoint(x: cx - 3, y: cy + 3))
            p.stroke()
        case .minimize:
            NSRect(x: cx - 3, y: cy + 2, width: 6, height: 2).fill()
        case .maximize:
            let r = NSRect(x: cx - 4, y: cy - 3, width: 8, height: 7)
            let p = NSBezierPath(rect: r); p.lineWidth = 1; p.stroke()
            NSRect(x: r.origin.x, y: r.origin.y, width: r.width, height: 2).fill()
        }
    }

    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let was = isPressed; isPressed = false; needsDisplay = true
        if was && bounds.contains(convert(event.locationInWindow, from: nil)) { action?() }
    }
    override func mouseDragged(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if inside != isPressed { isPressed = inside; needsDisplay = true }
    }
}

// MARK: - Gradient Title Bar (draggable, with caption buttons)

class Win95TitleBar: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private var closeBtn: Win95CaptionButton!
    private var minBtn: Win95CaptionButton!
    private var maxBtn: Win95CaptionButton!

    var title: String = "Mandarin Desk" {
        didSet { titleLabel.stringValue = title }
    }
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        iconView.image = Win95.makeBookIcon(size: 16)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = Win95.titleFont
        titleLabel.textColor = .white
        titleLabel.backgroundColor = .clear
        titleLabel.isBordered = false
        titleLabel.isSelectable = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        closeBtn = Win95CaptionButton(symbol: .close)
        closeBtn.action = { NSApp.terminate(nil) }
        maxBtn = Win95CaptionButton(symbol: .maximize)
        maxBtn.action = { NSApp.mainWindow?.zoom(nil) }
        minBtn = Win95CaptionButton(symbol: .minimize)
        minBtn.action = { NSApp.mainWindow?.miniaturize(nil) }

        for btn in [minBtn!, maxBtn!, closeBtn!] {
            btn.translatesAutoresizingMaskIntoConstraints = false
            addSubview(btn)
        }

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 4),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            closeBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            closeBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 16),
            closeBtn.heightAnchor.constraint(equalToConstant: 14),

            maxBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -1),
            maxBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
            maxBtn.widthAnchor.constraint(equalToConstant: 16),
            maxBtn.heightAnchor.constraint(equalToConstant: 14),

            minBtn.trailingAnchor.constraint(equalTo: maxBtn.leadingAnchor, constant: -1),
            minBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
            minBtn.widthAnchor.constraint(equalToConstant: 16),
            minBtn.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    override func draw(_ dirtyRect: NSRect) {
        let left = NSColor(red: 0.05, green: 0.15, blue: 0.55, alpha: 1)
        let right = NSColor(red: 0.39, green: 0.58, blue: 0.93, alpha: 1)
        NSGradient(starting: left, ending: right)?.draw(in: bounds, angle: 0)
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

// MARK: - 7-Segment LED Counter

class LEDCounterView: NSView {
    var value: Int = 0 { didSet { needsDisplay = true } }
    var digitCount: Int = 3
    override var isFlipped: Bool { true }

    private static let segMap: [[Bool]] = [
        [true,  true,  true,  true,  true,  true,  false],
        [false, true,  true,  false, false, false, false],
        [true,  true,  false, true,  true,  false, true],
        [true,  true,  true,  true,  false, false, true],
        [false, true,  true,  false, false, true,  true],
        [true,  false, true,  true,  false, true,  true],
        [true,  false, true,  true,  true,  true,  true],
        [true,  true,  true,  false, false, false, false],
        [true,  true,  true,  true,  true,  true,  true],
        [true,  true,  true,  true,  false, true,  true],
    ]
    private let onColor  = NSColor(red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0)
    private let offColor = NSColor(red: 0.25, green: 0.02, blue: 0.02, alpha: 1.0)
    private let bgColor  = NSColor(red: 0.06, green: 0.06, blue: 0.04, alpha: 1.0)

    override func draw(_ dirtyRect: NSRect) {
        bgColor.setFill(); bounds.fill()
        Win95.drawBevel(in: bounds, raised: false)
        let ins: CGFloat = 3
        let dw = floor((bounds.width - ins * 2) / CGFloat(digitCount))
        let dh = bounds.height - ins * 2
        var v = max(0, min(value, 999))
        var digits = [Int]()
        for _ in 0..<digitCount { digits.insert(v % 10, at: 0); v /= 10 }
        for (i, d) in digits.enumerated() {
            drawDigit(d, in: NSRect(x: ins + CGFloat(i) * dw, y: ins, width: dw - 1, height: dh))
        }
    }

    private func drawDigit(_ d: Int, in r: NSRect) {
        guard d >= 0 && d <= 9 else { return }
        let segs = Self.segMap[d]
        let x = r.origin.x, y = r.origin.y, w = r.width, h = r.height
        let t = max(2, floor(w * 0.18))
        let g: CGFloat = 1
        let halfV = (h - 3 * t) / 2 - g
        let rects: [NSRect] = [
            NSRect(x: x+t+g,   y: y,              width: w-2*t-2*g, height: t),
            NSRect(x: x+w-t,   y: y+t+g,          width: t,         height: halfV),
            NSRect(x: x+w-t,   y: y+(h+t)/2+g,    width: t,         height: halfV),
            NSRect(x: x+t+g,   y: y+h-t,          width: w-2*t-2*g, height: t),
            NSRect(x: x,       y: y+(h+t)/2+g,    width: t,         height: halfV),
            NSRect(x: x,       y: y+t+g,          width: t,         height: halfV),
            NSRect(x: x+t+g,   y: y+(h-t)/2,      width: w-2*t-2*g, height: t),
        ]
        for (i, sr) in rects.enumerated() {
            (segs[i] ? onColor : offColor).setFill(); sr.fill()
        }
    }
}

// MARK: - Scoreboard

class Win95Scoreboard: NSView {
    let streakCounter = LEDCounterView()
    let bestCounter = LEDCounterView()
    override var isFlipped: Bool { true }

    override init(frame: NSRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        let sl = makeLabel("STREAK")
        let bl = makeLabel("BEST")
        for v: NSView in [sl, streakCounter, bl, bestCounter] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            sl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            sl.centerYAnchor.constraint(equalTo: centerYAnchor),
            streakCounter.leadingAnchor.constraint(equalTo: sl.trailingAnchor, constant: 4),
            streakCounter.centerYAnchor.constraint(equalTo: centerYAnchor),
            streakCounter.widthAnchor.constraint(equalToConstant: 48),
            streakCounter.heightAnchor.constraint(equalToConstant: 26),
            bl.trailingAnchor.constraint(equalTo: bestCounter.leadingAnchor, constant: -4),
            bl.centerYAnchor.constraint(equalTo: centerYAnchor),
            bestCounter.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            bestCounter.centerYAnchor.constraint(equalTo: centerYAnchor),
            bestCounter.widthAnchor.constraint(equalToConstant: 48),
            bestCounter.heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    private func makeLabel(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = NSFont.systemFont(ofSize: 9, weight: .bold)
        l.textColor = NSColor(white: 0.55, alpha: 1)
        l.isSelectable = false
        return l
    }

    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill(); bounds.fill()
        // outer raised frame, then inner inset
        Win95.drawBevel(in: bounds, raised: true)
        Win95.drawBevel(in: bounds.insetBy(dx: 2, dy: 2), raised: false)
    }
}

// MARK: - Win95 Button

class Win95Button: NSView {
    var title: String = "" { didSet { needsDisplay = true } }
    var font: NSFont = Win95.buttonFont { didSet { needsDisplay = true } }
    var textColor: NSColor = .black { didSet { needsDisplay = true } }
    var action: (() -> Void)?
    var isEnabled: Bool = true {
        didSet { needsDisplay = true; alphaValue = isEnabled ? 1.0 : 0.5 }
    }
    private(set) var isPressed = false
    override var isFlipped: Bool { true }

    convenience init(title: String, action: (() -> Void)? = nil) {
        self.init(frame: .zero); self.title = title; self.action = action
    }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = false }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill(); bounds.fill()
        Win95.drawBevel(in: bounds, raised: !isPressed)
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: textColor, .paragraphStyle: ps
        ]
        let str = NSAttributedString(string: title, attributes: attrs)
        let sz = str.size()
        let off: CGFloat = isPressed ? 1 : 0
        str.draw(in: NSRect(
            x: (bounds.width - sz.width) / 2 + off,
            y: (bounds.height - sz.height) / 2 + off,
            width: sz.width + 2, height: sz.height + 2))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }; isPressed = true; needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let was = isPressed; isPressed = false; needsDisplay = true
        if was && bounds.contains(convert(event.locationInWindow, from: nil)) { action?() }
    }
    override func mouseDragged(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if inside != isPressed { isPressed = inside; needsDisplay = true }
    }
    override var acceptsFirstResponder: Bool { true }
}

// MARK: - Win95 Label

class Win95Label: NSTextField {
    override var isFlipped: Bool { true }
    convenience init(text: String, font: NSFont = Win95.labelFont) {
        self.init(labelWithString: text)
        self.font = font; self.textColor = Win95.black
        self.backgroundColor = Win95.face; self.drawsBackground = false
        self.isBordered = false; self.isSelectable = false
    }
}

// MARK: - Win95 Separator

class Win95Separator: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { Win95.drawGroove(in: bounds) }
}

// MARK: - Win95 Scroll View

class Win95ScrollView: NSScrollView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill(); bounds.fill()
        Win95.drawBevel(in: bounds, raised: false)
    }
}

// MARK: - Status Dot

class StatusDot: NSView {
    enum State { case neutral, match, mismatch }
    var state: State = .neutral { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor
        switch state {
        case .neutral:  color = Win95.shadow
        case .match:    color = NSColor(red: 0, green: 0.6, blue: 0, alpha: 1)
        case .mismatch: color = NSColor(red: 0.75, green: 0, blue: 0, alpha: 1)
        }
        let inset = bounds.insetBy(dx: 2, dy: 2)
        let path = NSBezierPath(ovalIn: inset)
        color.setFill(); path.fill()
        Win95.dark.setStroke(); path.lineWidth = 0.5; path.stroke()
    }
}

// MARK: - Win95 Segmented Control

class Win95SegmentedControl: NSView {
    private let titles: [String]
    private(set) var selectedIndex: Int = 0
    var onChange: ((Int) -> Void)?
    override var isFlipped: Bool { true }

    init(titles: [String]) { self.titles = titles; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    func select(_ index: Int) {
        guard index >= 0, index < titles.count else { return }
        selectedIndex = index; needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill(); bounds.fill()
        let count = CGFloat(titles.count)
        let segW = floor(bounds.width / count)
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        for (i, title) in titles.enumerated() {
            let xOff = CGFloat(i) * segW
            let w = (i == titles.count - 1) ? (bounds.width - xOff) : segW
            let rect = NSRect(x: xOff, y: 0, width: w, height: bounds.height)
            let raised = i != selectedIndex
            if !raised {
                NSColor(white: 0.72, alpha: 1).setFill()
                rect.fill()
            }
            Win95.drawBevel(in: rect, raised: raised)
            let off: CGFloat = raised ? 0 : 1
            let displayTitle = (i == selectedIndex) ? "\u{2713} \(title)" : title
            let attrs: [NSAttributedString.Key: Any] = [
                .font: Win95.boldFont, .foregroundColor: NSColor.black, .paragraphStyle: ps
            ]
            let str = NSAttributedString(string: displayTitle, attributes: attrs)
            let sz = str.size()
            str.draw(in: NSRect(
                x: rect.minX + (rect.width - sz.width) / 2 + off,
                y: rect.minY + (rect.height - sz.height) / 2 + off,
                width: sz.width + 2, height: sz.height + 2))
        }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard bounds.contains(pt) else { return }
        let segW = bounds.width / CGFloat(titles.count)
        let idx = max(0, min(titles.count - 1, Int(pt.x / segW)))
        if idx != selectedIndex { selectedIndex = idx; needsDisplay = true; onChange?(idx) }
    }
    override var acceptsFirstResponder: Bool { true }
}

// MARK: - Win95 Inset Panel (recessed, warm-ivory fill)

class Win95InsetPanel: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Win95.warmIvory.setFill()
        bounds.fill()
        Win95.drawBevel(in: bounds, raised: false)
    }
}

// MARK: - Win95 Status Bar

class Win95StatusBar: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Win95.face.setFill()
        bounds.fill()
        // top groove line
        Win95.shadow.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        Win95.white.setFill()
        NSRect(x: 0, y: 1, width: bounds.width, height: 1).fill()
    }
}

// MARK: - Clickable Label

class ClickableLabel: NSTextField {
    var onClick: (() -> Void)?
    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if onClick != nil && !stringValue.isEmpty {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }
}
