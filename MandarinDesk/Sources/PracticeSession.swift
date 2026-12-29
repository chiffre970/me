import Foundation

class PracticeSession {
    enum Phase: Equatable {
        case idle
        case listening
        case correct(ratingLabel: String, reviewInfo: String)
        case mismatch(heardDisplay: String)
        case failed

        static func == (lhs: Phase, rhs: Phase) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle), (.listening, .listening), (.failed, .failed): return true
            case let (.correct(a1, a2), .correct(b1, b2)): return a1 == b1 && a2 == b2
            case let (.mismatch(a), .mismatch(b)): return a == b
            default: return false
            }
        }
    }

    private(set) var phase: Phase = .idle
    private(set) var streak: Int = 0
    private(set) var best: Int
    private(set) var previewStreak: Int = 0

    private var mismatchCount = 0
    private var cardGraded = false
    private var streakCounted = false

    private(set) var pendingOutcome: Outcome?
    private(set) var pendingCard: Card?

    private(set) var countdownValue: Int? = nil
    private var countdownTimer: Timer?
    private(set) var countdownFrozen = false
    private var countdownAction: (() -> Void)?
    var onCountdownTick: ((Int) -> Void)?

    var handsFree = false
    var micDenied = false

    private let persistBest: Bool
    private static let bestKey = "md_bestStreak"

    init() {
        persistBest = true
        best = UserDefaults.standard.integer(forKey: Self.bestKey)
        previewStreak = 0
    }

    init(testMode: Bool) {
        persistBest = false
        best = 0
        previewStreak = 0
    }

    func beginListening() {
        phase = .listening
    }

    func handleCorrect(card: Card, deck: DeckManager) {
        guard !cardGraded else { return }
        let outcome: Outcome = mismatchCount == 0 ? .correct : .assisted
        pendingOutcome = outcome
        pendingCard = card
        cardGraded = true

        if !streakCounted {
            previewStreak = streak + 1
            streakCounted = true
        }

        let rec = deck.record(for: card)
        let nextStr = SRSEngine.previewInterval(record: rec, rating: outcome.rating)
        phase = .correct(
            ratingLabel: outcome == .correct ? "Good" : "Hard",
            reviewInfo: "\(rec.state.rawValue) · next: \(nextStr)"
        )
    }

    func handleMismatch(heardDisplay: String, card: Card, deck: DeckManager) {
        mismatchCount += 1
        if mismatchCount >= 2 {
            if !cardGraded {
                pendingOutcome = .incorrect
                pendingCard = card
                cardGraded = true
            }
            previewStreak = 0
            streakCounted = true
            phase = .failed
        } else {
            phase = .mismatch(heardDisplay: heardDisplay)
        }
    }

    func handleNonCountingError() {
        if case .mismatch = phase { return }
        phase = .idle
    }

    func prepareForNewCard() {
        cancelCountdown()
        mismatchCount = 0
        cardGraded = false
        streakCounted = false
        pendingOutcome = nil
        pendingCard = nil
        previewStreak = streak
        phase = .idle
    }

    func resetForModeSwitch() { prepareForNewCard() }

    // MARK: - Deferred Grading

    func commitPendingGrade(deck: DeckManager) {
        guard let outcome = pendingOutcome, let card = pendingCard else { return }
        pendingOutcome = nil
        pendingCard = nil

        deck.recordOutcome(outcome, for: card)
        streak = previewStreak
        if streak > best {
            best = streak
            if persistBest { UserDefaults.standard.set(best, forKey: Self.bestKey) }
        }
    }

    func voidPendingGrade() {
        pendingOutcome = nil
        pendingCard = nil
        previewStreak = streak
        cardGraded = false
        mismatchCount = 0
        streakCounted = false
        phase = .idle
    }

    func overridePendingToCorrect() {
        pendingOutcome = .correct
        if previewStreak <= streak {
            previewStreak = streak + 1
        }
    }

    var hasPendingGrade: Bool { pendingOutcome != nil }
    var displayStreak: Int { previewStreak }
    var displayBest: Int { max(best, previewStreak) }

    // MARK: - Countdown

    func startCountdown(action: @escaping () -> Void) {
        cancelCountdown()
        countdownValue = 5
        countdownFrozen = false
        countdownAction = action
        onCountdownTick?(5)
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, !self.countdownFrozen else { return }
            if let v = self.countdownValue, v > 1 {
                self.countdownValue = v - 1
                self.onCountdownTick?(v - 1)
            } else {
                let act = self.countdownAction
                self.cancelCountdown()
                act?()
            }
        }
    }

    func skipCountdown() {
        guard countdownTimer != nil else { return }
        let action = countdownAction
        cancelCountdown()
        action?()
    }

    func freezeCountdown() { countdownFrozen = true }
    func unfreezeCountdown() { countdownFrozen = false }

    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownValue = nil
        countdownAction = nil
        countdownFrozen = false
    }

    // MARK: - Manual Rating (fallback)

    func manualRate(_ rating: Rating, card: Card, deck: DeckManager) {
        guard !cardGraded else { return }
        deck.apply(rating: rating, to: card)
        cardGraded = true
    }

    var isGraded: Bool { cardGraded }
}

// MARK: - Public interval formatter

extension PracticeSession {
    static func formatIntervalPublic(_ seconds: TimeInterval) -> String {
        if seconds < 0 { return "now" }
        if seconds < 90 { return "1m" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        let d = Int(seconds / 86400)
        if d < 31 { return "\(d)d" }
        return "\(d / 30)mo"
    }
}
