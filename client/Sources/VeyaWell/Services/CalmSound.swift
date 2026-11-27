import AVFoundation
import Foundation
import Observation

/// The soft music for Mind's tools, made on the device (no audio files, nothing
/// streamed): a slow, warm pad drifting through four chords. It's the only
/// sound, with nothing to choose. Fades in and out. See DESIGN.md › Mind.
@MainActor
@Observable
final class CalmSound {
    static let shared = CalmSound()

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var source: AVAudioSourceNode?
    @ObservationIgnored private var fade: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// Sleep sounds: when the music fades out, while a timer is running.
    private(set) var sleepEnd: Date?
    /// The sleep timer's full length, in seconds, for its ring.
    private(set) var sleepLength: Double = 1800

    /// Sleep sounds: the soft music for `minutes`, carrying on with the app
    /// closed (the audio background mode), then fading out over a minute.
    func startSleep(minutes: Int) {
        play()
        let end = Date.now.addingTimeInterval(Double(minutes) * 60)
        sleepLength = Double(minutes) * 60
        sleepEnd = end
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow - 60)))
            guard !Task.isCancelled, let self else { return }
            self.ramp(to: 0, seconds: 60) { [weak self] in
                self?.stopNow()
                self?.sleepEnd = nil
            }
        }
    }

    /// Stops sleep sounds early, with the usual short fade.
    func cancelSleep() {
        timer?.cancel()
        timer = nil
        sleepEnd = nil
        stop()
    }

    /// Starts the soft music, fading in over 2 seconds. Any sleep timer ends.
    func play() {
        timer?.cancel()
        timer = nil
        sleepEnd = nil
        stopNow()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = rate > 0 ? rate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        let state = SynthState(sampleRate: sampleRate)
        let node = Self.makeNode(format: format, state: state)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        do { try engine.start() } catch { return }
        self.engine = engine
        source = node
        ramp(to: 1, seconds: 2)
    }

    /// Made outside the main actor, so the render block (which runs on the
    /// real-time audio thread) isn't tied to it.
    nonisolated private static func makeNode(format: AVAudioFormat, state: SynthState) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            for frame in 0..<Int(frameCount) {
                data[frame] = state.next()
            }
            if buffers.count > 1 {
                for index in 1..<buffers.count {
                    if let other = buffers[index].mData?.assumingMemoryBound(to: Float.self) {
                        other.update(from: data, count: Int(frameCount))
                    }
                }
            }
            return noErr
        }
    }

    /// Fades out over 1.5 seconds, then stops. Leaves a running sleep timer alone.
    func stop() {
        guard engine != nil, sleepEnd == nil || timer == nil else { return }
        ramp(to: 0, seconds: 1.5) { [weak self] in self?.stopNow() }
    }

    private func stopNow() {
        fade?.cancel()
        engine?.stop()
        engine = nil
        source = nil
    }

    private func ramp(to target: Float, seconds: Double, then done: (@MainActor () -> Void)? = nil) {
        fade?.cancel()
        fade = Task { [weak self] in
            guard let mixer = self?.engine?.mainMixerNode else { return }
            let start = mixer.outputVolume
            let steps = 30
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                if Task.isCancelled { return }
                mixer.outputVolume = start + (target - start) * Float(step) / Float(steps)
            }
            done?()
        }
    }
}

/// The synth's running state. Only touched from the audio render thread after
/// it's made, so it's marked `@unchecked Sendable`.
private final class SynthState: @unchecked Sendable {
    let sampleRate: Double
    private var t: Double = 0
    private var low: Double = 0

    /// A minor, F major, C major and G major, low and open.
    private let chords: [[Double]] = [
        [110.00, 220.00, 261.63, 329.63, 493.88],
        [87.31, 174.61, 220.00, 261.63, 392.00],
        [130.81, 196.00, 261.63, 329.63, 392.00],
        [98.00, 196.00, 246.94, 293.66, 440.00],
    ]

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    private func chord(_ index: Int) -> Double {
        var sum = 0.0
        for (voice, frequency) in chords[index].enumerated() {
            // Two slightly detuned sines per note for a warm, slow chorus.
            let level = voice == 0 ? 0.9 : 0.55 / Double(voice)
            sum += level * (sin(2 * .pi * frequency * t) + sin(2 * .pi * frequency * 1.003 * t)) * 0.5
        }
        return sum
    }

    func next() -> Float {
        t += 1 / sampleRate
        // A chord every 10 seconds, crossfading over the last 3.
        let length = 10.0
        let index = Int(t / length) % chords.count
        let fraction = t.truncatingRemainder(dividingBy: length) / length
        let blend = fraction < 0.7 ? 0 : (1 - cos((fraction - 0.7) / 0.3 * .pi)) / 2
        let swell = 0.85 + 0.15 * sin(2 * .pi * 0.08 * t)
        let sample = ((1 - blend) * chord(index) + blend * chord((index + 1) % chords.count)) * swell * 0.07
        // A soft lowpass takes the edge off.
        low += (sample - low) * 0.08
        return Float(max(-1, min(1, low)))
    }
}
