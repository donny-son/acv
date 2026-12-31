import XCTest
import AVFoundation
@testable import AccessUI

final class PermissionTests: XCTestCase {
    func testRoleSpecificChecks() {
        XCTAssertEqual(MacRole.sender.items(localNetwork: true), [.screen,.network,.control])
        XCTAssertEqual(MacRole.receiver.items(localNetwork: true), [.network,.control,.monitor,.camera,.microphone])
        XCTAssertEqual(MacRole.sender.items(localNetwork: false), [.screen,.control])
        XCTAssertFalse(MacRole.receiver.items(localNetwork: false).contains(.network))
    }

    func testResetIsAlwaysScopedToTheCurrentApp() {
        let host = "com.monitorOS.controller", imac = "com.monitorOS.receiver"
        XCTAssertEqual(Access.control.resetArguments(role: .sender, bundle: host), ["reset","PostEvent",host])
        XCTAssertEqual(Access.control.resetArguments(role: .receiver, bundle: imac), ["reset","Accessibility",imac])
        XCTAssertTrue(Access.control.settings.absoluteString.hasSuffix("Privacy_Accessibility"))
        XCTAssertEqual(Access.monitor.resetArguments(role: .receiver, bundle: imac), ["reset","ListenEvent",imac])
        XCTAssertNil(Access.control.resetArguments(role: .receiver, bundle: host))
        XCTAssertNil(Access.screen.resetArguments(role: .receiver, bundle: imac))
        XCTAssertNil(Access.camera.resetArguments(role: .sender, bundle: host))
        XCTAssertNil(Access.network.resetArguments(role: .sender, bundle: host))
        XCTAssertNil(Access.screen.resetArguments(role: .sender, bundle: nil))
        XCTAssertNil(Access.control.resetArguments(role: .sender, bundle: ""))
    }

    func testMediaDoesNotConflateDeniedAndNotRequested() {
        XCTAssertEqual(Check.media(.notDetermined), .notRequested)
        XCTAssertEqual(Check.media(.restricted), .restricted)
        XCTAssertEqual(Check.media(.denied), .off)
        XCTAssertEqual(Check.media(.authorized), .ready)
    }
}
