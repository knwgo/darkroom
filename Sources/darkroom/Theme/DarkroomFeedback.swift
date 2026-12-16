import AppKit
import AVFoundation
import Foundation

/// Subtle, physically-inspired mechanical sound and trackpad haptic feedback for darkroom interactions.
/// Synthesizes short PCM transients in memory with zero external audio asset dependencies,
/// and automatically pauses its audio engine after brief idle periods.
@MainActor
final class DarkroomFeedback {
    static let shared = DarkroomFeedback()

    enum Event {
        /// Film advance / switching RAW frame or film stock
        case filmAdvance
        /// 5000K light table physical toggle switch
        case lightSwitch
        /// Optical loupe open/close or magnification detent
        case loupeClick
        /// Pick / reject / rating / 90-degree rotate subtle detent
        case stampMark
        /// Photo paper gently entering the developing tray
        case trayDip
        /// Gentle tray rocking / stop-bath fluid swish
        case trayAgitate
        /// Final fixed print edition stamp impression
        case editionStamp
    }

    var soundEnabled: Bool = true {
        didSet {
            if !soundEnabled {
                stopEngineIfIdle(immediate: true)
            }
        }
    }

    var hapticsEnabled: Bool = true

    private let sampleRate: Double = 44_100
    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayerIndex: Int = 0
    private var buffers: [Event: AVAudioPCMBuffer] = [:]
    private var idlePauseWorkItem: DispatchWorkItem?
    private var lastTriggerTime: [Event: CFAbsoluteTime] = [:]

    private init() {}

    func play(_ event: Event) {
        let now = CFAbsoluteTimeGetCurrent()
        let minInterval: CFAbsoluteTime = (event == .filmAdvance || event == .loupeClick) ? 0.055 : 0.035
        if let last = lastTriggerTime[event], now - last < minInterval {
            return
        }
        lastTriggerTime[event] = now

        if hapticsEnabled {
            performHaptic(for: event)
        }
        if soundEnabled {
            playSound(for: event)
        }
    }

    // MARK: - Haptics

    private func performHaptic(for event: Event) {
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch event {
        case .filmAdvance, .loupeClick:
            pattern = .alignment
        case .lightSwitch, .editionStamp:
            pattern = .levelChange
        case .stampMark, .trayDip, .trayAgitate:
            pattern = .generic
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    // MARK: - Audio Playback

    private func playSound(for event: Event) {
        guard ensureEngineReady(), !players.isEmpty else { return }
        guard let buffer = buffer(for: event) else { return }

        let player = players[nextPlayerIndex % players.count]
        nextPlayerIndex += 1

        if player.isPlaying {
            player.stop()
        }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
        scheduleIdlePause()
    }

    private func ensureEngineReady() -> Bool {
        if let engine = engine {
            if !engine.isRunning {
                do {
                    try engine.start()
                } catch {
                    return false
                }
            }
            return true
        }

        let newEngine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return false
        }

        let playerPool = [AVAudioPlayerNode(), AVAudioPlayerNode()]
        for node in playerPool {
            newEngine.attach(node)
            newEngine.connect(node, to: newEngine.mainMixerNode, format: format)
        }
        newEngine.mainMixerNode.outputVolume = 0.85

        do {
            try newEngine.start()
            self.engine = newEngine
            self.players = playerPool
            return true
        } catch {
            return false
        }
    }

    private func scheduleIdlePause() {
        idlePauseWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.stopEngineIfIdle(immediate: false)
            }
        }
        idlePauseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: item)
    }

    private func stopEngineIfIdle(immediate: Bool) {
        idlePauseWorkItem?.cancel()
        idlePauseWorkItem = nil
        if immediate {
            players.forEach { $0.stop() }
        }
        if let engine = engine, engine.isRunning {
            engine.pause()
        }
    }

    // MARK: - Procedural Mechanical Sound Synthesis

    private func buffer(for event: Event) -> AVAudioPCMBuffer? {
        if let cached = buffers[event] { return cached }
        let synthesized = synthesizeBuffer(for: event)
        buffers[event] = synthesized
        return synthesized
    }

    private func synthesizeBuffer(for event: Event) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return nil
        }

        let duration: Double
        switch event {
        case .filmAdvance: duration = 0.032
        case .lightSwitch: duration = 0.044
        case .loupeClick: duration = 0.024
        case .stampMark: duration = 0.026
        case .trayDip: duration = 0.220
        case .trayAgitate: duration = 0.280
        case .editionStamp: duration = 0.082
        }

        let frameCount = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        guard let dst = buffer.floatChannelData?[0] else { return nil }

        var rng: UInt64 = {
            switch event {
            case .filmAdvance: return 0x44A1_91F3
            case .lightSwitch: return 0x882C_31B7
            case .loupeClick: return 0x1F5E_A209
            case .stampMark: return 0x7B3D_44C1
            case .trayDip: return 0x9C01_E855
            case .trayAgitate: return 0x3E7B_C211
            case .editionStamp: return 0x5A2F_77D3
            }
        }()

        @inline(__always)
        func nextNoise() -> Float {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            let u = Double((rng >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
            return Float(u * 2.0 - 1.0)
        }

        var lp1: Float = 0
        var lp2: Float = 0
        var phase1: Double = 0
        var phase2: Double = 0
        let invSR = 1.0 / sampleRate
        let twoPi = 2.0 * Double.pi

        for i in 0..<Int(frameCount) {
            let t = Double(i) * invSR
            let progress = t / duration
            var sample: Float = 0

            switch event {
            case .filmAdvance:
                // Warm damped mechanical ratchet detent (like a Leica film advance / dial click)
                let env = exp(-t * 165.0)
                let freq = 250.0 - 120.0 * min(1.0, t / 0.015)
                phase1 += twoPi * freq * invSR
                let body = Float(sin(phase1)) * Float(env) * 0.55

                let rawN = nextNoise()
                lp1 += 0.24 * (rawN - lp1)
                let friction = lp1 * Float(exp(-t * 240.0)) * 0.45
                sample = (body + friction) * 0.22

            case .lightSwitch:
                // Crisp two-stage physical lightbox toggle switch
                let preClick = Float(exp(-t * 620.0)) * Float(sin(twoPi * 960.0 * t)) * 0.28
                let t2 = max(0.0, t - 0.010)
                let active2: Float = t >= 0.010 ? 1.0 : 0.0
                let env2 = Float(exp(-t2 * 210.0)) * active2
                let body = (Float(sin(twoPi * 410.0 * t2)) * 0.65 + Float(sin(twoPi * 1680.0 * t2)) * 0.35) * env2
                let rawN = nextNoise()
                lp1 += 0.38 * (rawN - lp1)
                let snap = lp1 * Float(exp(-t2 * 390.0)) * active2 * 0.40
                sample = (preClick + body + snap) * 0.26

            case .loupeClick:
                // Precision aperture-ring ball-bearing detent
                let envHigh = Float(exp(-t * 360.0))
                let envLow = Float(exp(-t * 200.0))
                let metallic = (Float(sin(twoPi * 1380.0 * t)) * 0.55 + Float(sin(twoPi * 2850.0 * t)) * 0.25) * envHigh
                let housing = Float(sin(twoPi * 320.0 * t)) * envLow * 0.38
                sample = (metallic + housing) * 0.20

            case .stampMark:
                // Soft rubber/wood confirmation tap
                let env = Float(exp(-t * 210.0))
                let freq = 330.0 - 140.0 * min(1.0, t / 0.014)
                phase1 += twoPi * freq * invSR
                sample = Float(sin(phase1)) * env * 0.20

            case .trayDip:
                // Subtle low-passed fluid swish as print paper enters the developer bath
                let attack = min(1.0, t / 0.045)
                let decay = exp(-max(0.0, t - 0.035) * 13.5)
                let env = Float(attack * decay)
                let rawN = nextNoise()
                let alpha = Float(0.085 - 0.045 * progress)
                lp1 += alpha * (rawN - lp1)
                lp2 += (alpha * 0.85) * (lp1 - lp2)
                sample = lp2 * env * 0.28

            case .trayAgitate:
                // Very gentle rocking liquid wash during stop/fix bath
                let wave = sin(progress * Double.pi)
                let swell = 0.65 + 0.35 * sin(progress * Double.pi * 2.0)
                let env = Float(wave * wave * swell)
                let rawN = nextNoise()
                let alpha = Float(0.060 + 0.025 * sin(progress * Double.pi))
                lp1 += alpha * (rawN - lp1)
                lp2 += (alpha * 0.80) * (lp1 - lp2)
                sample = lp2 * env * 0.22

            case .editionStamp:
                // Grounded darkroom rubber stamp thud on fiber paper
                let envLow = Float(exp(-t * 58.0))
                let freq = 162.0 - 82.0 * min(1.0, t / 0.032)
                phase1 += twoPi * freq * invSR
                phase2 += twoPi * (freq * 2.02) * invSR
                let thud = (Float(sin(phase1)) * 0.78 + Float(sin(phase2)) * 0.22) * envLow
                let rawN = nextNoise()
                lp1 += 0.16 * (rawN - lp1)
                let paperTouch = lp1 * Float(exp(-t * 240.0)) * 0.32
                sample = (thud + paperTouch) * 0.30
            }

            // Smooth 2ms tail fade-out to guarantee zero boundary clicks
            let tailFade: Float = progress > 0.90 ? Float((1.0 - progress) / 0.10) : 1.0
            dst[i] = max(-0.95, min(0.95, sample * tailFade))
        }

        return buffer
    }
}
