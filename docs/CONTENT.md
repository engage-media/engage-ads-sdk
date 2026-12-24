# Program metadata for video ads

Available in `2.0.0-alpha.3`. A publisher supplies public catalog data for **the current program** when it creates an ad request. The SDK never reads the video element's URL or invents program details. Omit unknown fields. A shared placement works across programs and apps. Keep the app identity, placement and publisher unchanged when the program changes.

Use an ID that identifies the program, episode or track. Keep account IDs, viewing history, private playlists, personalized titles and signed media URLs out of the data. The host app controls consent and whether it sends this metadata. In a game, omit the object if a rewarded opportunity has no surrounding program.

## Android and Fire OS

Pass `content` on each `AdRequest`. Create new metadata after a channel change.

```kotlin
val program = ContentMetadata(
    id = "ep-007", title = "Weekend Road Test", series = "Road Notes",
    season = "1", episode = 7, genre = "Automotive", language = "en",
    lengthSeconds = 1320, liveStream = false, contentRating = "TV-G",
    channel = ContentSource(id = "drive", name = "Drive"),
    network = ContentSource(name = "Example Network")
)
val request = AdRequest(
    placementId = placement, format = AdFormat.INSTREAM, content = program,
    video = VideoConstraints(maxAdsInPod = 1)
)
```

## iOS and tvOS

```swift
let program = ContentMetadata(
    id: "ep-007", title: "Weekend Road Test", liveStream: false, series: "Road Notes",
    season: "1", episode: 7, genre: "Automotive", language: "en",
    lengthSeconds: 1320, contentRating: "TV-G",
    channel: ContentSource(id: "drive", name: "Drive"),
    network: ContentSource(name: "Example Network")
)
let request = AdRequest(placementID: placement, format: .instream, content: program)
```

## Vega and Roku

Pass a `contentMetadata` object in the break options. On Vega, `content` remains the HTML video element. On Roku, use a BrightScript associative array as shown in the [Roku guide](../roku/README.md).

```js
const contentMetadata = {
  id: 'ep-007', title: 'Weekend Road Test', series: 'Road Notes',
  season: '1', episode: 7, genre: 'Automotive', language: 'en',
  lengthSeconds: 1320, liveStream: false, contentRating: 'TV-G',
  channel: {id: 'drive', name: 'Drive'}, network: {name: 'Example Network'}
};
const ad = createTvBreak({...options, contentMetadata});
```

## OpenRTB mapping

Only supplied fields appear in [OpenRTB 2.6 `app.content`](https://github.com/InteractiveAdvertisingBureau/openrtb2.x/blob/main/2.6.md#objectcontent). Blank strings and empty objects are omitted. No content keys are added to the endpoint or `imp.ext`.

| SDK input | OpenRTB field | Value |
| --- | --- | --- |
| `id`, `title`, `series`, `season`, `genre`, `artist`, `album`, `url` | Same names | Strings. Use a URL value on Apple. |
| `episode`, `lengthSeconds` | `episode`, `len` | Nonnegative integers. Length describes the program in seconds. |
| `contentRating` | `contentrating` | Rating such as TV-G |
| `language` | `language` or `langb` | Two-letter language code such as en, or a BCP 47 tag such as en-US |
| `keywords` | `keywords` | Array of strings joined with commas |
| `category`, `categories`, `categoryTaxonomy` | `cat`, `cattax` | The single category comes first. IDs are deduplicated. Supply the matching [taxonomy number](https://github.com/InteractiveAdvertisingBureau/AdCOM/blob/main/AdCOM%20v1.0%20FINAL.md#list_categorytaxonomies). |
| `channel`, `network`, `producer` | Same names | Each accepts optional `id`, `name` and `domain`. |
| `context`, `productionQuality` | `context`, `prodq` | AdCOM integer codes |
| `liveStream`, `realTime`, `firstBroadcast` | `livestream`, `realtime`, `firstbroadcast` | True sends 1 and false sends 0. Scheduled programming, a real-time event and a first airing are independent. |

## Direct VAST

Use [VAST macros](https://github.com/InteractiveAdvertisingBureau/vast/blob/master/VAST_4.x_macros.md) in **query values** when supported by your ad server. For example, `?asset=[CONTENTID]&uri=[CONTENTURI]&categories=[CONTENTCAT]`. The SDK encodes values and omits parameters whose required data is unavailable.

- For in-stream video, `[CONTENTID]` combines `idRegistry` (such as the publisher domain) and `id` with one space. The registry stays out of OpenRTB.
- For in-stream video, `[CONTENTURI]` uses the explicitly supplied `url`. Supply a public asset URI only when appropriate for the tag.
- `[CONTENTCAT]` uses comma-separated IDs when `categoryTaxonomy` identifies IAB Content Taxonomy 2.x (2, 5 or 6).

Test two consecutive breaks against a fixture server. Inspect the first request for the expected title, type, language and channel. Omit metadata for the second and confirm that `app.content` is absent. Verify that the placement, publisher, app and device type stay correct in both requests.
