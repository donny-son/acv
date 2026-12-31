import CoreMediaIO
import CoreMedia
import CoreVideo
import Foundation

let cameraName = "ACV iMac Camera"
let duration = CMTime(value: 1, timescale: 15)
var format: CMVideoFormatDescription?
guard CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCVPixelFormatType_32BGRA,
    width: 1280, height: 720, extensions: nil, formatDescriptionOut: &format) == noErr else { exit(1) }

final class Stream: NSObject, CMIOExtensionStreamSource {
    let formats = [CMIOExtensionStreamFormat(formatDescription: format!, maxFrameDuration: duration,
                                             minFrameDuration: duration, validFrameDurations: nil)]
    let sink: Bool
    weak var output: Stream?
    var stream: CMIOExtensionStream!
    private var timer: DispatchSourceTimer?
    private var consuming = false
    private var clients = 0
    init(sink: Bool) {
        self.sink = sink
        super.init()
        let id = sink ? "93CD6053-90FE-4A24-A21E-057FDA429281" : "93CD6053-90FE-4A24-A21E-057FDA429282"
        stream = CMIOExtensionStream(localizedName: sink ? "ACV Feed" : cameraName, streamID: UUID(uuidString:id)!,
                                     direction: sink ? .sink : .source, clockType: .hostTime, source: self)
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        var properties: Set<CMIOExtensionProperty> = [.streamActiveFormatIndex, .streamFrameDuration]
        if sink { properties.formUnion([.streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup]) }
        return properties
    }
    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let values = CMIOExtensionStreamProperties(dictionary: [:])
        values.activeFormatIndex = 0
        values.frameDuration = duration
        if sink { values.sinkBufferQueueSize = 3; values.sinkBuffersRequiredForStartup = 1 }
        return values
    }
    func setStreamProperties(_ properties: CMIOExtensionStreamProperties) throws {}
    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        !sink || (ACVIsProducer(client.pid) && stream.streamingClients.isEmpty)
    }
    func startStream() throws {
        clients += 1
        guard sink, timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in self?.pull() }
        self.timer = timer
        timer.resume()
    }
    func stopStream() throws {
        clients = max(0, clients - 1)
        if clients == 0 { timer?.cancel(); timer = nil }
    }
    private func pull() {
        guard !consuming, let client = stream.streamingClients.first else { return }
        consuming = true
        stream.consumeSampleBuffer(from: client) { [weak self] sample, sequence, _, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.consuming = false
                guard let sample, self.timer != nil else { return }
                let now = DispatchTime.now().uptimeNanoseconds
                self.stream.notifyScheduledOutputChanged(CMIOExtensionScheduledOutput(sequenceNumber: sequence,
                                                                                      hostTimeInNanoseconds: now))
                guard let output = self.output, output.clients > 0, let image = sample.imageBuffer,
                      CVPixelBufferGetWidth(image) == 1280, CVPixelBufferGetHeight(image) == 720,
                      CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA else { return }
                output.stream.send(sample, discontinuity: [], hostTimeInNanoseconds: now)
            }
        }
    }
}

final class Camera: NSObject, CMIOExtensionDeviceSource {
    let source = Stream(sink: false)
    let sink = Stream(sink: true)
    lazy var device = CMIOExtensionDevice(localizedName: cameraName,
        deviceID: UUID(uuidString:"93CD6053-90FE-4A24-A21E-057FDA429280")!, legacyDeviceID: nil, source: self)

    var availableProperties: Set<CMIOExtensionProperty> { [.deviceModel, .deviceTransportType] }
    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let values = CMIOExtensionDeviceProperties(dictionary: [:])
        values.model = cameraName
        values.transportType = 0x76697274 // 'virt'
        return values
    }
    func setDeviceProperties(_ properties: CMIOExtensionDeviceProperties) throws {}
}

final class Provider: NSObject, CMIOExtensionProviderSource {
    let camera = Camera()
    lazy var provider = CMIOExtensionProvider(source: self, clientQueue: .main)
    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) {}
    var availableProperties: Set<CMIOExtensionProperty> { [.providerManufacturer] }
    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let values = CMIOExtensionProviderProperties(dictionary: [:])
        values.manufacturer = "ACV"
        return values
    }
    func setProviderProperties(_ properties: CMIOExtensionProviderProperties) throws {}
}

let owner = Provider()
owner.camera.sink.output = owner.camera.source
try owner.camera.device.addStream(owner.camera.source.stream)
try owner.camera.device.addStream(owner.camera.sink.stream)
try owner.provider.addDevice(owner.camera.device)
CMIOExtensionProvider.startService(provider: owner.provider)
dispatchMain()
