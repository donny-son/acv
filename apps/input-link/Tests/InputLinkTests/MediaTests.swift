import XCTest
@testable import InputLink

final class MediaTests: XCTestCase {
    func testInterleavedRecords() throws {
        let host = Pairing(), client = Pairing()
        let tx = try client.connect(host.hello, sender: false)
        let rx = try host.connect(client.hello, sender: true)
        var fds: [Int32] = [-1,-1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds), 0)
        defer { close(fds[0]); close(fds[1]) }
        let reader = try XCTUnwrap(ReturnPath(fds[0]))
        let writer = try XCTUnwrap(ReturnPath(fds[1]))
        let image = Data(repeating: 33, count: Channel.maximumMediaBytes)
        let mic = Data(repeating: 2, count: 2048)
        let done = expectation(description: "all records")
        var index = 0
        reader.listen { data in
            do {
                let record = try XCTUnwrap(data)
                switch index {
                case 0: XCTAssertEqual(try rx.openMedia(record).1, image)
                case 1: XCTAssertEqual(try rx.open(record).kind, .keyDown)
                case 2: XCTAssertEqual(try rx.openMedia(record).1, mic)
                case 3: XCTAssertEqual(try rx.open(record).kind, .keyUp)
                case 4: XCTAssertTrue(try rx.openMedia(record).1.isEmpty); done.fulfill()
                default: XCTFail()
                }
                index += 1
            } catch { XCTFail("\(error)") }
        }
        try writer.sendMedia(.camera, data: image, channel: tx)
        try writer.sendRecord(tx.seal(Packet(.keyDown, code:4)))
        try writer.sendMedia(.microphone, data: mic, channel: tx)
        try writer.sendRecord(tx.seal(Packet(.keyUp, code:4)))
        try writer.sendRecord(tx.sealMedia(.camera, data: Data()))
        withExtendedLifetime((reader,writer)) { wait(for:[done], timeout:3) }
    }

    func testMediaBoundsAndSession() throws {
        let host = Pairing(), client = Pairing()
        let tx = try client.connect(host.hello, sender: false)
        let rx = try host.connect(client.hello, sender: true)
        XCTAssertThrowsError(try tx.sealMedia(.keyDown, data: Data()))
        XCTAssertThrowsError(try tx.sealMedia(.camera, data: Data(count: Channel.maximumMediaBytes+1)))
        let record = try tx.sealMedia(.microphone, data: Data(count: 32))
        XCTAssertThrowsError(try rx.openMedia(record.dropLast()))
        XCTAssertThrowsError(try rx.openMedia(record.dropLast() + [record.last! ^ 1]))
        XCTAssertEqual(try rx.openMedia(record).0, .microphone)
        XCTAssertThrowsError(try rx.openMedia(record))
    }
}
