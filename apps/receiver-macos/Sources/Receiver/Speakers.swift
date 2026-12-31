import AVFoundation

// PCM records contain two planar Float32 channels at 48 kHz. Never block
// video on device startup or let playback drift behind a stalled output.
final class Speakers {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    private let queue = DispatchQueue(label: "org.monitoros.playback", qos: .userInitiated)
    private let space = DispatchSemaphore(value: 10)
    private var connected = false

    static func decode(_ data: Data, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !data.isEmpty, data.count <= 32768, data.count % 8 == 0,
              format.channelCount == 2, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(data.count/8)),
              let samples = pcm.floatChannelData else { return nil }
        pcm.frameLength = pcm.frameCapacity
        data.withUnsafeBytes { raw in
            for c in 0..<2 {
                for i in 0..<Int(pcm.frameLength) {
                    let value = raw.loadUnaligned(fromByteOffset: c*data.count/2 + i*4, as: Float.self)
                    samples[c][i] = value.isFinite ? min(1, max(-1, value)) : 0
                }
            }
        }
        return pcm
    }

    func play(_ data: Data) {
        guard space.wait(timeout: .now()) == .success else { return }
        queue.async { [self] in
            guard let pcm = Self.decode(data, format: format) else { space.signal(); return }
            if !connected {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                connected = true
            }
            if !engine.isRunning {
                do { try engine.start() } catch { space.signal(); return }
            }
            player.scheduleBuffer(pcm, completionCallbackType: .dataPlayedBack) { [space] _ in space.signal() }
            if !player.isPlaying { player.play() }
        }
    }

    func stop() {
        queue.async { [self] in
            if connected { player.stop(); engine.stop() }
        }
    }
}
