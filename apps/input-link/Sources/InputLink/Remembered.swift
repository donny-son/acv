import Foundation
import Security
import CryptoKit

// Store one local identity and one pinned peer per role. No iCloud sync.
public struct Remembered {
    private let query: [String: Any]
    public init(sender: Bool) {
        query = [kSecClass as String: kSecClassGenericPassword,
                 kSecAttrService as String: "org.monitoros.input.v1",
                 kSecAttrAccount as String: sender ? "sender" : "receiver"]
    }

    public func load() -> Pairing? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 64 else { return nil }
        return try? Pairing(identity: Data(data.prefix(32)), pin: Data(data.suffix(32)))
    }

    public func save(_ pairing: Pairing, peer: Data) -> Bool {
        guard peer.count == 32 else { return false }
        let value = [kSecValueData as String: pairing.identity + peer]
        var item = query
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = pairing.identity + peer
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            return SecItemUpdate(query as CFDictionary, value as CFDictionary) == errSecSuccess
        }
        return status == errSecSuccess
    }

    public func forget() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
