import Foundation
import CryptoKit

public enum LinkError: Error { case invalid }

public enum Kind: UInt8 {
    case ready = 1, pause, heartbeat, keyDown, keyUp, modifier, move, down, up, drag, scroll
}

// Each record fits the existing 64-byte frame header. Only public keys travel
// in cleartext. Fresh agreement per video session, separate keys per direction.
public struct Pairing {
    private let key: Curve25519.KeyAgreement.PrivateKey
    private let challenge = SymmetricKey(size: .bits192).withUnsafeBytes { Data($0) }
    private let pin: Data?
    var identity: Data { key.rawRepresentation }
    public init() {
        key = Curve25519.KeyAgreement.PrivateKey()
        pin = nil
    }
    init(identity: Data, pin: Data) throws {
        key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: identity)
        self.pin = pin
    }

    public var hasPin: Bool { pin != nil }
    public func recognizes(_ channel: Channel) -> Bool { pin == channel.peer }
    public var hello: Data {
        Data("MOSKEY01".utf8) + key.publicKey.rawRepresentation + challenge
    }

    public func connect(_ hello: Data, sender: Bool) throws -> Channel {
        guard hello.count == 64, hello.starts(with: "MOSKEY01".utf8) else { throw LinkError.invalid }
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: hello.dropFirst(8).prefix(32))
        guard peer.rawRepresentation != key.publicKey.rawRepresentation else { throw LinkError.invalid }
        let secret = try key.sharedSecretFromKeyAgreement(with: peer)
        let transcript = sender ? self.hello + hello : hello + self.hello
        func derive(_ label: String) -> SymmetricKey {
            secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript,
                sharedInfo: Data(("monitorOS/input/1/" + label).utf8), outputByteCount: 32)
        }
        let code = derive("compare").withUnsafeBytes { raw in
            stride(from: 0, to: 6, by: 2).map { String(format: "%02X%02X", raw[$0], raw[$0+1]) }
                .joined(separator: " ")
        }
        return Channel(code: code, peer: peer.rawRepresentation, tx: derive(sender ? "reply" : "events"),
                       rx: derive(sender ? "events" : "reply"))
    }
}

public struct Packet: Equatable {
    public let kind: Kind
    public let code, clicks: UInt8
    public let flags: UInt64
    public let x, y, dx, dy: Float

    public init(_ kind: Kind, code: UInt8 = 0, clicks: UInt8 = 0, flags: UInt64 = 0,
                x: Float = 0, y: Float = 0, dx: Float = 0, dy: Float = 0) {
        self.kind = kind
        self.code = code
        self.clicks = clicks
        self.flags = flags
        self.x = x
        self.y = y
        self.dx = dx
        self.dy = dy
    }

    public static func position(_ point: CGPoint, in size: CGSize) -> CGPoint? {
        let scale = min(size.width/16, size.height/9)
        guard scale > 0 else { return nil }
        let x = (point.x - size.width/2)/(16*scale) + 0.5
        let y = 0.5 - (point.y - size.height/2)/(9*scale)
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }
}

public final class Channel {
    public let code: String
    public let peer: Data
    private let tx, rx: SymmetricKey
    private var sent: UInt64 = 0, received: UInt64 = 0
    fileprivate init(code: String, peer: Data, tx: SymmetricKey, rx: SymmetricKey) {
        self.code = code
        self.peer = peer
        self.tx = tx
        self.rx = rx
    }

    public func seal(_ packet: Packet) throws -> Data {
        var body = Data([packet.kind.rawValue, packet.code, packet.clicks, 0])
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { body.append(contentsOf: $0) } }
        append(sent.bigEndian)
        append(packet.flags.bigEndian)
        for number in [packet.x, packet.y, packet.dx, packet.dy] { append(number.bitPattern.bigEndian) }
        guard let record = try AES.GCM.seal(body, using: tx).combined else { throw LinkError.invalid }
        sent += 1
        return record
    }

    public func open(_ record: Data) throws -> Packet {
        guard record.count == 64 else { throw LinkError.invalid }
        let body = try AES.GCM.open(AES.GCM.SealedBox(combined: record), using: rx)
        func integer<T: FixedWidthInteger>(_ offset: Int) -> T {
            body.withUnsafeBytes { T(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: T.self)) }
        }
        func number(_ offset: Int) -> Float { Float(bitPattern: integer(offset)) }
        guard let kind = Kind(rawValue: body[0]), integer(4) == received,
              (0...1).contains(number(20)), (0...1).contains(number(24)),
              abs(number(28)) <= 10000, abs(number(32)) <= 10000, body[1] < 128 else {
            throw LinkError.invalid
        }
        received += 1
        return Packet(kind, code: body[1], clicks: body[2], flags: integer(12),
                      x: number(20), y: number(24), dx: number(28), dy: number(32))
    }
}

// Own a duplicate so queued callbacks cannot use a recycled descriptor.
public final class ReturnPath {
    private let fd: Int32
    private var source: DispatchSourceRead?
    private var pending = Data()
    public init?(_ socket: Int32) {
        fd = dup(socket)
        guard fd >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
    }
    deinit {
        if let source { source.cancel() } else { close(fd) }
    }

    public func sendRecord(_ record: Data) throws {
        let n = record.withUnsafeBytes { send(fd, $0.baseAddress!, $0.count, MSG_DONTWAIT) }
        guard n == record.count else {
            shutdown(fd, SHUT_RDWR)
            throw LinkError.invalid
        }
    }

    public func listen(_ onRecord: @escaping (Data?) -> Void) {
        let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        reader.setCancelHandler { [fd] in close(fd) }
        reader.setEventHandler { [weak self] in
            guard let self else { return }
            var bytes = [UInt8](repeating: 0, count: 4096)
            let n = recv(self.fd, &bytes, bytes.count, MSG_DONTWAIT)
            if n < 0 && (errno == EAGAIN || errno == EINTR) { return }
            if n <= 0 {
                self.source?.cancel()
                onRecord(nil)
                return
            }
            self.pending.append(contentsOf: bytes.prefix(n))
            while self.pending.count >= 64 {
                let record = Data(self.pending.prefix(64))
                self.pending.removeFirst(64)
                onRecord(record)
            }
        }
        source = reader
        reader.resume()
    }
}
