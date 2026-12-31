#if MONITOROS_VIDEO_ONLY && canImport(CoreHID)
import CoreHID
import InputLink
import Foundation

@available(macOS 15, *)
private struct KeyboardDelegate: HIDVirtualDeviceDelegate {
    func hidVirtualDevice(_ device: HIDVirtualDevice, receivedSetReportRequestOfType type: HIDReportType,
                          id: HIDReportID?, data: Data) async throws { throw LinkError.invalid }
    func hidVirtualDevice(_ device: HIDVirtualDevice, receivedGetReportRequestOfType type: HIDReportType,
                          id: HIDReportID?, maxSize: Int) async throws -> Data { throw LinkError.invalid }
}

// Only for development builds where macOS permits a virtual HID device.
// Serialize reports so rapid key-down/up pairs cannot arrive out of order.
@available(macOS 15, *)
@MainActor final class VirtualKeyboard {
    private var state = KeyboardReport()
    private var last: Data?
    private let sink: AsyncStream<Data>.Continuation
    private var failed = false

    init?() {
        guard let device = HIDVirtualDevice(properties: .init(descriptor: KeyboardReport.descriptor,
            vendorID: 0xff00, productID: 0xac01, product: "ACV Keyboard", manufacturer: "ACV",
            uniqueID: "com.monitorOS.controller.keyboard")) else { return nil }
        let (stream, sink) = AsyncStream.makeStream(of: Data.self, bufferingPolicy: .bufferingNewest(64))
        self.sink = sink
        Task { [weak self] in
            await device.activate(delegate: KeyboardDelegate())
            do {
                for await report in stream {
                    try await device.dispatchInputReport(data: report, timestamp: .now)
                }
            } catch {
                self?.failed = true
                print("ACV: HID dispatch unavailable, reverting to CGEvent")
            }
        }
    }
    deinit { sink.finish() }

    func post(_ packet: Packet) -> Bool {
        guard !failed, let report = state.update(packet) else { return false }
        if last != report { sink.yield(report); last = report }
        return true
    }

    func reset() {
        state = KeyboardReport()
        if last != nil { sink.yield(Data(count: 8)); last = nil }
    }
}
#endif
