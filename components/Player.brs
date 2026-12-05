' =====================================================================
' Player controls shared by Live TV, Movies and Series
'   OK          first press: info screen, second press: playback options
'   Play/Pause  pause / resume          A  favorite          B  captions
'   Back        stop                    *  playback options
'   Live:  Up/Down channel, Left channel guide
'   VOD:   Left/Right seek 10 s, Rewind/Fast-forward 60 s, Replay back 10 s,
'          Up/Down previous / next episode (episode lists)
' Remote focus stays on the hidden channel list so that OK reaches the app.
' =====================================================================

sub playerKey(key as String)
    if key = "back" then
        if m.nerd.visible then
            toggleNerd()
            return
        end if
        wasVod = m.vodPlaying
        stopPlayback()
        if wasVod then
            showPendingResults()
        else if m.playFromGuide then
            m.playFromGuide = false
            m.gKeep = true
            openGuide()
        else
            showPendingResults()
        end if
    else if key = "play" then
        togglePause()
    else if key = "a" then
        toggleFavPlaying()
    else if key = "b" then
        toggleCaptions()
    else if key = "options" then
        showPlayMenu()
    else if m.vodPlaying then
        if key = "left" or key = "replay" then
            vodSeek(-10)
        else if key = "right" then
            vodSeek(10)
        else if key = "rewind" then
            vodSeek(-60)
        else if key = "fastforward" then
            vodSeek(60)
        end if
    else
        if key = "up" then
            zap(-1)
        else if key = "down" then
            zap(1)
        else if key = "left" then
            openGuide()
        else if key = "guide" then
            openGuide()
        else if key = "rewind" or key = "fastforward" then
            showStatus("Rewind and fast-forward are not available on live channels", 2)
        else if key = "replay" then
            previousChannel()
        end if
    end if
end sub

sub togglePause()
    st = m.video.state
    if st = "paused" then
        m.video.control = "resume"
        hideStatus()
    else if st = "playing" or st = "buffering" then
        m.video.control = "pause"
        showStatus("Paused   (Play/Pause to resume)", 0)
    end if
end sub

sub vodSeek(delta as Integer)
    dur = Int(m.video.duration)
    base = Int(m.video.position)
    if m.seekDisplay <> invalid then
        if nowSecs() - m.seekDisplay.t < 3 then base = m.seekDisplay.sp
    end if
    target = base + delta
    if target < 0 then target = 0
    if dur > 10 and target > dur - 5 then target = dur - 5
    m.video.seek = target
    m.seekDisplay = { sp: target, t: nowSecs() }
    showOverlayFor(4)
    updateVodBanner()
end sub

' First OK shows the info screen, the next OK opens the playback options.
sub playerOk()
    if m.nerd.visible then
        toggleNerd()
        return
    end if
    if m.okPrompt then
        m.okPrompt = false
        m.ovHelp.visible = false
        showPlayMenu()
    else
        showInfo()
    end if
end sub

sub showInfo()
    updateBanner()
    if m.vodPlaying then
        m.ovHelp.text = "OK again: playback options     Play/Pause: pause / resume     A: favorite     B: captions     Back: stop"
    else
        m.ovHelp.text = "OK again: playback options     Play/Pause: pause / resume     Replay: previous channel     A: favorite     B: captions     Back: stop"
    end if
    m.ovHelp.visible = true
    m.okPrompt = true
    showOverlayFor(8)
    m.nerdTimer.control = "stop"
    m.nerdTimer.control = "start"
end sub

' ---------------------------------------------------------------------
' Favorite of whatever is playing (an episode counts for its series)
' ---------------------------------------------------------------------

function playingFavId() as String
    if m.vodPlaying then
        d = m.vod
        if d.kind = "episode" then return d.sid
        return d.id
    end if
    return m.playingId
end function

function isFavPlaying() as Boolean
    id = playingFavId()
    if id = "" then return false
    return isFav(id)
end function

sub toggleFavPlaying()
    if m.vodPlaying then
        toggleFavDetail(m.vod)
    else
        toggleFav(m.playingId, m.playingName, m.playingIcon)
    end if
end sub

' favorite of a movie / episode detail record (an episode counts for its series)
sub toggleFavDetail(d as Object)
    if d.kind = "episode" then
        sd = m.seriesData
        if sd <> invalid and sd.id = d.sid then
            toggleFav(sd.id, sd.name, sd.cover)
        else
            showStatus("Open the series from the Series list to add it to Favorites", 4)
        end if
    else
        toggleFav(d.id, d.title, d.icon)
    end if
end sub

function favIdOfDetail(d as Object) as String
    if d.kind = "episode" then return d.sid
    return d.id
end function

' ---------------------------------------------------------------------
' Audio tracks (some files have a silent or unsupported default track)
' ---------------------------------------------------------------------

function audioTrackName(t as Object) as String
    nm = firstS(t, ["Name", "Description"])
    lang = firstS(t, ["Language"])
    out = nm
    if lang <> "" then
        if out = "" then
            out = lang
        else
            out = out + " (" + lang + ")"
        end if
    end if
    if out = "" then out = "track " + firstS(t, ["Track"])
    return out
end function

function audioTracksList() as Object
    tracks = fldOf(m.video, "availableAudioTracks")
    if type(tracks) = "roArray" then return tracks
    return []
end function

function currentAudioIndex(tracks as Object) as Integer
    cur = toS(fldOf(m.video, "currentAudioTrack"))
    for i = 0 to tracks.Count() - 1
        if type(tracks[i]) = "roAssociativeArray" then
            if toS(tracks[i].Track) = cur then return i
        end if
    end for
    return 0
end function

' ---------------------------------------------------------------------
' Playback options (second OK press)
' ---------------------------------------------------------------------

' progress line + title shown for a movie / episode when OK is pressed
sub updateVodBanner()
    d = m.vod
    if d = invalid then return
    ' no thumbnail in the banner
    m.ovLogo.visible = false
    m.ovName.translation = [80, 870]
    m.ovName.width = 1760
    setRtl(m.ovName, d.title, "font:LargeBoldSystemFont", 36, 0)

    started = m.vodStarted
    dur = 0
    posn = m.vodStartAt
    if started then
        ' before playback starts the player still reports the previous title's length
        dur = Int(m.video.duration)
        posn = Int(m.video.position)
    end if
    if m.seekDisplay <> invalid then
        ' just after a seek the player still reports the old position: show the target
        if nowSecs() - m.seekDisplay.t < 3 then
            posn = m.seekDisplay.sp
        else
            m.seekDisplay = invalid
        end if
    end if

    frac = -1.0
    if not started then
        if posn > 0 then
            txt = "Starting at " + fmtDur(posn)
        else
            txt = "Starting ..."
        end if
    else
        txt = fmtDur(posn)
        if dur > 0 then
            txt = txt + " / " + fmtDur(dur) + "     " + (posn * 100 \ dur).ToStr() + "%"
            frac = posn / dur
        end if
    end if
    st = m.video.state
    if st = "paused" then txt = txt + "     (paused)"
    if st = "buffering" then txt = txt + "     (buffering)"
    nextTxt = "Left / Right: seek 10 s     Rewind / Fast-forward: 60 s     Replay: back 10 s"
    nx = nextEpisode(d)
    if nx <> invalid then nextTxt = "NEXT  " + nx.title
    setRtl(m.ovEpg, txt, "font:MediumSystemFont", 28, 0)
    setRtl(m.ovNext, nextTxt, "font:SmallSystemFont", 24, 0)
    setBar(frac)
end sub

' full details of a playback error go to the debug log (the on-screen message is brief)
sub logVideoError(where as String)
    v = m.video
    logLine("VIDEO ERROR (" + where + ")  code=" + toS(fldOf(v, "errorCode")) + "  msg=" + toS(fldOf(v, "errorMsg")) + "  str=" + toS(fldOf(v, "errorStr")))
    ei = fldOf(v, "errorInfo")
    if type(ei) = "roAssociativeArray" then logLine("   errorInfo: " + maskUrl(dumpAA(ei)))
    url = ""
    if v.content <> invalid then url = v.content.url
    logLine("   videoFormat=" + toS(fldOf(v, "videoFormat")) + "  audioFormat=" + toS(fldOf(v, "audioFormat")) + "  url=" + maskUrl(url))
end sub

' a few seconds after a movie starts: warn when the Roku found no playable audio
sub onAudioCheck()
    if not m.vodPlaying then return
    af = toS(fldOf(m.video, "audioFormat"))
    vf = toS(fldOf(m.video, "videoFormat"))
    logLine("audio check: video=" + vf + "  audio=" + af + "  provider says audio=" + toS(m.vod.ainfo))
    if af = "none" then
        msg = "No sound: the Roku cannot play this file's audio format"
        if toS(m.vod.ainfo) <> "" then msg = msg + " (" + toS(m.vod.ainfo) + ")"
        showStatus(msg, 8)
    end if
end sub

' =====================================================================
' Playback menu: an on-screen panel (Roku's dialogs cannot stay open while
' their entries change). OK on Audio / Captions steps to the next choice and
' leaves the menu open; Left / Right step back / forward; Back closes it.
' =====================================================================

sub playerInit()
    m.menuOpen = false
    m.menuActs = []
    m.audioIdx = 0
    m.capIdx = 0
    m.capLast = 1
    m.playMenu = m.top.findNode("playMenu")
    m.pmTitle = m.top.findNode("pmTitle")
    m.pmList = m.top.findNode("pmList")
    m.pmList.observeField("itemSelected", "onPmSelected")
end sub

' Off, CC1-CC4 (in-band captions) and any subtitle tracks the file lists
function captionOptions() as Object
    opts = [{ label: "Off", track: "" }]
    for n = 1 to 4
        opts.push({ label: "CC" + n.ToStr(), track: "eia608/" + n.ToStr() })
    end for
    subs = fldOf(m.video, "availableSubtitleTracks")
    if type(subs) = "roArray" then
        for each t in subs
            if type(t) = "roAssociativeArray" then
                tn = firstS(t, ["TrackName"])
                if tn <> "" and Left(LCase(tn), 6) <> "eia608" then
                    nm = firstS(t, ["Description", "Language"])
                    if nm = "" then nm = tn
                    opts.push({ label: nm, track: tn })
                end if
            end if
        end for
    end if
    return opts
end function

function captionLabel(i as Integer) as String
    opts = captionOptions()
    if i < 0 or i >= opts.Count() then return "Off"
    return opts[i].label
end function

function captionIndexNow() as Integer
    mode = toS(fldOf(m.video, "globalCaptionMode"))
    if mode = "" or mode = "Off" then return 0
    opts = captionOptions()
    cur = toS(fldOf(m.video, "subtitleTrack"))
    for i = 1 to opts.Count() - 1
        if opts[i].track = cur then return i
    end for
    if m.capLast >= 1 and m.capLast < opts.Count() then return m.capLast
    return 1
end function

sub applyCaptionIdx(i as Integer)
    opts = captionOptions()
    n = opts.Count()
    if i < 0 then i = n - 1
    if i >= n then i = 0
    if i = 0 then
        if m.video.hasField("globalCaptionMode") then m.video.globalCaptionMode = "Off"
    else
        if m.video.hasField("globalCaptionMode") then m.video.globalCaptionMode = "On"
        if m.video.hasField("subtitleTrack") then m.video.subtitleTrack = opts[i].track
        m.capLast = i
        if i <= 4 then m.capChan = i
    end if
    m.capIdx = i
end sub

' B button: captions on / off (on = the last choice made)
sub toggleCaptions()
    mode = toS(fldOf(m.video, "globalCaptionMode"))
    if mode = "" or mode = "Off" then
        idx = m.capLast
        if idx < 1 then idx = 1
        applyCaptionIdx(idx)
        showStatus("Captions on (" + captionLabel(m.capIdx) + ")", 3)
    else
        applyCaptionIdx(0)
        showStatus("Captions off", 3)
    end if
end sub

sub stepAudio(dirn as Integer)
    tracks = audioTracksList()
    n = tracks.Count()
    if n < 2 then return
    m.audioIdx = m.audioIdx + dirn
    if m.audioIdx < 0 then m.audioIdx = n - 1
    if m.audioIdx >= n then m.audioIdx = 0
    t = tracks[m.audioIdx]
    if type(t) = "roAssociativeArray" then
        if m.video.hasField("audioTrack") then m.video.audioTrack = toS(t.Track)
    end if
end sub

function playMenuItems() as Object
    items = []
    if not m.vodPlaying then items.push({ act: "guide", label: "Open channel guide" })
    if not m.nerd.visible then items.push({ act: "info", label: "Show stream info" })

    favLbl = "Add to favorites"
    if isFavPlaying() then favLbl = "Remove from favorites"
    if m.vodPlaying then
        if m.vod.kind = "episode" then favLbl = favLbl + "  (series)"
    end if
    items.push({ act: "fav", label: favLbl })

    if not m.vodPlaying then
        swLbl = "Force MPEG-TS (.ts)"
        if m.curExt = "ts" then swLbl = "Force HLS (.m3u8)"
        items.push({ act: "fmt", label: swLbl })
    end if

    items.push({ act: "cap", label: "Captions:   <  " + captionLabel(m.capIdx) + "  >" })

    tracks = audioTracksList()
    n = tracks.Count()
    if n > 1 then
        nm = ""
        if m.audioIdx < n then
            if type(tracks[m.audioIdx]) = "roAssociativeArray" then nm = audioTrackName(tracks[m.audioIdx])
        end if
        items.push({ act: "audio", label: "Audio:   <  " + nm + "  >    " + (m.audioIdx + 1).ToStr() + " of " + n.ToStr() })
    end if
    return items
end function

sub refreshPlayMenu(keep as Integer)
    items = playMenuItems()
    m.menuActs = []
    rows = []
    for each it in items
        m.menuActs.push(it.act)
        rows.push({ title: it.label })
    end for
    node = CreateObject("roSGNode", "ContentNode")
    node.update({ children: rows }, true)
    m.pmList.content = node
    if keep >= items.Count() then keep = items.Count() - 1
    if keep > 0 then m.pmList.jumpToItem = keep
end sub

sub showPlayMenu()
    if m.menuOpen then return
    tracks = audioTracksList()
    m.audioIdx = 0
    if tracks.Count() > 0 then m.audioIdx = currentAudioIndex(tracks)
    m.capIdx = captionIndexNow()
    title = m.playingName
    if m.vodPlaying then title = m.vod.title
    setRtl(m.pmTitle, title, "font:MediumBoldSystemFont", 28, 0)
    refreshPlayMenu(0)
    m.playMenu.visible = true
    m.menuOpen = true
    m.pmList.setFocus(true)
end sub

sub closePlayMenu()
    m.playMenu.visible = false
    m.menuOpen = false
    m.chList.setFocus(true)
end sub

sub stepMenuItem(act as String, dirn as Integer)
    if act = "audio" then
        stepAudio(dirn)
    else if act = "cap" then
        applyCaptionIdx(m.capIdx + dirn)
    end if
end sub

sub onPmSelected(event as Object)
    idx = event.getData()
    if idx < 0 or idx >= m.menuActs.Count() then return
    act = m.menuActs[idx]
    if act = "cap" or act = "audio" then
        stepMenuItem(act, 1)
        refreshPlayMenu(idx)
        return
    end if
    closePlayMenu()
    if act = "guide" then
        openGuide()
    else if act = "info" then
        toggleNerd()
    else if act = "fav" then
        toggleFavPlaying()
    else if act = "fmt" then
        if m.curExt = "m3u8" then
            m.triedTs = true
            startStream(m.playingId, "ts")
        else
            startStream(m.playingId, "m3u8")
        end if
    end if
end sub

' keys while the menu is showing (Left / Right reach the app because the list ignores them)
sub menuKey(key as String)
    if key = "back" or key = "options" then
        closePlayMenu()
    else if key = "left" or key = "right" then
        idx = m.pmList.itemFocused
        if idx >= 0 and idx < m.menuActs.Count() then
            act = m.menuActs[idx]
            if act = "cap" or act = "audio" then
                dirn = 1
                if key = "left" then dirn = -1
                stepMenuItem(act, dirn)
                refreshPlayMenu(idx)
            end if
        end if
    end if
end sub
