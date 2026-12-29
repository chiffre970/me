import AppKit
import AVFoundation

class MainViewController: NSViewController {

    // MARK: - State

    private var deckManager = DeckManager()
    private var speechManager = SpeechManager()
    private var practiceSession = PracticeSession()
    private var currentCard: Card?
    private var refreshTimer: Timer?
    private var eventMonitor: Any?

    private var practiceMode: PracticeMode = .mixed
    private enum InputMode { case word, sentence }
    private var inputMode: InputMode = .word
    private var currentSkillLevel: SkillLevel = .pronunciation
    private var speechAvailable = true
    private var detailsVisible = false
    private var feedbackDetailBase: String = ""
    private var lastTranscript: String = ""
    private var manuallyPaused = false

    // MARK: - UI

    private var titleBar: Win95TitleBar!
    private var scoreboard: Win95Scoreboard!
    // Dictionary panel
    private var dictPanel: Win95InsetPanel!
    private var modeLabel: NSTextField!
    private var hanziLabel: ClickableLabel!
    private var traditionalLabel: NSTextField!
    private var pinyinLabel: NSTextField!
    private var meaningLabel: NSTextField!
    // Details (expandable)
    private var infoBtn: Win95Button!
    private var detailsScroll: NSScrollView!
    private var detailsHeight: NSLayoutConstraint!
    // Result area
    private var feedbackLabel: NSTextField!
    private var exampleZhLabel: NSTextField!
    private var exampleEnLabel: NSTextField!
    private var feedbackDetail: NSTextField!
    // Control strip
    private var speakBtn: Win95Button!
    private var playBtn: Win95Button!
    private var inputModeControl: Win95SegmentedControl!
    // Manual rating fallback
    private var manualRow: NSStackView!
    private var manualHeight: NSLayoutConstraint!
    // Status bar
    private var statusBar: Win95StatusBar!
    private var stateLabel: NSTextField!
    private var queueLabel: NSTextField!
    private var reportBtn: Win95Button!

    // MARK: - Lifecycle

    override func loadView() {
        let v = Win95Panel()
        v.frame = NSRect(x: 0, y: 0, width: 420, height: 530)
        self.view = v
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        speechManager.delegate = self
        buildUI()
        installKeyHandler()
        installWindowObserver()
        practiceSession.onCountdownTick = { [weak self] value in
            self?.updateCountdownDisplay(value)
        }
        practiceSession.handsFree = true
        loadNextCard()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.requestInitialMicPermission()
        }
    }

    deinit {
        if let m = eventMonitor { NSEvent.removeMonitor(m) }
        NotificationCenter.default.removeObserver(self)
        refreshTimer?.invalidate()
        practiceSession.cancelCountdown()
    }

    // MARK: - Build UI

    private func buildUI() {
        let M: CGFloat = 10

        // MARK: Title bar
        titleBar = Win95TitleBar(frame: .zero)
        titleBar.title = "Mandarin Desk"
        titleBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleBar)

        // MARK: Scoreboard
        scoreboard = Win95Scoreboard(frame: .zero)
        scoreboard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scoreboard)

        // MARK: Dictionary panel (recessed warm-ivory)
        dictPanel = Win95InsetPanel()
        dictPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dictPanel)

        modeLabel = makeLabel("", font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                              color: Win95.shadow, align: .center)
        dictPanel.addSubview(modeLabel)

        let hl = ClickableLabel(labelWithString: "")
        hl.font = Win95.hanziFont
        hl.textColor = Win95.black
        hl.alignment = .center
        hl.translatesAutoresizingMaskIntoConstraints = false
        hl.lineBreakMode = .byTruncatingTail
        hl.isSelectable = false
        hl.onClick = { [weak self] in self?.hanziClicked() }
        hanziLabel = hl
        dictPanel.addSubview(hanziLabel)

        traditionalLabel = makeLabel("", font: Win95.traditionalFont, color: Win95.shadow, align: .center)
        dictPanel.addSubview(traditionalLabel)

        pinyinLabel = makeLabel("", font: Win95.pinyinFont, color: Win95.teal, align: .center)
        dictPanel.addSubview(pinyinLabel)

        meaningLabel = makeLabel("", font: Win95.meaningFont, color: Win95.dark, align: .center)
        meaningLabel.lineBreakMode = .byWordWrapping
        meaningLabel.maximumNumberOfLines = 2
        dictPanel.addSubview(meaningLabel)

        infoBtn = Win95Button(title: "i")
        infoBtn.font = NSFont(name: "Georgia-Italic", size: 11) ?? Win95.boldFont
        infoBtn.translatesAutoresizingMaskIntoConstraints = false
        infoBtn.action = { [weak self] in self?.toggleDetails() }
        dictPanel.addSubview(infoBtn)

        NSLayoutConstraint.activate([
            modeLabel.topAnchor.constraint(equalTo: dictPanel.topAnchor, constant: 6),
            modeLabel.leadingAnchor.constraint(equalTo: dictPanel.leadingAnchor, constant: 8),
            modeLabel.trailingAnchor.constraint(equalTo: dictPanel.trailingAnchor, constant: -8),
            modeLabel.heightAnchor.constraint(equalToConstant: 16),

            hanziLabel.topAnchor.constraint(equalTo: modeLabel.bottomAnchor, constant: 4),
            hanziLabel.leadingAnchor.constraint(equalTo: dictPanel.leadingAnchor, constant: 8),
            hanziLabel.trailingAnchor.constraint(equalTo: dictPanel.trailingAnchor, constant: -8),
            hanziLabel.heightAnchor.constraint(equalToConstant: 64),

            traditionalLabel.topAnchor.constraint(equalTo: hanziLabel.bottomAnchor, constant: 0),
            traditionalLabel.leadingAnchor.constraint(equalTo: dictPanel.leadingAnchor, constant: 8),
            traditionalLabel.trailingAnchor.constraint(equalTo: dictPanel.trailingAnchor, constant: -8),
            traditionalLabel.heightAnchor.constraint(equalToConstant: 16),

            pinyinLabel.topAnchor.constraint(equalTo: traditionalLabel.bottomAnchor, constant: 4),
            pinyinLabel.leadingAnchor.constraint(equalTo: dictPanel.leadingAnchor, constant: 8),
            pinyinLabel.trailingAnchor.constraint(equalTo: dictPanel.trailingAnchor, constant: -8),
            pinyinLabel.heightAnchor.constraint(equalToConstant: 20),

            meaningLabel.topAnchor.constraint(equalTo: pinyinLabel.bottomAnchor, constant: 2),
            meaningLabel.leadingAnchor.constraint(equalTo: dictPanel.leadingAnchor, constant: 8),
            meaningLabel.trailingAnchor.constraint(equalTo: infoBtn.leadingAnchor, constant: -4),
            meaningLabel.bottomAnchor.constraint(equalTo: dictPanel.bottomAnchor, constant: -6),

            infoBtn.trailingAnchor.constraint(equalTo: dictPanel.trailingAnchor, constant: -6),
            infoBtn.bottomAnchor.constraint(equalTo: dictPanel.bottomAnchor, constant: -6),
            infoBtn.widthAnchor.constraint(equalToConstant: 22),
            infoBtn.heightAnchor.constraint(equalToConstant: 20),
        ])

        // MARK: Details scroll (expandable)
        detailsScroll = NSScrollView()
        detailsScroll.translatesAutoresizingMaskIntoConstraints = false
        detailsScroll.hasVerticalScroller = true
        detailsScroll.borderType = .bezelBorder
        detailsScroll.autohidesScrollers = true
        let tv = NSTextView()
        tv.isEditable = false; tv.isSelectable = true
        tv.font = Win95.detailsFont; tv.textColor = Win95.black
        tv.backgroundColor = Win95.white
        tv.textContainerInset = NSSize(width: 4, height: 4)
        tv.isVerticallyResizable = true
        tv.textContainer?.widthTracksTextView = true
        detailsScroll.documentView = tv
        view.addSubview(detailsScroll)

        // MARK: Feedback / result area
        feedbackLabel = makeLabel("", font: Win95.feedbackFont, align: .center)
        view.addSubview(feedbackLabel)

        exampleZhLabel = makeLabel("", font: Win95.pinyinFont, color: Win95.teal, align: .center)
        exampleZhLabel.lineBreakMode = .byWordWrapping
        exampleZhLabel.maximumNumberOfLines = 2
        view.addSubview(exampleZhLabel)

        exampleEnLabel = makeLabel("", font: Win95.smallFont, color: Win95.dark, align: .center)
        exampleEnLabel.lineBreakMode = .byWordWrapping
        exampleEnLabel.maximumNumberOfLines = 2
        view.addSubview(exampleEnLabel)

        feedbackDetail = makeLabel("", font: Win95.smallFont, color: Win95.dark, align: .center)
        view.addSubview(feedbackDetail)

        // MARK: Manual rating fallback
        let agBtn = ratingButton("Again", color: NSColor(red: 0.7, green: 0, blue: 0, alpha: 1))
        agBtn.action = { [weak self] in self?.manualRate(.again) }
        let hdBtn = ratingButton("Hard", color: .black)
        hdBtn.action = { [weak self] in self?.manualRate(.hard) }
        let gdBtn = ratingButton("Good", color: .black)
        gdBtn.action = { [weak self] in self?.manualRate(.good) }
        let ezBtn = ratingButton("Easy", color: NSColor(red: 0, green: 0.5, blue: 0, alpha: 1))
        ezBtn.action = { [weak self] in self?.manualRate(.easy) }
        manualRow = NSStackView(views: [agBtn, hdBtn, gdBtn, ezBtn])
        manualRow.orientation = .horizontal; manualRow.spacing = 6
        manualRow.distribution = .fillEqually
        manualRow.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(manualRow)

        // MARK: Compact control strip
        speakBtn = Win95Button(title: "Pause")
        speakBtn.font = Win95.boldFont
        speakBtn.translatesAutoresizingMaskIntoConstraints = false
        speakBtn.action = { [weak self] in self?.speakBtnClicked() }
        view.addSubview(speakBtn)

        playBtn = Win95Button(title: "▶")
        playBtn.translatesAutoresizingMaskIntoConstraints = false
        playBtn.action = { [weak self] in self?.playTTS() }
        view.addSubview(playBtn)

        inputModeControl = Win95SegmentedControl(titles: ["Word", "Sentence"])
        inputModeControl.translatesAutoresizingMaskIntoConstraints = false
        inputModeControl.onChange = { [weak self] idx in
            self?.switchInputMode(idx == 1 ? .sentence : .word)
        }
        view.addSubview(inputModeControl)

        // MARK: Status bar
        statusBar = Win95StatusBar()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusBar)

        stateLabel = makeLabel("", font: Win95.smallFont, color: Win95.shadow, align: .left)
        statusBar.addSubview(stateLabel)

        queueLabel = makeLabel("", font: Win95.smallFont, color: Win95.shadow, align: .center)
        statusBar.addSubview(queueLabel)

        reportBtn = Win95Button(title: "Report")
        reportBtn.font = Win95.smallFont
        reportBtn.translatesAutoresizingMaskIntoConstraints = false
        reportBtn.action = { [weak self] in self?.reportAndAdvance() }
        statusBar.addSubview(reportBtn)

        NSLayoutConstraint.activate([
            stateLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 8),
            stateLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            stateLabel.widthAnchor.constraint(equalTo: statusBar.widthAnchor, multiplier: 0.45),

            queueLabel.centerXAnchor.constraint(equalTo: statusBar.centerXAnchor),
            queueLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),

            reportBtn.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -6),
            reportBtn.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            reportBtn.widthAnchor.constraint(equalToConstant: 50),
            reportBtn.heightAnchor.constraint(equalToConstant: 20),
        ])

        // MARK: Constraints — main layout
        detailsHeight = detailsScroll.heightAnchor.constraint(equalToConstant: 0)
        manualHeight = manualRow.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 2),
            titleBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 2),
            titleBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -2),
            titleBar.heightAnchor.constraint(equalToConstant: 26),

            scoreboard.topAnchor.constraint(equalTo: titleBar.bottomAnchor, constant: 3),
            scoreboard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            scoreboard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            scoreboard.heightAnchor.constraint(equalToConstant: 42),

            dictPanel.topAnchor.constraint(equalTo: scoreboard.bottomAnchor, constant: 6),
            dictPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            dictPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),

            detailsScroll.topAnchor.constraint(equalTo: dictPanel.bottomAnchor, constant: 4),
            detailsScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            detailsScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            detailsHeight,

            feedbackLabel.topAnchor.constraint(equalTo: detailsScroll.bottomAnchor, constant: 8),
            feedbackLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            feedbackLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            feedbackLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),

            exampleZhLabel.topAnchor.constraint(equalTo: feedbackLabel.bottomAnchor, constant: 4),
            exampleZhLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            exampleZhLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            exampleZhLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 18),

            exampleEnLabel.topAnchor.constraint(equalTo: exampleZhLabel.bottomAnchor, constant: 2),
            exampleEnLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            exampleEnLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            exampleEnLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 16),

            feedbackDetail.topAnchor.constraint(equalTo: exampleEnLabel.bottomAnchor, constant: 4),
            feedbackDetail.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            feedbackDetail.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            feedbackDetail.heightAnchor.constraint(equalToConstant: 16),

            manualRow.topAnchor.constraint(equalTo: feedbackDetail.bottomAnchor, constant: 4),
            manualRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            manualRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            manualHeight,

            speakBtn.topAnchor.constraint(equalTo: manualRow.bottomAnchor, constant: 6),
            speakBtn.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: M),
            speakBtn.widthAnchor.constraint(equalToConstant: 90),
            speakBtn.heightAnchor.constraint(equalToConstant: 26),

            playBtn.centerYAnchor.constraint(equalTo: speakBtn.centerYAnchor),
            playBtn.leadingAnchor.constraint(equalTo: speakBtn.trailingAnchor, constant: 6),
            playBtn.widthAnchor.constraint(equalToConstant: 32),
            playBtn.heightAnchor.constraint(equalToConstant: 26),

            inputModeControl.centerYAnchor.constraint(equalTo: speakBtn.centerYAnchor),
            inputModeControl.leadingAnchor.constraint(equalTo: playBtn.trailingAnchor, constant: 6),
            inputModeControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -M),
            inputModeControl.heightAnchor.constraint(equalToConstant: 26),

            statusBar.topAnchor.constraint(equalTo: speakBtn.bottomAnchor, constant: 6),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 26),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        reportBtn.isHidden = true
        manualRow.isHidden = true
        detailsScroll.isHidden = true
        exampleZhLabel.isHidden = true
        exampleEnLabel.isHidden = true
    }

    private func makeLabel(_ text: String, font: NSFont, color: NSColor = Win95.black, align: NSTextAlignment = .left) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = font; l.textColor = color; l.alignment = align
        l.translatesAutoresizingMaskIntoConstraints = false
        l.lineBreakMode = .byTruncatingTail
        l.isSelectable = false
        return l
    }

    private func ratingButton(_ title: String, color: NSColor) -> Win95Button {
        let b = Win95Button(title: title)
        b.font = Win95.boldFont; b.textColor = color
        b.translatesAutoresizingMaskIntoConstraints = false
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return b
    }

    // MARK: - Initial Permission

    private func requestInitialMicPermission() {
        if !UserDefaults.standard.bool(forKey: "md_micRationale") {
            UserDefaults.standard.set(true, forKey: "md_micRationale")
            let alert = NSAlert()
            alert.messageText = "Voice Practice"
            alert.informativeText = "Mandarin Desk listens to your pronunciation and gives real-time feedback. Audio is processed on-device and never recorded."
            alert.addButton(withTitle: "Enable Microphone")
            alert.addButton(withTitle: "Not Now")
            if alert.runModal() != .alertFirstButtonReturn {
                practiceSession.handsFree = false
                manuallyPaused = true
                speakBtn.title = "Speak"
            }
        }
    }

    // MARK: - Key Handler

    private func installKeyHandler() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.view.window?.isKeyWindow == true else { return event }
            if event.keyCode == 49 {
                self.speakBtnClicked()
                return nil
            }
            if event.keyCode == 15 { // R — retry current card
                self.retryCurrentCard()
                return nil
            }
            return event
        }
    }

    // MARK: - Window Observer

    private func installWindowObserver() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification, object: nil)
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === view.window else { return }
        speechManager.stopListening()
        speechManager.stopSpeaking()
        speechManager.onSpeechFinished = nil
        practiceSession.cancelCountdown()
        if practiceSession.hasPendingGrade {
            practiceSession.commitPendingGrade(deck: deckManager)
            updateScoreboard()
        }
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === view.window else { return }
        guard !manuallyPaused, practiceSession.handsFree, let card = currentCard else { return }
        if practiceSession.isGraded {
            loadNextCard()
            return
        }
        if currentSkillLevel == .pronunciation {
            scheduleAutoSpeak(card)
        } else {
            scheduleAutoListen()
        }
    }

    // MARK: - Card Logic

    func loadNextCard() {
        refreshTimer?.invalidate(); refreshTimer = nil
        speechManager.stopListening(); speechManager.stopSpeaking()
        speechManager.onSpeechFinished = nil
        practiceSession.prepareForNewCard()
        currentCard = nil

        guard let card = deckManager.nextCard() else {
            showEmptyState(); scheduleRefresh(); return
        }
        currentCard = card
        showCard(card)
    }

    private func showCard(_ card: Card) {
        showCardForSkillLevel(card)
        clearFeedback()
        updateScoreboard()
        updateQueueLabel()
        hideDetails()
        speakBtn.title = practiceSession.handsFree ? "Pause" : "Speak"
        speakBtn.isEnabled = true
        if let tv = detailsScroll.documentView as? NSTextView {
            tv.string = card.details
        }

        if currentSkillLevel == .pronunciation {
            scheduleAutoSpeak(card)
        } else if practiceSession.handsFree && !manuallyPaused {
            scheduleAutoListen()
        }
    }

    private func showCardForSkillLevel(_ card: Card) {
        let rec = deckManager.record(for: card)
        let level = SkillLevel.forCard(rec, mode: practiceMode, sessionIndex: deckManager.sessionIndex)
        currentSkillLevel = level
        modeLabel.stringValue = level.prompt

        switch level {
        case .pronunciation:
            hanziLabel.stringValue = card.hanzi
            traditionalLabel.stringValue = card.traditional != card.hanzi ? "(\(card.traditional))" : ""
            updateCardInfo(card)
        case .reading:
            hanziLabel.stringValue = card.hanzi
            traditionalLabel.stringValue = card.traditional != card.hanzi ? "(\(card.traditional))" : ""
            pinyinLabel.stringValue = ""
            meaningLabel.stringValue = ""
        case .recall:
            // Show English meaning as the recall cue; hide Hanzi until answered
            hanziLabel.stringValue = ""
            traditionalLabel.stringValue = ""
            pinyinLabel.stringValue = ""
            meaningLabel.stringValue = card.meaning
            meaningLabel.font = NSFont.boldSystemFont(ofSize: 15)
        }
    }

    private func revealFullCard(_ card: Card) {
        hanziLabel.stringValue = card.hanzi
        traditionalLabel.stringValue = card.traditional != card.hanzi ? "(\(card.traditional))" : ""
        meaningLabel.font = Win95.meaningFont
        updateCardInfo(card)
    }

    private func updateCardInfo(_ card: Card) {
        pinyinLabel.stringValue = card.pinyin
        meaningLabel.stringValue = card.meaning
    }

    private func showEmptyState() {
        modeLabel.stringValue = ""
        hanziLabel.stringValue = ""
        traditionalLabel.stringValue = ""
        pinyinLabel.stringValue = ""
        meaningLabel.stringValue = ""
        feedbackLabel.stringValue = "Queue empty"
        feedbackLabel.textColor = Win95.shadow
        feedbackDetail.stringValue = "Come back later!"
        speakBtn.isEnabled = false
        updateQueueLabel()
    }

    private func scheduleRefresh() {
        guard let nextDue = deckManager.nextDueDate() else { return }
        let delay = max(1, nextDue.timeIntervalSinceNow)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.loadNextCard()
        }
    }

    private func clearFeedback() {
        feedbackLabel.stringValue = ""
        feedbackLabel.textColor = Win95.black
        feedbackDetail.stringValue = ""
        feedbackDetailBase = ""
        stateLabel.stringValue = ""
        exampleZhLabel.stringValue = ""; exampleZhLabel.isHidden = true
        exampleEnLabel.stringValue = ""; exampleEnLabel.isHidden = true
        reportBtn.isHidden = true
        manualRow.isHidden = true; manualHeight.constant = 0
    }

    // MARK: - Example Display

    private func showExample(for card: Card) {
        if let example = ExampleLookup.shared.example(for: card.hanzi) {
            exampleZhLabel.stringValue = example.zh
            exampleZhLabel.isHidden = false
            exampleEnLabel.stringValue = example.en
            exampleEnLabel.isHidden = false
        } else {
            exampleZhLabel.isHidden = true
            exampleEnLabel.isHidden = true
        }
    }

    // MARK: - Countdown Display

    private func updateCountdownDisplay(_ value: Int) {
        feedbackDetail.stringValue = "\(feedbackDetailBase) \u{00B7} \(value)... \u{00B7} R:retry"
    }

    // MARK: - Details Toggle

    private func toggleDetails() {
        detailsVisible = !detailsVisible
        if detailsVisible {
            detailsHeight.constant = 70; detailsScroll.isHidden = false
        } else {
            hideDetails()
        }
    }

    private func hideDetails() {
        detailsVisible = false; detailsHeight.constant = 0; detailsScroll.isHidden = true
    }

    // MARK: - Auto-Speak / Auto-Listen

    private func scheduleAutoSpeak(_ card: Card) {
        guard practiceSession.handsFree, !manuallyPaused else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.currentCard?.rank == card.rank,
                  !self.speechManager.isListening else { return }
            self.feedbackDetail.stringValue = "Listen..."
            self.speechManager.onSpeechFinished = { [weak self] in
                guard let self, self.practiceSession.handsFree,
                      self.currentCard?.rank == card.rank else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.currentCard?.rank == card.rank else { return }
                    self.startListeningForCard()
                }
            }
            self.speechManager.speak(card.hanzi)
            if !self.speechManager.isSpeaking {
                self.speechManager.onSpeechFinished = nil
                self.scheduleAutoListen()
            }
        }
    }

    private func startListeningForCard() {
        guard let card = currentCard, !speechManager.isListening,
              !speechManager.isSpeaking, practiceSession.handsFree,
              !practiceSession.micDenied, speechAvailable else { return }
        practiceSession.beginListening()
        speechManager.sentenceMode = (inputMode == .sentence)
        feedbackDetail.stringValue = "Listening..."
        speechManager.requestPermissionsAndStart(for: card)
    }

    private func scheduleAutoListen() {
        let rank = currentCard?.rank
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.practiceSession.handsFree, !self.manuallyPaused,
                  self.currentCard?.rank == rank else { return }
            self.startListeningForCard()
        }
    }

    // MARK: - Hanzi Click

    private func hanziClicked() {
        guard let card = currentCard, !speechManager.isListening else { return }
        if practiceSession.countdownValue != nil {
            practiceSession.freezeCountdown()
            speechManager.onSpeechFinished = { [weak self] in
                self?.practiceSession.unfreezeCountdown()
            }
        }
        speechManager.speak(card.hanzi)
    }

    // MARK: - Speak / Listen

    private func speakBtnClicked() {
        if practiceSession.countdownValue != nil {
            speechManager.stopSpeaking()
            speechManager.onSpeechFinished = nil
            practiceSession.unfreezeCountdown()
            practiceSession.skipCountdown()
            return
        }
        speakOrToggle()
    }

    func speakOrToggle() {
        guard let card = currentCard else { return }

        if speechManager.isListening {
            // "Stop" — pause hands-free
            speechManager.stopListening()
            practiceSession.handsFree = false
            manuallyPaused = true
            speakBtn.title = "Speak"
            return
        }

        if practiceSession.handsFree {
            // "Pause" — stop any playback and go idle
            speechManager.stopSpeaking()
            speechManager.onSpeechFinished = nil
            if practiceSession.hasPendingGrade {
                practiceSession.commitPendingGrade(deck: deckManager)
                updateScoreboard()
            }
            practiceSession.cancelCountdown()
            practiceSession.handsFree = false
            manuallyPaused = true
            speakBtn.title = "Speak"
            return
        }

        // "Speak" — resume
        if speechManager.isSpeaking {
            speechManager.stopSpeaking()
            speechManager.onSpeechFinished = nil
        }
        practiceSession.cancelCountdown()

        if practiceSession.isGraded {
            // Card already graded; advance rather than re-attempting
            if practiceSession.hasPendingGrade {
                practiceSession.commitPendingGrade(deck: deckManager)
            }
            loadNextCard()
            return
        }

        practiceSession.handsFree = true
        manuallyPaused = false
        clearFeedback()
        if currentSkillLevel == .pronunciation {
            scheduleAutoSpeak(card)
        } else {
            startListeningForCard()
        }
    }

    private func playTTS() {
        guard let card = currentCard, !speechManager.isListening else { return }
        if practiceSession.countdownValue != nil {
            practiceSession.freezeCountdown()
            speechManager.onSpeechFinished = { [weak self] in
                self?.practiceSession.unfreezeCountdown()
            }
        }
        speechManager.speak(card.hanzi)
    }

    // MARK: - Mode

    private func switchInputMode(_ mode: InputMode) {
        guard mode != inputMode else { return }
        speechManager.stopListening(); speechManager.stopSpeaking()
        speechManager.onSpeechFinished = nil
        inputMode = mode
        inputModeControl.select(mode == .sentence ? 1 : 0)
        practiceSession.resetForModeSwitch()
        if let card = currentCard { showCard(card) }
    }

    @objc func setPracticeMode(_ sender: NSMenuItem) {
        guard let mode = PracticeMode(rawValue: sender.title) else { return }
        practiceMode = mode
        if let menu = sender.menu {
            for item in menu.items { item.state = (item.title == mode.rawValue) ? .on : .off }
        }
        speechManager.stopListening(); speechManager.stopSpeaking()
        speechManager.onSpeechFinished = nil
        practiceSession.resetForModeSwitch()
        if let card = currentCard { showCard(card) }
    }

    // MARK: - Manual Rating (fallback)

    private func manualRate(_ rating: Rating) {
        guard let card = currentCard else { return }
        practiceSession.manualRate(rating, card: card, deck: deckManager)
        loadNextCard()
    }

    private func showManualFallback() {
        speechAvailable = false
        manualRow.isHidden = false; manualHeight.constant = 26
    }

    // MARK: - Scoreboard

    private func updateScoreboard() {
        scoreboard.streakCounter.value = practiceSession.displayStreak
        scoreboard.bestCounter.value = practiceSession.displayBest
    }

    private func updateQueueLabel() {
        let due = deckManager.dueCount, new = deckManager.newCount
        queueLabel.stringValue = "Due: \(due) \u{00B7} New: \(new) \u{00B7} Studied: \(deckManager.totalReviewed)"
    }

    // MARK: - Result Handling

    private func processCorrect() {
        guard let card = currentCard else { return }
        practiceSession.handleCorrect(card: card, deck: deckManager)
        if case .correct(let rl, let ri) = practiceSession.phase {
            feedbackLabel.stringValue = "Correct!"
            feedbackLabel.textColor = NSColor(red: 0, green: 0.55, blue: 0, alpha: 1)
            feedbackDetailBase = "\(rl) \u{00B7} \(ri)"
            feedbackDetail.stringValue = feedbackDetailBase
        }
        revealFullCard(card)
        showExample(for: card)
        updateScoreboard()
        reportBtn.isHidden = false

        practiceSession.startCountdown { [weak self] in
            self?.advanceAfterCountdown()
        }
        if currentSkillLevel != .pronunciation {
            practiceSession.freezeCountdown()
            speechManager.onSpeechFinished = { [weak self] in
                self?.practiceSession.unfreezeCountdown()
            }
            speechManager.speak(card.hanzi)
            if !speechManager.isSpeaking {
                practiceSession.unfreezeCountdown()
                speechManager.onSpeechFinished = nil
            }
        }
    }

    private func processMismatch(heardDisplay: String, detail: String = "") {
        guard let card = currentCard else { return }
        practiceSession.handleMismatch(heardDisplay: heardDisplay, card: card, deck: deckManager)

        switch practiceSession.phase {
        case .mismatch(let hd):
            feedbackLabel.stringValue = "Heard: \(hd)"
            feedbackLabel.textColor = NSColor(red: 0.75, green: 0.4, blue: 0, alpha: 1)
            feedbackDetailBase = detail.isEmpty ? "Trying again" : "\(detail) \u{2014} trying again"
            feedbackDetail.stringValue = feedbackDetailBase
            revealFullCard(card)
            showExample(for: card)
            reportBtn.isHidden = false

            practiceSession.startCountdown { [weak self] in
                self?.retryAfterCountdown()
            }
            if currentSkillLevel != .pronunciation {
                practiceSession.freezeCountdown()
                speechManager.onSpeechFinished = { [weak self] in
                    self?.practiceSession.unfreezeCountdown()
                }
                speechManager.speak(card.hanzi)
                if !speechManager.isSpeaking {
                    practiceSession.unfreezeCountdown()
                    speechManager.onSpeechFinished = nil
                }
            }

        case .failed:
            feedbackLabel.stringValue = "Incorrect"
            feedbackLabel.textColor = NSColor(red: 0.7, green: 0, blue: 0, alpha: 1)
            let rec = deckManager.record(for: card)
            feedbackDetailBase = "Again \u{00B7} next: \(SRSEngine.previewInterval(record: rec, rating: .again))"
            feedbackDetail.stringValue = feedbackDetailBase
            revealFullCard(card)
            showExample(for: card)
            reportBtn.isHidden = false
            updateScoreboard()

            practiceSession.startCountdown { [weak self] in
                self?.advanceAfterCountdown()
            }
            if currentSkillLevel != .pronunciation {
                practiceSession.freezeCountdown()
                speechManager.onSpeechFinished = { [weak self] in
                    self?.practiceSession.unfreezeCountdown()
                }
                speechManager.speak(card.hanzi)
                if !speechManager.isSpeaking {
                    practiceSession.unfreezeCountdown()
                    speechManager.onSpeechFinished = nil
                }
            }

        default: break
        }
    }

    private func advanceAfterCountdown() {
        practiceSession.commitPendingGrade(deck: deckManager)
        updateScoreboard()
        loadNextCard()
    }

    private func retryAfterCountdown() {
        guard let card = currentCard else { return }
        showCardForSkillLevel(card)
        clearFeedback()
        if currentSkillLevel == .pronunciation {
            scheduleAutoSpeak(card)
        } else {
            scheduleAutoListen()
        }
    }

    private func retryCurrentCard() {
        guard let card = currentCard,
              practiceSession.countdownValue != nil || practiceSession.hasPendingGrade else { return }
        speechManager.stopSpeaking()
        speechManager.onSpeechFinished = nil
        practiceSession.cancelCountdown()
        practiceSession.voidPendingGrade()
        updateScoreboard()
        showCardForSkillLevel(card)
        clearFeedback()
        if currentSkillLevel == .pronunciation {
            scheduleAutoSpeak(card)
        } else {
            scheduleAutoListen()
        }
    }

    // MARK: - Pause

    func pauseSession() {
        speechManager.stopListening()
        speechManager.stopSpeaking()
        speechManager.onSpeechFinished = nil
        if practiceSession.hasPendingGrade {
            practiceSession.commitPendingGrade(deck: deckManager)
        }
        practiceSession.cancelCountdown()
        practiceSession.handsFree = false
        manuallyPaused = true
        updateScoreboard()
        speakBtn.title = "Speak"
    }

    // MARK: - Report

    private func reportAndAdvance() {
        guard let card = currentCard else { return }

        let judgement: String
        switch practiceSession.pendingOutcome {
        case .some(.correct):   judgement = "correct"
        case .some(.assisted):  judgement = "assisted"
        case .some(.incorrect): judgement = "incorrect"
        case nil:               judgement = "voided"
        }

        practiceSession.voidPendingGrade()

        let entry = ReportEntry(
            word: card.hanzi, meaning: card.meaning,
            timestamp: Date(), promptMode: currentSkillLevel.rawValue,
            transcript: lastTranscript, judgement: judgement
        )
        ReportStore.shared.add(entry)

        updateScoreboard()
        practiceSession.cancelCountdown()
        deckManager.suppressNextPick(rank: card.rank)
        loadNextCard()
    }

    @objc func showReportedWords() {
        let reports = ReportStore.shared.reports
        let alert = NSAlert()
        alert.messageText = "Reported Words (\(reports.count))"

        if reports.isEmpty {
            alert.informativeText = "No reported words yet."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .short; formatter.timeStyle = .short
        var text = ""
        for report in reports.reversed() {
            text += "\(report.word) \u{2014} \(report.meaning)\n"
            text += "  \(formatter.string(from: report.timestamp)) \u{00B7} \(report.promptMode) \u{00B7} \(report.judgement)\n"
            if !report.transcript.isEmpty { text += "  Heard: \(report.transcript)\n" }
            text += "\n"
        }

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        scrollView.hasVerticalScroller = true; scrollView.autohidesScrollers = true
        let textView = NSTextView(frame: scrollView.contentView.bounds)
        textView.isEditable = false; textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.string = text
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        alert.accessoryView = scrollView
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Public API

    func saveState() {
        if practiceSession.hasPendingGrade {
            practiceSession.commitPendingGrade(deck: deckManager)
        }
        deckManager.saveSRSState()
    }

    @objc func showStats() {
        let total = deckManager.cards.count
        let alert = NSAlert()
        alert.messageText = "Mandarin Desk Statistics"
        alert.informativeText = """
        Deck: \(total) cards
        Studied: \(deckManager.totalReviewed)
        Due now: \(deckManager.dueCount)
        New available: \(deckManager.newCount)
        Streak: \(practiceSession.streak) \u{00B7} Best: \(practiceSession.best)
        """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc func toggleCloudRecognition(_ sender: NSMenuItem) {
        speechManager.useCloudRecognition = !speechManager.useCloudRecognition
        sender.state = speechManager.useCloudRecognition ? .on : .off
    }

    // MARK: - Preview

    func configureForPreview() {
        let card = Card(rank: 7, hanzi: "\u{8F66}", traditional: "\u{8ECA}",
                        pinyin: "ch\u{0113}", meaning: "car; vehicle",
                        details: "CL:\u{8F86}[li\u{00E0}ng]. Also means chess rook.")
        currentCard = card
        currentSkillLevel = .pronunciation
        modeLabel.stringValue = "Say this word"
        hanziLabel.stringValue = card.hanzi
        traditionalLabel.stringValue = "(\(card.traditional))"
        updateCardInfo(card)
        feedbackLabel.stringValue = "Correct!"
        feedbackLabel.textColor = NSColor(red: 0, green: 0.55, blue: 0, alpha: 1)
        exampleZhLabel.stringValue = "\u{6211}\u{5305}\u{4E86}\u{4E00}\u{8F86}\u{8F66}\u{3002}"
        exampleZhLabel.isHidden = false
        exampleEnLabel.stringValue = "I rented a car."
        exampleEnLabel.isHidden = false
        feedbackDetailBase = "Good \u{00B7} review \u{00B7} next: 1d"
        feedbackDetail.stringValue = feedbackDetailBase + " \u{00B7} 5..."
        scoreboard.streakCounter.value = 5
        scoreboard.bestCounter.value = 18
        stateLabel.stringValue = "Heard: \u{8F66} (ch\u{0113})"
        queueLabel.stringValue = "Due: 3 \u{00B7} New: 7 \u{00B7} Studied: 31"
        reportBtn.isHidden = false
    }
}

// MARK: - SpeechManagerDelegate

extension MainViewController: SpeechManagerDelegate {
    func speechManagerDidUpdateTranscript(_ text: String, isFinal: Bool) {
        stateLabel.stringValue = text.isEmpty ? "" : "Heard: \(text)"
    }

    func speechManagerDidFinish(transcript: String) {
        speakBtn.title = practiceSession.handsFree ? "Pause" : "Speak"
        lastTranscript = transcript
        guard let card = currentCard else { return }
        stateLabel.stringValue = transcript.isEmpty ? "" : "Heard: \(transcript)"

        if !SpeechManager.containsHanCharacters(transcript) {
            practiceSession.handleNonCountingError()
            if practiceSession.handsFree {
                feedbackDetail.stringValue = "No Chinese detected \u{2014} listening again..."
                scheduleAutoListen()
            } else {
                speakBtn.title = "Speak"
                feedbackDetail.stringValue = "No Chinese detected \u{2014} tap Speak to try again"
            }
            return
        }

        if inputMode == .sentence {
            handleSentenceFinish(transcript: transcript, card: card)
        } else {
            handleWordFinish(transcript: transcript, card: card)
        }
    }

    private func handleWordFinish(transcript: String, card: Card) {
        let result = SpeechManager.classifyTranscript(transcript, card: card)
        let isCorrect = result.label == .wordMatched
            || result.label == .sameSoundDifferent
            || result.label == .possibleHomophone

        if isCorrect {
            processCorrect()
        } else {
            var display = result.heardHanzi
            if let reading = result.heardReading { display += " (\(reading))" }
            processMismatch(heardDisplay: display, detail: result.label.rawValue)
        }
    }

    private func handleSentenceFinish(transcript: String, card: Card) {
        let result = SpeechManager.classifySentenceTranscript(transcript, card: card)
        if result.outcome == .found {
            processCorrect()
        } else {
            let display = result.outcome == .loneTarget
                ? "\(card.hanzi) alone \u{2014} use in a sentence"
                : "Target not found"
            processMismatch(heardDisplay: display)
        }
    }

    func speechManagerDidFail(error: SpeechError) {
        practiceSession.handleNonCountingError()

        switch error {
        case .silence:
            speakBtn.title = practiceSession.handsFree ? "Pause" : "Speak"
            if practiceSession.handsFree {
                feedbackDetail.stringValue = "No speech detected \u{2014} listening again..."
                scheduleAutoListen()
            } else {
                feedbackDetail.stringValue = "No speech detected \u{2014} tap Speak to try again"
            }
        case .notAvailable, .notAuthorized, .microphoneDenied, .onDeviceUnavailable:
            practiceSession.handsFree = false
            manuallyPaused = true
            speakBtn.title = "Speak"
            feedbackDetail.stringValue = error.localizedDescription
            practiceSession.micDenied = true
            showManualFallback()
            if case .onDeviceUnavailable = error {
                promptCloudRecognition()
            }
        default:
            practiceSession.handsFree = false
            manuallyPaused = true
            speakBtn.title = "Speak"
            feedbackDetail.stringValue = error.localizedDescription
        }
    }

    func speechManagerStateChanged(isListening: Bool) {
        if isListening {
            speakBtn.title = "Stop"
        } else {
            speakBtn.title = practiceSession.handsFree ? "Pause" : "Speak"
        }
    }

    private func promptCloudRecognition() {
        let alert = NSAlert()
        alert.messageText = "On-Device Recognition Unavailable"
        alert.informativeText = "Enable cloud recognition to continue?"
        alert.addButton(withTitle: "Enable Cloud")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            speechManager.useCloudRecognition = true
            practiceSession.micDenied = false
            if let card = currentCard {
                speechManager.startListening(for: card)
            }
        }
    }
}
