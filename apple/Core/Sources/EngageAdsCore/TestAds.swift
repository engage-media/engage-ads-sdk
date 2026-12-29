import Foundation

/// Immutable test-media-v1 assets. Neither a publisher URL nor a tracker from an auction is used.
enum TestAds {
    private static let base = "https://cdn.jsdelivr.net/gh/engage-media/engage-ads-sdk@c715e557f4aa78691143cf482793c2c516aa8cba/contracts/fixtures"
    private static let html = """
    <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><style>
    body{margin:0;display:grid;place-items:center;height:100vh;background:#0c1931;color:#61ebcd;font:bold 18px sans-serif}
    </style>Engage · Test ad
    """
    private static let om = """
    <AdVerifications><Verification vendor="engage-fixture">
    <JavaScriptResource apiFramework="omid" browserOptional="true">\(base)/verification/omid-verification.js</JavaScriptResource>
    <VerificationParameters>mode=test</VerificationParameters>
    </Verification></AdVerifications>
    """

    private static func video(verification: String) -> String {
        """
        <VAST version="4.2" xmlns="http://www.iab.com/VAST"><Ad id="engage-test"><InLine>
        <AdSystem version="1.0">Engage Test</AdSystem><AdTitle>Test ad</AdTitle>
        <Impression>\(base)/media/event.png?impression</Impression>
        <AdServingId>engage-test</AdServingId>
        \(verification)
        <Creatives><Creative id="test"><UniversalAdId idRegistry="unknown">engage-test</UniversalAdId>
        <Linear><Duration>00:00:08</Duration><TrackingEvents>
        <Tracking event="start">\(base)/media/event.png?start</Tracking>
        <Tracking event="complete">\(base)/media/event.png?complete</Tracking>
        </TrackingEvents><MediaFiles>
        <MediaFile delivery="progressive" type="video/mp4" width="1280" height="720">\(base)/media/engage-test.mp4</MediaFile>
        </MediaFiles></Linear></Creative></Creatives></InLine></Ad></VAST>
        """
    }

    static func make(_ request: AdRequest, configuration: EngageConfiguration,
                     transport: any HTTPTransport) throws -> LoadedCreative {
        try OpenRTBRequestBuilder.validate(configuration: configuration, request: request)
        let kind: CreativeKind
        switch request.format {
        case .native: kind = .native
        case .banner: kind = .html
        case .interstitial: kind = request.video == nil ? .html : .vast
        case .instream, .rewarded: kind = .vast
        }
        if case .vastTag = configuration.endpoint, kind != .vast {
            throw EngageError.unsupported("Direct VAST requires video")
        }
        if kind == .html && request.size == nil { throw EngageError.invalidRequest("Display size is required") }
        let vast = video(verification: configuration.deviceCategory == .mobile ? om : "")
        var native: NativePayload?
        if kind == .native {
            let spec = request.nativeAssets.isEmpty ?
                OpenRTBRequestBuilder.defaultNativeAssets(video: request.video) : request.nativeAssets
            guard spec.count <= 64, Set(spec.map(\.id)).count == spec.count else {
                throw EngageError.invalidRequest("Invalid native asset count or duplicate IDs")
            }
            let assets = spec.map { asset in
                let value: NativeAssetValue = switch asset.kind {
                case .title: .title("Engage test ad")
                case .data: .data("Sample playback · No charge")
                case .image: .image(NativeImage(url: URL(string: base + "/media/engage-test.png")!, width: 1200, height: 627))
                case .video: .video(vast)
                }
                return NativeAsset(id: asset.id, value: value)
            }
            native = NativePayload(assets: assets, requiredAssetIDs: Set(spec.filter(\.required).map(\.id)),
                                   clickURL: nil, impressionTrackers: [], clickTrackers: [], eventTrackers: [],
                                   verificationResources: [])
        }
        let markup = switch kind {
        case .native: ""
        case .html: html
        case .vast: vast
        }
        return LoadedCreative(markup: markup, kind: kind, format: request.format, requestID: UUID().uuidString,
                              bidID: nil, billingURL: nil, expiry: nil, native: native, transport: transport,
                              timeout: configuration.requestTimeout, creativeTimeout: configuration.creativeTimeout,
                              diagnostics: configuration.diagnostics, measurementBackend: nil,
                              measurementCapabilities: nil, testMode: true)
    }
}
