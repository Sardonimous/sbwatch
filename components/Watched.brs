' =====================================================================
' Watched episodes (included by MainScene; shares its "m")
' Stored in the registry key "watched" as season / episode NUMBERS in ranges,
' newest series first, capped at 3000 characters (oldest series dropped):
'     <seriesId>=<season>:1-10,12|<season>:1-3;<seriesId>=...
' An episode is marked automatically when it finishes (or reaches ~95%);
' B or Play/Pause on an episode list toggles it, on a season list a whole season.
' =====================================================================

function parseRanges(s as String) as Object
    out = []
    for each part in s.Tokenize(",")
        dash = Instr(1, part, "-")
        if dash > 1 then
            lo = Int(Val(Left(part, dash - 1)))
            hi = Int(Val(Mid(part, dash + 1)))
            if hi - lo > 5000 then hi = lo + 5000
            for k = lo to hi
                out.push(k)
            end for
        else
            out.push(Int(Val(part)))
        end if
    end for
    return out
end function

function formatRanges(arr as Object) as String
    out = ""
    n = arr.Count()
    i = 0
    while i < n
        j = i
        running = true
        while running
            if j + 1 < n then
                if arr[j + 1] = arr[j] + 1 then
                    j = j + 1
                else
                    running = false
                end if
            else
                running = false
            end if
        end while
        piece = arr[i].ToStr()
        if j > i then piece = piece + "-" + arr[j].ToStr()
        if out <> "" then out = out + ","
        out = out + piece
        i = j + 1
    end while
    return out
end function

sub sortInts(arr as Object)
    for i = 1 to arr.Count() - 1
        cur = arr[i]
        j = i - 1
        moving = true
        while moving
            if j < 0 then
                moving = false
            else if arr[j] > cur then
                arr[j + 1] = arr[j]
                j = j - 1
            else
                moving = false
            end if
        end while
        arr[j + 1] = cur
    end for
end sub

function serializeWatched(list as Object) as String
    out = ""
    for each rec in list
        part = ""
        for each k in rec.seasons.Keys()
            if part <> "" then part = part + "|"
            part = part + k + ":" + formatRanges(rec.seasons[k])
        end for
        if part <> "" then
            if out <> "" then out = out + ";"
            out = out + rec.sid + "=" + part
        end if
    end for
    return out
end function

function loadWatched() as Object
    if m.watchedCache <> invalid then return m.watchedCache
    out = []
    s = regRead("watched")
    if s <> "" then
        for each rec in s.Tokenize(";")
            p = Instr(1, rec, "=")
            if p > 1 then
                seasons = {}
                for each part in Mid(rec, p + 1).Tokenize("|")
                    q = Instr(1, part, ":")
                    if q > 1 then seasons[Left(part, q - 1)] = parseRanges(Mid(part, q + 1))
                end for
                out.push({ sid: Left(rec, p - 1), seasons: seasons })
            end if
        end for
    end if
    m.watchedCache = out
    return out
end function

sub saveWatched(list as Object)
    s = serializeWatched(list)
    while Len(s) > 3000 and list.Count() > 1
        list.Pop()
        s = serializeWatched(list)
    end while
    regWrite("watched", s)
    m.watchedCache = list
end sub

function isWatched(sid as String, season as Integer, num as Integer) as Boolean
    for each rec in loadWatched()
        if rec.sid = sid then
            arr = rec.seasons[season.ToStr()]
            if arr = invalid then return false
            for each x in arr
                if x = num then return true
            end for
            return false
        end if
    end for
    return false
end function

' returns the list with one episode marked / unmarked (the series moves to the front)
function watchedApply(list as Object, sid as String, season as Integer, num as Integer, on as Boolean) as Object
    rec = invalid
    rest = []
    for each r in list
        if r.sid = sid then
            rec = r
        else
            rest.push(r)
        end if
    end for
    if rec = invalid then rec = { sid: sid, seasons: {} }
    key = season.ToStr()
    arr = rec.seasons[key]
    if arr = invalid then arr = []
    out = []
    found = false
    for each x in arr
        if x = num then
            found = true
            if on then out.push(x)
        else
            out.push(x)
        end if
    end for
    if on and not found then
        out.push(num)
        sortInts(out)
    end if
    if out.Count() > 0 then
        rec.seasons[key] = out
    else
        rec.seasons.Delete(key)
    end if
    result = []
    if rec.seasons.Count() > 0 then result.push(rec)
    for each r in rest
        result.push(r)
    end for
    return result
end function

sub markWatched(sid as String, season as Integer, num as Integer, on as Boolean)
    saveWatched(watchedApply(loadWatched(), sid, season, num, on))
end sub

' episodes of this season that are marked watched
function watchedAmong(sid as String, s as Object) as Integer
    n = 0
    for each ep in s.eps
        if ep.num > 0 then
            if isWatched(sid, s.num, ep.num) then n = n + 1
        end if
    end for
    return n
end function

function watchedTotal(sid as String) as Integer
    n = 0
    for each rec in loadWatched()
        if rec.sid = sid then
            for each k in rec.seasons.Keys()
                n = n + rec.seasons[k].Count()
            end for
        end if
    end for
    return n
end function

' sets the "watched" flag of every episode row of a list node
sub decorateWatched(node as Object, sid as String)
    for i = 0 to node.getChildCount() - 1
        ch = node.getChild(i)
        if ch.hasField("watched") then
            w = 0
            sNum = Int(Val(nodeStr(ch, "season")))
            num = Int(Val(nodeStr(ch, "epnum")))
            if num > 0 then
                if isWatched(sid, sNum, num) then w = 1
            end if
            ch.watched = w
        end if
    end for
end sub

function firstUnwatchedIndex(node as Object) as Integer
    for i = 0 to node.getChildCount() - 1
        ch = node.getChild(i)
        if ch.hasField("watched") then
            if Int(Val(nodeStr(ch, "watched"))) = 0 then return i
        end if
    end for
    return 0
end function

sub markEpisodeDone(d as Object)
    if d.kind <> "episode" then return
    n = Int(Val(toS(d.epnum)))
    if n <= 0 or toS(d.sid) = "" then return
    markWatched(d.sid, d.season, n, true)
end sub

' B / Play-Pause on a list: episodes toggle "watched", seasons mark the whole season, otherwise sort
sub listAltAction()
    lk = m.listKind
    if lk = "episodes" then
        toggleWatchedFocused()
    else if lk = "seasons" then
        toggleSeasonWatched()
    else
        cycleSort()
    end if
end sub

sub toggleWatchedFocused()
    item = currentFocusedItem()
    sd = m.seriesData
    if item = invalid or sd = invalid then return
    sNum = Int(Val(nodeStr(item, "season")))
    num = Int(Val(nodeStr(item, "epnum")))
    if num <= 0 then return
    was = isWatched(sd.id, sNum, num)
    markWatched(sd.id, sNum, num, not was)
    if was then
        showStatus("Marked as not watched", 2)
    else
        showStatus("Marked as watched", 2)
    end if
    refreshResumeLabels()
end sub

sub toggleSeasonWatched()
    item = currentFocusedItem()
    sd = m.seriesData
    if item = invalid or sd = invalid then return
    num = Int(Val(Mid(item.id, 2)))
    for each s in sd.seasons
        if s.num = num then
            everything = true
            for each ep in s.eps
                if ep.num > 0 then
                    if not isWatched(sd.id, num, ep.num) then everything = false
                end if
            end for
            list = loadWatched()
            for each ep in s.eps
                if ep.num > 0 then list = watchedApply(list, sd.id, num, ep.num, not everything)
            end for
            saveWatched(list)
            idx = m.chList.itemFocused
            m.chList.content = seasonsNode(sd)
            if idx > 0 then m.chList.jumpToItem = idx
            if everything then
                showStatus("Season marked as not watched", 2)
            else
                showStatus("Season marked as watched", 2)
            end if
            return
        end if
    end for
end sub
