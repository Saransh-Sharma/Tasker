import AVFAudio
import Foundation
import Observation

enum BriefingVoice {
    static let mute = "lifeboardBriefingMutedV1"
    static let names = "lifeboardBriefingSaysNamesV1"
    static let speed = "lifeboardBriefingSpeedV1"
    static let voice = "lifeboardBriefingSystemVoiceV1"
    static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    @MainActor
    static func installed() -> [AVSpeechSynthesisVoice] {
        let languageCode = Locale(identifier: language).language.languageCode
        return AVSpeechSynthesisVoice.speechVoices().filter {
            // Exclude third-party speech extensions and personal voices. A
            // briefing may contain personal record titles when names are on.
            $0.identifier.hasPrefix("com.apple.") && !$0.voiceTraits.contains(.isPersonalVoice)
                && Locale(identifier: $0.language).language.languageCode == languageCode
        }.sorted { ($0.language, $0.name) < ($1.language, $1.name) }
    }
}

@MainActor
protocol BriefingSpeaking: AnyObject {
    func speak(_ text: String, voice: String, speed: Double, finished: @escaping @MainActor (Bool) -> Void)
    func stop()
}

/// Only one sentence is ever submitted to the system. A cancelled request
/// cannot start the next one, even if the speech delegate calls back late.
@MainActor
@Observable
final class BriefingPlayer {
    private(set) var currentID: String?
    private(set) var isPaused = false
    private(set) var unavailable = false
    @ObservationIgnored private let driver: any BriefingSpeaking
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var queue: [BriefingUtterance] = []
    @ObservationIgnored private var voice = ""
    @ObservationIgnored private var speed = 1.0

    init(driver: (any BriefingSpeaking)? = nil) {
        self.driver = driver ?? BriefingSystemVoice()
    }

    func play(_ lines: [BriefingUtterance], voice: String, speed: Double, muted: Bool) {
        stop()
        guard !muted else { return }
        queue = lines
        self.voice = voice
        self.speed = speed
        speak()
    }

    private func speak() {
        guard let line = queue.first else { stop(); return }
        currentID = line.id
        generation &+= 1
        let ticket = generation
        driver.speak(line.text, voice: voice, speed: speed) { [weak self] finished in
            guard let self, self.generation == ticket else { return }
            guard finished else {
                self.stop()
                self.unavailable = true
                return
            }
            self.queue.removeFirst()
            self.speak()
        }
    }

    func stop() {
        generation &+= 1
        driver.stop()
        queue.removeAll()
        currentID = nil
        isPaused = false
        unavailable = false
    }

    func pause() {
        guard currentID != nil else { return }
        generation &+= 1
        isPaused = true
        driver.stop()
    }

    func resume(muted: Bool) {
        guard !muted else { stop(); return }
        guard isPaused else { return }
        isPaused = false
        speak()
    }
}

@MainActor
private final class BriefingSystemVoice: NSObject, BriefingSpeaking, AVSpeechSynthesizerDelegate {
    private var synth: AVSpeechSynthesizer?
    private var active: ObjectIdentifier?
    private var completion: (@MainActor (Bool) -> Void)?

    func speak(_ text: String, voice: String, speed: Double, finished: @escaping @MainActor (Bool) -> Void) {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .record, session.category != .playAndRecord,
              !UserDefaults.standard.bool(forKey: BriefingVoice.mute) else { finished(false); return }
        let installed = BriefingVoice.installed()
        let current = AVSpeechSynthesisVoice.currentLanguageCode()
        guard let selected = installed.first(where: { $0.identifier == voice })
            ?? installed.first(where: { $0.language == current })
            ?? installed.first else { finished(false); return }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = selected
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(1.5, max(0.75, speed)))
        let speaker = synth ?? AVSpeechSynthesizer()
        speaker.delegate = self
        speaker.usesApplicationAudioSession = true
        synth = speaker
        completion = finished
        active = ObjectIdentifier(utterance)
        speaker.speak(utterance)
    }

    func stop() {
        active = nil
        completion = nil
        synth?.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance), success: true)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(ObjectIdentifier(utterance), success: false)
    }

    nonisolated private func finish(_ id: ObjectIdentifier, success: Bool) {
        _Concurrency.Task { @MainActor [weak self] in
            guard let self, self.active == id else { return }
            self.active = nil
            let callback = self.completion
            self.completion = nil
            callback?(success)
        }
    }
}
