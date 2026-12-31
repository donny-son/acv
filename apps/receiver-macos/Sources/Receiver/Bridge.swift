import Darwin
import Foundation
import dnssd

// Match the helper's discovery filter. Never fall back to Wi-Fi or wildcard bind.
struct Bridge {
    let index: UInt32
    let address: sockaddr_in6

    static func current() -> Bridge? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var node = list
        while let entry = node?.pointee {
            node = entry.ifa_next
            guard String(cString: entry.ifa_name) == "bridge0",
                  let addr = entry.ifa_addr, addr.pointee.sa_family == AF_INET6 else { continue }
            var a = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
            let linkLocal = withUnsafeBytes(of: a.sin6_addr) { $0[0] == 0xfe && $0[1] == 0x80 }
            let index = if_nametoindex(entry.ifa_name)
            guard linkLocal, index != 0 else { continue }
            a.sin6_scope_id = index
            a.sin6_port = UInt16(5202).bigEndian
            return Bridge(index: index, address: a)
        }
        return nil
    }

    func listenForVideo(status: (String) -> Void, receive: (Int32) throws -> Void) throws {
        let server = socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP)
        guard server >= 0 else { throw Failure(String(localized: "Cannot create video socket")) }
        defer { close(server) }
        var interface = index, yes: Int32 = 1
        var local = address
        let length = socklen_t(MemoryLayout<sockaddr_in6>.size)
        guard setsockopt(server, IPPROTO_IPV6, IPV6_BOUND_IF, &interface, 4) == 0,
              setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, 4) == 0,
              withUnsafePointer(to: &local, { p in
                  p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, length) }
              }) == 0, listen(server, 1) == 0 else {
            throw Failure(String(localized: "Cannot listen on bridge0 port 5202") + " · " + String(cString: strerror(errno)))
        }
        var service: DNSServiceRef?
        let result = DNSServiceRegister(&service, 0, index, nil, "_monitoros._tcp", "local.",
                                        nil, local.sin6_port, 0, nil, nil, nil)
        guard result == 0, let service else { throw Failure(String(localized: "Bonjour failed") + " (\(result))") }
        defer { DNSServiceRefDeallocate(service) }
        status(String(localized: "Waiting for ACV on Thunderbolt Bridge"))
        var event = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
        while let current = Self.current(), current.index == index,
              memcmpAddress(current.address.sin6_addr, address.sin6_addr) {
            let ready = poll(&event, 1, 1000)
            if ready == 0 { continue }
            guard ready > 0, event.revents & Int16(POLLIN) != 0 else { return }
            let client = accept(server, nil, nil)
            guard client >= 0 else { return }
            defer { close(client) }
            var seconds: Int32 = 5
            setsockopt(client, SOL_SOCKET, SO_KEEPALIVE, &yes, 4)
            setsockopt(client, IPPROTO_TCP, TCP_KEEPALIVE, &seconds, 4)
            setsockopt(client, IPPROTO_TCP, TCP_KEEPINTVL, &seconds, 4)
            setsockopt(client, IPPROTO_TCP, TCP_KEEPCNT, &seconds, 4)
            status(String(localized: "Connected · waiting for the first 5K frame"))
            do { try receive(client) }
            catch { status(String(format: String(localized: "%@ · waiting for reconnection"), String(describing: error))) }
        }
    }

    private func memcmpAddress(_ a: in6_addr, _ b: in6_addr) -> Bool {
        var lhs = a, rhs = b
        return memcmp(&lhs, &rhs, MemoryLayout<in6_addr>.size) == 0
    }
}
