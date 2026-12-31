#if MONITOROS_VIDEO_ONLY
import AVFoundation
import MonitorOSCapture
import ScreenCaptureKit

// ScreenCaptureKit delivers 48 kHz Float32. Keep audio off the video callback queue.
final class SpeakerCapture: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "org.monitoros.speakers", qos: .userInitiated)
    private let transport: MonitorOSAsyncFrameTransport

    init(transport: MonitorOSAsyncFrameTransport) { self.transport = transport }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .audio, sample.isValid, let desc = sample.formatDescription,
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
              format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate == 48000,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
              format.mChannelsPerFrame == 2, (1...4096).contains(sample.numSamples) else { return }
        let n = sample.numSamples
        try? sample.withAudioBufferList { buffers, _ in
            var planar = Data(count: n * 8)
            let valid = planar.withUnsafeMutableBytes { bytes -> Bool in
                let out = bytes.bindMemory(to: Float.self)
                if buffers.count == 2 {
                    for c in 0..<2 {
                        guard let base = buffers[c].mData, buffers[c].mDataByteSize >= n*4 else { return false }
                        (bytes.baseAddress! + c*n*4).copyMemory(from: base, byteCount: n*4)
                    }
                } else if buffers.count == 1, let data = buffers[0].mData, buffers[0].mDataByteSize >= n*8 {
                    let samples = data.assumingMemoryBound(to: Float.self)
                    for i in 0..<n { out[i] = samples[i*2]; out[n+i] = samples[i*2+1] }
                } else { return false }
                return true
            }
            if valid { transport.sendAudio(planar) }
        }
    }
}
#endif
