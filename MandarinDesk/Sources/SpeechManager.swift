import Foundation
import AVFoundation
import Speech

// MARK: - Speech Manager Delegate

protocol SpeechManagerDelegate: AnyObject {
    func speechManagerDidUpdateTranscript(_ text: String, isFinal: Bool)
    func speechManagerDidFinish(transcript: String)
    func speechManagerDidFail(error: SpeechError)
    func speechManagerStateChanged(isListening: Bool)
}

enum SpeechError: Error, LocalizedError {
    case notAuthorized
    case notAvailable
    case microphoneDenied
    case onDeviceUnavailable
    case audioEngineError(Error)
    case recognitionError(Error)
    case silence

    var errorDescription: String? {
        switch self {
        case .notAuthorized:        return "Speech recognition not authorized."
        case .notAvailable:         return "Speech recognition not available for Mandarin on this device."
        case .microphoneDenied:     return "Microphone access denied. Enable in System Settings > Privacy."
        case .onDeviceUnavailable:  return "On-device Mandarin recognition unavailable. Enable cloud in settings."
        case .audioEngineError(let e): return "Audio error: \(e.localizedDescription)"
        case .recognitionError(let e): return "Recognition error: \(e.localizedDescription)"
        case .silence:              return "No speech detected."
        }
    }
}

class SpeechManager: NSObject {
    weak var delegate: SpeechManagerDelegate?

    // TTS
    private let synthesizer = AVSpeechSynthesizer()
    private var chineseVoice: AVSpeechSynthesisVoice?

    // Recognition
    private var recognizer: SFSpeechRecognizer?
    private var audioEngine = AVAudioEngine()
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var silenceTimer: Timer?
    private var finalizationTimer: Timer?
    private var maxRecordingTimer: Timer?
    private(set) var isListening = false
    private var currentListenID: UUID?
    private var tapInstalled = false
    private var lastPartialTranscript = ""
    private var hasDeliveredResult = false

    var onSpeechFinished: (() -> Void)?
    var useCloudRecognition = false
    var sentenceMode = false

    private var silenceTimeout: TimeInterval { sentenceMode ? 6.0 : 2.5 }
    // Hard cap: prevents indefinite recording if silence timer is repeatedly reset.
    private var maxRecordingTimeout: TimeInterval { sentenceMode ? 90.0 : 30.0 }
    // Bounded wait after endAudio() for Apple to send a final result.
    private let finalizationTimeout: TimeInterval = 2.0

    override init() {
        super.init()
        synthesizer.delegate = self
        setupVoice()
        setupRecognizer()
    }

    // MARK: - TTS

    private func setupVoice() {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        chineseVoice = voices.first(where: { $0.language.hasPrefix("zh") && $0.quality == .enhanced })
                     ?? voices.first(where: { $0.language.hasPrefix("zh-CN") || $0.language.hasPrefix("zh_CN") })
                     ?? voices.first(where: { $0.language.hasPrefix("zh") })
    }

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        guard let voice = chineseVoice else {
            delegate?.speechManagerDidFail(error: .notAvailable)
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = 0.4
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    var isSpeaking: Bool { synthesizer.isSpeaking }

    // MARK: - Speech Recognition Setup

    private func setupRecognizer() {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
        if recognizer == nil {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh_CN"))
        }
    }

    // MARK: - Recognition

    func requestPermissionsAndStart(for card: Card) {
        let attemptID = UUID()
        currentListenID = attemptID

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self, self.currentListenID == attemptID else { return }
                switch status {
                case .authorized:
                    self.requestMicAndStart(for: card, attemptID: attemptID)
                case .denied, .restricted:
                    self.delegate?.speechManagerDidFail(error: .notAuthorized)
                case .notDetermined:
                    self.delegate?.speechManagerDidFail(error: .notAuthorized)
                @unknown default:
                    self.delegate?.speechManagerDidFail(error: .notAuthorized)
                }
            }
        }
    }

    private func requestMicAndStart(for card: Card, attemptID: UUID) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startListening(for: card, attemptID: attemptID)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, self.currentListenID == attemptID else { return }
                    if granted { self.startListening(for: card, attemptID: attemptID) }
                    else { self.delegate?.speechManagerDidFail(error: .microphoneDenied) }
                }
            }
        default:
            delegate?.speechManagerDidFail(error: .microphoneDenied)
        }
    }

    func startListening(for card: Card, attemptID: UUID = UUID()) {
        guard !isListening else { return }
        guard let recognizer, recognizer.isAvailable else {
            delegate?.speechManagerDidFail(error: .notAvailable)
            return
        }
        if !useCloudRecognition && !recognizer.supportsOnDeviceRecognition {
            delegate?.speechManagerDidFail(error: .onDeviceUnavailable)
            return
        }

        stopListening()

        let listenID = attemptID
        currentListenID = listenID
        lastPartialTranscript = ""
        hasDeliveredResult = false

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = !useCloudRecognition
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }
        tapInstalled = true

        do {
            try audioEngine.start()
        } catch {
            cleanupAudio()
            delegate?.speechManagerDidFail(error: .audioEngineError(error))
            return
        }

        isListening = true
        delegate?.speechManagerStateChanged(isListening: true)
        scheduleSilenceTimer()
        scheduleMaxRecordingTimer(listenID: listenID)

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            DispatchQueue.main.async {
                guard self.currentListenID == listenID else { return }

                if let result {
                    let text = result.bestTranscription.formattedString
                    if !text.isEmpty {
                        self.lastPartialTranscript = text
                    }
                    self.delegate?.speechManagerDidUpdateTranscript(text, isFinal: result.isFinal)
                    if result.isFinal {
                        // Prefer the just-delivered text; fall back to last stored partial.
                        self.deliverResult(!text.isEmpty ? text : self.lastPartialTranscript)
                        return
                    }
                    if !text.isEmpty {
                        self.rescheduleSilenceTimer()
                    }
                }

                if let error {
                    let nsErr = error as NSError
                    // 301/0 in kAFAssistantErrorDomain: normal end-of-utterance after endAudio().
                    // 203: no speech detected in this segment.
                    // Both are benign endings — score whatever partial we have, or report silence.
                    let isBenignEnd = nsErr.domain == "kAFAssistantErrorDomain"
                        && (nsErr.code == 301 || nsErr.code == 0)
                    let isNoSpeech = nsErr.code == 203

                    if isBenignEnd || isNoSpeech {
                        if !self.lastPartialTranscript.isEmpty {
                            self.deliverResult(self.lastPartialTranscript)
                        } else {
                            self.deliverFailure(.silence)
                        }
                    } else if nsErr.code == 1101 || nsErr.code == 4 {
                        self.deliverFailure(.onDeviceUnavailable)
                    } else {
                        self.deliverFailure(.recognitionError(error))
                    }
                }
            }
        }
    }

    // MARK: - User finish (scores best available transcript; distinct from cancel)

    func userFinish() {
        guard isListening else { return }
        endAndFinalize()
    }

    // MARK: - Cancel (no result delivered)

    func stopListening() {
        currentListenID = nil
        silenceTimer?.invalidate(); silenceTimer = nil
        finalizationTimer?.invalidate(); finalizationTimer = nil
        maxRecordingTimer?.invalidate(); maxRecordingTimer = nil
        recognitionTask?.cancel(); recognitionTask = nil
        recognitionRequest?.endAudio(); recognitionRequest = nil
        cleanupAudio()
        lastPartialTranscript = ""
        hasDeliveredResult = false
        if isListening {
            isListening = false
            delegate?.speechManagerStateChanged(isListening: false)
        }
    }

    private func cleanupAudio() {
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if audioEngine.isRunning {
            audioEngine.stop()
        }
    }

    // Signal end of audio input, then wait a bounded time for Apple's final result.
    // Called by silence timer, max-recording timer, and userFinish().
    private func endAndFinalize() {
        recognitionRequest?.endAudio()
        cleanupAudio()
        scheduleFinalizationTimer()
    }

    private func scheduleFinalizationTimer() {
        finalizationTimer?.invalidate()
        finalizationTimer = Timer.scheduledTimer(withTimeInterval: finalizationTimeout, repeats: false) { [weak self] _ in
            guard let self, self.isListening else { return }
            if !self.lastPartialTranscript.isEmpty {
                self.deliverResult(self.lastPartialTranscript)
            } else {
                self.deliverFailure(.silence)
            }
        }
    }

    private func deliverResult(_ transcript: String) {
        guard !hasDeliveredResult else { return }
        hasDeliveredResult = true
        let t = transcript
        currentListenID = nil
        silenceTimer?.invalidate(); silenceTimer = nil
        finalizationTimer?.invalidate(); finalizationTimer = nil
        maxRecordingTimer?.invalidate(); maxRecordingTimer = nil
        recognitionTask?.cancel(); recognitionTask = nil
        recognitionRequest?.endAudio(); recognitionRequest = nil
        cleanupAudio()
        lastPartialTranscript = ""
        isListening = false
        delegate?.speechManagerStateChanged(isListening: false)
        delegate?.speechManagerDidFinish(transcript: t)
    }

    private func deliverFailure(_ error: SpeechError) {
        guard !hasDeliveredResult else { return }
        hasDeliveredResult = true
        currentListenID = nil
        silenceTimer?.invalidate(); silenceTimer = nil
        finalizationTimer?.invalidate(); finalizationTimer = nil
        maxRecordingTimer?.invalidate(); maxRecordingTimer = nil
        recognitionTask?.cancel(); recognitionTask = nil
        recognitionRequest?.endAudio(); recognitionRequest = nil
        cleanupAudio()
        lastPartialTranscript = ""
        isListening = false
        delegate?.speechManagerStateChanged(isListening: false)
        delegate?.speechManagerDidFail(error: error)
    }

    private func scheduleSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceTimeout, repeats: false) { [weak self] _ in
            guard let self, self.isListening else { return }
            self.endAndFinalize()
        }
    }

    private func rescheduleSilenceTimer() {
        scheduleSilenceTimer()
    }

    private func scheduleMaxRecordingTimer(listenID: UUID) {
        maxRecordingTimer?.invalidate()
        maxRecordingTimer = Timer.scheduledTimer(withTimeInterval: maxRecordingTimeout, repeats: false) { [weak self] _ in
            guard let self, self.isListening, self.currentListenID == listenID else { return }
            self.endAndFinalize()
        }
    }

    // MARK: - Sentence Classification

    struct SentenceMatchResult {
        enum Outcome { case found, loneTarget, notFound }
        var outcome: Outcome
        var matchedWord: String
        var rawTranscript: String
        var matchRange: Range<String.Index>?
    }

    static func classifySentenceTranscript(_ transcript: String, card: Card) -> SentenceMatchResult {
        let normH = normalizeChinese(card.hanzi)
        let normTrad = normalizeChinese(card.traditional)
        let normAll = normalizeChinese(transcript)

        guard !normH.isEmpty else {
            return SentenceMatchResult(outcome: .notFound, matchedWord: card.hanzi,
                                       rawTranscript: transcript, matchRange: nil)
        }

        if normAll == normH || normAll == normTrad {
            let matched = normAll == normH ? card.hanzi : card.traditional
            return SentenceMatchResult(outcome: .loneTarget, matchedWord: matched,
                                       rawTranscript: transcript, matchRange: transcript.range(of: matched))
        }

        let tokens = tokenizeChinese(transcript)

        if !tokens.isEmpty {
            if let range = findTargetAtTokenBoundary(tokens: tokens, target: normH) {
                return SentenceMatchResult(outcome: .found, matchedWord: card.hanzi,
                                           rawTranscript: transcript, matchRange: range)
            }
            if normH != normTrad, let range = findTargetAtTokenBoundary(tokens: tokens, target: normTrad) {
                return SentenceMatchResult(outcome: .found, matchedWord: card.traditional,
                                           rawTranscript: transcript, matchRange: range)
            }
        } else {
            if normAll.contains(normH) {
                return SentenceMatchResult(outcome: .found, matchedWord: card.hanzi,
                                           rawTranscript: transcript, matchRange: transcript.range(of: card.hanzi))
            }
            if normH != normTrad && normAll.contains(normTrad) {
                return SentenceMatchResult(outcome: .found, matchedWord: card.traditional,
                                           rawTranscript: transcript, matchRange: transcript.range(of: card.traditional))
            }
        }

        return SentenceMatchResult(outcome: .notFound, matchedWord: card.hanzi,
                                   rawTranscript: transcript, matchRange: nil)
    }

    static func tokenizeChinese(_ text: String) -> [(String, Range<String.Index>)] {
        var tokens: [(String, Range<String.Index>)] = []
        let cfStr = text as CFString
        let locale = Locale(identifier: "zh-CN") as CFLocale
        let range = CFRange(location: 0, length: CFStringGetLength(cfStr))
        let tokenizer = CFStringTokenizerCreate(nil, cfStr, range, kCFStringTokenizerUnitWordBoundary, locale)
        var tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
        while tokenType != [] {
            let cfRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let startUTF16 = text.utf16.index(text.utf16.startIndex, offsetBy: cfRange.location)
            let endUTF16 = text.utf16.index(startUTF16, offsetBy: cfRange.length)
            if let start = startUTF16.samePosition(in: text),
               let end = endUTF16.samePosition(in: text) {
                tokens.append((String(text[start..<end]), start..<end))
            }
            tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
        }
        return tokens
    }

    private static func findTargetAtTokenBoundary(tokens: [(String, Range<String.Index>)], target: String) -> Range<String.Index>? {
        guard !target.isEmpty else { return nil }
        var i = 0
        while i < tokens.count {
            let normFirst = normalizeChinese(tokens[i].0)
            if normFirst.isEmpty { i += 1; continue }

            var combined = ""
            for j in i..<tokens.count {
                let norm = normalizeChinese(tokens[j].0)
                if norm.isEmpty { break }
                combined += norm
                if combined == target {
                    return tokens[i].1.lowerBound..<tokens[j].1.upperBound
                }
                if combined.count > target.count { break }
            }
            i += 1
        }
        return nil
    }

    private static func normalizeChinese(_ s: String) -> String {
        s.unicodeScalars.filter { scalar in
            let v = scalar.value
            return (v >= 0x4E00 && v <= 0x9FFF) ||
                   (v >= 0x3400 && v <= 0x4DBF) ||
                   (v >= 0x20000 && v <= 0x2A6DF) ||
                   (v >= 0xF900 && v <= 0xFAFF)
        }.map { Character($0) }.reduce("") { $0 + String($1) }
    }

    // MARK: - Transcript Classification

    static func classifyTranscript(_ transcript: String, card: Card) -> TranscriptResult {
        let normT = normalize(transcript)
        let normH = normalize(card.hanzi)
        let normTrad = normalize(card.traditional)

        // Exact match or target hanzi appears within transcript
        if normT == normH || normT == normTrad || normT.contains(normH) || normT.contains(normTrad) {
            return TranscriptResult(
                label: .wordMatched,
                heardHanzi: normT,
                heardReading: nil,
                targetReading: card.pinyin,
                dotState: .match
            )
        }

        let heardPinyins = HomophoneLookup.shared.pinyins(for: normT)

        guard !heardPinyins.isEmpty else {
            return TranscriptResult(
                label: .differentTranscript,
                heardHanzi: normT,
                heardReading: nil,
                targetReading: card.pinyin,
                dotState: .mismatch
            )
        }

        let targetNormed = normalizePinyin(card.pinyin)
        let matchingReadings = heardPinyins.filter { normalizePinyin($0) == targetNormed }

        if !matchingReadings.isEmpty {
            // Single-pronunciation character: same syllable and tone confirmed.
            // Multi-pronunciation (polyphone): may have been read with a different tone.
            let label: TranscriptResult.Label = heardPinyins.count == 1
                ? .sameSoundDifferent : .possibleHomophone
            let dot: StatusDot.State = heardPinyins.count == 1 ? .match : .neutral
            return TranscriptResult(
                label: label,
                heardHanzi: normT,
                heardReading: heardPinyins.joined(separator: " / "),
                targetReading: card.pinyin,
                dotState: dot
            )
        }

        return TranscriptResult(
            label: .differentReading,
            heardHanzi: normT,
            heardReading: heardPinyins.joined(separator: " / "),
            targetReading: card.pinyin,
            dotState: .mismatch
        )
    }

    private static func normalize(_ s: String) -> String {
        s.components(separatedBy: CharacterSet.punctuationCharacters.union(.whitespaces))
         .joined()
         .trimmingCharacters(in: .whitespaces)
    }

    private static func normalizePinyin(_ pinyin: String) -> String {
        pinyin.lowercased().replacingOccurrences(of: " ", with: "")
    }
}

extension SpeechManager: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            let callback = self?.onSpeechFinished
            self?.onSpeechFinished = nil
            callback?()
        }
    }
}

extension SpeechManager {
    static func containsHanCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (v >= 0x4E00 && v <= 0x9FFF) ||
                   (v >= 0x3400 && v <= 0x4DBF) ||
                   (v >= 0x20000 && v <= 0x2A6DF) ||
                   (v >= 0xF900 && v <= 0xFAFF)
        }
    }

    func requestPermissionsProactively(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { completion(false); return }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async { completion(granted) }
                }
            }
        }
    }
}
