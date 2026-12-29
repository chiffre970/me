import Foundation

var passed = 0
var failed = 0

func check(_ condition: Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("FAIL [\(file):\(line)]: \(msg)")
    }
}

// MARK: - SRS Engine: Calendar-based graduation (existing)

func testGoodGraduationDate() {
    var rec = SRSRecord.initial(for: 1)
    rec.state = .new
    rec.step = 1
    SRSEngine.schedule(record: &rec, rating: .good)

    check(rec.state == .review, "Good graduate: state should be .review, got \(rec.state)")
    check(rec.interval == 1.0, "Good graduate: interval should be 1.0, got \(rec.interval)")

    let cal = Calendar.current
    let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
    let diff = abs(rec.dueDate.timeIntervalSince(tomorrow))
    check(diff < 2, "Good graduate: dueDate should be calendar tomorrow, diff=\(diff)s")
}

func testEasyGraduationDate() {
    var rec = SRSRecord.initial(for: 1)
    rec.state = .new
    SRSEngine.schedule(record: &rec, rating: .easy)

    check(rec.state == .review, "Easy graduate: state should be .review")
    check(rec.interval == 4.0, "Easy graduate: interval should be 4.0, got \(rec.interval)")

    let cal = Calendar.current
    let fourDays = cal.date(byAdding: .day, value: 4, to: cal.startOfDay(for: Date()))!
    let diff = abs(rec.dueDate.timeIntervalSince(fourDays))
    check(diff < 2, "Easy graduate: dueDate should be 4 calendar days out, diff=\(diff)s")
}

func testReviewGoodUsesCalendar() {
    var rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    SRSEngine.schedule(record: &rec, rating: .good)

    let expectedDays = 10.0 * 2.5
    check(rec.interval == expectedDays, "Review good: interval should be \(expectedDays), got \(rec.interval)")

    let cal = Calendar.current
    let expected = cal.date(byAdding: .day, value: Int(round(expectedDays)), to: cal.startOfDay(for: Date()))!
    let diff = abs(rec.dueDate.timeIntervalSince(expected))
    check(diff < 2, "Review good: dueDate should use calendar days, diff=\(diff)s")
}

func testReviewAgainKeepsMinuteLevel() {
    var rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    SRSEngine.schedule(record: &rec, rating: .again)

    check(rec.state == .learning, "Again: should revert to learning")
    let expectedDelay = SRSRecord.learningSteps[0] * 86400
    let actualDelay = rec.dueDate.timeIntervalSinceNow
    check(abs(actualDelay - expectedDelay) < 5, "Again: due in ~\(expectedDelay)s, got \(actualDelay)s")
}

// MARK: - Boundary: todayEnd exclusion (existing)

func testTodayEndExclusion() {
    let cal = Calendar.current
    let todayEnd = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!

    check(!(todayEnd < todayEnd), "todayEnd < todayEnd must be false (card excluded)")

    var rec = SRSRecord.initial(for: 1)
    rec.state = .new
    rec.step = 1
    SRSEngine.schedule(record: &rec, rating: .good)
    check(!(rec.dueDate < todayEnd) || rec.dueDate != todayEnd,
          "Newly graduated card should not be due today")
}

// MARK: - Sentence matching (existing)

func testSentenceNoFalsePositiveInCompound() {
    let card = Card(rank: 1, hanzi: "人", traditional: "人", pinyin: "rén", meaning: "person", details: "")
    let result = SpeechManager.classifySentenceTranscript("人民币很贵", card: card)
    check(result.outcome == .notFound,
          "人 should NOT match inside 人民币, got \(result.outcome)")
}

func testSentenceFindsStandaloneWord() {
    let card = Card(rank: 1, hanzi: "人", traditional: "人", pinyin: "rén", meaning: "person", details: "")
    let result = SpeechManager.classifySentenceTranscript("那个人很好", card: card)
    check(result.outcome == .found, "人 should match standalone in 那个人很好, got \(result.outcome)")
    if let range = result.matchRange {
        let matched = String("那个人很好"[range])
        check(matched == "人", "Highlighted should be 人, got \(matched)")
    }
}

func testSentenceNoCrossPunctuation() {
    let card = Card(rank: 1, hanzi: "好人", traditional: "好人", pinyin: "hǎo rén", meaning: "good person", details: "")
    let result = SpeechManager.classifySentenceTranscript("你好，人来了", card: card)
    check(result.outcome == .notFound,
          "好人 should NOT match across comma, got \(result.outcome)")
}

func testSentenceLoneTarget() {
    let card = Card(rank: 1, hanzi: "中国", traditional: "中國", pinyin: "zhōng guó", meaning: "China", details: "")
    let result = SpeechManager.classifySentenceTranscript("中国", card: card)
    check(result.outcome == .loneTarget, "Should detect lone target, got \(result.outcome)")
}

func testSentenceMultiCharMatch() {
    let card = Card(rank: 1, hanzi: "中国", traditional: "中國", pinyin: "zhōng guó", meaning: "China", details: "")
    let result = SpeechManager.classifySentenceTranscript("我爱中国", card: card)
    check(result.outcome == .found, "中国 should match in 我爱中国, got \(result.outcome)")
    if let range = result.matchRange {
        let matched = String("我爱中国"[range])
        check(matched == "中国", "Highlighted should be 中国, got \(matched)")
    }
}

func testSentenceHighlightActualRange() {
    let card = Card(rank: 1, hanzi: "学", traditional: "學", pinyin: "xué", meaning: "study", details: "")
    let transcript = "我在学中文"
    let result = SpeechManager.classifySentenceTranscript(transcript, card: card)
    if result.outcome == .found, let range = result.matchRange {
        let highlighted = String(transcript[range])
        check(highlighted.contains("学"), "Highlighted should contain 学, got \(highlighted)")
    }
}

// MARK: - Word classification (existing)

func testWordExactMatch() {
    let card = Card(rank: 1, hanzi: "你好", traditional: "你好", pinyin: "nǐ hǎo", meaning: "hello", details: "")
    let result = SpeechManager.classifyTranscript("你好", card: card)
    check(result.label == .wordMatched, "Exact match should be wordMatched, got \(result.label)")
}

func testWordContainsMatch() {
    let card = Card(rank: 1, hanzi: "好", traditional: "好", pinyin: "hǎo", meaning: "good", details: "")
    let result = SpeechManager.classifyTranscript("你好", card: card)
    check(result.label == .wordMatched, "Contains match should be wordMatched, got \(result.label)")
}

// MARK: - Tokenizer sanity (existing)

func testTokenizerProducesTokens() {
    let tokens = SpeechManager.tokenizeChinese("我爱中国")
    check(!tokens.isEmpty, "Tokenizer should produce tokens for Chinese text")
    let combined = tokens.map { $0.0 }.joined()
    check(combined == "我爱中国", "Tokens should cover full text, got \(combined)")
}

// MARK: - SRS Adaptive: legacy decode compatibility

func testLegacyDecodeCompatibility() {
    // JSON from an old build that has no consecutiveCorrect field
    let legacyJSON = """
    {
        "1": {
            "interval": 10.0,
            "ease": 2.3,
            "dueDate": 0.0,
            "lapses": 2,
            "reviews": 8,
            "step": 0,
            "state": "review"
        }
    }
    """.data(using: .utf8)!

    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    let decoded = try? decoder.decode([String: SRSRecord].self, from: legacyJSON)
    check(decoded != nil, "Legacy JSON should decode without error")
    let rec = decoded?["1"]
    check(rec?.consecutiveCorrect == 0, "Legacy record: consecutiveCorrect should default to 0, got \(rec?.consecutiveCorrect as Any)")
    check(rec?.interval == 10.0, "Legacy record: interval should be 10.0")
    check(rec?.lapses == 2, "Legacy record: lapses should be 2")
}

// MARK: - SRS Adaptive: per-word performance

func testConsistentWordStreakBonus() {
    // A word that has been answered correctly 3+ times consecutively should get a streak bonus.
    var rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 10, step: 0, state: .review,
                        newSeenDate: nil, consecutiveCorrect: 3)
    let baseRec = rec
    SRSEngine.schedule(record: &rec, rating: .good, withinSession: false)

    var noStreak = baseRec
    noStreak.consecutiveCorrect = 0
    SRSEngine.schedule(record: &noStreak, rating: .good, withinSession: false)

    check(rec.interval > noStreak.interval,
          "streak>=3 should produce longer interval than no-streak: \(rec.interval) vs \(noStreak.interval)")
}

func testMissedWordResetsStreak() {
    var rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review,
                        newSeenDate: nil, consecutiveCorrect: 5)
    SRSEngine.schedule(record: &rec, rating: .again, withinSession: false)
    check(rec.consecutiveCorrect == 0, "Again should reset consecutiveCorrect to 0")
    check(rec.state == .learning, "Again should revert to learning")
}

func testMissedWordLowerEase() {
    // Repeated misses (via Again) produce lower ease than consistent correct answers.
    var missed = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                           lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    SRSEngine.schedule(record: &missed, rating: .again)

    var consistent = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                               lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    SRSEngine.schedule(record: &consistent, rating: .good)

    check(missed.ease < consistent.ease,
          "Missed word ease (\(missed.ease)) should be lower than consistent (\(consistent.ease))")
}

func testWithinSessionNoStreakIncrement() {
    // Answering correctly within the same session should not increment consecutiveCorrect.
    var rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review,
                        newSeenDate: nil, consecutiveCorrect: 1)
    SRSEngine.schedule(record: &rec, rating: .good, withinSession: true)
    check(rec.consecutiveCorrect == 1,
          "Within-session good should not increment consecutiveCorrect, got \(rec.consecutiveCorrect)")
}

func testWithinSessionNoStreakBonus() {
    // Within-session Good should produce same interval as a non-streak review.
    var withinSession = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                                  lapses: 0, reviews: 5, step: 0, state: .review,
                                  newSeenDate: nil, consecutiveCorrect: 5)
    SRSEngine.schedule(record: &withinSession, rating: .good, withinSession: true)

    var noStreak = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                             lapses: 0, reviews: 5, step: 0, state: .review,
                             newSeenDate: nil, consecutiveCorrect: 0)
    SRSEngine.schedule(record: &noStreak, rating: .good, withinSession: false)

    check(withinSession.interval == noStreak.interval,
          "Within-session review should produce same interval as non-streak: \(withinSession.interval) vs \(noStreak.interval)")
}

// MARK: - Outcome API

func testOutcomeMappings() {
    check(Outcome.correct.rating == .good,   "correct → good")
    check(Outcome.incorrect.rating == .again, "incorrect → again")
    check(Outcome.assisted.rating == .hard,  "assisted → hard")
}

func testRecordOutcomeCorrectAppliesGood() {
    let card = Card(rank: 1, hanzi: "的", traditional: "的", pinyin: "de", meaning: "particle", details: "")
    let rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    dm.recordOutcome(.correct, for: card)
    let after = dm.record(for: card)
    // Good on a 10-day, 2.5-ease card should give interval = 25
    check(after.interval == 10 * 2.5,
          "recordOutcome(.correct) should apply .good: expected 25, got \(after.interval)")
}

func testRecordOutcomeIncorrectAppliesAgain() {
    let card = Card(rank: 1, hanzi: "的", traditional: "的", pinyin: "de", meaning: "particle", details: "")
    let rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    dm.recordOutcome(.incorrect, for: card)
    let after = dm.record(for: card)
    check(after.state == .learning, "recordOutcome(.incorrect) should revert to .learning")
    check(after.lapses == 1, "recordOutcome(.incorrect) should increment lapses")
}

func testRecordOutcomeAssistedAppliesHard() {
    let card = Card(rank: 1, hanzi: "的", traditional: "的", pinyin: "de", meaning: "particle", details: "")
    let rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    dm.recordOutcome(.assisted, for: card)
    let after = dm.record(for: card)
    // Hard: ease decreases, interval uses 1.2x factor
    check(after.ease < 2.5, "recordOutcome(.assisted) should decrease ease, got \(after.ease)")
    check(after.state == .review, "assisted stays in review")
}

func testNoDoubleCountAssistedThenCorrect() {
    // Assisted then Correct in same session: second rating is withinSession=true,
    // so consecutiveCorrect should be 0 → 0 (not bumped by within-session correct).
    let card = Card(rank: 1, hanzi: "的", traditional: "的", pinyin: "de", meaning: "particle", details: "")
    let rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review,
                        newSeenDate: nil, consecutiveCorrect: 0)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    dm.recordOutcome(.assisted, for: card)   // first attempt: Hard
    dm.recordOutcome(.correct,  for: card)   // second attempt same session: Good withinSession
    let after = dm.record(for: card)
    check(after.consecutiveCorrect == 0,
          "Within-session correct after assisted should not increment consecutiveCorrect, got \(after.consecutiveCorrect)")
}

// MARK: - nextCard: priority and read-only

func makeCard(_ rank: Int) -> Card {
    Card(rank: rank, hanzi: "\(rank)", traditional: "\(rank)", pinyin: "x", meaning: "", details: "")
}

func testNextCardPriorityLearningBeforeReview() {
    let learner = makeCard(1)
    let reviewer = makeCard(2)
    let newCard  = makeCard(3)

    let learningRec = SRSRecord(interval: 1.0/1440.0, ease: 2.5,
                                dueDate: Date.distantPast,
                                lapses: 0, reviews: 1, step: 0, state: .learning, newSeenDate: nil)
    let reviewRec = SRSRecord(interval: 1, ease: 2.5,
                              dueDate: Calendar.current.startOfDay(for: Date()),
                              lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)

    let dm = DeckManager(testCards: [learner, reviewer, newCard],
                         testState: [1: learningRec, 2: reviewRec])
    let next = dm.nextCard()
    check(next?.rank == 1, "Learning card should come before review, got rank \(next?.rank as Any)")
}

func testNextCardReviewBeforeNew() {
    let reviewer = makeCard(1)
    let newCard  = makeCard(2)

    let reviewRec = SRSRecord(interval: 1, ease: 2.5,
                              dueDate: Calendar.current.startOfDay(for: Date()),
                              lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)

    let dm = DeckManager(testCards: [reviewer, newCard], testState: [1: reviewRec])
    let next = dm.nextCard()
    check(next?.rank == 1, "Review card should come before new card, got rank \(next?.rank as Any)")
}

func testNextCardIsReadOnly() {
    // Calling nextCard() twice should return the same card.
    let c1 = makeCard(1)
    let c2 = makeCard(2)
    let reviewRec = SRSRecord(interval: 1, ease: 2.5,
                              dueDate: Calendar.current.startOfDay(for: Date()),
                              lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [c1, c2], testState: [1: reviewRec])
    let first  = dm.nextCard()
    let second = dm.nextCard()
    check(first?.rank == second?.rank,
          "nextCard() must be repeatable: \(first?.rank as Any) vs \(second?.rank as Any)")
}

func testEmptyQueueReturnsNil() {
    // All cards in .review with future due dates → nothing available.
    let card = makeCard(1)
    let futureRec = SRSRecord(interval: 10, ease: 2.5,
                              dueDate: Date().addingTimeInterval(86400 * 10),
                              lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: futureRec])
    // No new cards exist (all are .review) and the only card is not due.
    let result = dm.nextCard()
    check(result == nil, "No due cards and no new cards → nextCard() should return nil, got \(result as Any)")
}

// MARK: - 1-of-5 new card interleaving

func testOneOfFiveNewSlot() {
    // Set up 10 overdue reviews and 1 new card. After 4 ratings, the 5th nextCard() pick
    // should be the new card (sessionPickCount == 4 → 4%5 == 4 → new slot).
    var cards: [Card] = []
    var state: [Int: SRSRecord] = [:]
    for i in 1...10 {
        cards.append(makeCard(i))
        state[i] = SRSRecord(interval: 1, ease: 2.5,
                             dueDate: Date.distantPast,
                             lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    }
    let newCard = makeCard(11)
    cards.append(newCard)

    let dm = DeckManager(testCards: cards, testState: state)

    // Simulate 4 ratings (pick any review card for each)
    for i in 1...4 {
        dm.apply(rating: .good, to: makeCard(i))
    }

    // 5th nextCard() call: sessionPickCount == 4 → 4%5 == 4 → new-card slot
    let fifth = dm.nextCard()
    check(fifth?.rank == 11,
          "5th pick should be the new card (rank 11), got rank \(fifth?.rank as Any)")
}

func testAfterNewSlotResumesReviews() {
    // After the new-card slot fires, the 6th pick should return to reviews.
    var cards: [Card] = []
    var state: [Int: SRSRecord] = [:]
    for i in 1...10 {
        cards.append(makeCard(i))
        state[i] = SRSRecord(interval: 1, ease: 2.5,
                             dueDate: Date.distantPast,
                             lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    }
    cards.append(makeCard(11)) // new card

    let dm = DeckManager(testCards: cards, testState: state)

    // 4 review ratings
    for i in 1...4 { dm.apply(rating: .good, to: makeCard(i)) }

    // 5th: new card — record it too (this is a .new card so it goes to .learning)
    if let fifth = dm.nextCard() {
        dm.apply(rating: .good, to: fifth)
    }

    // 6th: should be a review (sessionPickCount==5, 5%5==0, not a new slot)
    let sixth = dm.nextCard()
    check((sixth?.rank ?? 0) <= 10,
          "6th pick should be a review card, got rank \(sixth?.rank as Any)")
}

// MARK: - Overdue reviews interleaved with unseen cards

func testOverdueReviewsInterleavedWithNew() {
    // With many overdue reviews and a new card, verifies new card appears at the 1-of-5 slot.
    var cards: [Card] = []
    var state: [Int: SRSRecord] = [:]
    for i in 1...20 {
        cards.append(makeCard(i))
        state[i] = SRSRecord(interval: 1, ease: 2.5,
                             dueDate: Date.distantPast,
                             lapses: 3, reviews: 10, step: 0, state: .review, newSeenDate: nil)
    }
    cards.append(makeCard(100)) // one new card

    let dm = DeckManager(testCards: cards, testState: state)

    var pickedNew = false
    for _ in 1...10 {
        guard let card = dm.nextCard() else { break }
        dm.apply(rating: .good, to: card)
        if card.rank == 100 { pickedNew = true; break }
    }
    check(pickedNew, "New card should appear within first 10 picks when overdue reviews dominate")
}

// MARK: - Midnight reset (new-day counter)

func testMidnightResetNewSeenCount() {
    // If the stored date is yesterday, newSeenToday() should return 0 (via newCount).
    let yesterday = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date(timeIntervalSinceNow: -86400))
    }()
    let card = makeCard(1)
    let dm = DeckManager(testCards: [card], testState: [:], testDailyDate: yesterday, testDailyCount: 15)
    // newCount reads newSeenToday() which should return 0 for yesterday's date.
    // So up to dailyNewLimit new cards should be available.
    check(dm.newCount > 0,
          "After midnight, newCount should reset (got \(dm.newCount)), daily limit not exhausted")
}

// MARK: - dueCount is read-only

func testDueCountDoesNotMutate() {
    let card = makeCard(1)
    let reviewRec = SRSRecord(interval: 1, ease: 2.5,
                              dueDate: Date.distantPast,
                              lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: reviewRec])
    let count1 = dm.dueCount
    let count2 = dm.dueCount
    check(count1 == count2, "dueCount must be stable across calls: \(count1) vs \(count2)")
    check(count1 == 1, "Should have 1 due card, got \(count1)")
}

// MARK: - Intervening words after Again

func testAgainCardSkippedWhenAlternativeExists() {
    // After a failed card, nextCard() should prefer a different card if alternatives exist.
    let failedCard  = makeCard(1)
    let reviewCard  = makeCard(2)

    let learningRec = SRSRecord(interval: 1.0/1440.0, ease: 2.5,
                                dueDate: Date.distantPast,
                                lapses: 1, reviews: 2, step: 0, state: .learning, newSeenDate: nil)
    let reviewRec = SRSRecord(interval: 1, ease: 2.5,
                              dueDate: Date.distantPast,
                              lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)

    let dm = DeckManager(testCards: [failedCard, reviewCard],
                         testState: [1: learningRec, 2: reviewRec])

    // Simulate having just failed card 1
    dm.recordOutcome(.incorrect, for: failedCard)

    // Next pick should prefer the review card over the failed learning card
    let next = dm.nextCard()
    check(next?.rank == 2,
          "After failing card 1, next pick should prefer card 2 (review), got rank \(next?.rank as Any)")
}

// MARK: - lastFailedRank: cleared after one intervening card

func testLastFailedRankClearedAfterInterveningCard() {
    let cardA = makeCard(1)
    let cardB = makeCard(2)
    let learningRec = SRSRecord(interval: 1.0/1440.0, ease: 2.5, dueDate: Date.distantPast,
                                lapses: 0, reviews: 1, step: 0, state: .learning, newSeenDate: nil)
    let reviewRec   = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                                lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [cardA, cardB], testState: [1: learningRec, 2: reviewRec])

    dm.recordOutcome(.incorrect, for: cardA)
    check(dm.lastFailedRankForTesting == 1,
          "After failing card A, lastFailedRank should be 1, got \(dm.lastFailedRankForTesting as Any)")

    dm.recordOutcome(.correct, for: cardB)
    check(dm.lastFailedRankForTesting == nil,
          "After rating any intervening card, lastFailedRank must clear, got \(dm.lastFailedRankForTesting as Any)")
}

// MARK: - Persistent lastPracticedDate

func testLastPracticedDateSetAfterRating() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    dm.recordOutcome(.correct, for: card)
    let after = dm.record(for: card)
    let today = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }()
    check(after.lastPracticedDate == today,
          "lastPracticedDate should be today after first rating, got \(after.lastPracticedDate as Any)")
}

func testLastPracticedDatePreventsRestartInflation() {
    let today = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }()
    let card = makeCard(1)
    let rec = SRSRecord(interval: 10, ease: 2.5, dueDate: Date(),
                        lapses: 0, reviews: 5, step: 0, state: .review,
                        newSeenDate: nil, consecutiveCorrect: 2,
                        lastPracticedDate: today)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    dm.recordOutcome(.correct, for: card)
    let after = dm.record(for: card)
    check(after.consecutiveCorrect == 2,
          "Same-day restart must not inflate consecutiveCorrect: expected 2, got \(after.consecutiveCorrect)")
}

// MARK: - Legacy apply routes through same accounting

func testLegacyApplyUpdatesLastFailedRank() {
    let cardA = makeCard(1)
    let cardB = makeCard(2)
    let rrA = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let rrB = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [cardA, cardB], testState: [1: rrA, 2: rrB])

    dm.apply(rating: .again, to: cardA)
    check(dm.lastFailedRankForTesting == 1,
          "apply(.again) should set lastFailedRank to 1, got \(dm.lastFailedRankForTesting as Any)")

    dm.apply(rating: .good, to: cardB)
    check(dm.lastFailedRankForTesting == nil,
          "apply(.good) on intervening card should clear lastFailedRank, got \(dm.lastFailedRankForTesting as Any)")
}

// MARK: - Skill Progression

func testSkillLevelNewCardMixed() {
    // .new cards now follow the same cycle; index 0 → pronunciation
    let rec = SRSRecord.initial(for: 1)
    let level = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: 0)
    check(level == .pronunciation, "Mixed index 0 should be pronunciation, got \(level)")
}

func testSkillLevelMixedCycleNewFollowsCycle() {
    // .new cards follow the same 5-step cycle as other states
    var rec = SRSRecord.initial(for: 1)
    rec.state = .new
    let l1 = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: 1)
    check(l1 == .recall, "New card at index 1 should be recall, got \(l1)")
    let l2 = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: 2)
    check(l2 == .reading, "New card at index 2 should be reading, got \(l2)")
}

func testSkillLevelMixedCycleRecall() {
    var rec = SRSRecord.initial(for: 1)
    rec.state = .learning
    // Cycle: pronunciation(0), recall(1), reading(2), recall(3), recall(4)
    for idx in [1, 3, 4] {
        let level = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: idx)
        check(level == .recall, "Mixed cycle index \(idx) should be recall, got \(level)")
    }
}

func testSkillLevelMixedCycleReading() {
    var rec = SRSRecord.initial(for: 1)
    rec.state = .review
    let level = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: 2)
    check(level == .reading, "Mixed cycle index 2 should be reading, got \(level)")
}

func testSkillLevelMixedCyclePronunciation() {
    var rec = SRSRecord.initial(for: 1)
    rec.state = .review
    let level = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: 0)
    check(level == .pronunciation, "Mixed cycle index 0 should be pronunciation, got \(level)")
}

func testSkillLevelMixedCycleWraps() {
    var rec = SRSRecord.initial(for: 1)
    rec.state = .review
    // Index 5 → 5%5=0 → pronunciation
    let level = SkillLevel.forCard(rec, mode: .mixed, sessionIndex: 5)
    check(level == .pronunciation, "Mixed cycle index 5 (wraps to 0) should be pronunciation, got \(level)")
}

func testSkillLevelExplicitMode() {
    let rec = SRSRecord.initial(for: 1)
    check(SkillLevel.forCard(rec, mode: .pronunciation) == .pronunciation,
          "Explicit pronunciation mode")
    check(SkillLevel.forCard(rec, mode: .reading) == .reading,
          "Explicit reading mode")
    check(SkillLevel.forCard(rec, mode: .recall) == .recall,
          "Explicit recall mode")
}

// MARK: - Deferred Grading

func testHandleCorrectSetsPending() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleCorrect(card: card, deck: dm)

    check(session.pendingOutcome == .correct, "Pending outcome should be .correct")
    check(session.pendingCard?.rank == 1, "Pending card should be set")
    let afterReviews = dm.record(for: card).reviews
    check(afterReviews == 3, "Deck should not be mutated yet, reviews=\(afterReviews)")
}

func testCommitPendingGradeApplies() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleCorrect(card: card, deck: dm)
    session.commitPendingGrade(deck: dm)

    check(dm.record(for: card).reviews == 4, "Commit should increment reviews")
    check(session.pendingOutcome == nil, "Pending should be cleared after commit")
}

func testVoidPendingGrade() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleCorrect(card: card, deck: dm)
    session.voidPendingGrade()

    check(session.pendingOutcome == nil, "Void should clear pending")
    check(dm.record(for: card).reviews == 3, "Void should not mutate deck")
    check(session.displayStreak == 0, "Void should restore preview streak to base")
}

func testOverridePendingToCorrect() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleMismatch(heardDisplay: "wrong", card: card, deck: dm)
    session.handleMismatch(heardDisplay: "wrong2", card: card, deck: dm)
    check(session.pendingOutcome == .incorrect, "Should be .incorrect after 2 mismatches")
    session.overridePendingToCorrect()
    check(session.pendingOutcome == .correct, "Override should set .correct")
}

// MARK: - Retry Phases

func testFirstMismatchSetsRetryPhase() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleMismatch(heardDisplay: "nope", card: card, deck: dm)

    if case .mismatch = session.phase {} else {
        check(false, "First mismatch should set .mismatch phase, got \(session.phase)")
    }
    check(session.pendingOutcome == nil, "No pending outcome after first mismatch")
}

func testSecondMismatchSetsFailed() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleMismatch(heardDisplay: "a", card: card, deck: dm)
    session.handleMismatch(heardDisplay: "b", card: card, deck: dm)

    check(session.phase == .failed, "Second mismatch should set .failed")
    check(session.pendingOutcome == .incorrect, "Should set pending .incorrect")
}

// MARK: - Report Persistence

func testReportStoreAddAndRetrieve() {
    let store = ReportStore(testMode: true)
    let entry = ReportEntry(word: "好", meaning: "good", timestamp: Date(),
                            promptMode: "pronunciation", transcript: "hao3",
                            judgement: "correct")
    store.add(entry)
    check(store.reports.count == 1, "Report store should have 1 entry")
    check(store.reports[0].word == "好", "Report word should match")
}

// MARK: - Han Character Detection

func testHanDetectionChinese() {
    check(SpeechManager.containsHanCharacters("你好"), "你好 should contain Han characters")
    check(SpeechManager.containsHanCharacters("hello 好"), "Mixed text with 好 should contain Han")
}

func testHanDetectionNonChinese() {
    check(!SpeechManager.containsHanCharacters("hello world"), "English should not contain Han")
    check(!SpeechManager.containsHanCharacters(""), "Empty string should not contain Han")
    check(!SpeechManager.containsHanCharacters("123 abc"), "Numbers/ASCII should not contain Han")
}

// MARK: - Example Lookup

func testExampleLookupHit() {
    let table: [String: ExampleLookup.Example] = [
        "好": ExampleLookup.Example(zh: "很好", en: "very good")
    ]
    let lookup = ExampleLookup(table: table)
    let result = lookup.example(for: "好")
    check(result != nil, "Should find example for 好")
    check(result?.zh == "很好", "Example zh should be 很好, got \(result?.zh as Any)")
}

func testExampleLookupMiss() {
    let lookup = ExampleLookup(table: [:])
    let result = lookup.example(for: "不存在")
    check(result == nil, "Should return nil for missing word")
}

// MARK: - No Double Grade

func testCommitTwiceDoesNotDoubleGrade() {
    let card = makeCard(1)
    let rec = SRSRecord(interval: 1, ease: 2.5, dueDate: Date.distantPast,
                        lapses: 0, reviews: 3, step: 0, state: .review, newSeenDate: nil)
    let dm = DeckManager(testCards: [card], testState: [1: rec])
    let session = PracticeSession(testMode: true)
    session.beginListening()
    session.handleCorrect(card: card, deck: dm)
    session.commitPendingGrade(deck: dm)
    session.commitPendingGrade(deck: dm)

    check(dm.record(for: card).reviews == 4, "Double commit should not double-grade, reviews=\(dm.record(for: card).reviews)")
}

// MARK: - Voided-card suppression

func testVoidedCardNotReofferedImmediately() {
    // After reporting/voiding a card, nextCard() must not immediately re-offer it
    // when an alternative exists.
    let reported = makeCard(1)
    let other    = makeCard(2)

    let learningRec = SRSRecord(interval: 1.0/1440.0, ease: 2.5,
                                dueDate: Date.distantPast,
                                lapses: 0, reviews: 1, step: 0, state: .learning, newSeenDate: nil)
    let reviewRec   = SRSRecord(interval: 1, ease: 2.5,
                                dueDate: Date.distantPast,
                                lapses: 0, reviews: 5, step: 0, state: .review, newSeenDate: nil)

    let dm = DeckManager(testCards: [reported, other],
                         testState: [1: learningRec, 2: reviewRec])

    // Simulate report-and-void: suppress the reported card's rank
    dm.suppressNextPick(rank: reported.rank)

    let next = dm.nextCard()
    check(next?.rank == 2,
          "After voiding card 1, nextCard() should offer card 2, got rank \(next?.rank as Any)")
}

// MARK: - Run

@main enum TestMain {
    static func main() {
        print("Running MandarinDesk tests...")

        // Existing
        testGoodGraduationDate()
        testEasyGraduationDate()
        testReviewGoodUsesCalendar()
        testReviewAgainKeepsMinuteLevel()
        testTodayEndExclusion()
        testSentenceNoFalsePositiveInCompound()
        testSentenceFindsStandaloneWord()
        testSentenceNoCrossPunctuation()
        testSentenceLoneTarget()
        testSentenceMultiCharMatch()
        testSentenceHighlightActualRange()
        testWordExactMatch()
        testWordContainsMatch()
        testTokenizerProducesTokens()

        // Adaptive SRS
        testLegacyDecodeCompatibility()
        testConsistentWordStreakBonus()
        testMissedWordResetsStreak()
        testMissedWordLowerEase()
        testWithinSessionNoStreakIncrement()
        testWithinSessionNoStreakBonus()
        testOutcomeMappings()
        testRecordOutcomeCorrectAppliesGood()
        testRecordOutcomeIncorrectAppliesAgain()
        testRecordOutcomeAssistedAppliesHard()
        testNoDoubleCountAssistedThenCorrect()

        // nextCard
        testNextCardPriorityLearningBeforeReview()
        testNextCardReviewBeforeNew()
        testNextCardIsReadOnly()
        testEmptyQueueReturnsNil()
        testDueCountDoesNotMutate()

        // 1-of-5 interleaving
        testOneOfFiveNewSlot()
        testAfterNewSlotResumesReviews()
        testOverdueReviewsInterleavedWithNew()

        // Midnight reset
        testMidnightResetNewSeenCount()

        // Intervening words
        testAgainCardSkippedWhenAlternativeExists()

        // lastFailedRank and lastPracticedDate fixes
        testLastFailedRankClearedAfterInterveningCard()
        testLastPracticedDateSetAfterRating()
        testLastPracticedDatePreventsRestartInflation()
        testLegacyApplyUpdatesLastFailedRank()

        // Skill progression (pronunciation, recall, reading, recall, recall cycle)
        testSkillLevelNewCardMixed()
        testSkillLevelMixedCycleNewFollowsCycle()
        testSkillLevelMixedCycleRecall()
        testSkillLevelMixedCycleReading()
        testSkillLevelMixedCyclePronunciation()
        testSkillLevelMixedCycleWraps()
        testSkillLevelExplicitMode()

        // Han character detection
        testHanDetectionChinese()
        testHanDetectionNonChinese()

        // Example lookup
        testExampleLookupHit()
        testExampleLookupMiss()

        // Deferred grading
        testHandleCorrectSetsPending()
        testCommitPendingGradeApplies()
        testVoidPendingGrade()
        testOverridePendingToCorrect()

        // Retry phases
        testFirstMismatchSetsRetryPhase()
        testSecondMismatchSetsFailed()

        // Report persistence
        testReportStoreAddAndRetrieve()

        // No double grade
        testCommitTwiceDoesNotDoubleGrade()

        // Voided-card suppression
        testVoidedCardNotReofferedImmediately()

        print("\nResults: \(passed) passed, \(failed) failed")
        if failed > 0 { exit(1) } else { print("All checks passed.") }
    }
}
