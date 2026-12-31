import Foundation

/// USB HID keyboard page, 8 modifiers plus six simultaneously held keys.
public struct KeyboardReport {
    public init() {}
    public static let descriptor = Data([
        0x05,1, 0x09,6, 0xa1,1, 0x05,7, 0x19,0xe0, 0x29,0xe7, 0x15,0, 0x25,1,
        0x75,1, 0x95,8, 0x81,2, 0x95,1, 0x75,8, 0x81,1,
        0x95,6, 0x75,8, 0x15,0, 0x26,0xff,0, 0x19,0, 0x2a,0xff,0, 0x81,0, 0xc0
    ])
    // Indexed by macOS virtual key code. Zero means no keyboard-page equivalent.
    private static let usages: [UInt8] = [
        4,22,7,9,11,10,29,27,6,25,100,5,20,26,8,21,
        28,23,30,31,32,33,35,34,46,38,36,45,37,39,48,18,
        24,47,12,19,40,15,13,52,14,51,49,54,56,17,16,55,
        43,44,53,42,0,41,231,227,225,57,226,224,229,230,228,0,
        108,99,0,85,0,87,0,83,0,0,0,84,88,0,86,109,
        110,103,98,89,90,91,92,93,94,95,111,96,97,137,135,133,
        62,63,64,60,65,66,145,68,144,104,107,105,0,67,101,69,
        0,106,73,74,75,76,61,77,59,78,58,80,79,81,82,0
    ]
    private var held = Set<UInt8>()
    public mutating func update(_ packet: Packet) -> Data? {
        guard Int(packet.code) < Self.usages.count else { return nil }
        let usage = Self.usages[Int(packet.code)]
        guard usage != 0 else { return nil }
        if packet.kind == .keyDown || (packet.kind == .modifier && packet.clicks != 0) {
            held.insert(usage)
        } else if packet.kind == .keyUp || packet.kind == .modifier {
            held.remove(usage)
        } else { return nil }
        var bytes = [UInt8](repeating: 0, count: 8)
        for id in held where id >= 224 { bytes[0] |= 1 << (id - 224) }
        let keys = held.filter { $0 < 224 }.sorted()
        if keys.count > 6 { return Data([bytes[0], 0, 1, 1, 1, 1, 1, 1]) }
        for (index, key) in keys.enumerated() { bytes[index+2] = key }
        return Data(bytes)
    }
}
