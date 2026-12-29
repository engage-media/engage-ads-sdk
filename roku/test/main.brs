sub AssertThat(ok as boolean, detail as string)
    if not ok then throw "FAILED " + detail
end sub

function MockHttp(url as string, body as dynamic, notice as boolean) as dynamic
    state = GetGlobalAA().fixture
    if notice
        state.notices.Push(url)
        return invalid
    end if
    if body = invalid
        state.gets.Push(url)
        return state.xml
    end if
    state.request = ParseJson(body)
    return state.response
end function

function FakeRaf() as object
    return {
        setAdPrefs: sub(fallback, retries)
            m.fallback = fallback
            m.retries = retries
        end sub
        setLimitAdTracking: sub(limited)
            m.limited = limited
        end sub
        setContentGenre: sub(genre, kids)
            m.genre = genre
            m.kids = kids
        end sub
        setContentId: sub(value)
            m.contentId = value
        end sub
        setContentLength: sub(seconds = invalid)
            m.seconds = seconds
        end sub
        setAdUrl: sub(path)
            m.path = path
        end sub
        setTrackingCallback: sub(callback, state)
            m.handler = callback
            m.state = state
        end sub
        getAds: function()
            m.markup = ReadAsciiFile(m.path)
            return [{ads: [{}]}]
        end function
        showAds: function(pods, ctx, view)
            f = GetGlobalAA().fixture
            f.shown = true
            f.pods = pods
            for each event in f.events
                m.handler(m.state, event, {})
            end for
            return f.resume
        end function
    }
end function

function Fixture() as object
    xml = "<VAST version=""3.0""><Ad><InLine><Creatives><Creative><Linear><MediaFiles><MediaFile type=""video/mp4"">https://example.org/ad.mp4</MediaFile></MediaFiles></Linear></Creative></Creatives></InLine></Ad></VAST>"
    bid = {id: "b", impid: "i", price: 1.25, adm: xml, nurl: "https://ads.example/win", burl: "https://ads.example/bill"}
    state = {response: FormatJson({id: "r", seatbid: [{bid: [bid]}]}), xml: xml, bid: bid,
        notices: [], gets: [], events: ["Impression", "Start", "Impression"], resume: true, shown: false}
    storage = GetGlobalAA()
    storage.fixture = state
    return state
end function

sub Main()
    program = {id: "007", idRegistry: "example.org", genre: "Cars", title: "A + B", episode: 0, series: "Roads",
        lengthSeconds: 1200, liveStream: false, language: "en-US", channel: {name: "Drive", private: "omit"},
        category: "8", categories: ["8", "16", ""], categoryTaxonomy: 6, keywords: [" auto ", "reviews"]}
    options = {endpoint: "https://ads.example/bid", app: {bundle: "test.roku", name: "Roku test", publisherId: "pub"},
        placementId: "slot", startDelay: -1, contentMetadata: program, width: 1920, height: 1080,
        privacy: {gdprApplies: false, childDirected: true, advertisingId: "omit"}}
    req = EngageRokuRequest(options, "r", "i")
    AssertThat(req.device.devicetype = 3 and req.device.lmt = 1 and req.device.ifa = invalid, "CTV and limited identity")
    AssertThat(req.imp[0].tagid = "slot" and req.imp[0].video.startdelay = -1 and req.imp[0].video.api = invalid, "placement")
    AssertThat(req.app.content.cat.Join(",") = "8,16" and req.app.content.channel.name = "Drive", "channel")
    AssertThat(req.app.content.livestream = 0 and req.app.content.langb = "en-US" and req.app.content.len = 1200, "program")
    AssertThat(req.regs.coppa = 1 and req.regs.gdpr = 0 and Instr(1,FormatJson(req),"omit") = 0, "privacy")
    raf = FakeRaf()
    f = Fixture()
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(result.status = "breakEnded" and result.displayed and result.resumeContent, "play")
    AssertThat(raf.markup = f.xml and not raf.fallback and raf.retries = 1 and raf.limited, "RAF input")
    AssertThat(raf.genre = "Cars" and raf.kids and raf.seconds = 1200 and raf.contentId = "007", "RAF content")
    raf.handler(raf.state, "Impression", {})
    AssertThat(not raf.state.active and raf.state.billing = invalid, "deactivate shared callback")
    AssertThat(f.notices.Join(",") = "https://ads.example/win,https://ads.example/bill", "billing exactly once")
    AssertThat(not CreateObject("roFileSystem").Exists(raf.path), "temporary file removed")
    f = Fixture()
    f.events = []
    f.resume = false
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(result.status = "dismissed" and not result.resumeContent and f.notices.Count() = 1, "Back before playback")
    f = Fixture()
    f.bid.Delete("adm")
    f.response = FormatJson({id: "r", seatbid: [{bid: [f.bid]}]})
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(f.gets.Count() = 1 and f.notices.Count() = 1 and result.displayed, "nurl markup fetched once")
    f = Fixture()
    for each body in ["", "{}", "not json", FormatJson({id: "r", seatbid: []}), FormatJson({id: "r", seatbid: [{bid: [f.bid, f.bid]}]})]
        f.response = body
        result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
        AssertThat(not f.shown and f.notices.Count() = 0 and result.resumeContent, "reject invalid winner")
    end for
    f = Fixture()
    broken = FakeRaf()
    broken.setTrackingCallback = sub(callback, state)
        throw "RAF setup failed"
    end sub
    result = EngageRokuRun(options, {}, broken, "r", "i", MockHttp)
    AssertThat(result.status = "error" and result.resumeContent and not f.shown, "RAF exception")
    AssertThat(not CreateObject("roFileSystem").Exists(raf.path), "clean up on exception")
    f.events = ["Error", "Start"]
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(result.status = "error" and f.notices.Count() = 1 and not result.displayed, "no billing on error")
    f = Fixture()
    f.bid.apis = [7]
    f.response = FormatJson({id: "r", seatbid: [{bid: [f.bid]}]})
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(result.status = "error" and not f.shown and f.notices.Count() = 0, "reject required OM")
    for each bad in [{impid:"other"}, {price:-1}, {exp:0}, {adm:"<VAST>"}, {burl:"http://ads.example/bill"}]
        f = Fixture()
        f.bid.Append(bad)
        f.response = FormatJson({id: "r", seatbid: [{bid: [f.bid]}]})
        result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
        AssertThat(result.status = "error" and not f.shown and f.notices.Count() = 0, "invalid bid")
    end for
    f = Fixture()
    options.protocol = "vast"
    options.endpoint = "https://ads.example/tag?type=[DEVICETYPE]&id=[CONTENTID]&cat=[CONTENTCAT]&uri=[CONTENTURI]"
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(result.displayed and f.notices.Count() = 0, "direct VAST")
    AssertThat(f.gets[0] = "https://ads.example/tag?type=3&id=example.org%20007&cat=8%2C16", "macros")
    options.Delete("contentMetadata")
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(f.gets[1] = "https://ads.example/tag?type=3" and raf.contentId = "" and raf.seconds = invalid, "clear previous metadata")
    tag = EngageRokuTag("https://ads.example/v?id=%5bCONTENTID%5d&keep=yes", {id:"[DEVICETYPE]", idRegistry:"pub"})
    AssertThat(tag = "https://ads.example/v?id=pub%20%5BDEVICETYPE%5D&keep=yes", "expand template once")
    options.testMode = true
    for each protocol in ["openrtb26", "vast"]
        options.protocol = protocol
        f = Fixture()
        raf = FakeRaf()
        result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
        AssertThat(result.displayed and result.status = "breakEnded", "test mode display")
        AssertThat(raf.path = invalid and raf.markup = invalid, "test mode bypass RAF getAds")
        AssertThat(f.notices.Count() = 0 and f.gets.Count() = 0 and f.request = invalid, "test mode isolation")
        testAd = f.pods[0].ads[0]
        AssertThat(testAd.duration = 8 and Instr(1, testAd.streams[0].url, "engage-test.mp4") > 0, "test media")
        AssertThat(testAd.tracking.Count() = 2 and testAd.tracking[0].event = "Impression", "sample tracking")
    end for
    options.testMode = "true"
    f = Fixture()
    result = EngageRokuRun(options, {}, raf, "r", "i", MockHttp)
    AssertThat(result.status = "error" and f.gets.Count() = 0, "invalid flag never uses production")
    print "PASS Engage Roku adapter"
end sub
