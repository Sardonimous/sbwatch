' =====================================================================
' Movies & Series with resume (included by MainScene; shares its "m")
'
'  mode      m.mode = "live" | "vod" (Movies) | "series"
'  lists     m.listKind = channels | movies | series | seasons | episodes | continue
'  nav       m.navStack remembers the list above when drilling into
'            series -> seasons -> episodes (Back pops it)
'  resume    registry key "resume": newest first, max 40 entries / 9 KB
'            { k:"m123"|"e456", p:position s, d:duration s, t:time, n:title,
'              i:icon, x:ext, id, ty:"m"|"e", sid:series id, se:season }
' =====================================================================

sub vodInit()
    m.mode = regRead("mode")
    if m.mode <> "vod" and m.mode <> "series" then m.mode = "live"
    m.listKind = "channels"
    m.navStack = []
    m.detailOpen = false
    m.detail = invalid
    m.detActs = []
    m.vodPlaying = false
    m.vodStarted = false
    m.vodFailed = false
    m.nextPending = invalid
    m.nextCount = 0
    m.nextTimer = m.top.findNode("nextTimer")
    m.nextTimer.observeField("fire", "onNextTimer")
    m.vod = invalid
    m.seriesData = invalid
    m.pendingItem = invalid
    m.vodListIdx = -1
    m.vodStartAt = 0
    m.infoCache = {}
    m.infoPending = {}
    m.itemMenuIdx = 0
    m.menuActs = []
    m.titleLbl = m.top.findNode("title")
    m.vodPoster = m.top.findNode("vodPoster")
    m.vodInfo = m.top.findNode("vodInfo")
    m.detGroup = m.top.findNode("detailView")
    m.detPoster = m.top.findNode("detPoster")
    m.detTitle = m.top.findNode("detTitle")
    m.detMeta = m.top.findNode("detMeta")
    m.detPlot = m.top.findNode("detPlot")
    m.detCast = m.top.findNode("detCast")
    m.detTech = m.top.findNode("detTech")
    m.detActions = m.top.findNode("detActions")
    m.detActions.observeField("itemSelected", "onDetAction")
    m.resumeTimer = m.top.findNode("resumeTimer")
    m.resumeTimer.observeField("fire", "onResumeTimer")
    updateTitle()
end sub

function modeName() as String
    if m.mode = "vod" then return "Movies"
    if m.mode = "series" then return "Series"
    return "Live TV"
end function

function categoriesAction() as String
    if m.mode = "vod" then return "get_vod_categories"
    if m.mode = "series" then return "get_series_categories"
    return "get_live_categories"
end function

function filterKey() as String
    if m.mode = "live" then return "catfilter"
    return "catfilter_" + m.mode
end function

function kindNoun(kind as String) as String
    if kind = "vod" then return "movies"
    if kind = "series" then return "series"
    return "channels"
end function

function listNoun() as String
    lk = m.listKind
    if lk = "movies" then return "movies"
    if lk = "series" then return "series"
    if lk = "seasons" then return "seasons"
    if lk = "episodes" then return "episodes"
    if lk = "continue" then return "titles"
    return "channels"
end function

sub updateTitle()
    m.titleLbl.text = "SBWatch - " + modeName()
end sub

' ---------------------------------------------------------------------
' Mode switch (Live TV / Movies / Series)
' ---------------------------------------------------------------------

sub openModeMenu()
    dlg = CreateObject("roSGNode", "StandardMessageDialog")
    dlg.title = "Browse"
    dlg.message = ["Currently: " + modeName()]
    dlg.buttons = ["Live TV", "Movies", "Series"]
    dlg.observeField("buttonSelected", "onModeMenu")
    m.modeDlg = dlg
    m.top.dialog = dlg
end sub

sub onModeMenu(event as Object)
    idx = event.getData()
    m.modeDlg.close = true
    newMode = "live"
    if idx = 1 then newMode = "vod"
    if idx = 2 then newMode = "series"
    if newMode = m.mode then return
    switchMode(newMode)
end sub

sub switchMode(newMode as String)
    m.mode = newMode
    regWrite("mode", newMode)
    refreshFavIds()
    m.navStack = []
    m.seriesData = invalid
    m.curCat = ""
    m.listKind = "channels"
    m.allCats = []
    m.chList.content = invalid
    m.shownCat = ""
    setRtl(m.chName, "", "font:MediumBoldSystemFont", 28, 0)
    setLogo(m.chLogo, "")
    m.vodPoster.visible = false
    m.vodInfo.visible = false
    m.epgList.visible = false
    m.epgText.visible = false
    updateTitle()
    showStatus("Loading " + modeName() + " categories ...", 0)
    runTask("categories", apiUrl(categoriesAction(), ""), "", "onCategories")
end sub

' ---------------------------------------------------------------------
' Category selection in Movies / Series
' ---------------------------------------------------------------------

sub vodCatSelected(cat as Object)
    if cat.id = "__fav" then
        node = nodeFromList(loadList(favKey()))
        if m.mode = "vod" then
            m.listKind = "movies"
            decorateResume(node, "m")
        else
            m.listKind = "series"
        end if
        showChannels(node, "No favorites yet. Press A on a title to add one.")
    else if cat.id = "__cont" then
        m.listKind = "continue"
        showChannels(continueNode(), "Nothing to continue yet. Stop a movie or episode part-way and it will appear here.")
    else if m.mode = "vod" then
        m.listKind = "movies"
        showStatus("Loading movies ...", 0)
        runTask("streams", apiUrl("get_vod_streams", "&category_id=" + urlEnc(cat.id)), cat.id, "onStreams")
    else
        m.listKind = "series"
        showStatus("Loading series ...", 0)
        runTask("series", apiUrl("get_series", "&category_id=" + urlEnc(cat.id)), cat.id, "onStreams")
    end if
end sub

sub vodSelected(idx as Integer)
    c = m.chList.content
    if c = invalid then return
    item = c.getChild(idx)
    if item = invalid then return
    lk = m.listKind
    if lk = "movies" then
        openMovie(item)
    else if lk = "series" then
        openSeries(item)
    else if lk = "seasons" then
        openSeason(item)
    else if lk = "episodes" then
        openEpisode(item)
    else if lk = "continue" then
        openContinue(item)
    end if
end sub

' title without the "   (resume 12:34)" suffix and without a search-result category tag
function baseTitle(item as Object) as String
    t = chanName(item)
    p = Instr(1, t, "   (resume ")
    if p > 0 then t = Left(t, p - 1)
    return t
end function

' ---------------------------------------------------------------------
' Right-hand panel for Movies / Series
' ---------------------------------------------------------------------

sub updateVodPanel(item as Object)
    m.epgText.visible = false
    m.epgList.visible = false

    lk = m.listKind
    ic = item.HDPosterUrl
    if ic = invalid then ic = ""

    ' Search results carry no poster: look the title up (cached) while it is highlighted
    info = invalid
    wantInfo = false
    if lk = "movies" or lk = "series" then
        ck = m.mode + ":" + item.id
        if m.infoCache.DoesExist(ck) then
            info = m.infoCache[ck]
            if ic = "" then ic = info.image
        else if ic = "" then
            wantInfo = true
            requestPanelInfo(item)
        end if
    end if
    setLogo(m.vodPoster, ic)

    key = ""
    if lk = "movies" then key = "m" + item.id
    if lk = "episodes" then key = "e" + item.id
    if lk = "continue" then key = nodeStr(item, "rkey")

    nl = Chr(10)
    txt = ""
    rating = nodeStr(item, "rating")
    if (rating = "" or rating = "0") and info <> invalid then rating = info.rating
    if rating <> "" and rating <> "0" then txt = "Rating: " + rating + nl
    if lk = "series" then
        wt = watchedTotal(item.id)
        if wt > 0 then txt = txt + "Watched: " + wt.ToStr() + " episodes" + nl
    end if
    if info <> invalid then
        meta = info.year
        if info.dur > 0 then meta = joinMeta(meta, fmtDur(info.dur))
        if info.genre <> "" then meta = joinMeta(meta, info.genre)
        if meta <> "" then txt = txt + meta + nl
        if info.vinfo <> "" or info.ainfo <> "" then txt = txt + "Video " + info.vinfo + "   Audio " + info.ainfo + nl
        pw = audioWarn(info.ainfo)
        if pw <> "" then txt = txt + "No sound expected: Roku cannot play " + info.ainfo + nl
    end if
    if info = invalid and lk <> "episodes" and lk <> "seasons" then
        imeta = nodeStr(item, "year")
        g = nodeStr(item, "genre")
        if g <> "" then imeta = joinMeta(imeta, g)
        if imeta <> "" then txt = txt + imeta + nl
    end if
    if lk = "episodes" then
        dur = Int(Val(nodeStr(item, "dur")))
        if dur > 0 then txt = txt + fmtDur(dur) + nl
    end if
    e = invalid
    if key <> "" then e = resumeFor(key)
    if e <> invalid then txt = txt + "Resume at " + fmtDur(e.p) + " of " + fmtDur(e.d) + nl
    plot = nodeStr(item, "plot")
    if plot = "" and info <> invalid then plot = info.plot
    ' episodes and seasons without their own description show the series description
    if plot = "" and m.seriesData <> invalid and (lk = "seasons" or lk = "episodes") then plot = m.seriesData.plot
    if Len(plot) > 330 then plot = Left(plot, 327) + "..."
    if plot <> "" then txt = txt + nl + plot + nl
    if wantInfo then txt = txt + nl + "Loading details ..." + nl
    if lk = "series" then
        txt = txt + nl + "OK: open series"
    else if lk = "seasons" then
        txt = txt + nl + "OK: open season"
    else
        txt = txt + nl + "OK: details and play"
    end if
    setRtl(m.vodInfo, txt, "font:SmallSystemFont", 24, 34)
    m.vodInfo.visible = true
end sub

' ---------------------------------------------------------------------
' Movies: details come from get_vod_info
' ---------------------------------------------------------------------

sub openMovie(item as Object)
    m.pendingItem = item
    showStatus("Loading details ...", 0)
    runTask("vodinfo", apiUrl("get_vod_info", "&vod_id=" + urlEnc(item.id)), item.id, "onVodInfo")
end sub

sub onVodInfo(event as Object)
    t = event.getRoSGNode()
    if t.state <> "stop" then return
    item = m.pendingItem
    if item = invalid then return
    if t.param <> item.id then return
    hideStatus()

    d = t.data
    if t.errorMsg <> "" or d = invalid then
        d = { name: "", plot: "", cast: "", director: "", genre: "", year: "", rating: "", dur: 0, ext: "", image: "" }
        showStatus("Could not load movie details - trying to play anyway", 3)
    end if

    ext = d.ext
    if ext = "" then ext = "mp4"
    icon = d.image
    if icon = "" and item.HDPosterUrl <> invalid then icon = item.HDPosterUrl

    meta = ""
    if d.year <> "" then meta = d.year
    if d.rating <> "" and d.rating <> "0" then meta = joinMeta(meta, "Rating " + d.rating)
    if d.dur > 0 then meta = joinMeta(meta, fmtDur(d.dur))
    if d.genre <> "" then meta = joinMeta(meta, d.genre)
    cast = ""
    if d.director <> "" then cast = "Director: " + d.director
    if d.cast <> "" then cast = joinMeta(cast, "Cast: " + d.cast)

    openDetail({ kind: "movie", key: "m" + item.id, id: item.id, title: baseTitle(item), icon: icon, ext: ext, plot: d.plot, meta: meta, cast: cast, dur: d.dur, sid: "", season: 0, vinfo: d.vinfo, ainfo: d.ainfo })
end sub

function joinMeta(a as String, b as String) as String
    if a = "" then return b
    return a + "     " + b
end function

' ---------------------------------------------------------------------
' Series -> seasons -> episodes
' ---------------------------------------------------------------------

sub openSeries(item as Object)
    m.pendingItem = item
    showStatus("Loading series ...", 0)
    runTask("seriesinfo", apiUrl("get_series_info", "&series_id=" + urlEnc(item.id)), item.id, "onSeriesInfo")
end sub

sub onSeriesInfo(event as Object)
    t = event.getRoSGNode()
    if t.state <> "stop" then return
    item = m.pendingItem
    if item = invalid then return
    if t.param <> item.id then return

    d = t.data
    if t.errorMsg <> "" or d = invalid then
        showStatus("Could not load the series: " + t.errorMsg, 5)
        return
    end if
    if d.seasons.Count() = 0 then
        showStatus("This series has no episodes listed", 4)
        return
    end if
    d.id = item.id
    if d.name = "" then d.name = baseTitle(item)
    if d.cover = "" and item.HDPosterUrl <> invalid then d.cover = item.HDPosterUrl
    m.seriesData = d

    pushNav()
    if d.seasons.Count() = 1 then
        showEpisodes(d.seasons[0])
    else
        m.listKind = "seasons"
        snode = seasonsNode(d)
        showChannels(snode, "No seasons found.")
        fs = firstUnwatchedIndex(snode)
        if fs > 0 then m.chList.jumpToItem = fs
    end if
end sub

function seasonsNode(d as Object) as Object
    items = []
    for each s in d.seasons
        total = s.eps.Count()
        wc = watchedAmong(d.id, s)
        word = "Season " + s.num.ToStr()
        if s.num = 0 then word = "Specials"
        label = word + "   (" + total.ToStr() + " episodes"
        if wc > 0 then label = label + ", " + wc.ToStr() + " watched"
        label = label + ")"
        flag = 0
        if total > 0 and wc >= total then flag = 1
        icon = s.cover
        if icon = "" then icon = d.cover
        items.push({ id: "s" + s.num.ToStr(), title: label, HDPosterUrl: icon, watched: flag })
    end for
    root = CreateObject("roSGNode", "ContentNode")
    root.update({ children: items }, true)
    return root
end function

sub openSeason(item as Object)
    d = m.seriesData
    if d = invalid then return
    num = Int(Val(Mid(item.id, 2)))
    for each s in d.seasons
        if s.num = num then
            pushNav()
            showEpisodes(s)
            return
        end if
    end for
end sub

sub showEpisodes(season as Object)
    d = m.seriesData
    items = []
    for each ep in season.eps
        et = ep.title
        if et = "" then et = "Episode " + ep.num.ToStr()
        img = ep.image
        if img = "" then img = d.cover
        items.push({ id: ep.id, title: "E" + two(ep.num) + "   " + et, HDPosterUrl: img, ext: ep.ext, dur: ep.dur, plot: ep.plot, season: season.num, epnum: ep.num, et: et, watched: 0 })
    end for
    root = CreateObject("roSGNode", "ContentNode")
    root.update({ children: items }, true)
    decorateResume(root, "e")
    decorateWatched(root, d.id)
    m.listKind = "episodes"
    showChannels(root, "No episodes found.")
    ' open at the first episode that has not been watched yet
    fi = firstUnwatchedIndex(root)
    if fi > 0 then m.chList.jumpToItem = fi
end sub

function episodeDetail(ep as Object, sNum as Integer) as Object
    d = m.seriesData
    et = ep.title
    if et = "" then et = "Episode " + ep.num.ToStr()
    ext = ep.ext
    if ext = "" then ext = "mp4"
    icon = ep.image
    if icon = "" then icon = d.cover
    meta = "Season " + sNum.ToStr() + "     Episode " + ep.num.ToStr()
    if ep.dur > 0 then meta = joinMeta(meta, fmtDur(ep.dur))
    return { kind: "episode", key: "e" + ep.id, id: ep.id, title: d.name + "  -  S" + two(sNum) + "E" + two(ep.num) + "  " + et, icon: icon, ext: ext, plot: ep.plot, meta: meta, cast: "", dur: ep.dur, sid: d.id, season: sNum, epnum: ep.num, vinfo: ep.vinfo, ainfo: ep.ainfo }
end function

function episodeFromItem(item as Object) as Object
    d = m.seriesData
    if d = invalid then return invalid
    sNum = Int(Val(nodeStr(item, "season")))
    for each s in d.seasons
        if s.num = sNum then
            for each ep in s.eps
                if ep.id = item.id then return episodeDetail(ep, sNum)
            end for
        end if
    end for
    return invalid
end function

sub openEpisode(item as Object)
    ed = episodeFromItem(item)
    if ed <> invalid then openDetail(ed)
end sub

' the episode that follows ep (same season, else first of the next season)
function nextEpisode(cur as Object) as Object
    d = m.seriesData
    if d = invalid then return invalid
    if cur.kind <> "episode" or cur.sid <> d.id then return invalid
    for si = 0 to d.seasons.Count() - 1
        s = d.seasons[si]
        if s.num = cur.season then
            for i = 0 to s.eps.Count() - 1
                if s.eps[i].id = cur.id then
                    if i + 1 < s.eps.Count() then return episodeDetail(s.eps[i + 1], s.num)
                    if si + 1 < d.seasons.Count() then
                        ns = d.seasons[si + 1]
                        if ns.eps.Count() > 0 then return episodeDetail(ns.eps[0], ns.num)
                    end if
                    return invalid
                end if
            end for
        end if
    end for
    return invalid
end function

' ---------------------------------------------------------------------
' Navigation stack (series -> seasons -> episodes)
' ---------------------------------------------------------------------

sub pushNav()
    m.navStack.push({ node: m.chList.content, idx: m.chList.itemFocused, kind: m.listKind })
end sub

sub popNav()
    s = m.navStack.Pop()
    m.listKind = s.kind
    m.chList.content = s.node
    if s.idx > 0 then m.chList.jumpToItem = s.idx
    m.chList.setFocus(true)
    refreshResumeLabels()
    updateHint()
    scheduleEpg()
end sub

' ---------------------------------------------------------------------
' Detail screen: poster, text and Play / Resume / Start over
' ---------------------------------------------------------------------

sub openDetail(d as Object)
    m.detail = d
    setLogo(m.detPoster, d.icon)
    setRtl(m.detTitle, d.title, "font:LargeBoldSystemFont", 40, 42)
    m.detMeta.text = d.meta
    setRtl(m.detPlot, d.plot, "font:SmallSystemFont", 24, 95)
    setRtl(m.detCast, d.cast, "font:SmallestSystemFont", 20, 120)

    tech = ""
    if toS(d.vinfo) <> "" then tech = "Video: " + d.vinfo
    if toS(d.ainfo) <> "" then tech = joinMeta(tech, "Audio: " + d.ainfo)
    warn = audioWarn(toS(d.ainfo))
    if warn <> "" then
        tech = tech + Chr(10) + warn
        m.detTech.color = "0xFFD166FF"
    else
        m.detTech.color = "0x8A97A6FF"
    end if
    setRtl(m.detTech, tech, "font:SmallestSystemFont", 20, 0)

    fillDetActions(d, 0)
    hideStatus()
    m.detGroup.visible = true
    m.detailOpen = true
    m.detActions.setFocus(true)
end sub

sub fillDetActions(d as Object, keepIdx as Integer)
    e = resumeFor(d.key)
    labels = []
    m.detActs = []
    if e <> invalid then
        labels.push("Resume from " + fmtDur(e.p))
        m.detActs.push("resume")
        labels.push("Start over")
        m.detActs.push("start")
    else
        labels.push("Play")
        m.detActs.push("play")
    end if
    favLbl = "Add to favorites"
    if d.kind = "episode" then favLbl = "Add series to favorites"
    if isFav(favIdOfDetail(d)) then
        favLbl = "Remove from favorites"
        if d.kind = "episode" then favLbl = "Remove series from favorites"
    end if
    labels.push(favLbl)
    m.detActs.push("fav")
    if d.kind = "episode" and Int(Val(toS(d.epnum))) > 0 then
        wl = "Mark as watched"
        if isWatched(d.sid, d.season, d.epnum) then wl = "Mark as not watched"
        labels.push(wl)
        m.detActs.push("watch")
    end if

    items = []
    for each l in labels
        items.push({ title: l })
    end for
    node = CreateObject("roSGNode", "ContentNode")
    node.update({ children: items }, true)
    m.detActions.content = node
    if keepIdx > 0 then m.detActions.jumpToItem = keepIdx
end sub

sub closeDetail()
    m.detGroup.visible = false
    m.detailOpen = false
    m.chList.setFocus(true)
    updateHint()
end sub

sub onDetAction(event as Object)
    idx = event.getData()
    if idx < 0 or idx >= m.detActs.Count() then return
    act = m.detActs[idx]
    d = m.detail
    if act = "fav" then
        toggleFavDetail(d)
        fillDetActions(d, idx)
        return
    end if
    if act = "watch" then
        markWatched(d.sid, d.season, d.epnum, not isWatched(d.sid, d.season, d.epnum))
        fillDetActions(d, idx)
        refreshResumeLabels()
        return
    end if
    startAt = 0
    if act = "resume" then
        e = resumeFor(d.key)
        if e <> invalid then startAt = e.p - 5
        if startAt < 0 then startAt = 0
    end if
    closeDetail()
    startVod(d, startAt)
end sub

' ---------------------------------------------------------------------
' Continue watching + resume storage
' ---------------------------------------------------------------------

function loadResume() as Object
    s = regRead("resume")
    if s = "" then return []
    arr = ParseJson(s)
    if type(arr) <> "roArray" then return []
    return arr
end function

function resumeFor(key as String) as Object
    for each e in loadResume()
        if e.k = key then return e
    end for
    return invalid
end function

function resumeMap() as Object
    map = {}
    for each e in loadResume()
        map[e.k] = e
    end for
    return map
end function

sub removeResume(key as String)
    arr = loadResume()
    out = []
    for each e in arr
        if e.k <> key then out.push(e)
    end for
    if out.Count() <> arr.Count() then regWrite("resume", FormatJson(out))
end sub

sub putResume(d as Object, posn as Integer, dur as Integer)
    icon = d.icon
    if Len(icon) > 140 then icon = ""
    e = { k: d.key, p: posn, d: dur, t: nowSecs(), n: Left(d.title, 70), i: icon, x: d.ext, id: d.id, ty: "m", sid: "", se: 0, en: 0 }
    if d.kind = "episode" then
        e.ty = "e"
        e.sid = d.sid
        e.se = d.season
        e.en = Int(Val(toS(d.epnum)))
    end if
    out = [e]
    for each x in loadResume()
        if x.k <> d.key and out.Count() < 30 then out.push(x)
    end for
    js = FormatJson(out)
    while Len(js) > 5000 and out.Count() > 1
        out.Pop()
        js = FormatJson(out)
    end while
    regWrite("resume", js)
end sub

function continueNode() as Object
    want = "m"
    if m.mode = "series" then want = "e"
    items = []
    for each e in loadResume()
        if e.ty = want then
            items.push({ id: e.id, title: e.n + "   (resume " + fmtDur(e.p) + ")", HDPosterUrl: e.i, rkey: e.k })
        end if
    end for
    root = CreateObject("roSGNode", "ContentNode")
    root.update({ children: items }, true)
    return root
end function

sub openContinue(item as Object)
    e = resumeFor(nodeStr(item, "rkey"))
    if e = invalid then
        showStatus("That entry is no longer available", 3)
        return
    end if
    kind = "movie"
    if e.ty = "e" then kind = "episode"
    ext = e.x
    if ext = "" then ext = "mp4"
    openDetail({ kind: kind, key: e.k, id: e.id, title: e.n, icon: e.i, ext: ext, plot: "", meta: "Stopped at " + fmtDur(e.p) + " of " + fmtDur(e.d), cast: "", dur: e.d, sid: e.sid, season: e.se, epnum: Int(Val(toS(e.en))), vinfo: "", ainfo: "" })
end sub

' adds "   (resume 12:34)" to the titles of items that have saved progress
sub decorateResume(node as Object, prefix as String)
    map = resumeMap()
    if map.Count() = 0 then return
    for i = 0 to node.getChildCount() - 1
        ch = node.getChild(i)
        e = map[prefix + ch.id]
        if e <> invalid then ch.title = stripResume(ch.title) + "   (resume " + fmtDur(e.p) + ")"
    end for
end sub

function stripResume(t as String) as String
    p = Instr(1, t, "   (resume ")
    if p > 0 then return Left(t, p - 1)
    return t
end function

function cloneList(node as Object) as Object
    items = []
    for i = 0 to node.getChildCount() - 1
        ch = node.getChild(i)
        items.push(itemAA(ch))
    end for
    root = CreateObject("roSGNode", "ContentNode")
    root.update({ children: items }, true)
    return root
end function

' list items are not re-drawn when a title changes, so build a fresh node
sub refreshResumeLabels()
    c = m.chList.content
    if c = invalid then return
    lk = m.listKind
    if lk <> "movies" and lk <> "episodes" and lk <> "continue" then return
    idx = m.chList.itemFocused
    if idx < 0 then idx = 0
    if lk = "continue" then
        node = continueNode()
    else
        node = cloneList(c)
        pre = "m"
        if lk = "episodes" then pre = "e"
        decorateResume(node, pre)
        if lk = "episodes" and m.seriesData <> invalid then decorateWatched(node, m.seriesData.id)
    end if
    m.chList.content = node
    n = node.getChildCount()
    if idx >= n then idx = n - 1
    if idx > 0 then m.chList.jumpToItem = idx
end sub

' ---------------------------------------------------------------------
' Playback
' ---------------------------------------------------------------------

sub startVod(d as Object, startAt as Integer)
    cancelNext()
    m.vod = d
    m.vodPlaying = true
    m.vodStarted = false
    m.vodFailed = false
    m.vodStartAt = startAt
    seg = "movie"
    if d.kind = "episode" then seg = "series"
    url = m.server + "/" + seg + "/" + urlEnc(m.user) + "/" + urlEnc(m.pass) + "/" + d.id + "." + d.ext

    logLine("play vod: " + maskUrl(url) + "  start=" + startAt.ToStr() + "s  provider audio=" + toS(d.ainfo) + "  video=" + toS(d.vinfo))
    c = CreateObject("roSGNode", "ContentNode")
    c.url = url
    c.title = nodeTitle(d.title)
    fmt = vodFormat(d.ext)
    if fmt <> "" then c.streamFormat = fmt
    c.live = false
    if m.video.hasField("subtitleTrack") then m.video.subtitleTrack = ""
    vtracks = []
    for n = 1 to 4
        vtracks.push({ Language: "eng", TrackName: "eia608/" + n.ToStr(), Description: "CC" + n.ToStr() })
    end for
    c.SubtitleTracks = vtracks
    c.SubtitleConfig = { TrackName: "eia608/" + m.capChan.ToStr() }
    if startAt > 0 then c.PlayStart = startAt
    m.video.content = c
    m.video.visible = true
    m.video.control = "play"
    syncVodList(d)
    m.chList.setFocus(true)
    m.overlay.visible = false
    m.resumeTimer.control = "stop"
    m.resumeTimer.control = "start"
    if startAt > 0 then
        showStatus("Resuming at " + fmtDur(startAt) + " ...", 0)
    else
        showStatus("Starting ...", 0)
    end if
end sub

sub onVodState()
    st = m.video.state
    if st = "buffering" then
        showStatus("Buffering ...", 0)
        updateVodBanner()
        showOverlayFor(60)
    else if st = "playing" then
        m.vodStarted = true
        hideStatus()
        if not m.okPrompt then showOverlayFor(3)
        m.audioCheckTimer.control = "stop"
        m.audioCheckTimer.control = "start"
    else if st = "finished" then
        if m.vodFailed or not m.vodStarted then return
        onVodFinished()
    else if st = "error" then
        ' stop here (never go on to the next episode) and keep the message up
        m.vodFailed = true
        logVideoError("vod " + m.vod.ext)
        msg = playbackErrorText()
        stopPlayback()
        showPendingResults()
        showStatus(msg, 12)
    end if
end sub

sub onVodFinished()
    d = m.vod
    if d = invalid then
        stopPlayback()
        return
    end if
    removeResume(d.key)
    markEpisodeDone(d)
    m.vodStarted = false
    nxt = nextEpisode(d)
    if nxt <> invalid then
        beginNextCountdown(nxt)
    else
        stopPlayback()
        showPendingResults()
    end if
end sub

' saves, or clears, the resume point of what is playing
sub saveVodProgress()
    d = m.vod
    if d = invalid then return
    if not m.vodStarted then return
    posn = Int(m.video.position)
    dur = Int(m.video.duration)
    if dur <= 0 then dur = d.dur
    if posn < 30 then
        removeResume(d.key)
    else if dur > 0 and (posn * 100 >= dur * 95 or dur - posn < 60) then
        removeResume(d.key)
        markEpisodeDone(d)
    else
        putResume(d, posn, dur)
    end if
end sub

sub onResumeTimer()
    if m.vodPlaying then saveVodProgress()
end sub

' ---------------------------------------------------------------------
' Up / Down while an episode plays = previous / next episode of the list
' ---------------------------------------------------------------------

sub syncVodList(d as Object)
    m.vodListIdx = m.chList.itemFocused
    if m.listKind <> "episodes" then return
    c = m.chList.content
    if c = invalid then return
    for i = 0 to c.getChildCount() - 1
        if c.getChild(i).id = d.id then
            m.vodListIdx = i
            if i <> m.chList.itemFocused then m.chList.jumpToItem = i
            return
        end if
    end for
end sub

sub vodListFocused()
    if m.nextPending <> invalid then cancelNext()
    idx = m.chList.itemFocused
    if idx >= 0 and m.vodListIdx >= 0 and idx <> m.vodListIdx then
        d = idx - m.vodListIdx
        if d > 1 or d < -1 then
            ' Rewind / Fast-forward page the hidden list: put the selection back and seek
            m.chList.jumpToItem = m.vodListIdx
            if d > 0 then
                vodSeek(60)
            else
                vodSeek(-60)
            end if
            return
        end if
    end if
    if m.listKind <> "episodes" then
        ' movies: the hidden list must not wander while watching
        if idx <> m.vodListIdx and m.vodListIdx >= 0 then m.chList.jumpToItem = m.vodListIdx
        return
    end if
    if idx < 0 or idx = m.vodListIdx then return
    c = m.chList.content
    if c = invalid then return
    item = c.getChild(idx)
    if item = invalid then return
    ed = episodeFromItem(item)
    if ed = invalid then return

    saveVodProgress()
    startAt = 0
    e = resumeFor(ed.key)
    if e <> invalid then startAt = e.p - 5
    if startAt < 0 then startAt = 0
    startVod(ed, startAt)
end sub

' ---------------------------------------------------------------------
' Favorites per mode, and removing items from Recently Watched / Continue
' ---------------------------------------------------------------------

function favKey() as String
    if m.mode = "vod" then return "favs_vod"
    if m.mode = "series" then return "favs_series"
    return "favs"
end function

' A: add / remove the highlighted title (a series' episodes use the series)
sub toggleFavFocused()
    item = currentFocusedItem()
    if item = invalid then return
    toggleFavForItem(item)
end sub

sub toggleFavForItem(item as Object)
    lk = m.listKind
    if m.mode = "live" then
        toggleFav(item.id, chanName(item), item.HDPosterUrl)
    else if lk = "movies" or lk = "series" then
        toggleFav(item.id, baseTitle(item), item.HDPosterUrl)
    else if lk = "continue" and m.mode = "vod" then
        toggleFav(item.id, baseTitle(item), item.HDPosterUrl)
    else if lk = "seasons" or lk = "episodes" then
        sd = m.seriesData
        if sd <> invalid then toggleFav(sd.id, sd.name, sd.cover)
    end if
end sub

sub showItemMenu()
    item = currentFocusedItem()
    if item = invalid then return
    m.itemMenuIdx = m.chList.itemFocused
    dlg = CreateObject("roSGNode", "StandardMessageDialog")
    dlg.title = dlgTitle(baseTitle(item), "Remove from list")
    if m.curCat = "__rec" then
        dlg.message = ["Recently Watched"]
    else
        dlg.message = ["Continue Watching"]
    end if
    btns = ["Remove this item", "Clear the whole list"]
    if m.curCat = "__rec" or m.mode = "vod" then
        favLbl = "Add to favorites"
        if isFav(item.id) then favLbl = "Remove from favorites"
        btns.push(favLbl)
    end if
    dlg.buttons = btns
    dlg.observeField("buttonSelected", "onItemMenu")
    m.itemDlg = dlg
    m.top.dialog = dlg
end sub

sub onItemMenu(event as Object)
    idx = event.getData()
    m.itemDlg.close = true
    c = m.chList.content
    if c = invalid then return
    item = c.getChild(m.itemMenuIdx)
    if item = invalid then return

    if idx = 2 then
        toggleFavForItem(item)
        return
    end if

    if m.curCat = "__rec" then
        if idx = 0 then
            out = []
            for each e in loadList("recents")
                if e.id <> item.id then out.push(e)
            end for
            saveList("recents", out)
        else
            saveList("recents", [])
        end if
        node = nodeFromList(loadList("recents"))
    else
        if idx = 0 then
            removeResume(nodeStr(item, "rkey"))
        else
            regWrite("resume", "")
        end if
        node = continueNode()
    end if

    n = node.getChildCount()
    m.chList.content = node
    if n = 0 then
        showStatus("The list is now empty", 3)
        m.catList.setFocus(true)
        return
    end if
    keep = m.itemMenuIdx
    if keep >= n then keep = n - 1
    if keep > 0 then m.chList.jumpToItem = keep
    if idx = 0 then
        showStatus("Removed", 2)
    else
        showStatus("List cleared", 2)
    end if
end sub

' plain-language text for a failed movie / episode (full details are in the debug log)
function playbackErrorText() as String
    v = m.video
    txt = toS(fldOf(v, "errorStr"))
    ei = fldOf(v, "errorInfo")
    if type(ei) = "roAssociativeArray" then txt = txt + " " + toS(ei.dbgmsg)
    code = 0
    p = Instr(1, txt, "response code:(")
    if p > 0 then code = Int(Val(Mid(txt, p + 15, 5)))
    if code = 403 then return "Playback error: the provider refused this file (HTTP 403). It may have been removed or blocked, or your account may be over its connection limit."
    if code = 404 then return "Playback error: the file was not found on the provider (HTTP 404)."
    if code > 0 then return "Playback error: the provider returned HTTP " + code.ToStr() + " for this file."
    ' the Roku's own decoder rejected the stream, e.g. "Unsupported AAC stream"
    u = Instr(1, txt, "Unsupported")
    if u > 0 then
        q = Instr(u, txt, ":")
        piece = Mid(txt, u)
        if q > u then piece = Mid(txt, u, q - u)
        if Right(piece, 1) = "." then piece = Left(piece, Len(piece) - 1)
        return "Playback error: the Roku cannot play this stream (" + piece + "). Its built-in decoder does not support this format."
    end if
    return "Playback error: " + toS(fldOf(v, "errorMsg")) + "  (code " + toS(fldOf(v, "errorCode")) + ")"
end function

' ---------------------------------------------------------------------
' Pause between episodes: a 10 second countdown before the next one starts
' (OK / Play = start now, Back = stop)
' ---------------------------------------------------------------------

sub beginNextCountdown(nxt as Object)
    m.nextPending = nxt
    m.nextCount = 10
    m.nextTimer.control = "stop"
    m.nextTimer.control = "start"
    showNextStatus()
end sub

sub showNextStatus()
    if m.nextPending = invalid then return
    showStatus("Next episode in " + m.nextCount.ToStr() + " s:  " + m.nextPending.title + "        OK: play now        Back: stop", 0)
end sub

sub onNextTimer()
    if m.nextPending = invalid then
        m.nextTimer.control = "stop"
        return
    end if
    m.nextCount = m.nextCount - 1
    if m.nextCount <= 0 then
        playNextNow()
    else
        showNextStatus()
    end if
end sub

sub playNextNow()
    nxt = m.nextPending
    if nxt = invalid then return
    cancelNext()
    startVod(nxt, 0)
end sub

sub cancelNext()
    m.nextPending = invalid
    if m.nextTimer <> invalid then m.nextTimer.control = "stop"
end sub

' how many favorites each list may hold (the Roku registry is only 32 KB)
function favCap() as Integer
    if m.mode = "live" then return 75
    return 35
end function

' ---------------------------------------------------------------------
' Poster / details for a highlighted title that has none (search results)
' ---------------------------------------------------------------------

sub requestPanelInfo(item as Object)
    ck = m.mode + ":" + item.id
    if m.infoPending.DoesExist(ck) then return
    m.infoPending[ck] = true
    if m.mode = "vod" then
        runTask("vodinfo", apiUrl("get_vod_info", "&vod_id=" + urlEnc(item.id)), item.id, "onPanelInfo")
    else
        runTask("seriesinfo", apiUrl("get_series_info", "&series_id=" + urlEnc(item.id)), item.id, "onPanelInfo")
    end if
end sub

sub onPanelInfo(event as Object)
    t = event.getRoSGNode()
    if t.state <> "stop" then return
    mk = "vod"
    if t.kind = "seriesinfo" then mk = "series"
    ck = mk + ":" + t.param
    if m.infoPending.DoesExist(ck) then m.infoPending.Delete(ck)

    entry = { image: "", plot: "", rating: "", year: "", genre: "", dur: 0, vinfo: "", ainfo: "" }
    d = t.data
    if t.errorMsg = "" and d <> invalid then
        if mk = "vod" then
            entry = { image: d.image, plot: d.plot, rating: d.rating, year: d.year, genre: d.genre, dur: d.dur, vinfo: d.vinfo, ainfo: d.ainfo }
        else
            entry = { image: d.cover, plot: d.plot, rating: d.rating, year: d.year, genre: d.genre, dur: 0, vinfo: "", ainfo: "" }
        end if
    end if
    if m.infoCache.Count() > 200 then m.infoCache = {}
    m.infoCache[ck] = entry

    ' refresh the panel if this title is still the highlighted one
    item = currentFocusedItem()
    if item = invalid then return
    if m.mode <> mk then return
    if item.id <> t.param then return
    if entry.image <> "" and item.hasField("HDPosterUrl") then item.HDPosterUrl = entry.image
    updateVodPanel(item)
end sub
