import XCTest
@testable import InputLink

final class MappingTests: XCTestCase {
    private func mappings() throws -> KeyMappings {
        let config = """
        {"profiles":[{"selected":true,"complex_modifications":{"rules":[{"manipulators":[
          {"type":"basic","from":{"key_code":"caps_lock","modifiers":{"optional":["any"]}},
           "to":[{"key_code":"left_shift","modifiers":["left_control","left_option","left_command"]}],
           "to_if_alone":[{"key_code":"escape"}]},
          {"type":"basic","from":{"key_code":"h","modifiers":{"mandatory":["left_command","left_shift","left_control","left_option"]}},
           "to":[{"key_code":"left_arrow"}]},
          {"type":"basic","conditions":[],"from":{"key_code":"a"},"to":[{"key_code":"b"}]},
          {"type":"basic","from":{"key_code":"s"},"to":[{"shell_command":"ignored"}]}
        ]}]}}]}
        """
        return try KeyMappings(profile: Data(config.utf8), swap: false)
    }

    func testTapAndHold() throws {
        var map = try mappings()
        XCTAssertEqual(map.count, 2)
        XCTAssertEqual(map.route(Packet(.keyDown, code:57)).first?.flags, 0x1e0000)
        XCTAssertEqual(map.route(Packet(.keyUp, code:57)).map(\.code), [56,53,53])
        _ = map.route(Packet(.keyDown, code:57))
        XCTAssertEqual(map.route(Packet(.keyDown, code:4)), [Packet(.keyDown, code:123)])
        XCTAssertEqual(map.route(Packet(.keyUp, code:57)).count, 1)
        XCTAssertEqual(map.route(Packet(.keyUp, code:4)), [Packet(.keyUp, code:123)])
        _ = map.route(Packet(.keyDown, code:57))
        map.reset()
        XCTAssertEqual(map.route(Packet(.keyDown, code:4)), [Packet(.keyDown, code:4)])
    }

    func testVirtualKeyboardReport() {
        var state = KeyboardReport()
        XCTAssertEqual(state.update(Packet(.modifier, code:55, clicks:1))?.first, 8)
        XCTAssertEqual(state.update(Packet(.keyDown, code:49)), Data([8,0,44,0,0,0,0,0]))
        XCTAssertEqual(state.update(Packet(.keyUp, code:49)), Data([8,0,0,0,0,0,0,0]))
        XCTAssertEqual(state.update(Packet(.modifier, code:55)), Data(count:8))
        XCTAssertNil(state.update(Packet(.modifier, code:63)))
    }

    func testSwap() throws {
        var map = try KeyMappings(profile:nil, swap:true)
        XCTAssertEqual(map.route(Packet(.modifier, code:58, clicks:1, flags:0x80000)),
                       [Packet(.modifier, code:55, clicks:1, flags:0x100000)])
        XCTAssertEqual(map.route(Packet(.down, flags:0x80000)).first?.flags, 0x100000)
        XCTAssertEqual(map.route(Packet(.modifier, code:58)), [Packet(.modifier, code:55)])
    }

    func testDisabledNavigationLeavesOptionBracketsForWindowManager() throws {
        let config = """
        {"profiles":[{"selected":true,"complex_modifications":{"rules":[
          {"enabled":false,"manipulators":[
            {"type":"basic","from":{"key_code":"open_bracket","modifiers":{"mandatory":["left_option"]}},
             "to":[{"key_code":"left_arrow","modifiers":["left_control"]}]},
            {"type":"basic","from":{"key_code":"close_bracket","modifiers":{"mandatory":["left_option"]}},
             "to":[{"key_code":"right_arrow","modifiers":["left_control"]}]}]},
          {"enabled":true,"manipulators":[{"type":"basic","from":{"key_code":"a"},"to":[{"key_code":"b"}]}]}
        ]}}]}
        """
        var map = try KeyMappings(profile: Data(config.utf8), swap: false)
        XCTAssertEqual(map.count, 1)
        _ = map.route(Packet(.modifier, code: 58, clicks: 1, flags: 0x80020))
        for code: UInt8 in [33, 30] {
            for kind: Kind in [.keyDown, .keyUp] {
                let packet = Packet(kind, code: code, flags: 0x80020)
                XCTAssertEqual(map.route(packet), [packet])
                XCTAssertEqual(packet.postingFlags(heldKeys: [58]).rawValue, 0x80020)
            }
        }
    }

    func testPostedSideFlagsFollowHeldKeysAndRespectConsumedModifiers() {
        let command = Packet(.modifier, code: 54, clicks: 1, flags: 0x100000)
        XCTAssertEqual(command.postingFlags(heldKeys: [54]).rawValue, 0x100010)
        XCTAssertEqual(command.postingFlags(heldKeys: [54,55]).rawValue, 0x100018)
        XCTAssertEqual(command.postingFlags(heldKeys: [55]).rawValue, 0x100008)
        XCTAssertEqual(Packet(.modifier, code: 54).postingFlags(heldKeys: []).rawValue, 0)
        let remapped = Packet(.keyDown, code: 123, flags: 0x40020)
        XCTAssertEqual(remapped.postingFlags(heldKeys: [58,62]).rawValue, 0x42000)
    }
}
