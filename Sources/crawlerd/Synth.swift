import AVFoundation
import CrawlerKit
import os

/// A tiny polyphonic synth. Every sound is generated on the fly: no audio files.
/// Footsteps walk a pentatonic scale by leg, so a gait plays as a little arpeggio.
final class Synth {
    enum Wave { case sine, square, triangle, noise, fm }

    struct Voice {
        var freq: Double
        var decay: Double
        var gain: Double
        var pan: Double = 0          // -1 left ... 1 right
        var wave: Wave = .sine
        var sweep = 0.0              // pitch glide in octaves
        var sweepTime = 0.05
        var delay = 0.0              // seconds before it starts
        var fmRatio = 0.0
        var fmIndex = 0.0
        var crush = 0                // bit depth, 0 = off
        var t = 0.0
        var phase = 0.0
        var modPhase = 0.0
    }

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let pending = OSAllocatedUnfairLock(initialState: [Voice]())
    private let volumeLock = OSAllocatedUnfairLock(initialState: 0.45)
    private var running = false
    private(set) var theme: SoundTheme = .soft
    private var lastStep = Date.distantPast
    var panWidth: (minX: Double, maxX: Double) = (0, 1440)

    init() {
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: .main) { [weak self] _ in
            guard let self, self.running else { return }
            self.stop()
            self.start()
        }
    }

    func apply(_ c: Config) {
        theme = c.soundTheme
        volumeLock.withLock { $0 = c.volume }
        if c.sound && c.visible { start() } else { stop() }
    }

    private func start() {
        guard !running else { return }
        let out = engine.outputNode.inputFormat(forBus: 0)
        let sr = out.sampleRate > 0 ? out.sampleRate : 48000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else { return }

        if source == nil {
            let state = RenderState(sampleRate: sr)
            let pending = self.pending
            let volume = self.volumeLock
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                let incoming = pending.withLock { p -> [Voice] in
                    guard !p.isEmpty else { return [] }
                    let v = p; p.removeAll(keepingCapacity: true); return v
                }
                state.voices.append(contentsOf: incoming)
                if state.voices.count > 40 { state.voices.removeFirst(state.voices.count - 40) }
                let vol = volume.withLock { $0 }
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                let left = abl[0].mData!.assumingMemoryBound(to: Float.self)
                let right = abl[1].mData!.assumingMemoryBound(to: Float.self)
                state.render(left: left, right: right, frames: Int(frameCount), volume: vol)
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            source = node
        }
        do {
            try engine.start()
            running = true
        } catch {
            running = false
        }
    }

    private func stop() {
        guard running else { return }
        engine.pause()
        running = false
        pending.withLock { $0.removeAll() }
    }

    private func enqueue(_ v: [Voice]) {
        guard running else { return }
        pending.withLock { $0.append(contentsOf: v) }
    }

    private func pan(_ x: Double) -> Double {
        let w = max(1, panWidth.maxX - panWidth.minX)
        return max(-0.8, min(0.8, ((x - panWidth.minX) / w) * 2 - 1))
    }

    private static func hz(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }
    private static let scale: [Double] = [0, 2, 4, 7, 9]
    private static func note(base: Double, degree: Int) -> Double {
        let d = max(0, degree)
        return hz(base + 12 * Double(d / 5) + scale[d % 5])
    }

    // MARK: Sounds

    func step(at p: Vec2, side: Double, pair: Int, pairs: Int, soft: Bool) {
        // Cap the rate so eight legs at full sprint still sound crisp, not mushy.
        let now = Date()
        guard now.timeIntervalSince(lastStep) > 0.028 else { return }
        lastStep = now

        let degree = pair + (side > 0 ? 2 : 0) + (Int.random(in: 0..<6) == 0 ? 1 : 0)
        let g = soft ? 0.45 : 1.0
        let pn = pan(p.x)
        var v: [Voice] = []
        switch theme {
        case .soft:
            v.append(Voice(freq: Synth.note(base: 72, degree: degree), decay: 0.05, gain: 0.2 * g, pan: pn,
                           sweep: -0.12, sweepTime: 0.04))
            v.append(Voice(freq: 1, decay: 0.0018, gain: 0.05 * g, pan: pn, wave: .noise))
        case .chip:
            v.append(Voice(freq: Synth.note(base: 72, degree: degree), decay: 0.035, gain: 0.07 * g, pan: pn,
                           wave: .square, crush: 4))
        case .glass:
            v.append(Voice(freq: Synth.note(base: 79, degree: degree), decay: 0.16, gain: 0.11 * g, pan: pn,
                           wave: .fm, fmRatio: 3.5, fmIndex: 2.2))
        case .tick:
            v.append(Voice(freq: 1, decay: 0.0035, gain: 0.22 * g, pan: pn, wave: .noise))
            v.append(Voice(freq: 2600 + Double(pair) * 180, decay: 0.008, gain: 0.08 * g, pan: pn, wave: .triangle))
        }
        enqueue(v)
    }

    func tag(at p: Vec2) {
        let pn = pan(p.x)
        let w: Wave = theme == .chip ? .square : theme == .glass ? .fm : .sine
        let g = theme == .chip ? 0.05 : 0.13
        enqueue([
            Voice(freq: Synth.note(base: 84, degree: 2), decay: 0.06, gain: g, pan: pn, wave: w, fmRatio: 2, fmIndex: 1, crush: theme == .chip ? 4 : 0),
            Voice(freq: Synth.note(base: 84, degree: 4), decay: 0.09, gain: g, pan: pn, wave: w, delay: 0.055, fmRatio: 2, fmIndex: 1, crush: theme == .chip ? 4 : 0),
        ])
    }

    func thread(from: Vec2, to: Vec2) {
        let pn = pan(to.x)
        enqueue([
            Voice(freq: 320, decay: 0.11, gain: 0.08, pan: pn, wave: theme == .chip ? .square : .sine,
                  sweep: 3, sweepTime: 0.16, crush: theme == .chip ? 5 : 0),
            Voice(freq: 1, decay: 0.03, gain: 0.025, pan: pn, wave: .noise),
        ] + (0..<3).map { i in
            Voice(freq: 2400 + Double(i) * 400, decay: 0.012, gain: 0.04, pan: pn, wave: .triangle,
                  delay: 0.2 + Double(i) * 0.09)
        })
    }

    func arpeggio(up: Bool, base: Double = 72) {
        let degrees = up ? [0, 2, 4, 5, 7] : [7, 5, 4, 2, 0]
        let w: Wave = theme == .chip ? .square : theme == .glass ? .fm : .sine
        let g = theme == .chip ? 0.05 : 0.12
        enqueue(degrees.enumerated().map { i, d in
            Voice(freq: Synth.note(base: base, degree: d), decay: 0.12, gain: g, wave: w,
                  delay: Double(i) * 0.06, fmRatio: 3, fmIndex: 1.5, crush: theme == .chip ? 4 : 0)
        })
    }

    // MARK: Pet sounds

    private var lastPet = Date.distantPast
    private func petGate(_ gap: Double) -> Bool {
        let now = Date()
        guard now.timeIntervalSince(lastPet) > gap else { return false }
        lastPet = now
        return true
    }

    /// Crunchy bite: a noise burst over a low, bit-crushed thump.
    func chomp(at p: Vec2) {
        guard petGate(0.07) else { return }
        let pn = pan(p.x)
        enqueue([
            Voice(freq: 1, decay: 0.018, gain: 0.12, pan: pn, wave: .noise),
            Voice(freq: Double.random(in: 150...230), decay: 0.035, gain: 0.1, pan: pn, wave: .square, sweep: -0.6, sweepTime: 0.04, crush: 3),
        ])
    }

    /// Tiny glassy tick as silk is laid.
    func webTick(at p: Vec2) {
        guard petGate(0.05) else { return }
        enqueue([Voice(freq: Double.random(in: 2200...3600), decay: 0.014, gain: 0.045, pan: pan(p.x), wave: .sine)])
    }

    /// Happy purr when petted: a rolling low trill.
    func purr(at p: Vec2) {
        let pn = pan(p.x)
        enqueue((0..<5).map { i in
            Voice(freq: 140 + Double(i % 2) * 30, decay: 0.05, gain: 0.07, pan: pn, wave: .triangle, delay: Double(i) * 0.045)
        } + [Voice(freq: Synth.note(base: 84, degree: Int.random(in: 0..<5)), decay: 0.08, gain: 0.05, pan: pn, wave: .fm,
                   delay: 0.22, fmRatio: 2, fmIndex: 1)])
    }

    func groom(at p: Vec2) {
        enqueue([Voice(freq: 1, decay: 0.006, gain: 0.04, pan: pan(p.x), wave: .noise)])
    }

    /// Sleepy, slow downward hum.
    func snore(at p: Vec2) {
        enqueue([Voice(freq: 220, decay: 0.45, gain: 0.05, pan: pan(p.x), wave: .sine, sweep: -0.5, sweepTime: 0.8)])
    }

    func chime() {
        enqueue([0, 2, 4, 5].enumerated().map { i, d in
            Voice(freq: Synth.note(base: 79, degree: d), decay: 0.35, gain: 0.1, wave: .fm,
                  delay: Double(i) * 0.085, fmRatio: 3.5, fmIndex: 1.6)
        })
    }
}

/// Lives on the audio thread only.
private final class RenderState {
    let sampleRate: Double
    var voices: [Synth.Voice] = []
    var noise: UInt32 = 0x1234567

    init(sampleRate: Double) { self.sampleRate = sampleRate }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, volume: Double) {
        let dt = 1 / sampleRate
        let master = volume * 0.9
        for n in 0..<frames {
            var l = 0.0, r = 0.0
            for i in voices.indices {
                if voices[i].delay > 0 { voices[i].delay -= dt; continue }
                var v = voices[i]
                let env = min(1, v.t / 0.0015) * exp(-v.t / v.decay)
                let f = v.freq * pow(2, v.sweep * min(1, v.t / v.sweepTime))
                var s: Double
                switch v.wave {
                case .sine:
                    s = sin(2 * .pi * v.phase)
                case .square:
                    s = v.phase.truncatingRemainder(dividingBy: 1) < 0.5 ? 0.8 : -0.8
                case .triangle:
                    let ph = v.phase.truncatingRemainder(dividingBy: 1)
                    s = 4 * abs(ph - 0.5) - 1
                case .noise:
                    noise ^= noise << 13; noise ^= noise >> 17; noise ^= noise << 5
                    s = Double(noise) / Double(UInt32.max) * 2 - 1
                case .fm:
                    let m = sin(2 * .pi * v.modPhase) * v.fmIndex * exp(-v.t / (v.decay * 0.4))
                    s = sin(2 * .pi * v.phase + m)
                    v.modPhase += f * v.fmRatio * dt
                }
                if v.crush > 0 {
                    let q = Double(1 << v.crush)
                    s = (s * q).rounded() / q
                }
                s *= env * v.gain
                l += s * (1 - max(0, v.pan))
                r += s * (1 + min(0, v.pan))
                v.phase += f * dt
                if v.phase > 1e6 { v.phase -= 1e6 }
                v.t += dt
                voices[i] = v
            }
            left[n] = Float(tanh(l * master * 1.6))
            right[n] = Float(tanh(r * master * 1.6))
        }
        voices.removeAll { $0.delay <= 0 && $0.t > $0.decay * 8 }
    }
}
