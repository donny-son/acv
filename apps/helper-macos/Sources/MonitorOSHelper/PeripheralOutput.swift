#if MONITOROS_VIDEO_ONLY
import CoreAudio
import CoreMediaIO
import CoreImage
import InputLink
import Foundation

final class PeripheralOutput {
    private let queue = DispatchQueue(label: "acv.camera.decode", qos: .userInitiated)
    private let audio = DispatchQueue(label: "acv.microphone", qos: .userInteractive)
    private let videoSlots = DispatchSemaphore(value: 2)
    private let audioSlots = DispatchSemaphore(value: 10)
    private let mic = microphoneID()
    private let camera = CameraSink.find()
    private lazy var context = CIContext()

    var capabilities: UInt8 { (camera == nil ? 0 : 2) | (mic == nil ? 0 : 4) }

    private static func microphoneID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var uid = "com.monitorOS.microphone.input" as CFString
        var id: AudioDeviceID = 0
        var size: UInt32 = 4
        let result = withUnsafePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return result == noErr && id != 0 ? id : nil
    }

    static func testCameraFrame() -> Bool {
        let context = CIContext()
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 720))
        guard let jpeg = context.jpegRepresentation(of: image, colorSpace: CGColorSpaceCreateDeviceRGB()),
              let sample = CameraSink.decode(jpeg, context: context),
              let pixel = sample.imageBuffer, CVPixelBufferGetWidth(pixel) == 1280,
              CVPixelBufferGetHeight(pixel) == 720,
              CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
              CameraSink.decode(Data(), context: context) == nil else { return false }
        guard CVPixelBufferLockBaseAddress(pixel, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixel)?.assumingMemoryBound(to: UInt8.self) else { return false }
        return bytes[0] < 10 && bytes[1] < 10 && bytes[2] > 245
    }

    // Exercise the installed HAL plug-in with silence, without opening a recording device.
    static func probeMicrophone() -> Bool {
        let output = PeripheralOutput()
        guard output.mic != nil else { print("ACV microphone not installed"); return false }
        let silence = Data(count: 960)
        let start = ProcessInfo.processInfo.systemUptime
        for _ in 0..<50 {
            guard output.write(silence) == noErr else { return false }
        }
        let ms = (ProcessInfo.processInfo.systemUptime - start) * 20
        print("ACV microphone: 50 silent writes, mean \(ms) ms")
        return output.write(Data()) == noErr
    }

    @discardableResult private func write(_ data: Data) -> OSStatus {
        guard let mic else { return kAudioHardwareBadDeviceError }
        var address = AudioObjectPropertyAddress(mSelector: 0x61637670, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var samples = data as CFData
        let status = withUnsafePointer(to: &samples) {
            AudioObjectSetPropertyData(mic, &address, 0, nil, UInt32(MemoryLayout<CFData>.size), $0)
        }
        if status != noErr { print("ACV microphone write failed: \(status)") }
        return status
    }

    func receive(_ kind: Kind, _ data: Data) {
        if kind == .microphone, mic != nil, data.count <= 16384, data.count % 2 == 0 {
            guard data.isEmpty || audioSlots.wait(timeout: .now()) == .success else { return }
            audio.async { [self] in
                write(data)
                if !data.isEmpty { audioSlots.signal() }
            }
        } else if kind == .camera, let camera {
            guard data.isEmpty || videoSlots.wait(timeout: .now()) == .success else { return }
            queue.async { [self] in
                if data.isEmpty { camera.stop(); return }
                defer { videoSlots.signal() }
                autoreleasepool { camera.send(data, context: context) }
            }
        }
    }

    func stop() {
        receive(.camera, Data())
        receive(.microphone, Data())
    }
}

private final class CameraSink {
    private let device, stream: UInt32
    private var buffers: CMSimpleQueue?
    private init(_ device: UInt32, _ stream: UInt32) { self.device = device; self.stream = stream }

    private static func ids(_ object: UInt32, _ selector: UInt32) -> [UInt32] {
        var address = CMIOObjectPropertyAddress(mSelector: selector, mScope: UInt32(kCMIOObjectPropertyScopeGlobal), mElement: 0)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
              size > 0, size % 4 == 0 else { return [] }
        var result = [UInt32](repeating: 0, count: Int(size/4))
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, &result) == noErr else { return [] }
        return Array(result.prefix(Int(used/4)))
    }

    static func find() -> CameraSink? {
        for device in ids(UInt32(kCMIOObjectSystemObject), UInt32(kCMIOHardwarePropertyDevices)) {
            var address = CMIOObjectPropertyAddress(mSelector: UInt32(kCMIODevicePropertyDeviceUID),
                                                    mScope: UInt32(kCMIOObjectPropertyScopeGlobal), mElement: 0)
            var uid: Unmanaged<CFString>?
            var used: UInt32 = 0
            guard CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<CFString>.size), &used, &uid) == noErr,
                  let name = uid?.takeRetainedValue() as String?, name == "93CD6053-90FE-4A24-A21E-057FDA429280" else { continue }
            for stream in ids(device, UInt32(kCMIODevicePropertyStreams)) {
                if ids(stream, UInt32(kCMIOStreamPropertyDirection)).first == 0 { return CameraSink(device, stream) }
            }
        }
        return nil
    }

    func stop() {
        if buffers != nil { CMIODeviceStopStream(device, stream); buffers = nil }
    }

    func send(_ jpeg: Data, context: CIContext) {
        if buffers == nil {
            var unmanaged: Unmanaged<CMSimpleQueue>?
            guard CMIOStreamCopyBufferQueue(stream, nil, nil, &unmanaged) == noErr,
                  let queue = unmanaged?.takeRetainedValue(),
                  CMIODeviceStartStream(device, stream) == noErr else { return }
            buffers = queue
        }
        guard let buffers, CMSimpleQueueGetCount(buffers) < CMSimpleQueueGetCapacity(buffers),
              let sample = Self.decode(jpeg, context: context) else { return }
        let owned = Unmanaged.passRetained(sample)
        if CMSimpleQueueEnqueue(buffers, element: owned.toOpaque()) != noErr { owned.release() }
    }

    static func decode(_ jpeg: Data, context: CIContext) -> CMSampleBuffer? {
        guard jpeg.starts(with: [0xff,0xd8]), let image = CIImage(data: jpeg),
              image.extent.size == CGSize(width: 1280, height: 720) else { return nil }
        var pixel: CVPixelBuffer?
        let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil,1280,720,kCVPixelFormatType_32BGRA,attrs,&pixel) == noErr,
              let pixel else { return nil }
        context.render(image, to: pixel)
        var format: CMVideoFormatDescription?
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1,timescale: 15),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator:nil,imageBuffer:pixel,
            formatDescriptionOut:&format) == noErr, let format,
            CMSampleBufferCreateReadyWithImageBuffer(allocator:nil,imageBuffer:pixel,formatDescription:format,
                sampleTiming:&timing,sampleBufferOut:&sample) == noErr, let sample else { return nil }
        return sample
    }
}
#endif
