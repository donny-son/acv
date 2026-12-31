import Foundation
import CoreGraphics

/// Conservative subset of Karabiner basic rules. Never interpret shell commands,
/// app conditions, or device-specific rules without a matching physical device.
public struct KeyMappings {
    private typealias Object = [String: Any]
    private struct Rule {
        let source, target: UInt8
        let required: Set<UInt8>
        let any: Bool
        let add: UInt64
        let alone: UInt8?
    }
    private static let codes: [String: UInt8] = [
        "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,
        "q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"1":18,"2":19,"3":20,"4":21,
        "6":22,"5":23,"equal_sign":24,"9":25,"7":26,"hyphen":27,"8":28,"0":29,
        "close_bracket":30,"o":31,"u":32,"open_bracket":33,"i":34,"p":35,
        "return_or_enter":36,"l":37,"j":38,"quote":39,"k":40,"semicolon":41,
        "backslash":42,"comma":43,"slash":44,"n":45,"m":46,"period":47,
        "tab":48,"spacebar":49,"grave_accent_and_tilde":50,"delete_or_backspace":51,
        "escape":53,"right_command":54,"left_command":55,"left_shift":56,
        "caps_lock":57,"left_option":58,"left_control":59,"right_shift":60,
        "right_option":61,"right_control":62,"f18":79,"home":115,"page_up":116,
        "delete_forward":117,"end":119,"page_down":121,"left_arrow":123,
        "right_arrow":124,"down_arrow":125,"up_arrow":126
    ]
    private static let masks: [UInt8: UInt64] = [
        54:1<<20,55:1<<20,56:1<<17,58:1<<19,59:1<<18,60:1<<17,61:1<<19,62:1<<18
    ]
    private let rules: [Rule]
    public var count: Int { rules.count }
    public var mapsCapsLock: Bool { rules.contains { $0.source == 57 } }
    private let swap: Bool
    private var modifiers = Set<UInt8>()
    private var held = [UInt8: Rule]()
    private var tap: (key: UInt8, time: TimeInterval)?

    public init(profile: Data?, swap: Bool) throws {
        self.swap = swap
        guard let profile else { rules = []; return }
        guard let root = try JSONSerialization.jsonObject(with: profile) as? Object,
              let profiles = root["profiles"] as? [Object],
              let active = profiles.first(where: { $0["selected"] as? Bool == true }),
              let complex = active["complex_modifications"] as? Object,
              let groups = complex["rules"] as? [Object] else { throw LinkError.invalid }
        rules = groups.filter { ($0["enabled"] as? Bool) != false }
            .flatMap { $0["manipulators"] as? [Object] ?? [] }
            .compactMap(Self.parse)
    }

    private static func parse(_ entry: Object) -> Rule? {
        guard entry["type"] as? String == "basic",
              Set(entry.keys).isSubset(of: ["type","from","to","to_if_alone","description"]),
              let from = entry["from"] as? Object, Set(from.keys).isSubset(of: ["key_code","modifiers"]),
              let source = codes[from["key_code"] as? String ?? ""], masks[source] == nil,
              let outputs = entry["to"] as? [Object], outputs.count == 1,
              Set(outputs[0].keys).isSubset(of: ["key_code","modifiers"]),
              let target = codes[outputs[0]["key_code"] as? String ?? ""] else { return nil }
        let mods = from["modifiers"] as? [String:[String]] ?? [:]
        guard from["modifiers"] == nil || from["modifiers"] is [String:[String]],
              Set(mods.keys).isSubset(of: ["mandatory","optional"]),
              mods["optional"] == nil || mods["optional"] == ["any"],
              outputs[0]["modifiers"] == nil || outputs[0]["modifiers"] is [String] else { return nil }
        let required = mods["mandatory"] ?? []
        let added = outputs[0]["modifiers"] as? [String] ?? []
        guard (required + added).allSatisfy({ masks[codes[$0] ?? 255] != nil }) else { return nil }
        var alone: UInt8?
        if entry["to_if_alone"] != nil {
            guard let actions = entry["to_if_alone"] as? [Object], actions.count == 1,
                  actions[0].count == 1, let key = codes[actions[0]["key_code"] as? String ?? ""],
                  masks[key] == nil, masks[target] != nil else { return nil }
            alone = key
        }
        return Rule(source: source, target: target, required: Set(required.compactMap { codes[$0] }),
                    any: mods["optional"] != nil, add: added.reduce(0) { $0 | masks[codes[$1]!]! }, alone: alone)
    }

    public mutating func reset() {
        modifiers.removeAll()
        held.removeAll()
        tap = nil
    }

    public mutating func route(_ p: Packet, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> [Packet] {
        let code: UInt8 = swap && p.code == 55 ? 58 : swap && p.code == 58 ? 55 : p.code
        if p.kind == .down || p.kind == .keyDown || (p.kind == .modifier && p.clicks != 0) { tap = nil }
        if p.kind == .modifier {
            if p.clicks != 0 { modifiers.insert(code) } else { modifiers.remove(code) }
        }
        var flags = p.flags
        if swap {
            let mask = Self.masks[55]! | Self.masks[58]!
            flags &= ~mask
            for key in modifiers { flags |= Self.masks[key] ?? 0 }
        }
        var effective = modifiers
        for (key, rule) in held where Self.masks[rule.target] != nil && key != code {
            effective.insert(rule.target)
            for (id, mask) in Self.masks where rule.add & mask != 0 && [55,56,58,59].contains(id) {
                effective.insert(id)
            }
            flags |= rule.add | Self.masks[rule.target]!
        }
        if p.kind == .keyDown && p.clicks == 0 {
            let known = effective.reduce(UInt64(0)) { $0 | (Self.masks[$1] ?? 0) }
            if let rule = rules.first(where: {
                $0.source == code && $0.required.isSubset(of: effective) &&
                ($0.any || ($0.required == effective && flags & 0x9e0000 == known))
            }) {
                held[code] = rule
                if rule.alone != nil { tap = (code, now) }
            }
        }
        if (p.kind == .keyUp || p.kind == .keyDown), let rule = held[code] {
            let down = p.kind == .keyDown
            if !down { held.removeValue(forKey: code) }
            for key in rule.required { flags &= ~Self.masks[key]! }
            if let mask = Self.masks[rule.target] {
                if down && p.clicks != 0 { return [] }
                var result = [Packet(.modifier, code: rule.target, clicks: down ? 1 : 0,
                                     flags: down ? flags | mask | rule.add : flags)]
                if !down, let tap, tap.key == code, now - tap.time < 1, let alone = rule.alone {
                    result += [Packet(.keyDown, code: alone, flags: flags), Packet(.keyUp, code: alone, flags: flags)]
                    self.tap = nil
                }
                return result
            }
            return [Packet(p.kind, code: rule.target, clicks: p.clicks, flags: flags | rule.add)]
        }
        return [Packet(p.kind, code: code, clicks: p.clicks, flags: flags, x: p.x, y: p.y, dx: p.dx, dy: p.dy)]
    }
}

extension Packet {
    // Rebuild device-specific NX flags from the keys held *after* remapping.
    // Copying raw side bits would reintroduce consumed or swapped modifiers.
    public func postingFlags(heldKeys: Set<UInt8>) -> CGEventFlags {
        var value = flags & 0x00fe0000
        for key in heldKeys {
            switch key {
            case 54 where value & 0x100000 != 0: value |= 0x10
            case 55 where value & 0x100000 != 0: value |= 0x08
            case 56 where value & 0x020000 != 0: value |= 0x02
            case 60 where value & 0x020000 != 0: value |= 0x04
            case 58 where value & 0x080000 != 0: value |= 0x20
            case 61 where value & 0x080000 != 0: value |= 0x40
            case 59 where value & 0x040000 != 0: value |= 0x01
            case 62 where value & 0x040000 != 0: value |= 0x2000
            default: break
            }
        }
        return CGEventFlags(rawValue: value)
    }
}
