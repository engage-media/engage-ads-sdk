import Foundation
import Testing
@testable import EngageAdsCore

@Suite struct TestModeTests {
    let live = URL(string: "https://example.invalid/live")!
    let app = AppMetadata(bundle: "example.app")

    @Test func bypassesAuctionTagBillingAndVerification() async throws {
        let transport = HandlerTransport { _ in
            Issue.record("Unexpected request")
            throw EngageError.noFill
        }
        for endpoint in [Endpoint.openRTB26(url: live), .vastTag(url: live)] {
            #expect(!EngageConfiguration(endpoint: endpoint, app: app, deviceCategory: .mobile).testMode)
            for category in [DeviceCategory.tv, .mobile] {
                let config = EngageConfiguration(endpoint: endpoint, app: app, deviceCategory: category, testMode: true)
                let client = EngageClient(configuration: config, transport: transport)
                let verification = RewardVerification(opportunityID: UUID().uuidString) { _ in
                    Issue.record("Unexpected reward verification")
                    return false
                }
                let ad = try await client.load(AdRequest(placementID: "private-slot",
                    format: category == .tv ? .instream : .rewarded,
                    rewardVerification: category == .tv ? nil : verification))
                #expect(ad.testMode && ad.kind == .vast)
                #expect(ad.bidID == nil && ad.rewardVerification == nil)
                try VASTValidator.validate(ad.markup, rewarded: true)
                #expect(ad.markup.contains("engage-test.mp4"))
                #expect(ad.markup.contains("omid-verification.js") == (category == .mobile))
                #expect(!ad.markup.contains("private-slot") && !ad.markup.contains(live.host!))
                try ad.beginDisplayImmediately()
                client.destroy()
                #expect(ad.state == .destroyed)
            }
        }
    }

    @Test func supportsDisplayAndNativeWithoutExternalTrackers() async throws {
        let client = EngageClient(configuration: EngageConfiguration(endpoint: .openRTB26(url: live),
            app: app, deviceCategory: .mobile, testMode: true))
        let banner = try await client.load(AdRequest(placementID: "slot", format: .banner,
            size: AdSize(width: 320, height: 50)))
        #expect(banner.kind == .html && banner.markup.contains("Test ad"))
        let ad = try await client.load(AdRequest(placementID: "slot", format: .native, video: VideoConstraints()))
        let native = try #require(ad.native)
        #expect(native.assets.count == 4)
        #expect(native.clickURL == nil && native.impressionTrackers.isEmpty && native.eventTrackers.isEmpty)
        client.destroy()
    }
}
