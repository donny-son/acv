import AVFoundation
import CoreImage
import InputLink

// A separate session per device keeps authorization and stop controls independent.
final class PeripheralCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
                               AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "acv.capture", qos: .userInitiated)
    private let kind: Kind
    private let deliver: (Data?) -> Void
    private lazy var context = CIContext()
    private var lastFrame = 0.0
    private let pending = DispatchSemaphore(value: 2)

    init(kind: Kind, deliver: @escaping (Data?) -> Void) {
        self.kind = kind
        self.deliver = deliver
    }

    func start() {
        let media: AVMediaType = kind == .camera ? .video : .audio
        AVCaptureDevice.requestAccess(for: media) { [weak self] allowed in
            self?.queue.async { [weak self] in
                guard let self else { return }
                guard allowed, self.configure() else { self.publish(nil); return }
                self.session.startRunning()
                if !self.session.isRunning { self.publish(nil) }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            session.stopRunning()
        }
    }

    private var stopped = false
    private func configure() -> Bool {
        guard !stopped else { return false }
        let device = kind == .camera
            ? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
            : AVCaptureDevice.default(for: .audio)
        guard let device,
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return false }
        session.addInput(input)
        if kind == .camera {
            guard session.canSetSessionPreset(.hd1280x720) else { return false }
            session.sessionPreset = .hd1280x720
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else { return false }
            session.addOutput(output)
        } else {
            let output = AVCaptureAudioDataOutput()
            output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else { return false }
            session.addOutput(output)
        }
        return true
    }

    private func publish(_ data: Data?) {
        guard pending.wait(timeout: .now()) == .success else { return }
        DispatchQueue.main.async { [weak self, pending] in
            self?.deliver(data)
            pending.signal()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !stopped else { return }
        if kind == .camera {
            let now = ProcessInfo.processInfo.systemUptime
            guard now-lastFrame >= 0.05, let buffer = sample.imageBuffer else { return }
            lastFrame = now
            if let jpeg = context.jpegRepresentation(of: CIImage(cvPixelBuffer: buffer),
                colorSpace: CGColorSpaceCreateDeviceRGB(),
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.65]),
               jpeg.count <= Channel.maximumMediaBytes { publish(jpeg) }
        } else if let block = sample.dataBuffer, block.dataLength > 0, block.dataLength <= 16384 {
            var data = Data(count: block.dataLength)
            let status = data.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count, destination: raw.baseAddress!)
            }
            if status == noErr { publish(data) }
        }
    }
}
