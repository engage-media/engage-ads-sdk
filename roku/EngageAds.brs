' Engage Roku preview. Run on the main BrightScript thread or a Task, never on the render thread.
' The caller supplies its Roku_Ads() instance and a persistent SceneGraph view.
function EngageRokuShowBreak(options as object, view as object, raf as object) as object
    device = CreateObject("roDeviceInfo")
    return EngageRokuRun(options, view, raf, device.GetRandomUUID(), device.GetRandomUUID(), EngageRokuHttp)
end function

function EngageRokuText(value as dynamic) as string
    if type(value) = "String" or type(value) = "roString" then return value.Trim()
    return ""
end function

function EngageRokuList(items as dynamic) as object
    result = []
    if type(items) <> "roArray" then return result
    for each item in items
        value = EngageRokuText(item)
        if value <> "" then result.Push(value)
    end for
    return result
end function

function EngageRokuInt(value as dynamic) as boolean
    return type(value) = "Integer" or type(value) = "roInt" or type(value) = "roInteger"
end function

function EngageRokuBit(value as dynamic) as dynamic
    if type(value) <> "Boolean" and type(value) <> "roBoolean" then return invalid
    if value then return 1
    return 0
end function

function EngageRokuContent(data as dynamic) as object
    fields = {}
    if type(data) <> "roAssociativeArray" then return fields
    for each key in ["id", "title", "series", "season", "genre", "artist", "album", "url", "contentrating"]
        value = EngageRokuText(data[key])
        if value <> "" then fields[key] = value
    end for
    for each key in ["network", "channel", "producer"]
        if type(data[key]) = "roAssociativeArray"
            source = {}
            for each field in ["id", "name", "domain"]
                value = EngageRokuText(data[key][field])
                if value <> "" then source[field] = value
            end for
            if source.Count() > 0 then fields[key] = source
        end if
    end for
    language = EngageRokuText(data.language)
    if CreateObject("roRegex", "^[a-z]{2}$", "i").IsMatch(language)
        fields.language = LCase(language)
    else if CreateObject("roRegex", "^[a-z]{2,8}(-[a-z0-9]{1,8})*$", "i").IsMatch(language)
        fields.langb = language
    end if
    numbers = {episode: data.episode, len: data.lengthSeconds, prodq: data.productionQuality, context: data.context}
    for each key in numbers
        if EngageRokuInt(numbers[key])
            if numbers[key] >= 0 and (key <> "context" or numbers[key] > 0) then fields[key] = numbers[key]
        end if
    end for
    for each key in ["livestream", "realtime", "firstbroadcast"]
        flag = EngageRokuBit(data[key])
        if flag <> invalid then fields[key] = flag
    end for
    words = EngageRokuList(data.keywords)
    if words.Count() > 0 then fields.keywords = words.Join(",")
    categories = EngageRokuList(data.categories)
    category = EngageRokuText(data.category)
    if category <> "" then categories.Unshift(category)
    if categories.Count() > 0
        fields.cat = []
        seen = {}
        for each category in categories
            if not seen.DoesExist(category) then fields.cat.Push(category)
            seen[category] = true
        end for
        if EngageRokuInt(data.categoryTaxonomy)
            if data.categoryTaxonomy > 0 then fields.cattax = data.categoryTaxonomy
        end if
    end if
    return fields
end function

function EngageRokuPrivacy(options as object) as object
    if type(options.privacy) = "roAssociativeArray" then return options.privacy
    return {}
end function

function EngageRokuRequest(options as object, requestId as string, impId as string) as dynamic
    if type(options.app) <> "roAssociativeArray" then return invalid
    bundle = EngageRokuText(options.app.bundle)
    title = EngageRokuText(options.app.name)
    placement = EngageRokuText(options.placementId)
    if bundle = "" or title = "" or placement = "" then return invalid
    app = {id: bundle, bundle: bundle, name: title}
    store = EngageRokuText(options.app.storeUrl)
    if store <> "" then app.storeurl = store
    publisher = EngageRokuText(options.app.publisherId)
    if publisher <> "" then app.publisher = {id: publisher}
    program = EngageRokuContent(options.contentMetadata)
    if program.Count() > 0 then app.content = program
    delay = options.startDelay
    if delay = invalid then delay = 0
    if not EngageRokuInt(delay) then return invalid
    if delay < -2 then return invalid
    video = {mimes: ["video/mp4"], protocols: [2, 3, 5, 6], linearity: 1, plcmt: 1, skip: 0, startdelay: delay, maxseq: 1}
    if options.width <> invalid or options.height <> invalid
        if not EngageRokuInt(options.width) or not EngageRokuInt(options.height) then return invalid
        if options.width <= 0 or options.height <= 0 then return invalid
        video.w = options.width
        video.h = options.height
    end if
    impression = {id: impId, tagid: placement, secure: 1, video: video}
    request = {id: requestId, at: 1, tmax: 5000, app: app, imp: [impression], device: {devicetype: 3, make: "Roku", os: "Roku OS", js: 0, lmt: 1}}
    privacy = EngageRokuPrivacy(options)
    regs = {}
    gdpr = EngageRokuBit(privacy.gdprApplies)
    if gdpr <> invalid then regs.gdpr = gdpr
    coppa = EngageRokuBit(privacy.childDirected)
    if coppa <> invalid then regs.coppa = coppa
    if EngageRokuText(privacy.usPrivacy) <> "" then regs.us_privacy = privacy.usPrivacy
    if EngageRokuText(privacy.gpp) <> "" then regs.gpp = privacy.gpp
    if type(privacy.gppSid) = "roArray"
        sections = []
        for each section in privacy.gppSid
            if not EngageRokuInt(section) then return invalid
            if section < 0 then return invalid
            sections.Push(section)
        end for
        if sections.Count() > 0 then regs.gpp_sid = sections
    end if
    if regs.Count() > 0 then request.regs = regs
    if EngageRokuText(privacy.consentString) <> "" then request.user = {consent: privacy.consentString}
    return request
end function

function EngageRokuHttps(value as dynamic) as boolean
    url = EngageRokuText(value)
    return CreateObject("roRegex", "^https://[a-z0-9.-]+(:[0-9]+)?([/?][^\s]*)?$", "i").IsMatch(url) and Instr(1, url, "${") = 0
end function

' All transfers run on the calling Task. Keep notices alive until RAF returns.
function EngageRokuHttp(url as string, body as dynamic, notice as boolean) as dynamic
    if not EngageRokuHttps(url) then return invalid
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.SetUrl(url)
    if body = invalid
        started = transfer.AsyncGetToString()
    else
        if Len(body) > 1048576 then return invalid
        transfer.AddHeader("Content-Type", "application/json")
        transfer.AddHeader("X-OpenRTB-Version", "2.6")
        started = transfer.AsyncPostFromString(body)
    end if
    if not started then return invalid
    if notice then return {transfer: transfer, port: port}
    message = wait(5000, port)
    if type(message) <> "roUrlEvent"
        transfer.AsyncCancel()
        return invalid
    end if
    status = message.GetResponseCode()
    if status = 204 then return ""
    if status < 200 or status >= 300 then return invalid
    result = message.GetString()
    if Len(result) > 2097152 then return invalid
    return result
end function

function EngageRokuWinner(response as dynamic, request as object) as object
    failure = {status: "error"}
    empty = {status: "noFill"}
    if type(response) <> "roAssociativeArray" then return failure
    if response.id <> request.id then return failure
    if response.seatbid = invalid then return empty
    if type(response.seatbid) <> "roArray" then return failure
    winner = invalid
    for each seat in response.seatbid
        if type(seat) <> "roAssociativeArray" then return failure
        if type(seat.bid) <> "roArray" then return failure
        for each candidate in seat.bid
            if winner <> invalid or type(candidate) <> "roAssociativeArray" then return failure
            winner = candidate
        end for
    end for
    if winner = invalid then return empty
    if winner.impid <> request.imp[0].id or EngageRokuText(winner.id) = "" then return failure
    if winner.api <> invalid then return failure
    if winner.apis <> invalid
        if type(winner.apis) <> "roArray" then return failure
        if winner.apis.Count() > 0 then return failure
    end if
    priceType = type(winner.price)
    if not EngageRokuInt(winner.price) and priceType <> "Float" and priceType <> "roFloat"
        if priceType <> "Double" and priceType <> "roDouble" then return failure
    end if
    if winner.price < 0 then return failure
    if winner.exp <> invalid
        if not EngageRokuInt(winner.exp) then return failure
        if winner.exp <= 0 then return failure
    end if
    for each key in ["nurl", "burl"]
        if winner[key] <> invalid
            if not EngageRokuHttps(winner[key]) then return failure
        end if
    end for
    if winner.adm <> invalid and EngageRokuText(winner.adm) = "" then return failure
    if winner.adm = invalid and winner.nurl = invalid then return failure
    return {status: "winner", bid: winner}
end function

function EngageRokuVast(markup as dynamic) as string
    xml = EngageRokuText(markup)
    if xml = "" or Len(xml) > 1048576 then return "error"
    if CreateObject("roRegex", "<!(DOCTYPE|ENTITY)", "i").IsMatch(xml) then return "error"
    root = CreateObject("roXMLElement")
    if not root.Parse(xml) then return "error"
    if root.GetName() <> "VAST" then return "error"
    ads = root.GetNamedElements("Ad")
    if ads.Count() = 0 then return "noFill"
    if ads.Count() <> 1 then return "error"
    ad = ads[0]
    if ad.GetNamedElements("InLine").Count() + ad.GetNamedElements("Wrapper").Count() <> 1 then return "error"
    return "ready"
end function

' Replace query values only. Never append routing parameters or the source media URL automatically.
function EngageRokuTag(endpoint as string, metadata as dynamic) as string
    start = Instr(1, endpoint, "?")
    if start = 0 then return endpoint
    fields = EngageRokuContent(metadata)
    values = {DEVICETYPE: "3", CONTENTID: "", CONTENTURI: EngageRokuText(fields.url), CONTENTCAT: ""}
    if fields.id <> invalid
        registry = EngageRokuText(metadata.idRegistry)
        if registry <> "" then values.CONTENTID = registry + " " + fields.id
    end if
    if fields.cattax = 2 or fields.cattax = 5 or fields.cattax = 6 then values.CONTENTCAT = fields.cat.Join(",")
    macro = CreateObject("roRegex", "(\[|%5[Bb])(DEVICETYPE|CONTENTID|CONTENTURI|CONTENTCAT)(\]|%5[Dd])", "")
    parts = []
    encoder = CreateObject("roUrlTransfer")
    for each pair in Mid(endpoint, start + 1).Split("&")
        separator = Instr(1, pair, "=")
        include = true
        if separator > 0
            raw = Mid(pair, separator + 1)
            expanded = ""
            ' Walk the template once. Never interpret an escaped catalog value as another macro.
            for each token in macro.MatchAll(raw)
                replacement = values[token[2]]
                if replacement = "" then include = false
                matchOffset = Instr(1, raw, token[0])
                expanded = expanded + Left(raw, matchOffset - 1) + encoder.Escape(replacement)
                raw = Mid(raw, matchOffset + Len(token[0]))
            end for
            pair = Left(pair, separator) + expanded + raw
        end if
        if include then parts.Push(pair)
    end for
    if parts.Count() = 0 then return Left(endpoint, start - 1)
    return Left(endpoint, start) + parts.Join("&")
end function

sub EngageRokuTracking(state = invalid as dynamic, eventType = invalid as dynamic, ctx = invalid as dynamic)
    if state = invalid then return
    if not state.active then return
    eventName = LCase(EngageRokuText(eventType))
    if eventName = "error" then state.failed = true
    if state.failed or state.displayed then return
    if eventName <> "impression" and eventName <> "start" then return
    state.displayed = true
    if state.billing <> invalid
        send = state.send
        state.billTransfer = send(state.billing, invalid, true)
    end if
end sub

' Construct the test pod directly. GetAds could request network backfill on parse failure.
function EngageRokuTestPods() as object
    base = "https://cdn.jsdelivr.net/gh/engage-media/engage-ads-sdk@c715e557f4aa78691143cf482793c2c516aa8cba/contracts/fixtures/media/"
    stream = {url: base + "engage-test.mp4", bitrate: 57, width: 1280, height: 720, mimeType: "video/mp4"}
    tracking = [
        {event: "Impression", url: base + "event.png?impression", triggered: false}
        {event: "Complete", url: base + "event.png?complete", triggered: false}
    ]
    ad = {duration: 8.0, streamFormat: "mp4", adServer: "Engage Test", adId: "engage-test",
        adTitle: "Test ad", streams: [stream], tracking: tracking}
    return [{viewed: false, renderSequence: "preroll", duration: 8.0, tracking: [], ads: [ad]}]
end function

function EngageRokuRun(options as object, view as object, raf as object, requestId as string, impId as string, send as function) as object
    failure = {status: "error", resumeContent: true, displayed: false}
    noFill = {status: "noFill", resumeContent: true, displayed: false}
    file = "tmp:/engage-" + requestId + ".xml"
    state = {active: false, failed: false, displayed: false, billing: invalid, send: send}
    result = failure
    installed = false
    try
        testMode = false
        if options.DoesExist("testMode")
            if EngageRokuBit(options.testMode) = invalid then return failure
            testMode = options.testMode
        end if
        if not testMode and not EngageRokuHttps(options.endpoint) then return failure
        protocol = EngageRokuText(options.protocol)
        timer = CreateObject("roTimespan")
        bid = invalid
        if testMode
            pods = EngageRokuTestPods()
        else if protocol = "openrtb26" or protocol = ""
            request = EngageRokuRequest(options, requestId, impId)
            if request = invalid then return failure
            response = send(options.endpoint, FormatJson(request), false)
            if response = invalid then return failure
            if response = "" then return noFill
            if Left(response.Trim(), 1) <> "{" then return failure
            selection = EngageRokuWinner(ParseJson(response), request)
            if selection.status = "noFill" then return noFill
            if selection.status <> "winner" then return failure
            bid = selection.bid
            state.billing = bid.burl
            markup = bid.adm
            if markup = invalid then markup = send(bid.nurl, invalid, false)
        else if protocol = "vast"
            markup = send(EngageRokuTag(options.endpoint, options.contentMetadata), invalid, false)
        else
            return failure
        end if
        if not testMode
            if markup = invalid then return failure
            if markup = "" then return noFill
            validation = EngageRokuVast(markup)
            if validation = "noFill" then return noFill
            if validation <> "ready" then return failure
            if not WriteAsciiFile(file, markup) then return failure
            installed = true
        end if
        privacy = EngageRokuPrivacy(options)
        content = {}
        if not testMode then content = EngageRokuContent(options.contentMetadata)
        raf.SetAdPrefs(false, 1)
        raf.SetLimitAdTracking(true)
        raf.SetContentId(EngageRokuText(content.id))
        raf.SetContentGenre(EngageRokuText(content.genre), EngageRokuBit(privacy.childDirected) = 1)
        if content.len <> invalid
            raf.SetContentLength(content.len)
        else
            raf.SetContentLength()
        end if
        raf.SetTrackingCallback(EngageRokuTracking, state)
        if not testMode
            raf.SetAdUrl(file)
            pods = raf.GetAds()
        end if
        result = EngageRokuRender(raf, view, pods, state, timer, bid)
    catch err
        result = failure
        result.displayed = state.displayed
    end try
    ' RAF can retain this object after a break. Make late callbacks inert
    ' and release notice URLs and transfer handles, even if RAF failed.
    state.active = false
    state.billing = invalid
    state.winTransfer = invalid
    state.billTransfer = invalid
    if installed then DeleteFile(file)
    return result
end function

function EngageRokuRender(raf as object, view as object, pods as dynamic, state as object, timer as object, bid as dynamic) as object
    noFill = {status: "noFill", resumeContent: true, displayed: false}
    failure = {status: "error", resumeContent: true, displayed: false}
    if pods = invalid then return noFill
    if type(pods) <> "roArray" then return failure
    if pods.Count() = 0 then return noFill
    if pods.Count() <> 1 then return failure
    if type(pods[0].ads) <> "roArray" then return failure
    if pods[0].ads.Count() = 0 then return noFill
    if pods[0].ads.Count() <> 1 then return failure
    if bid <> invalid
        if bid.exp <> invalid
            if timer.TotalMilliseconds() / 1000 >= bid.exp then return failure
        end if
        if bid.adm <> invalid and bid.nurl <> invalid
            send = state.send
            state.winTransfer = send(bid.nurl, invalid, true)
        end if
    end if
    state.active = true
    resume = raf.ShowAds(pods, invalid, view)
    state.active = false
    status = "breakEnded"
    if state.failed or not state.displayed then status = "error"
    if not resume then status = "dismissed"
    return {status: status, resumeContent: resume, displayed: state.displayed}
end function
