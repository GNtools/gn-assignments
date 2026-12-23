-- "My jobs": a small window with only the user's own assignments, when it opens
-- by itself, and the pictures that open from it.
local ADDON, ns = ...

local jobs, picture, options, list
local closed -- closed by hand, so "always" leaves it alone until the next pull
local fight -- the pull that is running: { enc, start }

BINDING_NAME_GNASSIGNMENTS_MYJOBS = "Show or hide My jobs"
local BINDING = "GNASSIGNMENTS_MYJOBS"

local DEFAULT = { show = "note", secs = 20, scale = 0.75, alpha = 0.7, phase = false, picScale = 1, picAlpha = 0.65, pops = true, spots = true }
local placing -- the windows can be dragged to their place while this is on
local MODES = {
    { "note", "When the raid leader sends the note" },
    { "always", "Always" },
    { "start", "For the first %d seconds of a fight" },
    { "fight", "For the whole fight" },
    { "never", "Never" },
}

local function saved()
    GNAssignmentsDB.jobs = GNAssignmentsDB.jobs or {}
    return GNAssignmentsDB.jobs
end
local function get(key)
    local v = saved()[key]
    if v == nil then return DEFAULT[key] end
    return v
end

---------------------------------------------------------------------------
-- What is in it
---------------------------------------------------------------------------

-- The boss of a pull, in the group this user is in.
local function fightBoss(enc)
    local db = GNAssignmentsDB
    if not db.data then return end
    -- This character first, then another of my characters; the group on screen when it's a tie.
    local function score(g)
        local boss, best = ns.GetBoss(g, enc), 0
        for _, name in ipairs(boss and boss.roster or {}) do
            local me = ns.IsMe(name)
            if me == "exact" then return 2 elseif me then best = 1 end
        end
        return best
    end
    local group = db.group or 1
    local best = score(group)
    for g in ipairs(db.data.groups) do
        local s = score(g)
        if s > best then group, best = g, s end
    end
    return (ns.GetBoss(group, enc))
end
local function currentBoss() return fight and fightBoss(fight.enc) or (ns.GetBoss()) end

-- "P2" and "Phase 2" -> 2
local function phaseOf(name)
    name = name:lower()
    return tonumber(name:match("^p%s*(%d+%.?%d*)") or name:match("^phase%s*(%d+%.?%d*)") or name:match("^stage%s*(%d+%.?%d*)"))
end
local function isBreak(name) return name:lower():find("^inter") ~= nil end

-- Northern Sky works out the phase of a boss that has more than one.
function ns.HasPhases(boss) return #ns.GetTimeline(boss).phases > 1 end

-- Which segments and reminders belong to this moment of the pull: two functions,
-- or nothing when everything should show. Bosses that Northern Sky runs as one
-- long phase go by the start times of the segments (boss.starts). What can't be
-- placed always shows.
local function thisPhase(boss)
    if not fight or not get("phase") then return end
    local segments, on = ns.Segments(boss), {}
    fight.tl = fight.tl or ns.GetTimeline(boss)
    local tl = fight.tl
    if #tl.phases > 1 then
        local NSI = _G.NorthernSkyRaidTools
        local now = type(NSI) == "table" and NSI.EncounterID == fight.enc and NSI.Phase
        if type(now) ~= "number" or issecretvalue and issecretvalue(now) then return end
        local best, inBreak
        for i, name in ipairs(segments) do
            local ph = phaseOf(name)
            if ph and ph <= now then best = math.max(best or ph, ph) end
            if isBreak(name) then
                -- It stands between two numbered ones, like the phases 1.5 and 1.75.
                local low, high = 0, nil
                for k = 1, i - 1 do low = phaseOf(segments[k]) or low end
                for k = #segments, i + 1, -1 do high = phaseOf(segments[k]) or high end
                high = high or low + 1
                local known = false
                for _, p in ipairs(tl.phases) do known = known or p.ph > low and p.ph < high end
                on[name] = not known or now > low and now < high
                inBreak = inBreak or known and on[name]
            end
        end
        for _, name in ipairs(segments) do
            local ph = phaseOf(name)
            if ph then on[name] = ph == best and not inBreak end
        end
        return function(name) return on[name] ~= false end, function(e) return e.ph == now end
    end
    if not (boss.starts and next(boss.starts)) then return end
    local at, before, from, to = GetTime() - fight.start, 0, 0, math.huge
    local times = {}
    for _, name in ipairs(segments) do
        -- One without a time of its own starts with the one before it.
        if boss.starts[name] or phaseOf(name) or isBreak(name) then
            before = boss.starts[name] or before
            times[name] = before
        end
    end
    for _, t in pairs(times) do if t <= at then from = math.max(from, t) else to = math.min(to, t) end end
    return function(name) return times[name] == nil or times[name] == from end, function(e)
        local t = ns.FightTime(tl, e.ph, e.t)
        return t >= from and t < to
    end
end

local function jobText(job, tl)
    local text = (job.level == "alt" and "|cffffe040" or "|cff40ff60") .. job.title .. "|r"
    if job.label then text = text .. ": |cffffffff" .. job.label .. "|r" end
    if job.type == "kicks" and job.of > 1 then
        text = text .. " |cffffffff- kick " .. table.concat(job.slots, ", ") .. " of " .. job.of .. "|r"
    end
    if job.level == "alt" then text = text .. " |cff9aa4b8(listed under another character)|r" end
    if #job.others > 0 and #job.others <= 4 then
        local names = {}
        for i, name in ipairs(job.others) do names[i] = (ns.Base(name)) end
        text = text .. " |cff9aa4b8with " .. table.concat(names, ", ") .. "|r"
    end
    if job.note then text = text .. "\n      |cffd8c890" .. job.note .. "|r" end
    for _, link in ipairs(job.links or {}) do
        text = text .. "\n      " .. ns.IconText(link.spell, 12) .. " |cff70b0ff" .. ns.LinkText(link, tl) .. "|r"
    end
    return text
end

-- segmentOn, eventOn: from thisPhase, to leave out what isn't now.
function ns.JobsText(boss, segmentOn, eventOn)
    local out, phase, tl = {}, nil, ns.GetTimeline(boss)
    for _, job in ipairs(ns.MyJobs(boss)) do
        if not segmentOn or segmentOn(job.phase) then
            if job.phase ~= (phase or "") then
                phase = job.phase
                out[#out + 1] = "|cffffd100" .. ns.SegmentTitle(phase) .. "|r"
            end
            out[#out + 1] = "  " .. jobText(job, tl)
        end
    end
    for _, from in ipairs({ boss, ns.Personal(boss) }) do
        for _, e in ipairs(from.events) do
            for _, name in ipairs(e.names) do
                if e.job and not e.off and (not eventOn or eventOn(e)) and ns.IsMe(name) == "exact" then
                    out[#out + 1] = ("  |cff70b0ff%s %s|r %s %s"):format(ns.PhaseName(e.ph), ns.TimeText(e.t), e.spell and ns.IconText(e.spell, 12) or "", e.text or ns.SpellName(e.spell) or "")
                    break
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The windows
---------------------------------------------------------------------------

-- Size, opacity and place. The place is kept as the top left corner on the screen.
local function dress(f, key, scale, alpha, x, y)
    f:SetScale(scale)
    f:SetAlpha(alpha)
    local at = saved()[key]
    f:ClearAllPoints()
    if at then f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at.x / scale, at.y / scale)
    else f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x / scale, y / scale) end -- x, y from the top left corner
end
local function window(name, key)
    local f = ns.Panel(UIParent, 0.05, 0.06, 0.08, 0.9, name)
    f:SetFrameStrata("DIALOG")
    ns.Movable(f)
    f:SetScript("OnDragStart", function(self) if placing then self:StartMoving() end end)
    -- While placing: a green edge and what to do.
    f.edge = ns.Panel(f, 0, 0, 0, 0)
    f.edge:SetPoint("TOPLEFT", -2, 2)
    f.edge:SetPoint("BOTTOMRIGHT", 2, -2)
    f.edge:SetBackdropBorderColor(0.3, 1, 0.45, 1)
    f.edge:EnableMouse(false)
    f.edge.text = ns.Label(f.edge, "GameFontNormalSmall", "CENTER")
    f.edge.text:SetPoint("BOTTOM", f, "TOP", 0, 4)
    f.edge.text:SetText("|cff60ff80Drag to place. Click the anchor when done.|r")
    f.edge:Hide()
    -- The anchor: places this window and the others that open by themselves.
    f.anchor = CreateFrame("Button", nil, f)
    f.anchor:SetSize(18, 18)
    f.anchor:SetPoint("TOPRIGHT", -32, -8)
    f.anchor:Hide() -- only on the windows it places
    f.anchor:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f.anchor.tex = f.anchor:CreateTexture(nil, "ARTWORK")
    f.anchor.tex:SetAllPoints()
    f.anchor.tex:SetTexture(ns.MEDIA .. "anchor.png")
    f.anchor.tex:SetVertexColor(0.7, 0.72, 0.8)
    f.anchor:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then return ns.ResetPlaces() end
        ns.PlaceWindows(not placing)
    end)
    ns.Tooltip(f.anchor, "Place the windows", "Click, then drag My jobs and the diagram window where you want them. Click the anchor again to lock them there. Right-click: back to where they started.")
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local scale = self.scaled or 1
        -- h: the screen's height then, so the spot can be told from the top too.
        saved()[key] = { x = self:GetLeft() * scale, y = self:GetTop() * scale, h = UIParent:GetHeight() }
    end)
    return f
end

local function close()
    closed = true
    if jobs then jobs:Hide() end
end

local function drawJobs()
    local boss = currentBoss()
    if not boss then jobs:Hide() return end
    if fight then fight.tl = nil end
    local segmentOn, eventOn = thisPhase(boss)
    local lines = ns.JobsText(boss, segmentOn, eventOn)
    jobs.drawn = table.concat(lines, "\n")
    jobs.title:SetText(boss.name)
    jobs.text:SetText(#lines > 0 and jobs.drawn or segmentOn and "Nothing for you in this phase." or "Nothing flagged for you on this boss.")
    for _, b in ipairs(jobs.pictures) do b:Hide() end
    local n = 0
    for _, section in ipairs(boss.sections) do
        if section.type == "diagram" and n < 8 and (not segmentOn or segmentOn(section.phase)) then
            n = n + 1
            local b = ns.Pooled(jobs.pictures, n, function()
                return ns.Button(jobs, "", 174, function(self) ns.ShowPicture(self.boss, self.section) end)
            end)
            b.boss, b.section = boss, section
            b:SetText((section.phase ~= "" and section.phase .. ": " or "") .. section.title)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", jobs.text, "BOTTOMLEFT", ((n - 1) % 2) * 180, -10 - math.floor((n - 1) / 2) * 28)
        end
    end
    -- In a pull only what is needed.
    jobs.full:SetShown(not fight)
    jobs.settings:SetShown(not fight)
    jobs.reminders:SetShown(not fight)
    jobs:SetSize(380, jobs.text:GetStringHeight() + (fight and 50 or 88) + math.ceil(n / 2) * 28)
    jobs.scaled = get("scale")
    dress(jobs, "place", get("scale"), get("alpha"), 142, -6)
end

function ns.ShowMyJobs()
    if not currentBoss() then return end
    closed = nil
    if not jobs then
        jobs = window("GNAssignmentsMyJobs", "place")
        jobs.title = ns.Label(jobs, "GameFontNormalLarge")
        jobs.title:SetPoint("TOPLEFT", 12, -10)
        jobs.text = ns.Label(jobs, "GameFontHighlight")
        jobs.text:SetPoint("TOPLEFT", 12, -34)
        jobs.text:SetWidth(356)
        jobs.text:SetSpacing(3)
        local x = ns.CloseButton(jobs, close)
        x:SetPoint("TOPRIGHT", -6, -6)
        jobs.anchor:ClearAllPoints()
        jobs.anchor:SetPoint("RIGHT", x, "LEFT", -6, 0)
        jobs.anchor:Show()
        jobs.full = ns.Button(jobs, "Full plan", 90, function() ns.Open() end)
        jobs.full:SetPoint("BOTTOMLEFT", 10, 10)
        jobs.settings = ns.Button(jobs, "Options", 80, function() ns.ShowJobsOptions() end, "When this opens, its size and opacity, a key for it, and how the pictures look.")
        jobs.settings:SetPoint("BOTTOMLEFT", 106, 10)
        jobs.reminders = ns.Button(jobs, "Reminders", 90, function() ns.ShowReminderList() end, "Turn off single reminders from the note, only on your screen.")
        jobs.reminders:SetPoint("BOTTOMLEFT", 192, 10)
        jobs.pictures = {}
        -- The phase changes without a redraw of anything else.
        local wait = 0
        jobs:SetScript("OnUpdate", function(_, elapsed)
            if not fight or not get("phase") then return end
            wait = wait + (elapsed or 0)
            if wait < 0.5 then return end
            wait = 0
            local boss = currentBoss()
            local segmentOn, eventOn = boss and thisPhase(boss)
            if boss and table.concat(ns.JobsText(boss, segmentOn, eventOn), "\n") ~= jobs.drawn then drawJobs() end
        end)
    end
    jobs:Show()
    drawJobs()
end

function ns.ToggleMyJobs()
    if jobs and jobs:IsShown() then close() else ns.ShowMyJobs() end
end
GNAssignments_ToggleMyJobs = function() ns.ToggleMyJobs() end

-- The leader sent the note of a boss.
function ns.JobsFromNote()
    if get("show") == "note" or jobs and jobs:IsShown() then ns.ShowMyJobs() end
end

local drawPicture
function ns.RefreshMyJobs()
    if list and list:IsShown() then drawList() end
    if get("show") == "always" and not closed and not (jobs and jobs:IsShown()) and GNAssignmentsDB.data then ns.ShowMyJobs()
    elseif jobs and jobs:IsShown() then drawJobs() end
    if picture and picture:IsShown() then drawPicture() end
end

---------------------------------------------------------------------------
-- A picture for during the fight: only to look at
---------------------------------------------------------------------------

local WIDTH = 500

function drawPicture()
    local ref = picture.ref
    local boss, section = ref and ns.GetBoss(ref.group, ref.enc), nil
    for _, s in ipairs(boss and boss.sections or {}) do if s.id == ref.id and s.pic then section = s end end
    picture.scaled = get("picScale")
    if not section then
        -- Only while placing: an empty one to put where pop-ups should show.
        if not placing then picture:Hide() return end
        picture.title:SetText("Diagrams pop up here")
        picture.clip:Hide()
        picture:SetSize(WIDTH + 12, WIDTH * 0.6 + 34)
        dress(picture, "picPlace", get("picScale"), get("picAlpha"), 713, 0)
        return
    end
    picture.clip:Show()
    local height = WIDTH * section.pic.h / 1000
    picture.title:SetText(section.title)
    picture:SetSize(WIDTH + 12, height + 34)
    local view = section.view
    local z = view and view.z or 1
    picture.clip:SetSize(WIDTH, height)
    picture.canvas:SetSize(WIDTH * z, height * z)
    picture.canvas:ClearAllPoints()
    picture.canvas:SetPoint("TOPLEFT", (view and view.x or 0) * WIDTH, -(view and view.y or 0) * height)
    -- A pop-up can show only each player's own name; one opened by hand shows everyone's.
    picture.canvas.mine = picture.popped and picture.popMine or false
    ns.DrawDiagram(picture.canvas, boss, section, WIDTH * z / 1000)
    picture.scaled = get("picScale")
    dress(picture, "picPlace", get("picScale"), get("picAlpha"), 713, 0)
end

local function makePicture()
    if picture then return end
    picture = window("GNAssignmentsPicture", "picPlace")
    picture.title = ns.Label(picture, "GameFontNormal")
    picture.title:SetPoint("TOPLEFT", 10, -8)
    local x = ns.CloseButton(picture)
    x:SetPoint("TOPRIGHT", -4, -4)
    picture.anchor:ClearAllPoints()
    picture.anchor:SetPoint("RIGHT", x, "LEFT", -6, 0)
    picture.anchor:Show()
    picture.clip = CreateFrame("Frame", nil, picture)
    picture.clip:SetPoint("TOPLEFT", 6, -28)
    picture.clip:SetClipsChildren(true)
    picture.canvas = CreateFrame("Frame", nil, picture.clip)
    picture.canvas:SetPoint("TOPLEFT", 0, 0)
    picture.canvas:SetClipsChildren(true)
    picture:Hide()
end

-- The same button again closes it.
function ns.ShowPicture(boss, section)
    makePicture()
    picture.popped, picture.popMine = nil, nil
    local old = picture.ref
    picture.ref = { group = ns.GroupOf(boss), enc = boss.enc, id = section.id }
    if picture:IsShown() and old and old.group == picture.ref.group and old.enc == boss.enc and old.id == section.id then picture:Hide() return end
    picture:Show()
    drawPicture()
end

-- A diagram that pops up in the fight for a while. One opened by hand stays.
local function popPicture(boss, section, secs, mine)
    makePicture()
    picture.ref = { group = ns.GroupOf(boss), enc = boss.enc, id = section.id }
    local untilAt = GetTime() + secs
    picture.popped, picture.popMine = untilAt, mine == true
    picture:Show()
    drawPicture()
    C_Timer.After(secs, function()
        if picture.popped == untilAt then
            picture.popped = nil
            picture:Hide()
        end
    end)
end

-- For Play on the Timeline tab: the same pop-up, if pop-ups are on.
function ns.PopPicture(boss, section, secs, mine)
    if get("pops") and secs > 0 then popPicture(boss, section, secs, mine) end
end
function ns.HidePopped()
    if picture and picture.popped then
        picture.popped = nil
        picture:Hide()
    end
end

---------------------------------------------------------------------------
-- Placing the windows
---------------------------------------------------------------------------

function ns.PlacingWindows() return placing == true end
function ns.PlaceWindows(on)
    placing = on and true or nil
    if placing then
        ns.ShowMyJobs()
        makePicture()
        if not picture:IsShown() then
            picture.sample = true
            local boss = currentBoss()
            picture.ref = nil
            for _, s in ipairs(boss and boss.sections or {}) do
                if s.pic then picture.ref = { group = ns.GroupOf(boss), enc = boss.enc, id = s.id } break end
            end
            picture:Show()
            drawPicture()
        end
    else
        -- Locking keeps where both are, moved or not.
        for _, f in ipairs({ jobs, picture }) do
            if f and f:IsShown() and f:GetLeft() then
                local scale = f.scaled or 1
                saved()[f == jobs and "place" or "picPlace"] = { x = f:GetLeft() * scale, y = f:GetTop() * scale, h = UIParent:GetHeight() }
            end
        end
        if picture and picture.sample then
            picture.sample = nil
            picture:Hide()
        end
    end
    for _, f in ipairs({ jobs, picture }) do
        if f then
            f.edge:SetShown(placing == true)
            f.anchor.tex:SetVertexColor(placing and 0.4 or 0.7, placing and 1 or 0.72, placing and 0.55 or 0.8)
        end
    end
end
function ns.ResetPlaces()
    saved().place, saved().picPlace = nil, nil
    ns.RefreshMyJobs()
    if picture and picture:IsShown() then drawPicture() end
    ns.Print("My jobs and the diagram window are back where they started.")
end

---------------------------------------------------------------------------
-- The note's reminders for me, each one on or off on this screen only
---------------------------------------------------------------------------

local function drawList()
    local boss = currentBoss()
    if not boss then list:Hide() return end
    local items = ns.MyNoteReminders(boss)
    list.title:SetText("Reminders: " .. boss.name)
    for _, b in ipairs(list.rows) do b:Hide() end
    local y = 58
    for i, r in ipairs(items) do
        local b = ns.Pooled(list.rows, i, function()
            local b = ns.Button(list, "", 376, function(self)
                ns.HideReminder(self.key, not ns.ReminderHidden(self.key))
                drawList()
            end)
            b:SetHeight(22)
            b.text:SetJustifyH("LEFT")
            return b
        end)
        local hidden = ns.ReminderHidden(r.key)
        b.key = r.key
        b:SetText(("%s%s %s  %s %s|r"):format(hidden and "|cff707070" or "|cffffffff", hidden and "Off" or "On ", ns.PhaseName(r.ph) .. " " .. ns.TimeText(r.t),
            r.spell and ns.IconText(r.spell, 14) or "", r.text or ""))
        b:SetOn(not hidden)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 12, -y)
        y = y + 25
    end
    list.empty:SetShown(#items == 0)
    list:SetHeight(y + (#items == 0 and 30 or 8))
end

function ns.ShowReminderList()
    if not list then
        list = window("GNAssignmentsReminderList", "listPlace")
        list:SetWidth(400)
        tinsert(UISpecialFrames, "GNAssignmentsReminderList")
        list.title = ns.Label(list, "GameFontNormalLarge")
        list.title:SetPoint("TOPLEFT", 12, -10)
        local about = ns.Label(list, "GameFontDisableSmall")
        about:SetPoint("TOPLEFT", 12, -32)
        about:SetWidth(370)
        about:SetText("Click one to turn it off or on. Only on your screen. If the plan moves it, it shows again.")
        list.empty = ns.Label(list, "GameFontHighlight")
        list.empty:SetPoint("TOPLEFT", 12, -60)
        list.empty:SetText("The note has no reminders for you on this boss.")
        local x = ns.CloseButton(list)
        x:SetPoint("TOPRIGHT", -6, -6)
        list.rows = {}
        local at = saved().listPlace
        if not at then list:SetPoint("CENTER", 400, 0) end
    end
    if saved().listPlace then dress(list, "listPlace", 1, 1, 0, 0) end
    list:Show()
    drawList()
end

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------

-- A key as the game writes it, or nil while only Shift, Ctrl or Alt is down.
local function keyName(key)
    if key:match("^[LR]?SHIFT$") or key:match("^[LR]?CTRL$") or key:match("^[LR]?ALT$") or key:match("^[LR]?META$") or key == "UNKNOWN" then return end
    return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
end
local function setKey(key)
    if InCombatLockdown() then ns.Print("Keys can't be changed in combat.") return end
    local old = GetBindingKey(BINDING)
    if key then
        local used = GetBindingAction(key)
        if used and used ~= "" and used ~= BINDING then
            ns.Print(("%s is already used for \"%s\". Pick another key."):format(key, _G["BINDING_NAME_" .. used] or used))
            return
        end
    end
    while old do
        SetBinding(old)
        old = GetBindingKey(BINDING)
    end
    if key then SetBinding(key, BINDING) end
    SaveBindings(GetCurrentBindingSet())
end

local function buildOptions()
    local o = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsJobsOptions")
    options = o
    o:SetPoint("CENTER", -400, 0) -- beside what it changes
    o:SetFrameStrata("FULLSCREEN_DIALOG")
    ns.Movable(o)
    tinsert(UISpecialFrames, "GNAssignmentsJobsOptions")
    local x = ns.CloseButton(o)
    x:SetPoint("TOPRIGHT", -6, -6)
    local y = 12
    local function title(text, font)
        local l = ns.Label(o, font or "GameFontNormal")
        l:SetPoint("TOPLEFT", 14, -y)
        l:SetText(text)
        y = y + (font and 28 or 20)
    end
    local function put(key, value)
        saved()[key] = value
        o.mark()
        ns.RefreshMyJobs()
    end
    local function slider(text, key, low, high, step, shown)
        local s = ns.Slider(o, text, 332, low, high, step, shown, function(v) put(key, v) end)
        s:SetPoint("TOPLEFT", 14, -y)
        s.key = key
        o.sliders[#o.sliders + 1] = s
        y = y + 26
        return s
    end
    local function button(text, width, left, onClick)
        local b = ns.Button(o, text, width, onClick)
        b:SetHeight(22)
        b:SetPoint("TOPLEFT", left, -y)
        return b
    end
    local function percent(v) return ("%d%%"):format(v * 100 + 0.5) end
    o.sliders, o.modes = {}, {}

    title("My jobs", "GameFontNormalLarge")
    title("Opens by itself")
    for i, mode in ipairs(MODES) do
        o.modes[i] = button("", 332, 14, function()
            closed = nil
            put("show", mode[1])
        end)
        y = y + 25
    end
    y = y + 4
    o.secs = slider("Seconds", "secs", 5, 120, 5, function(v) return v .. " s" end)
    o.key = button("", 332, 14, function(self, mouse)
        if mouse == "RightButton" then
            setKey()
            o.listening = nil
        else
            o.listening = not o.listening
        end
        o.mark()
    end)
    o.key:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ns.Tooltip(o.key, "Key", "Click, then press the key. Works in every mode above, also in a fight. Escape cancels, right-click removes the key.")
    o:SetScript("OnKeyDown", function(_, key)
        if not o.listening then return end
        local name = keyName(key)
        if not name then return end
        o.listening = nil
        if key ~= "ESCAPE" then setKey(name) end
        o.mark()
    end)
    y = y + 32
    title("Window")
    slider("Size", "scale", 0.5, 2, 0.05, percent)
    slider("Opacity", "alpha", 0.1, 1, 0.05, percent)
    o.phase = button("In a fight, only show the current phase", 332, 14, function() put("phase", not get("phase")) end)
    ns.Tooltip(o.phase, "Current phase", "Goes by your segments. P1, Phase 2 and Intermission are matched to the phase Northern Sky is in. On bosses it treats as one long phase, it goes by the time under right-click on a segment > Starts at. Whatever can't be matched always shows.")
    y = y + 34
    title("Pictures opened from it")
    -- Shows one to try it on, if none is open.
    local function sample()
        if picture and picture:IsShown() then return end
        local boss = currentBoss()
        for _, section in ipairs(boss and boss.sections or {}) do if section.pic then return ns.ShowPicture(boss, section) end end
    end
    for _, s in ipairs({ slider("Size", "picScale", 0.4, 2, 0.05, percent), slider("Opacity", "picAlpha", 0.1, 1, 0.05, percent) }) do s.before = sample end
    o.pops = button("Pop up diagrams during the fight", 332, 14, function() put("pops", not get("pops")) end)
    ns.Tooltip(o.pops, "Pop-ups", "Diagrams the plan sets to pop up before a boss spell or at a time. Right-click a diagram's title > Pop up in the fight.")
    y = y + 28
    o.place = button("Place the windows", 332, 14, function() ns.PlaceWindows(not placing) o.mark() end)
    y = y + 34
    title("Notices")
    o.spots = button("Tell me when my assignments change", 332, 14, function() put("spots", not get("spots")) end)
    ns.Tooltip(o.spots, "Assignment changes", "When a plan comes in from someone else: what moved in Your jobs, and a new place that isn't where you usually stand on that boss.")
    y = y + 34
    o:SetSize(360, y)

    function o.mark()
        for i, b in ipairs(o.modes) do
            b:SetText((MODES[i][2]:format(get("secs"))))
            b:SetOn(get("show") == MODES[i][1])
        end
        o.secs:SetAlpha(get("show") == "start" and 1 or 0.4)
        for _, s in ipairs(o.sliders) do s:Set(get(s.key)) end
        o.phase:SetOn(get("phase"))
        o.pops:SetOn(get("pops"))
        o.spots:SetOn(get("spots"))
        o.place:SetOn(placing == true)
        o.place:SetText(placing and "Placing: drag them, then click here or the anchor" or "Place the windows")
        o.key:SetText(o.listening and "|cff40ff60Press a key, Escape to cancel|r" or "Key to show or hide it: " .. (GetBindingKey(BINDING) or "none"))
        o.key:SetOn(o.listening and true or false)
        -- Only takes the keyboard while it waits for a key.
        o:EnableKeyboard(o.listening and true or false)
    end
    o:SetScript("OnHide", function()
        o.listening = nil
        o:EnableKeyboard(false)
    end)
end

function ns.ShowJobsOptions()
    if not options then buildOptions() end
    options:Show()
    options.mark()
end

---------------------------------------------------------------------------
-- Pulls
---------------------------------------------------------------------------

-- The moments a diagram pops up: phase, seconds into that phase, how long.
-- forMe: only the ones for this player (a pop-up can be for the players in a box).
function ns.PopTimes(boss, forMe)
    local out, tl = {}, ns.GetTimeline(boss)
    for _, section in ipairs(boss.sections) do
        for _, pop in ipairs(section.pic and section.pops or {}) do
            if not forMe or ns.PopForMe(boss, pop) and not ns.PopHidden(boss, section, pop) then
                if pop.spell then
                    for _, a in ipairs(tl.abilities) do
                        if a.spell == pop.spell and a.ph == pop.ph then
                            for i, t in ipairs(a.times) do
                                if pop.n == 0 or pop.n == i then out[#out + 1] = { section = section, pop = pop, ph = a.ph, at = t - pop.lead, dur = pop.dur, cast = t } end
                            end
                        end
                    end
                else
                    out[#out + 1] = { section = section, pop = pop, ph = pop.ph, at = pop.t - pop.lead, dur = pop.dur }
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.ph ~= b.ph then return a.ph < b.ph end return a.at < b.at end)
    return out, tl
end

-- Each phase starts when Northern Sky says it does; the first one with the pull.
local popper = CreateFrame("Frame")
local popWait = 0
function ns.PopTick(elapsed)
    popWait = popWait + (elapsed or 1)
    if popWait < 0.1 or not fight or not fight.pops then return end
    popWait = 0
    local now = GetTime()
    local NSI = _G.NorthernSkyRaidTools
    local ph = type(NSI) == "table" and NSI.EncounterID == fight.enc and NSI.Phase
    if type(ph) == "number" and not (issecretvalue and issecretvalue(ph)) and not fight.phaseStart[ph] then fight.phaseStart[ph] = now end
    for _, p in ipairs(fight.pops) do
        local start = fight.phaseStart[p.ph]
        if not p.done and start and now >= start + p.at then
            p.done = true
            local left = start + p.at + p.dur - now
            if left > 0.5 then popPicture(fight.boss, p.section, left, p.pop.mine) end
        end
    end
end
popper:SetScript("OnUpdate", function(_, elapsed) ns.PopTick(elapsed) end)

function ns.PullStarted(enc)
    fight = { enc = enc, start = GetTime() }
    local mode = get("show")
    local boss = fightBoss(enc)
    if boss and get("pops") then
        local tl
        fight.pops, tl = ns.PopTimes(boss, true)
        fight.boss = boss
        fight.phaseStart = { [tl.phases[1] and tl.phases[1].ph or 1] = fight.start }
    end
    if (mode == "start" or mode == "fight") and boss and #ns.JobsText(boss) > 0 then
        ns.ShowMyJobs()
        if mode == "start" then
            local this = fight
            C_Timer.After(get("secs"), function() if fight == this and jobs:IsShown() then close() end end)
        end
    else
        closed = nil
        ns.RefreshMyJobs()
    end
end

function ns.PullEnded()
    if not fight then return end
    fight = nil
    if picture and picture.popped then picture.popped = nil picture:Hide() end
    if get("show") == "fight" and jobs then jobs:Hide() end
    ns.RefreshMyJobs()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ENCOUNTER_START")
events:RegisterEvent("ENCOUNTER_END")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, enc)
    if event == "ENCOUNTER_START" then ns.PullStarted(enc)
    elseif event == "ENCOUNTER_END" then ns.PullEnded()
    else
        -- The saved plan is ready a moment after logging in.
        C_Timer.After(2, function()
            if not (IsEncounterInProgress and IsEncounterInProgress()) then fight = nil end
            ns.RefreshMyJobs()
            ns.CheckMySpots()
        end)
    end
end)

---------------------------------------------------------------------------
-- Where I usually stand, and telling me when that changes
---------------------------------------------------------------------------

-- "Soaks - Group 2" for every row that has me in it and shows in Your jobs.
local function spotsOf(boss)
    local out, set = {}, {}
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            for i, name in ipairs(line.job and line.names or {}) do
                if ns.IsMe(name) then
                    local spot = (section.phase ~= "" and section.phase .. ": " or "") .. section.title
                        .. (line.label and line.label ~= "" and " - " .. line.label or "")
                        .. ((section.type == "kicks" or section.type == "soakgroups") and (" (#%d)"):format(i) or "")
                    if not set[spot] then set[spot] = true out[#out + 1] = spot end
                end
            end
        end
    end
    return out, set
end
ns.SpotsOf = spotsOf

-- Saved variables are shared by all my characters, so each one has its own memory
-- (db.spots.chars), and in it each boss of each group.
-- quiet: only remember, as after my own edits.
function ns.CheckMySpots(quiet)
    local db = GNAssignmentsDB
    local who = UnitName("player")
    if not db.data or not who then return end
    who = who .. "-" .. (GetRealmName and GetRealmName() or "")
    if not db.spots or not db.spots.chars then db.spots = { chars = {} } end
    local memory = db.spots.chars[who] or { last = {}, usual = {} }
    db.spots.chars[who] = memory
    local news, seen = {}, {}
    for _, group in ipairs(db.data.groups) do
        for _, b in ipairs(group.bosses) do
            local enc = b.enc
            local boss = not seen[enc] and fightBoss(enc)
            seen[enc] = true
            if boss then
                local now, nowSet = spotsOf(boss)
                local at = ns.GroupOf(boss) .. "|" .. enc
                local last = memory.last[at]
                local usual = memory.usual[at] or {}
                if last and not quiet and get("spots") then
                    local lastSet, gone, new = {}, {}, {}
                    for _, s in ipairs(last) do lastSet[s] = true if not nowSet[s] then gone[#gone + 1] = s end end
                    for _, s in ipairs(now) do if not lastSet[s] then new[#new + 1] = s end end
                    local lines = {}
                    local function odd(s) return usual[s] and "" or "  |cffff9040not your usual spot|r" end
                    if #gone == 1 and #new == 1 then
                        lines[1] = ("Moved: |cff9aa4b8%s|r  >  |cffffffff%s|r%s"):format(gone[1], new[1], odd(new[1]))
                    else
                        for _, s in ipairs(new) do lines[#lines + 1] = ("New: |cffffffff%s|r%s"):format(s, odd(s)) end
                        for _, s in ipairs(gone) do lines[#lines + 1] = ("No longer: |cff9aa4b8%s|r"):format(s) end
                    end
                    if #lines > 0 then news[#news + 1] = "|cffffd100" .. boss.name .. "|r\n" .. table.concat(lines, "\n") end
                end
                memory.last[at] = now
                for _, s in ipairs(now) do usual[s] = true end
                memory.usual[at] = usual
            end
        end
    end
    if #news > 0 then ns.Notice("Your assignments changed" .. (db.by and (" (from %s)"):format(db.by) or ""), table.concat(news, "\n\n")) end
end
