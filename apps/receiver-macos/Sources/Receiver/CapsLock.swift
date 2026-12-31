import IOKit.hid
import Foundation

// A flagsChanged event reports the latched state, not the physical release
// needed for a tap/hold rule. Subscribe only to the Caps Lock usage.
final class CapsLock {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private let change: (Bool) -> Void
    private var down = false

    init?(_ change: @escaping (Bool) -> Void) {
        self.change = change
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDDeviceUsagePageKey: 1,
                                               kIOHIDDeviceUsageKey: 6] as CFDictionary)
        IOHIDManagerSetInputValueMatching(manager, [kIOHIDElementUsagePageKey: 7,
                                                   kIOHIDElementUsageKey: 57] as CFDictionary)
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard result == kIOReturnSuccess, let context else { return }
            let owner = Unmanaged<CapsLock>.fromOpaque(context).takeUnretainedValue()
            let pressed = IOHIDValueGetIntegerValue(value) != 0
            guard owner.down != pressed else { return }
            owner.down = pressed
            owner.change(pressed)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return nil }
    }

    deinit {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, 0)
    }
}
