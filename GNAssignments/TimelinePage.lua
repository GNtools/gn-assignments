-- Timeline tab: boss casts, the assignments linked to them and player cooldowns.
local ADDON, ns = ...

local NAMES, ROW, TOP = 190, 22, 66
local page
local shown = { zoom = 1, offset = 0 } -- zoom 1 fits the whole fight
local counts = {}
local pane -- the part being drawn: page.upper (boss casts) or page.lower (assignments and cooldowns)
local DIVIDER = 10

local function change(boss, fn) return ns.Change({ boss }, fn) end
local drag -- the cooldown being dragged: { event, name, time, copy }

---------------------------------------------------------------------------
-- Menus
---------------------------------------------------------------------------

-- The spells of one player. done(name, spell, text). from = the plan, or the user's own reminders.
local function spellEntries(root, name, done, from)
    from = from or ns.GetBoss()
    local more
    local function add(to, id, spell) to:CreateButton(ns.IconText(id) .. " " .. spell, function() done(name, id) end) end
    local listed = {}
    local function first(id)
        local spell = id > 0 and not listed[id] and ns.SpellName(id)
        if spell then
            listed[id] = true
            add(root, id, spell)
        end
    end
    -- What this player already has a line for comes first.
    for _, e in ipairs(ns.EventsOf(from, name)) do first(e.spell or 0) end
    for _, id in ipairs(ns.PickedSpells(from, name)) do first(id) end
    if next(listed) then root:CreateDivider() end
    for _, s in ipairs(ns.cooldowns[ns.ClassOf(name) or ""] or {}) do
        local spell = not listed[s[1]] and ns.SpellName(s[1])
        if spell then
            if s[3] == "util" or s[3] == "self" then
                more = more or {}
                more[#more + 1] = { s[1], spell }
            else
                add(root, s[1], spell)
            end
        end
    end
    if more then
        local sub = root:CreateButton("Utility and own defense")
        for _, m in ipairs(more) do add(sub, m[1], m[2]) end
    end
    root:CreateDivider()
    root:CreateButton("Other spell", function()
        ns.SpellPrompt("Spell ID or name", function(id) done(name, id) end)
    end)
    root:CreateButton("Text only", function() ns.Prompt("Reminder text", "", function(v) if v ~= "" then done(name, nil, v) end end) end)
end

-- The same for the user's own reminders, for one of their characters.
local function myEntries(root, boss, done)
    local chars, mine = ns.MyChars(boss), ns.Personal(boss)
    if #chars == 1 then return spellEntries(root, chars[1], done, mine) end
    for _, name in ipairs(chars) do spellEntries(root:CreateButton(ns.ColorName(name)), name, done, mine) end
end

-- Roster player > spell. done(name, spell, text)
local function cooldownMenu(root, boss, done)
    if #boss.roster == 0 then root:CreateTitle("Put players on this boss first") end
    for _, name in ipairs((ns.Sorted(boss.roster))) do
        local sub = root:CreateButton(ns.ColorName(name))
        spellEntries(sub, name, done)
    end
end

-- A cooldown at a fight time lands on that whole second, in whatever phase it is.
local function addAt(boss, time, name, spell, text, on)
    local ph, t = ns.Second(ns.GetTimeline(boss), time)
    change(boss, function() table.insert(boss.events, { t = t, ph = ph, names = { name }, spell = spell, text = text, on = on }) end)
end

-- A spell that isn't on the timeline. at = the first cast time to suggest
local function newCast(boss, at)
    ns.Prompt("Spell ID or name", "", function(v)
        if v == "" then return end
        local id = tonumber(v)
        local name = id and (ns.SpellName(id) or "Spell " .. v) or v
        ns.Prompt("Cast times of " .. name, ns.TimeText(at), function(times)
            times = ns.ParseTimes(times)
            if #times == 0 then return end
            local tl, byPhase = ns.GetTimeline(boss), {}
            change(boss, function()
                for _, time in ipairs(times) do
                    local ph, t = ns.PhaseAt(tl, time)
                    if not byPhase[ph] then
                        byPhase[ph] = { spell = id or 0, name = name, ph = ph, times = {} }
                        table.insert(boss.custom, byPhase[ph])
                    end
                    table.insert(byPhase[ph].times, t)
                end
            end)
        end, "Fight times as on the ruler, with spaces between. For example 0:20 1:05 4:50.")
    end, "For a spell that isn't on the timeline yet.")
end

local function castRef(ability, n) return { spell = ability.spell, name = ability.name, ph = ability.ph, n = n } end

local function castMenu(boss, ability, n)
    return function(root)
        local t = ability.times[n]
        root:CreateTitle(("%s %d, %s %s"):format(ability.name, n, ns.PhaseName(ability.ph), ns.TimeText(t)))
        local tl = ns.GetTimeline(boss)
        local function addHere(to, name, spell, text)
            local time = math.floor(ns.FightTime(tl, ability.ph, t) + 0.5)
            -- A cast in the first moments of a phase mustn't round back into the one before.
            if ns.PhaseAt(tl, time) < ability.ph then time = time + 1 end
            addAt(to, time, name, spell, text, castRef(ability, n))
        end
        local function forMe(to) myEntries(to, boss, function(name, spell, text) addHere(ns.Personal(boss), name, spell, text) end) end
        if not ns.Editing() then return forMe(root:CreateButton("Remind only me")) end
        local function goTo()
            GNAssignmentsDB.tab = "boss"
            ns.Refresh()
        end
        local function assign(text, mode)
            ns.SegmentMenu(root, text, boss, function(segment)
                ns.NewFromCast(boss, ability, mode, nil, segment)
                goTo()
            end)
        end
        assign("Assign players to this cast", n)
        if #ability.times > 1 then
            assign("Assign players to every cast", 0)
            assign("Assign different players to each cast", "each")
        end
        local link = root:CreateButton("Link an assignment you already have")
        for _, section in ipairs(boss.sections) do
            if section.lines and #section.lines > 0 then
                local sub = link:CreateButton((section.phase ~= "" and section.phase .. ": " or "") .. section.title)
                for i, line in ipairs(section.lines) do
                    local names = {}
                    for k = 1, math.min(3, #line.names) do names[k] = (ns.Base(line.names[k])) end
                    sub:CreateCheckbox((line.label or "Row " .. i) .. "  |cff9aa4b8" .. table.concat(names, ", ") .. "|r",
                        function() return ns.HasLink(line, ability, n) ~= nil end,
                        function() change(boss, function() ns.ToggleLink(line, ability, n) end) end)
                end
            end
        end
        local here = {}
        for _, e in ipairs(boss.events) do
            local a, i = ns.CastOf(e, tl)
            if a and i == n and a.spell == ability.spell and a.name == ability.name and a.ph == ability.ph then
                for _, name in ipairs(e.names) do here[#here + 1] = { e = e, name = name } end
            end
        end
        if #here > 0 then
            local on = root:CreateButton("Cooldowns on this cast")
            for _, h in ipairs(here) do
                on:CreateCheckbox(("%s %s  %s"):format(h.e.spell and ns.IconText(h.e.spell) or "", ns.EventLabel(h.e) or "Reminder", ns.ColorName(h.name)),
                    function() return not h.e.off end,
                    function() change(boss, function() h.e = ns.SwitchEvent(boss, h.e, h.name, h.e.off == true) end) end)
            end
        end
        cooldownMenu(root:CreateButton("Add a cooldown here"), boss, function(name, spell, text) addHere(boss, name, spell, text) end)
        local diagrams = {}
        for _, section in ipairs(boss.sections) do if section.pic then diagrams[#diagrams + 1] = section end end
        if #diagrams > 0 then
            local pop = root:CreateButton("Pop up a diagram before it")
            for _, section in ipairs(diagrams) do
                local d = pop:CreateButton(section.title ~= "" and section.title or "Diagram")
                d:CreateButton("Before this cast", function() ns.AddPop(boss, section, { spell = ability.spell, ph = ability.ph, n = n, t = 0, lead = 3, dur = 8 }) end)
                if #ability.times > 1 then d:CreateButton("Before every cast", function() ns.AddPop(boss, section, { spell = ability.spell, ph = ability.ph, n = 0, t = 0, lead = 3, dur = 8 }) end) end
            end
        end
        forMe(root:CreateButton("Remind only me"))
        if ability.custom then
            root:CreateDivider()
            root:CreateButton("Change cast times", function()
                local old = {}
                local start = ns.FightTime(ns.GetTimeline(boss), ability.ph, 0)
                for i, v in ipairs(ability.custom.times) do old[i] = ns.TimeText(v + start) end
                ns.Prompt("Cast times", table.concat(old, " "), function(v)
                    local times = ns.ParseTimes(v)
                    for i, t in ipairs(times) do times[i] = math.max(0, t - start) end
                    change(boss, function() ability.custom.times = times end)
                end, "Fight times as on the ruler, with spaces between.")
            end)
            root:CreateButton("|cffff6060Remove this spell|r", function()
                change(boss, function() table.remove(boss.custom, ns.IndexOf(boss.custom, ability.custom)) end)
            end)
        end
    end
end

function ns.ParseTimes(text)
    local out = {}
    for word in text:gmatch("[^%s,]+") do
        local t = ns.ParseTime(word)
        if t and t >= 0 then out[#out + 1] = t end
    end
    table.sort(out)
    return out
end

local function eventMenu(boss, event, name)
    return function(root)
        root:CreateTitle(("%s, %s"):format(event.text or ns.SpellName(event.spell) or "Reminder", ns.TimeText((ns.FightTime(ns.GetTimeline(boss), event.ph, event.t)))))
        if ns.Editing() or boss.personal then
            root:CreateButton("Options", function() ns.ShowCooldownOptions(boss, event, name) end)
            root:CreateButton("|cffff6060Delete|r", function()
                change(boss, function() table.remove(boss.events, ns.IndexOf(boss.events, (ns.OwnEvent(boss, event, name)))) end)
            end)
        end
        -- Someone else's plan sends this to me: I can still turn it off for myself.
        if not boss.personal and not event.off and ns.IsMe(name) == "exact" then
            local key = ns.EventKey(boss, event)
            root:CreateCheckbox("Hide this reminder for me", function() return ns.ReminderHidden(key) end, function()
                ns.HideReminder(key, not ns.ReminderHidden(key))
                ns.Refresh()
            end)
        end
    end
end

-- My reminders in the raid's plan, hidden or shown on my screen at once.
local function hideAll(root, boss, events)
    local keys = {}
    for _, e in ipairs(events) do if not e.off then keys[#keys + 1] = ns.EventKey(boss, e) end end
    if #keys == 0 then return end
    local all = true
    for _, k in ipairs(keys) do if not ns.ReminderHidden(k) then all = false end end
    root:CreateButton(all and "Show these reminders for me again" or "Hide these reminders for me", function()
        ns.HideReminders(keys, not all)
        ns.Refresh()
    end)
end

-- Right-click on one spell under my name.
local function spellRowMenu(boss, name, spell)
    return function(root)
        root:CreateTitle(spell == 0 and "Text reminders" or ns.IconText(spell) .. " " .. (ns.SpellName(spell) or "Spell " .. spell))
        local events = {}
        for _, e in ipairs(ns.EventsOf(boss, name)) do if (e.spell or 0) == spell then events[#events + 1] = e end end
        hideAll(root, boss, events)
    end
end

-- Right-click on a player's name.
local function playerMenu(boss, name)
    return function(root)
        local mine, any = ns.EventsOf(boss, name), false
        for _, e in ipairs(mine) do any = any or not e.off end
        root:CreateTitle(ns.ColorName(name))
        if not boss.personal and ns.IsMe(name) == "exact" then hideAll(root, boss, mine) end
        if not (boss.personal or ns.Editing()) then
            -- A raider: only what is about their own screen.
            root:CreateDivider()
            root:CreateButton("Minimize every player", function() local db = GNAssignmentsDB db.folded = db.folded or {} for _, b in ipairs(page.heads) do if b:IsShown() and not b.mine then db.folded[b.key] = true end end ns.Refresh() end)
            root:CreateButton("Open every player", function() local db = GNAssignmentsDB db.folded = db.folded or {} for _, b in ipairs(page.heads) do if b:IsShown() and not b.mine then db.folded[b.key] = nil end end ns.Refresh() end)
            return
        end
        if boss.personal or ns.Arranging() then root:CreateButton("Choose spells", function() ns.ShowSpells(name, boss.personal) end) end
        if #mine > 0 then
            root:CreateButton(any and "Turn all off" or "Turn all on", function()
                change(boss, function() for _, e in ipairs(mine) do ns.SwitchEvent(boss, e, name, not any) end end)
            end)
        end
        for _, stray in ipairs(boss.personal and {} or ns.Strays(boss, name)) do
            root:CreateButton(("Give %d back to %s"):format(#stray.events, ns.ColorName(stray.name)), function()
                change(boss, function() for _, e in ipairs(stray.events) do ns.OwnEvent(boss, e, name).names = { stray.name } end end)
            end)
        end
        -- The same character in another group, with nothing planned here yet.
        for g, group in ipairs(GNAssignmentsDB.data.groups) do
            local other = not boss.personal and g ~= GNAssignmentsDB.group and #mine == 0 and not ns.IsToken(name) and ns.GetBoss(g, boss.enc)
            local theirs = other and ns.EventsOf(other, name) or {}
            if #theirs > 0 then
                root:CreateButton(("Copy %d from %s"):format(#theirs, group.name), function()
                    change(boss, function()
                        for _, e in ipairs(theirs) do
                            local copy = CopyTable(e)
                            copy.names = { name }
                            table.insert(boss.events, copy)
                        end
                    end)
                end)
            end
        end
        local function fold(on)
            local db = GNAssignmentsDB
            db.folded = db.folded or {}
            for _, b in ipairs(page.heads) do if b:IsShown() and b.mine == boss.personal then db.folded[b.key] = on end end
            ns.Refresh()
        end
        root:CreateDivider()
        root:CreateButton(boss.personal and "Minimize all characters" or "Minimize every player", function() fold(true) end)
        root:CreateButton(boss.personal and "Open all characters" or "Open every player", function() fold(nil) end)
    end
end

---------------------------------------------------------------------------
-- Phase lines
---------------------------------------------------------------------------

local moving -- fight length while a phase line is dragged, so the scale holds still

-- Phase starts with line `index` at `time`. Later lines keep their distance.
local function movedTo(tl, index, time)
    local out = {}
    local by = time - tl.stops[index].at
    for i, p in ipairs(tl.stops) do
        if i >= index then out[#out + 1] = { ph = p.ph, at = p.at + by }
        elseif p.moved then out[#out + 1] = { ph = p.ph, at = p.at } end
    end
    return out
end

local function dragPhase(index)
    local boss = ns.GetBoss()
    local tl = ns.GetTimeline(boss)
    if index < 2 or not tl.stops[index] then return end
    local before, low, last = boss.phases, tl.stops[index - 1].at + 1, nil
    local grab = tl.stops[index].at - (ns.CursorIn(page.lane)) / page.pps
    ns.Drag(function()
        if ns.GetBoss() ~= boss then return end
        local time = math.max(low, math.floor((ns.CursorIn(page.lane)) / page.pps + grab + 0.5))
        if time == last then return end
        last, moving = time, moving or tl.total
        boss.phases = movedTo(tl, index, time)
        ns.DrawTimelinePage(boss)
    end, function()
        moving = nil
        boss.phases = before
        if last and ns.GetBoss() == boss then
            change(boss, function() boss.phases = movedTo(tl, index, last) end)
        else
            ns.Refresh()
        end
    end)
end

local function phaseMenu(boss, tl, index)
    local p = tl.stops[index]
    return function(root)
        root:CreateTitle(("%s at %s"):format(p.finish and "End" or ns.PhaseName(p.ph), ns.TimeText(p.at)))
        if index > 1 then
            root:CreateButton("Set start time", function()
                ns.Prompt("Fight time", ns.TimeText(p.at), function(v)
                    local t = ns.ParseTime(v)
                    if t then change(boss, function() boss.phases = movedTo(tl, index, math.max(t, tl.stops[index - 1].at + 1)) end) end
                end, "As on the ruler. Later phases move along.")
            end)
        end
        if boss.phases then root:CreateButton("Reset all phases", function() change(boss, function() boss.phases = nil end) end) end
    end
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------

function ns.BuildTimelinePage(parent)
    page = parent
    page.tags, page.stops, page.labels, page.icons, page.bars, page.lines, page.ticks = {}, {}, {}, {}, {}, {}, {}
    page.folds, page.heads, page.spellHits = {}, {}, {}
    page.laneWidth = page:GetWidth() - NAMES - 26

    local x = 0
    local function right(text, width, onClick, tooltip)
        local b = ns.Button(page, text, width, onClick, tooltip)
        b:SetPoint("TOPRIGHT", -x, 0)
        x = x + width + 6
        return b
    end
    -- Keeps the time at `x` (pixels from the left edge) where it is.
    local function zoom(factor, x)
        x = math.max(0, math.min(page.laneWidth, x or page.laneWidth / 2))
        local t = (shown.offset + x) / page.pps
        local old = shown.zoom
        shown.zoom = math.max(1, math.min(math.max(1, page.len / 15), old * factor)) -- down to 15 seconds across
        shown.offset = t * page.pps * shown.zoom / old - x
        ns.Refresh()
    end
    right("+", 26, function() zoom(1.5) end)
    right("-", 26, function() zoom(1 / 1.5) end)
    page.all = right("All casts", 90, function()
        GNAssignmentsDB.allCasts = not GNAssignmentsDB.allCasts
        ns.Refresh()
    end, "On: every boss spell. Off: only the ones that usually need a plan.")
    page.paste = right("Paste WoWUtils", 120, function() ns.ShowCooldownImport() end, "Paste a COPY CDs export. It replaces all cooldowns already on that boss, not the linked assignments.")
    page.play = ns.Button(page, "Play", 64, function()
        if ns.Playing() then ns.StopPlaying() else ns.Play() end
    end)
    ns.Tooltip(page.play, "Play", "Runs in real time from the left edge of what you see, and shows your reminders where Northern Sky shows them in the fight, with sound. Only on your own screen.")
    page.play:SetPoint("TOPLEFT", 2, 34 - TOP - 5)
    page.playTime = ns.Label(page, "GameFontHighlight")
    page.playTime:SetPoint("LEFT", page.play, "RIGHT", 8, 0)

    page.ruler = CreateFrame("Frame", nil, page)
    page.ruler:SetPoint("TOPLEFT", NAMES, 34 - TOP)
    page.ruler:SetSize(page.laneWidth, 34)
    page.ruler:SetClipsChildren(true)
    page.rulerLane = CreateFrame("Frame", nil, page.ruler)

    -- Boss casts above, what the raid does below. Both move sideways together,
    -- each scrolls down by itself.
    local function part(wheel)
        local p = { pools = {} }
        p.scroll, p.content = ns.Scroll(page)
        p.content:SetWidth(page:GetWidth() - 26)
        p.clip = CreateFrame("Button", nil, p.content)
        p.clip:SetPoint("TOPLEFT", NAMES, 0)
        p.clip:SetClipsChildren(true)
        p.clip:RegisterForClicks("RightButtonUp")
        p.lane = CreateFrame("Frame", nil, p.clip)
        p.clip:SetScript("OnClick", function(self)
            local boss = ns.GetBoss()
            if not boss then return end
            local _, at = ns.CursorIn(p.clip)
            local onMine = p == page.lower and page.mine and at >= page.mine[1] and at < page.mine[2]
            local t = math.max(0, math.floor(ns.CursorIn(page.lane) / page.pps + 0.5))
            ns.Menu(self, function(root)
                root:CreateTitle(("%s, %s"):format(ns.TimeText(t), ns.PhaseName((ns.PhaseAt(ns.GetTimeline(boss), t)))))
                local function add(name, spell, text) addAt(ns.Personal(boss), t, name, spell, text) end
                for _, row in ipairs(onMine and page.rows or {}) do
                    if row.mine and at >= row.y and at < row.y + ROW then return spellEntries(root, row.name, add, ns.Personal(boss)) end
                end
                myEntries(onMine and root or root:CreateButton("Remind only me"), boss, add)
                if onMine then return end
                if not ns.Editing() then return end
                root:CreateDivider()
                cooldownMenu(root, boss, function(name, spell, text) addAt(boss, t, name, spell, text) end)
                if p == page.upper then
                    root:CreateDivider()
                    root:CreateButton("New boss cast", function() newCast(boss, t) end)
                end
            end)
        end)
        p.clip:SetScript("OnMouseDown", function(_, mouse)
            if mouse ~= "LeftButton" then return end
            local x0, y0 = GetCursorPosition()
            -- A double-click on a player's line puts that spell there.
            local last = p.last
            p.last = { GetTime(), x0, y0 }
            if wheel == "scroll" and last and GetTime() - last[1] < 0.4 and math.abs(x0 - last[2]) + math.abs(y0 - last[3]) < 6 then
                p.last = nil
                if ns.AddOnRow(p.clip) then return end
            end
            local from, down = shown.offset, p.scroll:GetVerticalScroll()
            ns.Drag(function()
                local x, y = GetCursorPosition()
                local scale = p.clip:GetEffectiveScale()
                page.slider:SetValue(from - (x - x0) / scale)
                p.scroll:SetVerticalScroll(math.max(0, math.min(p.scroll:GetVerticalScrollRange(), down + (y - y0) / scale)))
            end)
        end)
        p.scroll:SetScript("OnMouseWheel", function(self, delta)
            local x = ns.CursorIn(p.clip)
            if IsShiftKeyDown() then page.slider:SetValue(page.slider:GetValue() - delta * 60)
            elseif x >= 0 and (wheel == "zoom" or IsControlKeyDown()) then zoom(delta > 0 and 1.25 or 0.8, x)
            else self:Wheel(delta) end
        end)
        return p
    end
    page.upper, page.lower = part("zoom"), part("scroll")
    page.lane = page.upper.lane -- for times under the cursor; both lanes have the same ones
    page.upper.scroll:SetPoint("TOPLEFT", 0, -TOP)
    -- Between them: drag it to give either part more room.
    page.divider = CreateFrame("Button", nil, page)
    page.divider:SetHeight(DIVIDER)
    local line = page.divider:CreateTexture(nil, "ARTWORK")
    line:SetPoint("LEFT")
    line:SetPoint("RIGHT")
    line:SetHeight(2)
    ns.Paint(line, 0.3, 0.34, 0.45, 1)
    local glow = page.divider:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    ns.Paint(glow, 0.5, 0.65, 1, 0.25)
    page.divider:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" then return end
        local _, y0 = ns.CursorIn(page)
        local from = page.upper.scroll:GetHeight()
        ns.Drag(function()
            local _, y = ns.CursorIn(page)
            GNAssignmentsDB.casts = math.max(44, from + y - y0)
            ns.PlacePanes()
        end)
    end)
    ns.Tooltip(page.divider, "Drag to resize", "More room for the boss casts or for the assignments.")

    page.slider = CreateFrame("Slider", nil, page, "BackdropTemplate")
    page.slider:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    ns.PaintBackdrop(page.slider, 0.15, 0.17, 0.23, 1)
    page.slider:SetOrientation("HORIZONTAL")
    page.slider:SetPoint("BOTTOMLEFT", NAMES, 2)
    page.slider:SetSize(page.laneWidth, 12)
    page.slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = page.slider:GetThumbTexture()
    ns.PaintVertex(thumb, 0.4, 0.5, 0.7, 1)
    thumb:SetSize(60, 12)
    page.slider:SetMinMaxValues(0, 1)
    page.slider:SetValue(0)
    page.slider:SetScript("OnValueChanged", function(_, value)
        shown.offset = value
        ns.PlaceLanes()
    end)
    page.hint = ns.Label(page, "GameFontDisableSmall")
    page.hint:SetPoint("BOTTOMLEFT", 2, 3)
    page.hint:SetWidth(NAMES - 8)
    page.hint:SetText("Wheel on the casts: zoom. Below: scroll.")
    -- A line down the whole page at the mouse.
    page.cross = CreateFrame("Frame", nil, page)
    page.cross:SetFrameLevel(page:GetFrameLevel() + 30)
    page.cross:SetSize(1, 10)
    page.cross.line = page.cross:CreateTexture(nil, "OVERLAY")
    page.cross.line:SetAllPoints()
    ns.Paint(page.cross.line, 1, 1, 1, 0.55)
    page.cross.back = page.cross:CreateTexture(nil, "BACKGROUND")
    page.cross.back:SetPoint("BOTTOM", page.cross, "TOP", 0, 0)
    page.cross.back:SetSize(34, 14)
    ns.Paint(page.cross.back, 0.85, 0.87, 0.92, 1)
    page.cross.time = ns.Label(page.cross, "GameFontHighlightSmall", "CENTER")
    page.cross.time:SetPoint("CENTER", page.cross.back)
    page.cross.time:SetTextColor(0, 0, 0, 1)
    page.cross:Hide()
    page:SetScript("OnUpdate", function() ns.PlaceCross() end)
    page:HookScript("OnHide", function()
        drag = nil
        ns.StopPlaying()
        if not ns.HideZoom then return end
        ns.HideZoom()
        ns.HideCooldownWindows()
    end)
    page.help = ns.Label(page, "GameFontDisableSmall")
    page.help:SetPoint("TOPLEFT", 2, -3)
    page.help:SetWidth(page:GetWidth() - 290)
end

function ns.PlaceCross()
    if not page.pps then return end
    local x, y = ns.CursorIn(page)
    x = drag and NAMES + drag.time * page.pps - shown.offset or x
    local on = x >= NAMES and x <= NAMES + page.laneWidth and (drag or y > TOP - 34 and y < page:GetHeight() - 16 and page:IsMouseOver())
    page.cross:SetShown(on and true or false)
    if not on or page.cross.x == x and page.cross.pps == page.pps and page.cross.offset == shown.offset then return end
    page.cross.x, page.cross.pps, page.cross.offset = x, page.pps, shown.offset
    page.cross:SetPoint("TOPLEFT", x, 2 - TOP)
    page.cross:SetHeight(page:GetHeight() - TOP - 16)
    page.cross.time:SetText(ns.TimeText((x - NAMES + shown.offset) / page.pps))
end

---------------------------------------------------------------------------
-- Play
---------------------------------------------------------------------------

local play -- { key, boss, group, tl, from, t0, steps, next, at, notes, frames }
local runner = CreateFrame("Frame")
runner:Hide()

function ns.Playing() return play ~= nil end

local function inFight()
    local NSI = _G.NorthernSkyRaidTools
    return IsEncounterInProgress and IsEncounterInProgress() or type(NSI) == "table" and NSI.EncounterID ~= nil
end

-- NSRT's frames are on the same layer as this window, so they go above it while playing.
local function settle()
    for f, strata in pairs(play.frames) do f:SetFrameStrata(strata) end
    play.frames = {}
end

local function clearShown()
    settle()
    if play.list and not inFight() then _G.NorthernSkyRaidTools:HideAllReminders() end
end

function ns.StopPlaying()
    if not play then return end
    clearShown()
    if ns.HidePopped then ns.HidePopped() end
    play = nil
    runner:Hide()
    page.play:SetText("Play")
    page.play:SetOn(false)
    page.playTime:SetText("")
    page.head:Hide()
end

-- What changes the reminders: the notes and where the phases start.
local function signature(boss, tl)
    local shared, own = ns.PlayNotes(GNAssignmentsDB.group, boss)
    local out = { shared, own }
    for _, p in ipairs(tl.stops) do out[#out + 1] = p.ph .. "@" .. p.at end
    for _, p in ipairs(ns.PopTimes and ns.PopTimes(boss, true) or {}) do out[#out + 1] = ("pop %s %d %s %s %s"):format(p.section.id, p.ph, p.at, p.dur, tostring(p.pop.mine)) end
    return table.concat(out, "\n")
end

-- Everything that happens from `from` on. Reminders already on screen by then come first.
local function schedule(boss, from)
    local tl, why = ns.GetTimeline(boss), nil
    play.tl, play.from, play.t0, play.at, play.next, play.boss = tl, from, GetTime(), from, 1, boss
    play.notes = signature(boss, tl)
    play.list, why = ns.PlayReminders(GNAssignmentsDB.group, boss, tl)
    local steps = {}
    for _, p in ipairs(tl.phases) do
        if p.at > from then steps[#steps + 1] = { at = p.at, order = 0 } end
    end
    local current = ns.PhaseAt(tl, from)
    for i, r in ipairs(play.list or {}) do
        if r.at >= from or r.ends > from and r.info.phase == current then
            steps[#steps + 1] = { at = math.max(from, r.at), order = i, show = r }
        end
    end
    -- Diagrams pop up as they would in the fight.
    for _, p in ipairs(ns.PopTimes and ns.PopTimes(boss, true) or {}) do
        local at, over = ns.FightTime(tl, p.ph, math.max(0, p.at))
        if not over and at + p.dur > from and (at >= from or p.ph == current) then
            steps[#steps + 1] = { at = math.max(from, at), order = 1e6, pop = p, ends = at + p.dur }
        end
    end
    table.sort(steps, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.order < b.order
    end)
    play.steps = steps
    return why
end

local function step(s)
    local NSI = _G.NorthernSkyRaidTools
    if s.pop then
        if ns.PopPicture then ns.PopPicture(play.boss, s.pop.section, s.ends - play.at, s.pop.pop.mine) end
        return
    end
    if not play.list then return end
    if not s.show then return clearShown() end -- a new phase, as NSRT does it
    local info, left = s.show.info, s.show.ends - play.at
    if left <= 0 then return end
    if play.at - s.show.at > 0.1 then
        info.totalDuration = info.dur
        info.expires = GetTime() + left
    end
    local ok, f = pcall(NSI.DisplayReminder, NSI, info)
    if not ok then
        if not play.failed then ns.Print("NSRT could not show a reminder: " .. tostring(f)) end
        play.failed = true
    elseif f and f.SetFrameStrata then
        play.frames[f] = play.frames[f] or f:GetFrameStrata()
        f:SetFrameStrata("DIALOG")
    end
end

local function placeHead()
    local x = play.at * page.pps - shown.offset
    local on = x >= 0 and x <= page.laneWidth
    page.head:SetShown(on)
    if on then
        page.head:SetPoint("TOPLEFT", NAMES + x, 2 - TOP)
        page.head:SetHeight(page:GetHeight() - TOP - 16)
    end
    return x
end

runner:SetScript("OnUpdate", function()
    if not play then return end
    if inFight() then return ns.StopPlaying() end
    local before = play.at
    play.at = play.from + GetTime() - play.t0
    while play.steps[play.next] and play.steps[play.next].at <= play.at do
        play.next = play.next + 1
        step(play.steps[play.next - 1])
    end
    if play.at >= play.tl.total then return ns.StopPlaying() end
    -- Near the right edge the timeline moves along, unless the line was scrolled out of view.
    local x = placeHead()
    if x > page.laneWidth * 0.75 and x <= page.laneWidth and not drag then
        page.slider:SetValue(shown.offset + (play.at - before) * page.pps)
        placeHead()
    end
    local text = ns.TimeText(math.floor(play.at))
    if play.text ~= text then
        play.text = text
        page.playTime:SetText(text)
    end
end)

function ns.Play()
    local boss = ns.GetBoss()
    if not boss or not page.pps then return end
    if inFight() then return ns.Print("You can't play the timeline during a boss fight.") end
    ns.StopPlaying()
    if not page.head then
        page.head = CreateFrame("Frame", nil, page)
        page.head:SetFrameLevel(page:GetFrameLevel() + 29)
        page.head:SetSize(2, 10)
        page.head.line = page.head:CreateTexture(nil, "OVERLAY")
        page.head.line:SetAllPoints()
        ns.Paint(page.head.line, 0.25, 1, 0.4, 0.9)
    end
    play = { key = shown.key, frames = {} }
    local why = schedule(boss, shown.offset / page.pps)
    if play.list then _G.NorthernSkyRaidTools:HideAllReminders() end
    if why then ns.Print(why) end
    page.play:SetText("Stop")
    page.play:SetOn(true)
    runner:Show()
    runner:GetScript("OnUpdate")(runner)
end

-- After every redraw: another boss stops it, a changed plan goes on from here.
local function keepPlaying(boss)
    if not play then return end
    if play.key ~= shown.key then return ns.StopPlaying() end
    if not moving and signature(boss, ns.GetTimeline(boss)) ~= play.notes then
        clearShown()
        schedule(boss, play.at)
    end
    placeHead()
end

-- A new cooldown where the mouse is, on the line it is on.
function ns.AddOnRow(clip)
    local boss = ns.GetBoss()
    local _, y = ns.CursorIn(clip)
    local time = math.max(0, ns.CursorIn(page.lane) / page.pps)
    for _, row in ipairs(page.rows) do
        if y >= row.y and y < row.y + ROW and (row.mine or ns.Arranging()) then
            local function add(name, spell, text) addAt(row.mine and ns.Personal(boss) or boss, time, name, spell, text) end
            if row.spell == 0 then ns.Prompt("Reminder text", "", function(v) if v ~= "" then add(row.name, nil, v) end end)
            elseif row.spell then add(row.name, row.spell)
            else
                ns.Menu(clip, function(root)
                    root:CreateTitle(("%s at %s"):format(ns.ColorName(row.name), ns.TimeText(math.floor(time + 0.5))))
                    spellEntries(root, row.name, add, row.mine and ns.Personal(boss))
                end)
            end
            return true
        end
    end
end

-- How the height is split. The casts never get more room than they need.
function ns.PlacePanes()
    local room = page:GetHeight() - TOP - 22 - DIVIDER
    local width = page:GetWidth() - 26
    local top = math.min(page.upper.height, GNAssignmentsDB.casts or room * 0.62, room - 80)
    page.upper.scroll:SetSize(width, top)
    page.divider:ClearAllPoints()
    page.divider:SetPoint("TOPLEFT", 0, -TOP - top)
    page.divider:SetWidth(width)
    page.lower.scroll:ClearAllPoints()
    page.lower.scroll:SetPoint("TOPLEFT", 0, -TOP - top - DIVIDER)
    page.lower.scroll:SetSize(width, room - top)
    ns.PlaceLanes()
end

function ns.PlaceLanes()
    page.upper.lane:SetPoint("TOPLEFT", -shown.offset, 0)
    page.lower.lane:SetPoint("TOPLEFT", -shown.offset, 0)
    page.rulerLane:SetPoint("TOPLEFT", -shown.offset, 0)
end

local function take(kind, create)
    local pool = pane.pools[kind] or {}
    pane.pools[kind] = pool
    local id = tostring(pane) .. kind
    counts[id] = (counts[id] or 0) + 1
    return ns.Pooled(pool, counts[id], function()
        local f = create()
        table.insert(page[kind], f)
        return f
    end)
end

local function label(text, y, header, indent)
    local fs = take("labels", function()
        local f = ns.Label(pane.content, "GameFontHighlightSmall")
        f:SetWordWrap(false)
        return f
    end)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", header and 2 or indent or 6, -y - 5)
    fs:SetWidth(header and pane.content:GetWidth() or NAMES - 6 - (indent or 6))
    fs:SetText(text)
end

local function bar(x, y, width, height, r, g, b, a)
    local t = take("bars", function() return pane.lane:CreateTexture(nil, "ARTWORK") end)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", x, -y)
    t:SetSize(math.max(1, width), height)
    ns.Paint(t, r, g, b, a)
end

-- An icon at a time. info: { tip = {..}, menu = fn, event = event, name = player }
-- A cooldown is switched on and off with a click and moved with a drag.
local function icon(spell, t, y, info)
    local f = take("icons", function()
        local b = CreateFrame("Button", nil, pane.lane)
        b:SetSize(18, 18)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.edge = b:CreateTexture(nil, "BACKGROUND")
        b.edge:SetPoint("TOPLEFT", -1, 1)
        b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
        b.texture = b:CreateTexture(nil, "ARTWORK")
        b.texture:SetAllPoints()
        b.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b:SetScript("OnClick", function(self, mouse)
            local allowed = mouse == "RightButton" and (self.info.open or ns.Editing() or self.info.mine) or ns.Arranging()
            if not allowed or self.dragged then return end
            local event, name = self.info.event, self.info.name
            if event and mouse == "LeftButton" then
                GameTooltip:Hide()
                local boss = self.info.boss
                change(boss, function() ns.SwitchEvent(boss, event, name, event.off == true) end)
            elseif self.info.menu then ns.Menu(self, self.info.menu) end
        end)
        -- Letting go after a drag must not count as a click.
        b:SetScript("OnMouseDown", function(self) self.dragged = nil end)
        b:SetScript("OnEnter", function(self)
            if drag then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.info.tip[1])
            for i = 2, #self.info.tip do GameTooltip:AddLine(self.info.tip[i], 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function(self)
            if not ns.Arranging() then return end
            -- A diagram's pop-up: only sideways, nothing else to show.
            local P = self.info.pop
            if P then
                local was = ns.FightTime(page.shown.tl, P.ph, math.max(0, P.at))
                local grab = ns.CursorIn(page.lane) / page.pps - was
                self.dragged = true
                GameTooltip:Hide()
                self:SetFrameLevel(page.lower.lane:GetFrameLevel() + 8)
                drag = { pop = P, time = was, was = was }
                self:SetScript("OnUpdate", function()
                    if not drag then return end
                    local time = math.max(0, math.floor(ns.CursorIn(page.lane) / page.pps - grab + 0.5))
                    if time == drag.last then return end
                    drag.time, drag.last = time, time
                    self:ClearAllPoints()
                    self:SetPoint("TOPLEFT", time * page.pps - 9, -self.y)
                end)
                return
            end
            if not self.info.event then return end
            local event, name = self.info.event, self.info.name
            local was = ns.FightTime(page.shown.tl, event.ph, event.t)
            local grab = ns.CursorIn(page.lane) / page.pps - was
            local frame, copy = self, IsAltKeyDown()
            self.dragged = true
            GameTooltip:Hide()
            if copy then
                -- The original stays where it is.
                frame = page.ghost
                frame:ClearAllPoints()
                frame.texture:SetTexture(ns.SpellIcon(event.spell))
                frame:Show()
            end
            frame:SetFrameLevel(page.lower.lane:GetFrameLevel() + 8)
            drag = { boss = self.info.boss, event = event, name = name, time = was, was = was, copy = copy }
            self:SetScript("OnUpdate", function()
                if not drag then return end
                local time = math.max(0, math.floor(ns.CursorIn(page.lane) / page.pps - grab + 0.5))
                if time == drag.last then return end
                drag.time, drag.last = time, time
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", page.lower.lane, "TOPLEFT", time * page.pps - 9, -self.y)
                ns.ShowZoom(page, page.shown, event, name, time, copy)
            end)
        end)
        b:SetScript("OnDragStop", function(self)
            self:SetScript("OnUpdate", nil)
            local d = drag
            drag = nil
            page.ghost:Hide()
            ns.HideZoom()
            if d and d.pop then
                if not d.last or d.time == d.was then return ns.Refresh() end
                local P = d.pop
                if ns.GetBoss() ~= P.boss or not ns.IndexOf(P.section.pops or {}, P.pop) then return ns.Refresh() end
                local tl = ns.GetTimeline(P.boss)
                change(P.boss, function()
                    if P.pop.spell then
                        -- Before a boss spell: the same distance from every cast it is on.
                        P.pop.lead = math.max(-60, math.min(60, math.floor(ns.FightTime(tl, P.ph, P.cast) - d.time + 0.5)))
                    else
                        P.pop.ph, P.pop.t = ns.PhaseAt(tl, d.time)
                        P.pop.lead = 0
                    end
                end)
                return
            end
            local boss = d and d.boss
            if not d or ns.GetBoss() ~= (boss.of or boss) or not ns.IndexOf(boss.events, d.event) then return end
            if not d.last or d.copy and d.time == d.was then return ns.Refresh() end
            local tl = ns.GetTimeline(boss)
            change(boss, function()
                local event = d.event
                if d.copy then
                    event = CopyTable(event)
                    event.names = { d.name }
                    table.insert(boss.events, event)
                else
                    event = ns.OwnEvent(boss, event, d.name)
                end
                ns.MoveEvent(event, tl, d.time)
            end)
        end)
        return b
    end)
    f.info, f.y = info, y + 2
    f:SetAlpha(info.dim and 0.35 or info.off and 0.45 or 1)
    f.texture:SetDesaturated(info.off == true)
    f:SetFrameLevel(pane.lane:GetFrameLevel() + 4)
    f:SetScript("OnUpdate", nil)
    f.texture:SetTexture(info.texture or ns.SpellIcon(spell))
    ns.Paint(f.edge, unpack(info.edge or { 0, 0, 0, 1 }))
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", t * page.pps - 9, -f.y)
end

local function gridStep(pps)
    for _, s in ipairs({ 1, 2, 5, 10, 15, 30, 60 }) do if s * pps >= 48 then return s end end
    return 120
end

function ns.DrawTimelinePage(boss)
    -- A file that is new in an update only loads after a full restart of the game, not after /reload.
    if not ns.DrawSpells then
        page.help:SetText("|cffff9040GN Assignments was updated. Close the game and start it again to use the timeline.|r")
        return
    end
    for _, kind in ipairs({ "tags", "stops", "labels", "icons", "bars", "lines", "ticks", "folds", "heads", "spellHits" }) do
        for _, f in ipairs(page[kind]) do
            f:Hide()
        end
    end
    wipe(counts)
    drag = nil
    ns.HideZoom()
    if not page.ghost then
        page.ghost = CreateFrame("Frame", nil, page.lower.lane)
        page.ghost:SetSize(18, 18)
        page.ghost.edge = page.ghost:CreateTexture(nil, "BACKGROUND")
        page.ghost.edge:SetPoint("TOPLEFT", -1, 1)
        page.ghost.edge:SetPoint("BOTTOMRIGHT", 1, -1)
        ns.Paint(page.ghost.edge, 0.25, 1, 0.4, 1)
        page.ghost.texture = page.ghost:CreateTexture(nil, "ARTWORK")
        page.ghost.texture:SetAllPoints()
        page.ghost.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    page.ghost:Hide()
    page.rows = {}
    pane = page.upper
    local editing, arrange = ns.Editing(), ns.Arranging()
    local tl = ns.GetTimeline(boss)
    page.paste:SetShown(arrange)
    page.all:SetOn(GNAssignmentsDB.allCasts)
    page.help:SetText(not editing and "" or arrange and "Cooldowns: click for on or off, drag to move, Alt-drag to copy, double-click a line for a new one. Click a name to pick spells."
        or "Right-click a cast, cooldown or empty spot. Press Edit to click and drag cooldowns.")

    local key = GNAssignmentsDB.group .. ":" .. boss.enc
    if shown.key ~= key then
        shown.key, shown.zoom, shown.offset = key, 1, 0
        page.upper.scroll:SetVerticalScroll(0)
        page.lower.scroll:SetVerticalScroll(0)
    end
    local length = moving or tl.total
    local pps = page.laneWidth / length * shown.zoom
    page.pps, page.len = pps, length
    local full = page.laneWidth * shown.zoom
    page.upper.lane:SetWidth(full)
    page.lower.lane:SetWidth(full)
    page.rulerLane:SetSize(full, 34)
    local offset = math.max(0, math.min(shown.offset, full - page.laneWidth))
    page.slider:SetMinMaxValues(0, full - page.laneWidth) -- this can move the slider by itself
    page.slider:SetShown(shown.zoom > 1)
    page.slider:GetThumbTexture():SetWidth(math.max(30, page.laneWidth / shown.zoom))
    shown.offset = offset
    page.slider:SetValue(shown.offset)

    -- Which rows are linked to which cast.
    local linked, rows = {}, {}
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            local here = {}
            for _, link in ipairs(line.links or {}) do
                for _, t in ipairs(ns.LinkTimes(link, tl)) do
                    local time, over = ns.FightTime(tl, link.ph, t)
                    local k = table.concat({ link.spell, link.name, link.ph, t }, "^")
                    here[#here + 1] = { time = time, over = over, spell = link.spell, name = link.name, key = k }
                    linked[k] = linked[k] or {}
                    local names = {}
                    for i, name in ipairs(line.names) do names[i] = ns.ColorName(name) end
                    table.insert(linked[k], "|cffffd100" .. section.title .. (line.label and " " .. line.label or "") .. ":|r " .. (#names > 0 and table.concat(names, ", ") or "nobody yet"))
                end
            end
            if #here > 0 then
                table.sort(here, function(a, b) return a.time < b.time end)
                rows[#rows + 1] = { section = section, line = line, at = here }
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.at[1].time ~= b.at[1].time then return a.at[1].time < b.at[1].time end
        return a.line.id < b.line.id
    end)

    local y = 0
    local function stripe(index) if index % 2 == 0 then bar(0, y, full, ROW, 1, 1, 1, 0.025) end end
    local OVER = "|cffff9040The phase has ended by then, so this won't happen|r"
    local function when(time, ph) return ("%s in the fight, %s"):format(ns.TimeText(time), ns.PhaseName(ph)) end

    -- Which cooldowns belong to which cast, for the tooltips.
    local castFor, usedOn = {}, {}
    page.shown = { tl = tl, casts = {}, uses = {} }
    local mine = ns.Personal(boss)
    for _, e in ipairs(mine.events) do if ns.CastOf(e, tl) then castFor[e] = true end end
    for _, e in ipairs(boss.events) do
        local a, i, picked = ns.CastOf(e, tl)
        if a then
            local k = table.concat({ a.spell, a.name, a.ph, a.times[i] }, "^")
            castFor[e] = k
            usedOn[k] = usedOn[k] or {}
            usedOn[k].picked = usedOn[k].picked or picked
            local names = {}
            for n, name in ipairs(e.names) do names[n] = ns.ColorName(name) end
            table.insert(usedOn[k], table.concat(names, ", ") .. ": " .. ns.EventLabel(e) .. (e.off and " |cff9aa4b8(off)|r" or ""))
        end
    end
    local function section(key, title, count)
        local b = take("folds", function() return ns.FoldButton(pane.content) end)
        b:Set(key)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 2, -y - 2)
        local folded = ns.Folded(key)
        label("        |cffffd100" .. title .. "|r" .. (folded and ("  |cff9aa4b8%d|r"):format(count) or ""), y, true)
        y = y + ROW
        return folded
    end

    -- One row per spell name for the whole fight. Casts after their phase's end
    -- are left out, unless somebody is assigned to them.
    local spells, byName = {}, {}
    for _, a in ipairs(tl.abilities) do
        for i, t in ipairs(a.times) do
            local k = table.concat({ a.spell, a.name, a.ph, t }, "^")
            local who, used = linked[k], usedOn[k]
            local wanted = who or used and used.picked
            local time, over = ns.FightTime(tl, a.ph, t)
            if (a.important or wanted or GNAssignmentsDB.allCasts) and (wanted or not over) then
                local row = byName[a.name]
                if not row then
                    row = { name = a.name, spell = a.spell, first = time }
                    byName[a.name] = row
                    spells[#spells + 1] = row
                end
                row.first = math.min(row.first, time)
                row[#row + 1] = { a = a, i = i, time = time, over = over, who = who, used = used, key = k }
            end
        end
    end
    table.sort(spells, function(a, b)
        if a.first ~= b.first then return a.first < b.first end
        return a.name < b.name
    end)
    for n, row in ipairs(spells) do
        stripe(n)
        label(ns.IconText(row.spell) .. " " .. row.name, y)
        for _, cast in ipairs(row) do
            local a, time = cast.a, cast.time
            local c = a.color or { 0.7, 0.7, 0.7 }
            if a.cast > 0 and not cast.over then bar((time - a.cast) * pps, y + 9, a.cast * pps, 4, c[1], c[2], c[3], 0.35) end
            if a.dur > 0 and not cast.over then bar(time * pps, y + 4, math.max(0, math.min(a.dur, tl.total - time)) * pps, 14, c[1], c[2], c[3], 0.35) end
            local tip = { ("%s %d of %d"):format(a.name, cast.i, #a.times), when(time, a.ph), a.category }
            if cast.over then tip[#tip + 1] = OVER end
            for _, text in ipairs(cast.who or {}) do tip[#tip + 1] = text end
            for _, text in ipairs(cast.used or {}) do tip[#tip + 1] = text end
            local edge = cast.who and { 0.25, 1, 0.4, 1 } or { c[1], c[2], c[3], 1 }
            table.insert(page.shown.casts, { time = time, spell = a.spell, edge = edge })
            tip[#tip + 1] = editing and "|cff40ff60Right-click to assign players or add a cooldown|r" or "|cff40ff60Right-click for a reminder only you get|r"
            icon(a.spell, time, y, { tip = tip, open = true, dim = cast.over, menu = castMenu(boss, a, cast.i), edge = edge })
        end
        y = y + ROW
    end
    if #spells == 0 then
        label(tl.source and "No boss casts to show. Try All casts." or "Boss casts come from Northern Sky Raid Tools, which isn't loaded or has none for this boss. You can add casts yourself: right-click the timeline here > New boss cast.", y, true)
        y = y + ROW
    end

    page.upper.height, pane, y = y + 2, page.lower, 0
    -- One line per spell. Returns the spells in order and the uses of each.
    local function linesOf(uses, name, picked)
        table.sort(uses, function(a, b) return a.time < b.time end)
        local bySpell, lines = {}, {}
        local function line(id)
            if not bySpell[id] then
                bySpell[id] = {}
                lines[#lines + 1] = id
            end
            return bySpell[id]
        end
        for _, use in ipairs(uses) do table.insert(line(use.e.spell or 0), use) end
        for _, id in ipairs(picked) do line(id) end
        for _, list in pairs(bySpell) do ns.MarkEarly(list) end
        -- In the order of the spell window, text reminders last.
        local order = { [0] = 1e9 }
        for i, s in ipairs(ns.cooldowns[ns.ClassOf(name) or ""] or {}) do order[s[1]] = i end
        table.sort(lines, function(a, b)
            local x, z = order[a] or 1e8, order[b] or 1e8
            if x ~= z then return x < z end
            return a < b
        end)
        return lines, bySpell
    end

    local function drawUse(use, name, r, g, b, bars, own)
        local e = use.e
        if bars and not use.over and not e.off then
            if use.cd then bar(use.time * pps, y + 4, math.min(use.cd, length - use.time) * pps, ROW - 8, r, g, b, 0.22) end
            if e.len then bar(use.time * pps, y + 4, math.min(e.len, length - use.time) * pps, ROW - 8, r, g, b, 0.5) end
        end
        local tip = { ns.EventLabel(e), (ns.Base(name)) .. ", " .. when(use.time, e.ph) }
        if castFor[e] then
            local a, n = ns.CastOf(e, tl)
            tip[#tip + 1] = ("For %s %d"):format(a.name, n)
        end
        if use.early then tip[#tip + 1] = "|cffff6060Still on cooldown from the last use|r" end
        if use.over then tip[#tip + 1] = OVER end
        if e.off then tip[#tip + 1] = own and "|cffff9040Off|r" or "|cffff9040Off: not in the note or in Your jobs|r"
        elseif e.job then tip[#tip + 1] = "Shows in Your jobs" end
        if editing or own then tip[#tip + 1] = arrange and ("|cff40ff60Click to turn %s, drag to move, Alt-drag to copy, right-click for options|r"):format(e.off and "on" or "off") or "|cff40ff60Right-click for options|r" end
        icon(e.spell, use.time, y, { tip = tip, dim = use.over, menu = eventMenu(own or boss, e, name), open = own ~= nil, mine = not own and not e.off and ns.IsMe(name) == "exact", boss = own or boss, event = e, name = name, off = e.off, edge = use.early and { 1, 0.2, 0.2, 1 } or { 0, 0, 0, 1 } })
    end

    -- A player's name and a line per spell. own = the user's own reminders.
    local function drawPlayer(name, uses, own)
        local r, g, b = ns.ClassRGB(name)
        local lines, bySpell = linesOf(uses, name, ns.PickedSpells(own or boss, name))

        local key = (own and "mine:" or "cd:") .. ns.Key(name)
        local folded = ns.Folded(key)
        local head = take("heads", function()
            local f = CreateFrame("Button", nil, pane.content)
            f:SetSize(NAMES - 2, ROW - 2)
            f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            f.back = f:CreateTexture(nil, "BACKGROUND")
            f.back:SetAllPoints()
            local glow = f:CreateTexture(nil, "HIGHLIGHT")
            glow:SetAllPoints()
            ns.Paint(glow, 1, 1, 1, 0.1)
            f.text = ns.Label(f, "GameFontHighlightSmall")
            f.text:SetPoint("TOPLEFT", 26, -5)
            f.text:SetWidth(NAMES - 54)
            f.text:SetWordWrap(false)
            f.count = ns.Label(f, "GameFontDisableSmall", "RIGHT")
            f.count:SetPoint("TOPRIGHT", -5, -5)
            f:SetScript("OnClick", function(self, mouse)
                if mouse == "RightButton" then
                    if self.mine then ns.Menu(self, playerMenu(ns.Personal(ns.GetBoss()), self.name))
                    elseif ns.Editing() or ns.IsMe(self.name) == "exact" then ns.Menu(self, playerMenu(ns.GetBoss(), self.name)) end
                elseif self.mine then ns.ShowSpells(self.name, true)
                elseif ns.Arranging() and not ns.IsToken(self.name) then ns.ShowSpells(self.name) end
            end)
            f:SetScript("OnEnter", function(self)
                if not self.mine and not ns.Arranging() then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText((ns.Base(self.name)))
                GameTooltip:AddLine("Click to choose spells, right-click for more.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            f:SetScript("OnLeave", GameTooltip_Hide)
            return f
        end)
        head.name, head.key, head.mine = name, key, own and true or nil
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 0, -y - 1)
        ns.Paint(head.back, r, g, b, 0.2)
        head.text:SetText(ns.ColorName(name))
        head.count:SetText(#uses > 0 and tostring(#uses) or "")
        if #lines > 0 then
            local fold = take("folds", function() return ns.FoldButton(pane.content) end)
            fold:SetFrameLevel(head:GetFrameLevel() + 2)
            fold:Set(key)
            fold:ClearAllPoints()
            fold:SetPoint("TOPLEFT", 2, -y - 2)
        end
        bar(0, y + 1, full, ROW - 2, r, g, b, 0.1)
        page.rows[#page.rows + 1] = { y = y, name = name, mine = own and true, spell = #lines == 1 and folded and lines[1] or nil }
        if folded then for _, use in ipairs(uses) do drawUse(use, name, r, g, b, false, own) end end
        y = y + ROW
        for i, id in ipairs(folded and {} or lines) do
            stripe(i)
            label(id == 0 and "Text reminders" or ns.IconText(id) .. " " .. (ns.SpellName(id) or "Spell " .. id), y, nil, 26)
            if not own and ns.IsMe(name) == "exact" then
                local hit = take("spellHits", function()
                    local b = CreateFrame("Button", nil, pane.content)
                    b:SetSize(NAMES - 2, ROW - 2)
                    b:RegisterForClicks("RightButtonUp")
                    local glow = b:CreateTexture(nil, "HIGHLIGHT")
                    glow:SetAllPoints()
                    ns.Paint(glow, 1, 1, 1, 0.06)
                    b:SetScript("OnClick", function(self) ns.Menu(self, spellRowMenu(self.boss, self.name, self.spell)) end)
                    return b
                end)
                hit.boss, hit.name, hit.spell = boss, name, id
                hit:ClearAllPoints()
                hit:SetPoint("TOPLEFT", 0, -y - 1)
                hit:Show()
            end
            page.rows[#page.rows + 1] = { y = y, name = name, mine = own and true, spell = id }
            for _, use in ipairs(bySpell[id]) do drawUse(use, name, r, g, b, true, own) end
            y = y + ROW
        end
    end

    -- The user's own, for each of their characters, on top.
    local mineFrom = y
    if not section("mine", "My reminders (only you)", #mine.events) then
        for _, name in ipairs(ns.MyChars(boss)) do
            local uses = {}
            for _, e in ipairs(ns.EventsOf(mine, name)) do
                local time, over = ns.FightTime(tl, e.ph, e.t)
                uses[#uses + 1] = { e = e, time = time, over = over }
                table.insert(page.shown.uses, { time = time, e = e, name = name })
            end
            drawPlayer(name, uses, mine)
        end
        if type(_G.NorthernSkyRaidTools) ~= "table" and #mine.events > 0 then
            label("|cffff9040Northern Sky Raid Tools isn't loaded. It is what shows these in the fight.|r", y, true)
            y = y + ROW
        end
    end
    page.mine = { mineFrom, y }
    y = y + 8

    -- Diagrams that pop up in the fight go with the assignments: a line each, with how long they stay up.
    local pops, popOrder, popsOf = ns.PopTimes and ns.PopTimes(boss) or {}, {}, {}
    for _, p in ipairs(pops) do
        if not popsOf[p.section] then popsOf[p.section] = {} popOrder[#popOrder + 1] = p.section end
        table.insert(popsOf[p.section], p)
    end
    local linksFolded = section("links", "Assignments linked to casts", #rows + #popOrder)
    for i, r in ipairs(linksFolded and {} or rows) do
        stripe(i)
        label(r.section.title .. (r.line.label and ": " .. r.line.label or ""), y)
        local names = {}
        for k, name in ipairs(r.line.names) do names[k] = ns.ColorName(name) end
        for _, at in ipairs(r.at) do
            local tip = { r.section.title .. (r.line.label and " " .. r.line.label or ""), ("%s at %s"):format(at.name, ns.TimeText(at.time)), #names > 0 and table.concat(names, ", ") or "Nobody yet" }
            if r.line.note then tip[#tip + 1] = r.line.note end
            if at.over then tip[#tip + 1] = OVER end
            if editing then tip[#tip + 1] = "|cff40ff60Right-click to change this row|r" end
            icon(at.spell, at.time, y, { tip = tip, dim = at.over, menu = ns.RowMenu(boss, r.section, r.line), edge = r.line.mute and { 0.4, 0.4, 0.4, 1 } or { 0.25, 1, 0.4, 1 } })
        end
        y = y + ROW
    end
    for n, sec in ipairs(linksFolded and {} or popOrder) do
        stripe(#rows + n)
        local title = sec.title and sec.title ~= "" and sec.title or "Diagram"
        label(("|T%s:14:14|t %s"):format(ns.DIAGRAM_ICON, title), y)
        for _, p in ipairs(popsOf[sec]) do
            local time, over = ns.FightTime(tl, p.ph, math.max(0, p.at))
            if not over then
                bar(time * pps, y + 4, math.max(0, math.min(p.dur, tl.total - time)) * pps, 14, 0.4, 0.75, 1, 0.3)
                local tip = { title .. " pops up", when(time, p.ph), ("Stays up for %d sec"):format(p.dur) }
                local box = ns.PopBox(boss, p.pop)
                tip[#tip + 1] = box and ("Only for the players in %s"):format(box.title) or "For everyone"
                if p.pop.mine then tip[#tip + 1] = "The picture shows only each player's own name" end
                local hidden = ns.PopHidden(boss, sec, p.pop)
                if hidden then tip[#tip + 1] = "|cff9aa4b8Hidden on your screen|r" end
                tip[#tip + 1] = editing and "|cff40ff60Right-click for its options" .. (ns.Arranging() and ", drag to move it" or "") .. "|r" or "|cff40ff60Right-click to hide it on your screen|r"
                icon(nil, time, y, { tip = tip, texture = ns.DIAGRAM_ICON, edge = box and { 1, 0.82, 0.25, 1 } or { 0.4, 0.75, 1, 1 },
                    pop = { boss = boss, section = sec, pop = p.pop, ph = p.ph, at = p.at, cast = p.cast }, open = true, off = hidden,
                    menu = function(root)
                        root:CreateTitle(title)
                        ns.PopItemMenu(root, boss, sec, p.pop)
                    end })
            end
        end
        y = y + ROW
    end
    if #rows + #popOrder == 0 and not linksFolded then
        label("|cff9aa4b8None yet. " .. (editing and "Right-click a boss cast above to make one." or "") .. "|r", y, true)
        y = y + ROW
    end

    y = y + 8
    -- Every player on the boss, then whoever else still has something here.
    local byPlayer, rostered, gone = {}, {}, {}
    local function player(name, list)
        local k = ns.Key(name)
        if not byPlayer[k] then
            byPlayer[k] = {}
            list[#list + 1] = name
        end
        return byPlayer[k]
    end
    for _, name in ipairs(boss.roster) do player(name, rostered) end
    for _, e in ipairs(boss.events) do
        local time, over = ns.FightTime(tl, e.ph, e.t)
        for _, name in ipairs(e.names) do
            table.insert(player(name, ns.IsToken(name) and rostered or gone), { e = e, time = time, over = over })
            table.insert(page.shown.uses, { time = time, e = e, name = name })
        end
    end

    local function planned(list)
        local n = 0
        for _, name in ipairs(list) do n = n + #byPlayer[ns.Key(name)] end
        return n
    end
    if not section("cooldowns", "On this boss", planned(rostered)) then
        for _, name in ipairs((ns.Sorted(rostered))) do drawPlayer(name, byPlayer[ns.Key(name)]) end
        if #rostered == 0 then
            label("|cff9aa4b8Nobody yet. Put players on this boss on the Roster tab.|r", y, true)
            y = y + ROW
        end
    end
    if #gone > 0 then
        y = y + 8
        if not section("cooldowns2", "Not on this boss, but planned here", planned(gone)) then
            for _, name in ipairs((ns.Sorted(gone))) do drawPlayer(name, byPlayer[ns.Key(name)]) end
        end
    end

    page.lower.height = y + 6
    local step = gridStep(pps)
    for _, p in ipairs({ page.upper, page.lower }) do
        pane = p
        p.content:SetHeight(p.height)
        p.clip:SetSize(page.laneWidth, math.max(p.height, page:GetHeight()))
        p.lane:SetHeight(p.height)
        for t = 0, length, step do
            local line = take("lines", function() return p.lane:CreateTexture(nil, "BACKGROUND") end)
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", t * pps, 0)
            line:SetSize(1, page:GetHeight() + p.height)
            ns.Paint(line, 1, 1, 1, 0.07)
        end
    end
    for t = 0, length, step do
        local tick = take("ticks", function() return ns.Label(page.rulerLane, "GameFontDisableSmall") end)
        tick:ClearAllPoints()
        tick:SetPoint("TOPLEFT", t * pps + 2, -19)
        tick:SetText(ns.TimeText(t))
    end

    -- Where each phase starts: a tag on the ruler and a line down the page. Both
    -- can be dragged.
    local function grip(f)
        f:RegisterForClicks("RightButtonUp")
        f:SetScript("OnMouseDown", function(self, mouse)
            if mouse == "LeftButton" and ns.Arranging() then dragPhase(self.index) end
        end)
        f:SetScript("OnClick", function(self)
            local current = ns.GetBoss()
            if ns.Editing() then ns.Menu(self, phaseMenu(current, ns.GetTimeline(current), self.index)) end
        end)
        return f
    end
    for i, p in ipairs(tl.stops) do
        local tag = take("tags", function()
            local b = grip(ns.Button(page.rulerLane, "", 44))
            b:SetHeight(16)
            b:SetBackdropColor(0.45, 0.34, 0.08, 1)
            return b
        end)
        tag.index = i
        tag:SetText(p.finish and "End" or ns.PhaseName(p.ph))
        tag:ClearAllPoints()
        -- The end sits at the right edge, so its tag goes on the left of the line.
        tag:SetPoint(p.finish and "TOPRIGHT" or "TOPLEFT", page.rulerLane, "TOPLEFT", p.at * pps, 0)
        for _, part in ipairs(i > 1 and { page.upper, page.lower } or {}) do
            pane = part
            local stop = take("stops", function()
                local b = grip(CreateFrame("Button", nil, part.lane))
                b.line = b:CreateTexture(nil, "ARTWORK")
                b.line:SetPoint("TOPLEFT", 3, 0)
                b.line:SetPoint("BOTTOMLEFT", 3, 0)
                b.line:SetWidth(2)
                ns.Paint(b.line, 1, 0.8, 0.2, 0.55)
                local glow = b:CreateTexture(nil, "HIGHLIGHT")
                glow:SetAllPoints()
                ns.Paint(glow, 1, 0.8, 0.2, 0.25)
                return b
            end)
            stop.index = i
            stop:SetSize(8, page:GetHeight() + part.height)
            stop:SetFrameLevel(part.lane:GetFrameLevel() + 1)
            stop:ClearAllPoints()
            stop:SetPoint("TOPLEFT", p.at * pps - 4, 0)
        end
    end
    ns.PlacePanes()
    ns.DrawSpells()
    keepPlaying(boss)
end
