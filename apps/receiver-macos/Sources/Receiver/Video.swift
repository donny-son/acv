import Foundation
import QuartzCore

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

struct Region: Equatable {
    let x, y, width, height: Int
    var bytes: Int { width * height * 2 }
    static let screen = Region(x: 0, y: 0, width: 5120, height: 2880)
}

// MOS5K002: network-order header, optional rectangle table, then tightly
// packed Y0 Cb Y1 Cr rows in descriptor order. TCP may split any field.
struct VideoStream {
    let fd: Int32
    private var initialized = false
    private(set) var rgb = false
    private(set) var videoBytes = 0
    private(set) var headerTime = 0.0
    var onAudio: ((Data) -> Void)?
    var onReply: ((Data) -> Void)?
    init(fd: Int32) { self.fd = fd }

    private func read(_ destination: UnsafeMutableRawPointer, _ count: Int) throws {
        var offset = 0
        while offset < count {
            let n = recv(fd, destination + offset, count - offset, 0)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { throw Failure(String(localized: "Source disconnected")) }
            offset += n
        }
    }

    private func words(_ count: Int) throws -> [Int] {
        var values = [UInt32](repeating: 0, count: count)
        try values.withUnsafeMutableBytes { try read($0.baseAddress!, $0.count) }
        return values.map { Int(UInt32(bigEndian: $0)) }
    }

    mutating func next(into buffer: UnsafeMutableRawBufferPointer) throws -> [Region] {
        var h = try words(16)
        while true {
            if h[0] == 0x4d4f5350 && h[1] == 0x434d3031 {
                let n = h[2]
                guard n > 0, n <= 32768, n % 8 == 0 else { throw Failure(String(localized: "Invalid audio record")) }
                var data = Data(count: n)
                try data.withUnsafeMutableBytes { try read($0.baseAddress!, n) }
                onAudio?(data)
                h = try words(16)
                continue
            }
            guard let onReply, h[0] == 0x4d4f5349, h[1] == 0x4e503031 else { break }
            let payload = Array(h.dropFirst(2)) + (try words(2))
            let record = payload.map { UInt32($0).bigEndian }.withUnsafeBytes { Data($0) }
            onReply(record)
            h = try words(16)
        }
        headerTime = CACurrentMediaTime()
        let size = h[13], count = h[15]
        let nextRGB = h[9] == 0x42475241
        let factor = nextRGB ? 2 : 1
        guard h[0...2] == [0x4d4f5335, 0x4b303032, 64],
              h[7...12] == [5120, 2880, nextRGB ? 0x42475241 : 0x79757666, 1, 10240 * factor, 0],
              h[14] == 0, size > 0, size <= Region.screen.bytes * factor,
              size <= buffer.count, count <= 64 else {
            throw Failure(String(localized: "Invalid 5K video header"))
        }
        var regions = [Region]()
        if count == 0 {
            regions = [.screen]
        } else {
            guard initialized, nextRGB == rgb else { throw Failure(String(localized: "Missing initial full frame")) }
            let table = try words(count * 4)
            for i in stride(from: 0, to: table.count, by: 4) {
                let r = Region(x: table[i], y: table[i+1], width: table[i+2], height: table[i+3])
                guard r.x.isMultiple(of: 2), r.width.isMultiple(of: 2),
                      r.width > 0, r.height > 0,
                      r.x + r.width <= 5120, r.y + r.height <= 2880 else {
                    throw Failure(String(localized: "Invalid 5K region"))
                }
                regions.append(r)
            }
        }
        guard regions.reduce(0, { $0 + $1.bytes }) * factor == size else {
            throw Failure(String(localized: "Incorrect video payload length"))
        }
        try read(buffer.baseAddress!, size)
        rgb = nextRGB
        videoBytes = 64 + count * 16 + size
        initialized = true
        return regions
    }
}
