import CoreGraphics
import InputLink

struct Keyboard {
    enum Action: Equatable {
        case local, consume, release, forward(Packet)
    }
    private var modifiers = Set<UInt8>()

    mutating func route(_ type: CGEventType, _ event: CGEvent) -> Action {
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        if type == .keyDown && key == 53 && flags.contains([.maskControl, .maskAlternate]) {
            return .release
        }
        guard (0..<128).contains(key) else { return .local }
        let code = UInt8(key)
        if type == .flagsChanged {
            let mask: CGEventFlags
            switch code {
            case 54,55: mask = .maskCommand
            case 56,60: mask = .maskShift
            case 58,61: mask = .maskAlternate
            case 59,62: mask = .maskControl
            case 63: mask = .maskSecondaryFn
            default: return .local
            }
            let down = flags.contains(mask) && !modifiers.contains(code)
            if down { modifiers.insert(code) } else if modifiers.remove(code) == nil { return .consume }
            return .forward(Packet(.modifier, code: code, clicks: down ? 1 : 0, flags: flags.rawValue))
        }
        guard type == .keyDown || type == .keyUp else { return .local }
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        return .forward(Packet(type == .keyDown ? .keyDown : .keyUp,
                               code: code, clicks: repeated ? 1 : 0, flags: flags.rawValue))
    }
}
