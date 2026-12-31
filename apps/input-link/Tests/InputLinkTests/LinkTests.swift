import XCTest
import InputLink

final class LinkTests: XCTestCase {
    func testPairedSession() throws {
        let mac = Pairing(), imac = Pairing()
        let host = try mac.connect(imac.hello, sender: true)
        let client = try imac.connect(mac.hello, sender: false)
        XCTAssertEqual(host.code, client.code)
        XCTAssertThrowsError(try mac.connect(mac.hello, sender: true))
        XCTAssertEqual(try client.open(host.seal(Packet(.ready))).kind, .ready)
        for kind: Kind in [.heartbeat, .modifier, .keyDown, .keyUp, .move, .down, .drag, .up, .scroll, .pause] {
            let p = Packet(kind, code: 2, clicks: 1, flags: 0x100000, x: 0.6, y: 0.4, dx: 7.5, dy: -25)
            let data = try client.seal(p)
            XCTAssertEqual(data.count, 64)
            XCTAssertEqual(try host.open(data), p)
            XCTAssertThrowsError(try host.open(data))
        }
    }

    func testSessionSeparationAndBounds() throws {
        let mac = Pairing(), imac = Pairing()
        let host = try mac.connect(imac.hello, sender: true)
        let client = try imac.connect(mac.hello, sender: false)
        let other = try Pairing().connect(imac.hello, sender: true)
        let valid = try client.seal(Packet(.move))
        XCTAssertThrowsError(try other.open(valid))
        XCTAssertThrowsError(try client.open(valid))
        XCTAssertEqual(try host.open(valid).kind, .move)
        XCTAssertThrowsError(try host.open(client.seal(Packet(.move, x: .nan))))
    }

    func testPosition() {
        let size = CGSize(width: 2560, height: 1440)
        XCTAssertEqual(Packet.position(.zero, in: size), CGPoint(x: 0,y: 1))
        XCTAssertEqual(Packet.position(CGPoint(x: 2560,y: 1440), in: size), CGPoint(x: 1,y: 0))
        XCTAssertNil(Packet.position(.zero, in: CGSize(width: 800, height: 800)))
        XCTAssertNil(Packet.position(.zero, in: .zero))
        XCTAssertEqual(Packet.position(CGPoint(x: 400,y: 400), in: CGSize(width: 800,height: 800)),
                       CGPoint(x: 0.5,y: 0.5))
    }

    func testReturnPath() throws {
        var fds: [Int32] = [-1,-1]
        XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds), 0)
        defer { close(fds[0]); close(fds[1]) }
        let host = try XCTUnwrap(ReturnPath(fds[0]))
        let client = try XCTUnwrap(ReturnPath(fds[1]))
        let received = expectation(description: "Received both records")
        received.expectedFulfillmentCount = 2
        let data = Pairing().hello
        host.listen { record in
            XCTAssertEqual(data, record)
            received.fulfill()
        }
        try client.sendRecord(data)
        try client.sendRecord(data)
        withExtendedLifetime(host) { wait(for: [received], timeout: 2) }
    }
}
