import Foundation

// MARK: - Homophone Lookup

struct HomophoneLookup {
    private let table: [String: [String]]

    static let shared: HomophoneLookup = {
        guard let url = Bundle.main.url(forResource: "homophone_map", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            return HomophoneLookup(table: [:])
        }
        return HomophoneLookup(table: table)
    }()

    private init(table: [String: [String]]) { self.table = table }

    func pinyins(for hanzi: String) -> [String] { table[hanzi] ?? [] }
}

// MARK: - Example Lookup

struct ExampleLookup {
    struct Example: Codable {
        let zh: String
        let en: String
    }
    private let table: [String: Example]

    static let shared: ExampleLookup = {
        guard let url = Bundle.main.url(forResource: "examples", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode([String: Example].self, from: data) else {
            return ExampleLookup(table: [:])
        }
        return ExampleLookup(table: table)
    }()

    init(table: [String: Example]) { self.table = table }

    func example(for hanzi: String) -> Example? { table[hanzi] }
}

// MARK: - Transcript Classification Result

struct TranscriptResult {
    enum Label: String {
        case wordMatched           = "Word matched"
        case sameSoundDifferent    = "Same sound, different characters"
        case possibleHomophone     = "Possible homophone"
        case differentReading      = "Different reading"
        case differentTranscript   = "Different transcript"
    }
    var label: Label
    var heardHanzi: String
    var heardReading: String?
    var targetReading: String
    var dotState: StatusDot.State
}

// MARK: - Deck Card (from JSON)

struct Card: Codable {
    let rank: Int
    let hanzi: String
    let traditional: String
    let pinyin: String
    let meaning: String
    let details: String
}

// MARK: - SRS State

enum CardState: String, Codable {
    case new, learning, review
}

enum Rating: Int {
    case again = 1, hard = 2, good = 3, easy = 4
}

// Outcome maps mic-workflow events to SRS ratings without double-counting.
// Use recordOutcome(_:for:) exclusively from the mic path so a single
// pronunciation attempt produces exactly one SRS update.
enum Outcome: Equatable {
    case correct    // → .good   (clear success)
    case incorrect  // → .again  (clear failure)
    case assisted   // → .hard   (needed a prompt; not counted again on subsequent correct)

    var rating: Rating {
        switch self {
        case .correct:  return .good
        case .incorrect: return .again
        case .assisted:  return .hard
        }
    }
}

struct SRSRecord: Codable {
    var interval: Double    // days
    var ease: Double        // ease factor
    var dueDate: Date
    var lapses: Int
    var reviews: Int
    var step: Int           // learning step index
    var state: CardState
    var newSeenDate: String? // "yyyy-MM-dd" audit field
    // Tracks day-scale successes; resets on Again; withinSession repeats do NOT increment.
    var consecutiveCorrect: Int
    // "yyyy-MM-dd" of last day this card was independently (not within-session) rated.
    // Persisted so a same-day app restart cannot re-inflate mastery.
    var lastPracticedDate: String?

    static let learningSteps: [Double] = [1.0 / 1440.0, 10.0 / 1440.0] // 1 min, 10 min

    // Memberwise init with backward-compatible defaults for consecutiveCorrect and lastPracticedDate.
    init(interval: Double, ease: Double, dueDate: Date, lapses: Int, reviews: Int,
         step: Int, state: CardState, newSeenDate: String?, consecutiveCorrect: Int = 0,
         lastPracticedDate: String? = nil) {
        self.interval = interval; self.ease = ease; self.dueDate = dueDate
        self.lapses = lapses; self.reviews = reviews; self.step = step
        self.state = state; self.newSeenDate = newSeenDate
        self.consecutiveCorrect = consecutiveCorrect
        self.lastPracticedDate = lastPracticedDate
    }

    // Explicit decode so legacy records missing consecutiveCorrect decode correctly.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        interval    = try c.decode(Double.self,    forKey: .interval)
        ease        = try c.decode(Double.self,    forKey: .ease)
        dueDate     = try c.decode(Date.self,      forKey: .dueDate)
        lapses      = try c.decode(Int.self,       forKey: .lapses)
        reviews     = try c.decode(Int.self,       forKey: .reviews)
        step        = try c.decode(Int.self,       forKey: .step)
        state       = try c.decode(CardState.self, forKey: .state)
        newSeenDate = try c.decodeIfPresent(String.self, forKey: .newSeenDate)
        consecutiveCorrect = (try? c.decodeIfPresent(Int.self, forKey: .consecutiveCorrect)) ?? 0
        lastPracticedDate = try? c.decodeIfPresent(String.self, forKey: .lastPracticedDate)
    }

    static func initial(for rank: Int) -> SRSRecord {
        SRSRecord(interval: 0, ease: 2.5, dueDate: .distantPast,
                  lapses: 0, reviews: 0, step: 0, state: .new, newSeenDate: nil)
    }
}

// MARK: - SRS Engine

struct SRSEngine {
    static let minEase = 1.3

    // withinSession: pass true when this card was already rated in the current app session.
    // Prevents back-to-back session repeats from inflating ease or streak bonuses.
    static func schedule(record: inout SRSRecord, rating: Rating, withinSession: Bool = false) {
        let now = Date()
        switch record.state {
        case .new, .learning:
            scheduleLearning(record: &record, rating: rating, now: now)
        case .review:
            scheduleReview(record: &record, rating: rating, now: now, withinSession: withinSession)
        }
        record.reviews += 1
    }

    private static func scheduleLearning(record: inout SRSRecord, rating: Rating, now: Date) {
        switch rating {
        case .again:
            record.step = 0
            record.state = .learning
            record.interval = SRSRecord.learningSteps[0]
            record.dueDate = now.addingTimeInterval(SRSRecord.learningSteps[0] * 86400)
        case .hard:
            let stepInterval = record.step < SRSRecord.learningSteps.count
                ? SRSRecord.learningSteps[record.step]
                : SRSRecord.learningSteps.last!
            record.state = .learning
            record.interval = stepInterval
            record.dueDate = now.addingTimeInterval(stepInterval * 86400)
        case .good:
            let nextStep = record.step + 1
            if nextStep >= SRSRecord.learningSteps.count {
                record.state = .review
                record.interval = 1.0
                record.dueDate = dueDateByCalendar(daysFromNow: 1, now: now)
                record.step = 0
            } else {
                record.step = nextStep
                record.state = .learning
                let stepInterval = SRSRecord.learningSteps[nextStep]
                record.interval = stepInterval
                record.dueDate = now.addingTimeInterval(stepInterval * 86400)
            }
        case .easy:
            record.state = .review
            record.interval = 4.0
            record.ease = min(record.ease + 0.15, 4.0)
            record.dueDate = dueDateByCalendar(daysFromNow: 4, now: now)
            record.step = 0
        }
    }

    private static func scheduleReview(record: inout SRSRecord, rating: Rating,
                                       now: Date, withinSession: Bool) {
        switch rating {
        case .again:
            record.consecutiveCorrect = 0
            record.lapses += 1
            record.ease = max(record.ease - 0.2, minEase)
            record.interval = max(1.0, record.interval * 0.5)
            record.state = .learning
            record.step = 0
            record.dueDate = now.addingTimeInterval(SRSRecord.learningSteps[0] * 86400)
        case .hard:
            // No streak change on Hard; penalise ease.
            record.ease = max(record.ease - 0.15, minEase)
            record.interval = max(record.interval * 1.2, record.interval + 1)
            record.dueDate = dueDateByCalendar(daysFromNow: record.interval, now: now)
        case .good:
            if !withinSession { record.consecutiveCorrect += 1 }
            // Streak bonus after 3+ consecutive day-scale successes.
            let bonus: Double = (!withinSession && record.consecutiveCorrect >= 3) ? 1.1 : 1.0
            record.interval = max(record.interval * record.ease * bonus, record.interval + 1)
            record.dueDate = dueDateByCalendar(daysFromNow: record.interval, now: now)
        case .easy:
            if !withinSession { record.consecutiveCorrect += 1 }
            record.ease = min(record.ease + 0.15, 4.0)
            let bonus: Double = (!withinSession && record.consecutiveCorrect >= 3) ? 1.1 : 1.0
            record.interval = max(record.interval * record.ease * 1.3 * bonus, record.interval + 1)
            record.dueDate = dueDateByCalendar(daysFromNow: record.interval, now: now)
        }
    }

    // Returns estimated next interval string for display on rating buttons.
    static func previewInterval(record: SRSRecord, rating: Rating) -> String {
        var copy = record
        schedule(record: &copy, rating: rating)
        let days = copy.interval
        if days < 1.0 / 1440.0 * 2 { return "1m" }
        if days < 1.0 / 144 { return "10m" }
        if days < 1 { return "\(Int(days * 1440))m" }
        if days < 2 { return "1d" }
        if days < 31 { return "\(Int(days))d" }
        if days < 365 { return "\(Int(days / 30))mo" }
        return "\(Int(days / 365))yr"
    }

    private static func dueDateByCalendar(daysFromNow days: Double, now: Date) -> Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let wholeDays = max(1, Int(round(days)))
        return cal.date(byAdding: .day, value: wholeDays, to: start)
            ?? start.addingTimeInterval(Double(wholeDays) * 86400)
    }
}

// MARK: - Deck Manager

class DeckManager {
    private(set) var cards: [Card] = []
    private var srsState: [Int: SRSRecord] = [:]
    private let storageURL: URL?
    static let dailyNewLimit = 20
    // In-memory daily count — used in test mode (storageURL == nil) instead of UserDefaults.
    private var inMemoryDailyDate: String? = nil
    private var inMemoryDailyCount: Int = 0

    // Session state — in-memory only, reset on app launch.
    // Modified only by recordOutcome/apply; nextCard and dueCount are read-only.
    private var sessionPickCount: Int = 0
    // Rank of the most recently failed card; prefer showing another card before it repeats.
    private var lastFailedRank: Int? = nil
    var lastFailedRankForTesting: Int? { lastFailedRank }
    var sessionIndex: Int { sessionPickCount }

    /// Suppress card `rank` from being the immediate next pick (e.g. after report/void).
    func suppressNextPick(rank: Int) { lastFailedRank = rank }

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MandarinDesk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        storageURL = dir.appendingPathComponent("srs.json")
        loadDeck()
        loadSRSState()
    }

    /// Testable init — bypasses Bundle, FileManager, and UserDefaults.
    init(testCards: [Card], testState: [Int: SRSRecord] = [:],
         testDailyDate: String? = nil, testDailyCount: Int = 0) {
        storageURL = nil
        cards = testCards
        srsState = testState
        inMemoryDailyDate = testDailyDate
        inMemoryDailyCount = testDailyCount
    }

    private func loadDeck() {
        guard let url = Bundle.main.url(forResource: "deck", withExtension: "json") else { return }
        guard let data = try? Data(contentsOf: url) else { return }
        cards = (try? JSONDecoder().decode([Card].self, from: data)) ?? []
        cards.sort { $0.rank < $1.rank }
    }

    private func loadSRSState() {
        guard let url = storageURL, let data = try? Data(contentsOf: url) else { return }
        let decoded = (try? JSONDecoder().decode([String: SRSRecord].self, from: data)) ?? [:]
        for (key, val) in decoded {
            if let rank = Int(key) { srsState[rank] = val }
        }
    }

    func saveSRSState() {
        guard let url = storageURL else { return }
        var dict: [String: SRSRecord] = [:]
        for (rank, rec) in srsState { dict["\(rank)"] = rec }
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func record(for card: Card) -> SRSRecord {
        srsState[card.rank] ?? SRSRecord.initial(for: card.rank)
    }

    // MARK: - nextCard — read-only and repeatable

    // Priority order:
    //   1. 1-of-5 new-card slot (every 5th sessionPickCount, if quota remains).
    //   2. Learning cards past due — skipping lastFailedRank when alternatives exist.
    //   3. Review cards due today (oldest first).
    //   4. New card (remaining daily quota).
    //   5. lastFailedRank learning card if it is the only card due.
    func nextCard() -> Card? {
        let now = Date()
        let todayEnd = Calendar.current.date(byAdding: .day, value: 1,
            to: Calendar.current.startOfDay(for: now))!
        let newSeen = newSeenToday()
        let canShowNew = newSeen < DeckManager.dailyNewLimit

        // Every 5th pick reserves a slot for a new card.
        let newSlot = (sessionPickCount % 5 == 4) && canShowNew

        let allLearningDue = cards.filter {
            let r = record(for: $0)
            return r.state == .learning && r.dueDate <= now
        }.sorted { record(for: $0).dueDate < record(for: $1).dueDate }

        // Prefer not repeating the most recently failed card while alternatives exist.
        let preferredLearning = allLearningDue.filter { $0.rank != lastFailedRank }

        let reviewsDue = cards.filter {
            let r = record(for: $0)
            return r.state == .review && r.dueDate < todayEnd
        }.sorted { record(for: $0).dueDate < record(for: $1).dueDate }

        // 1. New-card slot
        if newSlot, let first = cards.first(where: { record(for: $0).state == .new }) {
            return first
        }
        // 2. Learning due (skip last-failed when other options exist)
        if let first = preferredLearning.first { return first }
        // 3. Reviews due today
        if let first = reviewsDue.first { return first }
        // 4. New card (normal quota)
        if canShowNew, let first = cards.first(where: { record(for: $0).state == .new }) {
            return first
        }
        // 5. Last-failed learning card — only if it's the sole remaining option
        if let first = allLearningDue.first { return first }
        return nil
    }

    // MARK: - Recording outcomes

    /// Primary entry point for the mic workflow. Maps Outcome → Rating and applies session-
    /// awareness so within-session repeats do not inflate consecutiveCorrect or ease.
    /// Call exactly once per user attempt — do not call apply(rating:to:) separately.
    func recordOutcome(_ outcome: Outcome, for card: Card) {
        let withinSession = record(for: card).lastPracticedDate == todayString()
        applyRating(outcome.rating, to: card, withinSession: withinSession)
        sessionPickCount += 1
        // Clear suppression once any intervening card is rated; re-set only on a new failure.
        if outcome == .incorrect {
            lastFailedRank = card.rank
        } else {
            lastFailedRank = nil
        }
    }

    /// Backward-compatible public entry point — routes through the same session accounting.
    func apply(rating: Rating, to card: Card) {
        let withinSession = record(for: card).lastPracticedDate == todayString()
        applyRating(rating, to: card, withinSession: withinSession)
        sessionPickCount += 1
        if rating == .again {
            lastFailedRank = card.rank
        } else {
            lastFailedRank = nil
        }
    }

    private func applyRating(_ rating: Rating, to card: Card, withinSession: Bool) {
        var rec = record(for: card)
        let wasNew = rec.state == .new
        SRSEngine.schedule(record: &rec, rating: rating, withinSession: withinSession)
        if !withinSession { rec.lastPracticedDate = todayString() }
        srsState[card.rank] = rec
        if wasNew { markNewCardSeen() }
        saveSRSState()
    }

    // MARK: - Read-only stats

    var dueCount: Int {
        let now = Date()
        let todayEnd = Calendar.current.date(byAdding: .day, value: 1,
            to: Calendar.current.startOfDay(for: now))!
        return cards.filter {
            let r = record(for: $0)
            return (r.state == .learning && r.dueDate <= now)
                || (r.state == .review && r.dueDate < todayEnd)
        }.count
    }

    var newCount: Int {
        let available = cards.filter { record(for: $0).state == .new }.count
        return min(available, max(0, DeckManager.dailyNewLimit - newSeenToday()))
    }

    func nextDueDate() -> Date? {
        let now = Date()
        var nearest: Date?
        for card in cards {
            let rec = record(for: card)
            guard (rec.state == .learning || rec.state == .review) && rec.dueDate > now else { continue }
            if nearest == nil || rec.dueDate < nearest! { nearest = rec.dueDate }
        }
        if newSeenToday() >= DeckManager.dailyNewLimit,
           cards.contains(where: { record(for: $0).state == .new }) {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1,
                to: Calendar.current.startOfDay(for: now))!
            if nearest == nil || tomorrow < nearest! { nearest = tomorrow }
        }
        return nearest
    }

    var totalReviewed: Int {
        cards.filter { record(for: $0).reviews > 0 }.count
    }

    // MARK: - Private helpers

    // Pure read — does not write UserDefaults.
    private func newSeenToday() -> Int {
        let today = todayString()
        if storageURL == nil {
            return inMemoryDailyDate == today ? inMemoryDailyCount : 0
        }
        let stored = UserDefaults.standard.string(forKey: "md_lastNewDate") ?? ""
        return stored == today ? UserDefaults.standard.integer(forKey: "md_newToday") : 0
    }

    private func markNewCardSeen() {
        let today = todayString()
        if storageURL == nil {
            inMemoryDailyCount = (inMemoryDailyDate == today ? inMemoryDailyCount : 0) + 1
            inMemoryDailyDate = today
            return
        }
        let stored = UserDefaults.standard.string(forKey: "md_lastNewDate") ?? ""
        let count = (stored == today) ? UserDefaults.standard.integer(forKey: "md_newToday") : 0
        UserDefaults.standard.set(today, forKey: "md_lastNewDate")
        UserDefaults.standard.set(count + 1, forKey: "md_newToday")
    }

    private func todayString() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }
}

// MARK: - Practice Mode

enum PracticeMode: String, CaseIterable {
    case pronunciation = "Pronunciation"
    case reading = "Reading"
    case recall = "Recall"
    case mixed = "Mixed"
}

enum SkillLevel: String {
    case pronunciation = "Pronunciation"
    case reading = "Reading"
    case recall = "Recall"

    var prompt: String {
        switch self {
        case .pronunciation: return "Say this word"
        case .reading: return "Read aloud"
        case .recall: return "Say in Chinese"
        }
    }

    static func forCard(_ record: SRSRecord, mode: PracticeMode, sessionIndex: Int = 0) -> SkillLevel {
        switch mode {
        case .pronunciation: return .pronunciation
        case .reading: return .reading
        case .recall: return .recall
        case .mixed:
            let cycle = sessionIndex % 5
            switch cycle {
            case 0: return .pronunciation
            case 1: return .recall
            case 2: return .reading
            default: return .recall   // indices 3, 4
            }
        }
    }
}

// MARK: - Report

struct ReportEntry: Codable {
    let word: String
    let meaning: String
    let timestamp: Date
    let promptMode: String
    let transcript: String
    let judgement: String
}

class ReportStore {
    private let storageURL: URL?
    private(set) var reports: [ReportEntry] = []

    static let shared = ReportStore()

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MandarinDesk", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        storageURL = dir.appendingPathComponent("reports.json")
        load()
    }

    init(testMode: Bool) {
        storageURL = nil
    }

    func add(_ entry: ReportEntry) {
        reports.append(entry)
        save()
    }

    private func load() {
        guard let url = storageURL, let data = try? Data(contentsOf: url) else { return }
        reports = (try? JSONDecoder().decode([ReportEntry].self, from: data)) ?? []
    }

    private func save() {
        guard let url = storageURL else { return }
        if let data = try? JSONEncoder().encode(reports) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
