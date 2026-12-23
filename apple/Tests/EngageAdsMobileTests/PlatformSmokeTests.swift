#if os(iOS)
import XCTest
import UIKit
@testable import EngageAdsMobile

final class EngageAdsMobileSmokeTests: XCTestCase {
    @MainActor func testConfigurationUsesMobileCategory() {
        let endpoint = Endpoint.openRTB26(url: URL(string: "https://example.invalid/openrtb")!)
        let value = EngageConfiguration.mobile(endpoint: endpoint, app: AppMetadata(bundle: "test"))
        XCTAssertEqual(value.deviceCategory, .mobile)
        let expected = UIDevice.current.userInterfaceIdiom == .pad ? 5 : 4
        XCTAssertEqual(value.openRTBDeviceType, expected)
        let custom = EngageConfiguration.mobile(endpoint: endpoint, app: value.app,
            privacyDevice: DeviceMetadata(model: "custom"))
        XCTAssertEqual(custom.openRTBDeviceType, expected)
        let forced = EngageConfiguration.mobile(endpoint: endpoint, app: value.app,
            mobileDeviceType: expected == 5 ? .phone : .tablet)
        XCTAssertEqual(forced.openRTBDeviceType, expected == 5 ? 4 : 5)
    }
    @MainActor func testCustomContentControllerContract() {
        let controller = TestContentController(); controller.resumeContent(); XCTAssertTrue(controller.isPlaying)
        controller.pauseContent(); XCTAssertFalse(controller.isPlaying)
    }
}

@MainActor private final class TestContentController: EngageContentPlaybackController {
    var isPlaying = false
    func pauseContent() { isPlaying = false }
    func resumeContent() { isPlaying = true }
}
#endif
