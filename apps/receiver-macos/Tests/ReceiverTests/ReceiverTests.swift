import XCTest
import MetalKit
import CoreVideo
@testable import Receiver

final class ReceiverTests: XCTestCase {
    private func words(_ values: [UInt32]) -> Data {
        values.map { $0.bigEndian }.withUnsafeBytes { Data($0) }
    }

    private func header(_ size: Int, _ count: UInt32) -> Data {
        Data("MOS5K002".utf8) + words([64, 0, 1, 0, 0, 5120, 2880,
            kCVPixelFormatType_422YpCbCr8FullRange, 1, 10240, 0, UInt32(size), 0, count])
    }

    private func withStream(_ data: Data, body: (inout VideoStream) throws -> Void) throws {
        var fds: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else { throw Failure("socketpair") }
        defer { close(fds[0]) }
        let writer = fds[1]
        var yes: Int32 = 1
        setsockopt(writer, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
        DispatchQueue.global().async {
            defer { close(writer) }
            data.withUnsafeBytes { raw in
                var i = 0
                while i < raw.count {
                    let n = send(writer, raw.baseAddress! + i, min(i == 0 ? 7 : 65536, raw.count-i), 0)
                    guard n > 0 else { break }
                    i += n
                }
            }
        }
        var stream = VideoStream(fd: fds[0])
        try body(&stream)
    }

    func testRejectBadHeadersAndDeltaBeforeFullFrame() throws {
        var wrong = header(4, 1)
        wrong[0] = 0
        for data in [wrong, header(4, 1), header(4, 0), header(4, 65),
                     header(Region.screen.bytes + 4, 0), Data([1, 2])] {
            try withStream(data) { stream in
                var buffer = [UInt8](repeating: 0, count: 8)
                try buffer.withUnsafeMutableBytes { raw in
                    XCTAssertThrowsError(try stream.next(into: raw))
                }
            }
        }
    }

    func testFullFrameThenDisjointDeltasOnGPU() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal unavailable") }
        let renderer = try Renderer(device: device)
        var data = header(Region.screen.bytes, 0)
        data.append(Data(repeating: 128, count: Region.screen.bytes))
        let reply = Data(0..<64)
        data.append(Data("MOSINP01".utf8) + reply)
        data.append(header(12, 2))
        data.append(words([0, 0, 2, 2, 5118, 2879, 2, 1]))
        data.append(contentsOf: [0,128,255,128, 255,128,0,128, 54,99,54,255])
        data.append(header(4, 1))
        data.append(words([5119, 0, 2, 1]))
        try withStream(data) { stream in
            var replies = [Data]()
            stream.onReply = { replies.append($0) }
            try renderer.upload(&stream)
            try renderer.upload(&stream)
            XCTAssertEqual(replies, [reply])
            XCTAssertThrowsError(try renderer.upload(&stream))
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: 5120, height: 2880, mipmapped: false)
        desc.usage = .renderTarget
        desc.storageMode = .private
        let target = try XCTUnwrap(device.makeTexture(descriptor: desc))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].storeAction = .store
        let draw = try XCTUnwrap(renderer.render(pass))
        draw.waitUntilCompleted()
        XCTAssertEqual(draw.status, .completed)
        let output = try XCTUnwrap(device.makeBuffer(length: 5120*2880*4, options: .storageModeShared))
        let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        let copy = try XCTUnwrap(command.makeBlitCommandEncoder())
        copy.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(),
                  sourceSize: .init(width: 5120, height: 2880, depth: 1), to: output,
                  destinationOffset: 0, destinationBytesPerRow: 5120*4, destinationBytesPerImage: 0)
        copy.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        let bytes = output.contents().assumingMemoryBound(to: UInt8.self)
        XCTAssertLessThan(bytes[0], 3)
        XCTAssertGreaterThan(bytes[4], 252)
        XCTAssertGreaterThan(bytes[5120*4], 252)
        XCTAssertEqual(Int(bytes[8]), 128, accuracy: 2)
        XCTAssertGreaterThan(bytes[output.length-2], 252)
        XCTAssertLessThan(bytes[output.length-4], 3)
    }
}
