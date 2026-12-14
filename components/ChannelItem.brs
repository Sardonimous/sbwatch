sub init()
    m.logo = m.top.findNode("logo")
    m.name = m.top.findNode("name")
    f = CreateObject("roSGNode", "Font")
    f.uri = "font:SystemFontFile"
    f.size = 30
    m.latFont = f
    m.name.font = f
    m.star = m.top.findNode("star")
    m.check = m.top.findNode("check")
    m.global.observeField("favIds", "refreshStar")
    m.global.observeField("showLogos", "onLogosChange")
    m.global.observeField("showFavStars", "refreshStar")
end sub

sub onContent()
    c = m.top.itemContent
    if c = invalid then return
    setRtl(m.name, c.title, m.latFont, 30, 0)
    applyLayout(c)
    refreshStar()
    refreshCheck(c)
end sub

' A star marks channels that are in Favorites (not shown on the Favorites list itself)
sub refreshStar()
    show = false
    c = m.top.itemContent
    if c <> invalid then
        if m.global.showFavStars = true then
            ids = m.global.favIds
            if ids <> invalid then
                if ids.DoesExist(c.id) then show = true
            end if
        end if
    end if
    m.star.visible = show
end sub

sub onFocus()
    if m.top.itemHasFocus then
        m.name.color = "0xFFFFFFFF"
        m.name.repeatCount = -1
    else
        m.name.color = "0xC8D1DCFF"
        m.name.repeatCount = 0
    end if
end sub

' channel logos only on Live TV lists; Movies / Series lists show names only
sub applyLayout(c as Object)
    if m.global.showLogos = true then
        setLogo(m.logo, c.HDPosterUrl)
        m.name.translation = [90, 0]
        m.name.maxWidth = 580
    else
        m.logo.visible = false
        m.name.translation = [14, 0]
        m.name.maxWidth = 650
    end if
end sub

sub onLogosChange()
    c = m.top.itemContent
    if c <> invalid then applyLayout(c)
end sub

' a green check marks watched episodes (and fully watched seasons)
sub refreshCheck(c as Object)
    show = false
    if c.hasField("watched") then
        if c.watched = 1 then show = true
    end if
    m.check.visible = show
end sub
