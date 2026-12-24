import Foundation
import Testing
@testable import EngageAdsCore

@Suite struct ContentTests {
    let content = ContentMetadata(id: "007", title: "A + B", url: URL(string: "https://example.org/show?a=1&b=a+b"),
        keywords: [" auto ", "", "reviews"], category: "8", liveStream: false, series: "Roads",
        season: "S1", episode: 0, genre: "Cars", language: "en-US", lengthSeconds: 1200, contentRating: "TV-G",
        categories: ["8", "16", " "], categoryTaxonomy: 6, channel: ContentSource(name: "Drive"),
        network: ContentSource(domain: "example.org"), producer: ContentSource(name: "Studio"),
        context: 1, productionQuality: 1, realTime: false, firstBroadcast: true, idRegistry: "example.org")
    let endpoint = URL(string: "https://ads.example/video")!

    @Test func perBreakProgramData() throws {
        for category in [DeviceCategory.tv, .mobile] {
            let config = EngageConfiguration(endpoint: .openRTB26(url: endpoint),
                app: AppMetadata(bundle: "example.app", publisherID: "pub"), deviceCategory: category)
            func app(_ metadata: ContentMetadata?) throws -> [String: Any] {
                let request = AdRequest(placementID: "slot", format: category == .tv ? .instream : .rewarded, content: metadata)
                let auction = try OpenRTBRequestBuilder.build(configuration: config, privacy: Privacy(), request: request)
                let body = try #require(JSONSerialization.jsonObject(with: auction.body) as? [String: Any])
                return try #require(body["app"] as? [String: Any])
            }
            let value = try #require(try app(content)["content"] as? [String: Any])
            #expect(value["id"] as? String == "007")
            #expect(value["cat"] as? [String] == ["8", "16"])
            #expect(value["cattax"] as? Int == 6)
            #expect(value["langb"] as? String == "en-US")
            #expect(value["language"] == nil)
            #expect(value["len"] as? Int == 1200)
            #expect(value["liveStream"] == nil)
            #expect(value["livestream"] as? Int == 0)
            #expect(value["episode"] as? Int == 0)
            #expect(value["channel"] as? [String: String] == ["name": "Drive"])
            #expect(value["keywords"] as? String == "auto,reviews")
            #expect(value["idRegistry"] == nil)
            #expect(try app(nil)["content"] == nil)
            #expect(try app(ContentMetadata(title: " ", lengthSeconds: -1, channel: ContentSource()))["content"] == nil)
        }
    }

    @Test func directTagUsesActualRequest() async throws {
        let recorder = RequestRecorder()
        let transport = HandlerTransport { request in
            recorder.add(request)
            return HTTPResponse(statusCode: 204, body: Data())
        }
        let config = EngageConfiguration(endpoint: .vastTag(url: endpoint,
            parameters: ["id": "[CONTENTID]", "uri": "[CONTENTURI]", "cat": "[CONTENTCAT]", "keep": "yes"]),
            app: AppMetadata(bundle: "example.app"), deviceCategory: .tv)
        let client = EngageClient(configuration: config, transport: transport)
        for metadata in [content, nil] {
            do {
                _ = try await client.load(AdRequest(placementID: "slot", format: .instream, content: metadata))
                Issue.record("Expected no fill")
            } catch EngageError.noFill {}
        }
        let urls = recorder.all.map(\.url)
        try #require(urls.count == 2)
        let items = try #require(URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "uri" }?.value == content.url?.absoluteString)
        #expect(items.first { $0.name == "id" }?.value == "example.org 007")
        #expect(items.first { $0.name == "cat" }?.value == "8,16")
        #expect(urls[1].query == "keep=yes")
    }
}
