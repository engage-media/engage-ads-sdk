import Foundation
import Testing
@testable import EngageAdsCore

@Suite struct RewardTests {
    private let url = URL(string: "https://ads.test/tag")!

    @Test func rejectsPodSettingsBeforeAnyNetworkCall() async throws {
        let recorder = RequestRecorder()
        for endpoint in [Endpoint.openRTB26(url: url), Endpoint.vastTag(url: url)] {
            let config = EngageConfiguration(endpoint: endpoint, app: AppMetadata(bundle: "test"), deviceCategory: .mobile)
            let client = EngageClient(configuration: config, transport: HandlerTransport { request in
                recorder.add(request)
                return HTTPResponse(statusCode: 204)
            })
            for video in [VideoConstraints(podDuration: 30), VideoConstraints(maximumAds: 2)] {
                await #expect(throws: EngageError.invalidRequest("Rewarded placements cannot request a pod")) {
                    try await client.load(AdRequest(placementID: "level", format: .rewarded, video: video))
                }
            }
        }
        #expect(recorder.all.isEmpty)
    }

    @Test func onlySingleVASTAdsCanBeRewarded() throws {
        let pod = #"<VAST xmlns="urn:iab:vast"><Ad sequence="1"/><Ad sequence="2"/></VAST>"#
        try VASTValidator.validate(pod)
        for markup in [pod, "<VMAP><AdSource/></VMAP>"] {
            #expect(throws: EngageError.unsupported("Rewarded VAST requires exactly one ad")) {
                try VASTValidator.validate(markup, rewarded: true)
            }
        }
        try VASTValidator.validate("<VAST><Ad><Wrapper><Extension><Ad/></Extension></Wrapper></Ad></VAST>", rewarded: true)
    }

    @Test func verifiedRequestReservesOpportunityIDAndOmitsPodFields() throws {
        let config = EngageConfiguration(endpoint: .openRTB26(url: url), app: AppMetadata(bundle: "test"), deviceCategory: .mobile)
        let id = "publisher_issued_123"
        let verification = RewardVerification(opportunityID: id) { _ in false }
        let request = AdRequest(placementID: "slot", format: .rewarded, video: VideoConstraints(maximumAds: 1),
                                rewardVerification: verification)
        let built = try OpenRTBRequestBuilder.build(configuration: config, privacy: Privacy(), request: request)
        let body = try JSONSerialization.jsonObject(with: built.body) as! [String: Any]
        let imp = (body["imp"] as! [[String: Any]])[0]
        #expect((imp["ext"] as? [String: String]) == ["engage_reward_id": id])
        #expect((imp["video"] as! [String: Any])["maxseq"] == nil)
        #expect(throws: (any Error).self) {
            try AdRequest(placementID: "slot", format: .instream, rewardVerification: verification).validateReward()
        }
        #expect(throws: (any Error).self) {
            try AdRequest(placementID: "slot", format: .rewarded, ext: ["engage_reward_id": .string(id)]).validateReward()
        }
    }

    @Test @MainActor func clientDestroyInvalidatesPlaybackAndPreservesOneBill() async throws {
        let recorder = URLRecorder()
        let config = EngageConfiguration(endpoint: .openRTB26(url: url), app: AppMetadata(bundle: "test"), deviceCategory: .mobile)
        let client = EngageClient(configuration: config, transport: HandlerTransport { request in
            guard let data = request.body else {
                recorder.add(request.url)
                return HTTPResponse(statusCode: 204)
            }
            let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            let imp = (body["imp"] as! [[String: Any]])[0]
            let bid: [String: Any] = ["id": "bid", "price": 1, "impid": imp["id"]!, "adm": "<VAST><Ad/></VAST>",
                                      "burl": "https://ads.test/bill"]
            let response: [String: Any] = ["id": body["id"]!, "seatbid": [["bid": [bid]]]]
            return HTTPResponse(statusCode: 200, body: try JSONSerialization.data(withJSONObject: response))
        })
        let creative = try await client.load(AdRequest(placementID: "slot", format: .rewarded))
        let cancelled = URL(string: "https://ads.test/cancel")!
        try creative.bindPlayback { recorder.add(cancelled) }
        #expect(throws: (any Error).self) { try creative.bindPlayback {} }
        try creative.beginDisplayImmediately()
        client.destroy()
        creative.destroy()
        #expect(creative.state == .destroyed)
        for _ in 0..<100 {
            if recorder.count("/cancel") == 1 && recorder.count("/bill") == 1 { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        #expect(recorder.count("/cancel") == 1)
        #expect(recorder.count("/bill") == 1)
    }
}
