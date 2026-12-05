import AVFoundation
import Speech
import SwiftUI

/// Hold to speak, for real: the microphone, turned into text on the iPhone (on-device recognition when
/// the phone has it), with the voice level for the talk box's grill. iOS asks once for the microphone and
/// for speech recognition.
@MainActor @Observable
final class CareSpeech {
    enum Trouble { case denied, unavailable }

    /// What's been heard so far.
    var transcript = ""
    /// 0 to 1, the voice's loudness right now.
    var level = 0.0
    var listening = false
    var trouble: Trouble?

    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    /// Still held: a release while permission is being asked cancels the start.
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var finished = false

    func start() async {
        wanted = true
        trouble = nil
        transcript = ""
        guard await Self.authorize() else {
            trouble = .denied
            wanted = false
            return
        }
        guard wanted, !listening else { return }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable
        else {
            trouble = .unavailable
            wanted = false
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let feed = SpeechFeed(request: request) { [weak self] rms in
                Task { @MainActor in self?.hear(rms) }
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), block: feed.tap())
            engine.prepare()
            try engine.start()

            self.recognizer = recognizer
            self.engine = engine
            self.request = request
            finished = false
            task = recognizer.recognitionTask(with: request, resultHandler: SpeechFeed.results { [weak self] text, final in
                Task { @MainActor in self?.heard(text, final: final) }
            })
            listening = true
        } catch {
            teardown()
            trouble = .unavailable
        }
    }

    /// Stops listening and gives back what was said (waits a moment for the last words).
    func stop() async -> String {
        wanted = false
        guard listening else { return "" }
        listening = false
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        for _ in 0..<9 where !finished {
            try? await Task.sleep(for: .milliseconds(100))
        }
        task?.cancel()
        teardown()
        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func hear(_ rms: Float) {
        let db = 20 * log10(max(Double(rms), 0.000_001))
        level = max(0, min(1, (db + 50) / 45))
    }

    private func heard(_ text: String?, final: Bool) {
        if let text, !text.isEmpty { transcript = text }
        if final { finished = true }
    }

    private func teardown() {
        engine = nil
        request = nil
        task = nil
        recognizer = nil
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated private static func authorize() async -> Bool {
        let status = await withCheckedContinuation { (done: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) }
        }
        guard status == .authorized else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}

/// The audio-thread side: hands each buffer to the recognizer and measures its loudness. Built outside
/// the main actor, since the audio engine and the recognizer call it on their own threads.
private final class SpeechFeed: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest
    let onLevel: @Sendable (Float) -> Void

    init(request: SFSpeechAudioBufferRecognitionRequest, onLevel: @escaping @Sendable (Float) -> Void) {
        self.request = request
        self.onLevel = onLevel
    }

    func tap() -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { [self] buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var sum: Float = 0
            for i in 0..<count { sum += samples[i] * samples[i] }
            onLevel((sum / Float(count)).squareRoot())
        }
    }

    static func results(_ send: @escaping @Sendable (String?, Bool) -> Void) -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            if let result {
                send(result.bestTranscription.formattedString, result.isFinal)
            } else if error != nil {
                send(nil, true)
            }
        }
    }
}
