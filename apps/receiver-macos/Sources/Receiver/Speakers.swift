import AVFoundation
import AudioToolbox
import CoreAudio

// PCM records contain two planar Float32 channels at 48 kHz. Never block
// video on device startup or let playback drift behind a stalled output.
final class Speakers {
    private var engine = AVAudioEngine()
    private var builtIn = false

    // Bind just this playback engine, never change the iMac's system default.
    private static func selectSpeakers(_ engine: AVAudioEngine) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size > 0, size % 4 == 0, let unit = engine.outputNode.audioUnit else { return false }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size/4))
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return false }
        for var id in ids {
            address.mScope = kAudioObjectPropertyScopeGlobal
            address.mSelector = kAudioDevicePropertyTransportType
            var transport: UInt32 = 0
            size = 4
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport) == noErr,
                  transport == kAudioDeviceTransportTypeBuiltIn else { continue }
            address.mSelector = kAudioDevicePropertyStreams
            address.mScope = kAudioObjectPropertyScopeOutput
            guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size >= 4 else { continue }
            guard size % 4 == 0 else { continue }
            var streams = [AudioObjectID](repeating: 0, count: Int(size/4))
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &streams) == noErr else { continue }
            address.mScope = kAudioObjectPropertyScopeGlobal
            address.mSelector = kAudioStreamPropertyTerminalType
            guard streams.contains(where: { stream in
                var terminal: UInt32 = 0
                var length: UInt32 = 4
                return AudioObjectGetPropertyData(stream, &address, 0, nil, &length, &terminal) == noErr &&
                    terminal == kAudioStreamTerminalTypeSpeaker
            }) else { continue }
            return AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                        kAudioUnitScope_Global, 0, &id, 4) == noErr
        }
        return false
    }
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
            let prefer = UserDefaults.standard.bool(forKey: "preferBuiltInSpeakers")
            if connected && prefer != builtIn {
                player.stop()
                engine.stop()
                engine.detach(player)
                engine = AVAudioEngine()
                connected = false
            }
            if !connected {
                builtIn = prefer
                if prefer && !Self.selectSpeakers(engine) { print("ACV: built-in speaker unavailable, using default output") }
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
