-- Cooldowns on the timeline: the window with a player's spells, the options of
-- one cooldown and the close-up while dragging.
local ADDON, ns = ...

ns.sounds = { "01", "02", "03", "04", "05", "06", "07", "08", "09", "10", "5seconds321", "Adds", "Beam", "Blue", "Bomb", "Boss", "Boss Buffed", "Break", "Charge", "Clear", "Collect", "Debuff", "Dispel",
    "Done", "DropPool", "DropStar", "East", "Feather", "Fire", "Fixate", "Frost", "Fung", "Gate", "Go Light", "Green", "HealAbsorb", "Hide", "Interrupt", "Large", "Left", "Light", "Linked", "Macro",
    "MindControl", "Moon", "Move", "Next", "No Star", "North", "Obelisk", "Orange", "Orb", "Pillar", "Purple", "Ranged", "Red", "Right", "Root", "Rune", "RunOut", "Safe", "Shroom", "Skull", "Small",
    "Soak", "Solo", "South", "Spread", "Stack", "Suck", "Targeted", "Taunt", "Void", "West", "Yellow" }
local COLORS = { "1 0.15 0.15 1", "0.15 1 0.15 1", "0.2 0.4 1 1", "1 1 0.2 1", "0 1 1 1", "0.65 0.15 1 1", "1 0.5 0 1", "1 0.4 0.7 1", "1 1 1 1", "0.7 0.4 0.15 1" }

local function change(boss, fn) return ns.Change({ boss }, fn) end
local function kindName(event) return event.text or ns.SpellName(event.spell) or "Reminder" end

local function window(name, width, height)
    local f = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, name)
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    ns.Movable(f)
    tinsert(UISpecialFrames, name)
    f.title = ns.Label(f, "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 14, -12)
    return f
end

local function spellButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetPoint("TOPLEFT", -2, 2)
    b.edge:SetPoint("BOTTOMRIGHT", 2, -2)
    b.texture = b:CreateTexture(nil, "ARTWORK")
    b.texture:SetAllPoints()
    b.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return b
end

---------------------------------------------------------------------------
-- A player's spells. Lit ones have a line on the timeline.
---------------------------------------------------------------------------

local spells

-- How often this player uses each spell on the boss. 0 = text only.
function ns.SpellCounts(boss, name)
    local counts = {}
    for _, e in ipairs(ns.EventsOf(boss, name)) do counts[e.spell or 0] = (counts[e.spell or 0] or 0) + 1 end
    return counts
end

-- The plan, or the user's own reminders.
local function target()
    local boss = ns.GetBoss()
    return boss and spells.mine and ns.Personal(boss) or boss
end

local function pick(id)
    local boss, name = target(), spells.name
    local on = ns.IndexOf(ns.PickedSpells(boss, name), id) ~= nil
    if not on and (ns.SpellCounts(boss, name)[id] or 0) > 0 then
        spells.hint:SetText("Already planned on this boss, so its line shows until you delete those.")
        return
    end
    spells.said = nil
    ns.PickSpell(boss, name, id, not on)
end

function ns.DrawSpells()
    if not spells or not spells:IsShown() then return end
    local boss, name = target(), spells.name
    if not boss or not (spells.mine or ns.Arranging()) then
        spells:Hide()
        return
    end
    for _, b in ipairs(spells.icons) do b:Hide() end
    for _, fs in ipairs(spells.labels) do fs:Hide() end
    spells.title:SetText(ns.ColorName(name) .. "  on " .. boss.name .. (spells.mine and "  |cff9aa4b8only for you|r" or ""))
    spells.hint:SetText(spells.mine and "Click a spell for a line, then double-click the line to add it."
        or "Click a spell to give it a line on this boss's timeline.")
    local counts, picked, known = ns.SpellCounts(boss, name), ns.PickedSpells(boss, name), { [0] = true }
    local groups = {}
    for i, kind in ipairs(ns.kinds) do groups[i] = { title = kind[2] } end
    for _, s in ipairs(ns.cooldowns[ns.ClassOf(name) or ""] or {}) do
        if ns.SpellName(s[1]) then
            known[s[1]] = true
            for i, kind in ipairs(ns.kinds) do if kind[1] == s[3] then table.insert(groups[i], s[1]) end end
        end
    end
    local other = { title = "Other" }
    for id in pairs(counts) do
        if not known[id] then
            known[id] = true
            other[#other + 1] = id
        end
    end
    for _, id in ipairs(picked) do
        if not known[id] then
            known[id] = true
            other[#other + 1] = id
        end
    end
    table.sort(other)
    groups[#groups + 1] = other

    local y, n, rows = 62, 0, 0
    for _, group in ipairs(groups) do
        if #group > 0 then
            rows = rows + 1
            local fs = ns.Pooled(spells.labels, rows, function() return ns.Label(spells, "GameFontNormal") end)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", 14, -y - 8)
            fs:SetText(group.title)
            for i, id in ipairs(group) do
                n = n + 1
                local b = ns.Pooled(spells.icons, n, function()
                    local b = spellButton(spells, 30)
                    b.count = ns.Label(b, "GameFontHighlightSmall", "RIGHT")
                    b.count:SetPoint("BOTTOMRIGHT", -1, 1)
                    b:SetScript("OnClick", function(self) pick(self.id) end)
                    b:SetScript("OnEnter", function(self)
                        GameTooltip:SetOwner(self, "ANCHOR_TOP")
                        GameTooltip:SetText(ns.SpellName(self.id) or "Spell " .. self.id)
                        local cd = ns.CooldownOf(self.id)
                        if cd then GameTooltip:AddLine("Cooldown " .. ns.TimeText(cd), 1, 1, 1) end
                        if self.used then GameTooltip:AddLine(self.used .. " planned on this boss", 1, 1, 1) end
                        GameTooltip:Show()
                    end)
                    b:SetScript("OnLeave", GameTooltip_Hide)
                    return b
                end)
                b.id, b.used = id, counts[id]
                local on = b.used or ns.IndexOf(picked, id)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", 130 + (i - 1) % 8 * 38, -y - math.floor((i - 1) / 8) * 38)
                b.texture:SetTexture(ns.SpellIcon(id))
                b.texture:SetDesaturated(not on)
                b:SetAlpha(on and 1 or 0.5)
                ns.Paint(b.edge, on and 0.25 or 0.2, on and 0.9 or 0.22, on and 0.45 or 0.28, 1)
                b.count:SetText(b.used and tostring(b.used) or "")
            end
            y = y + math.ceil(#group / 8) * 38 + 6
        end
    end
    if rows == 0 then spells.hint:SetText("Set this character's class on the Players tab to see its spells. You can always add one by ID or name.") end
    spells.text:SetOn(counts[0] or ns.IndexOf(picked, 0))
    spells:SetHeight(y + 48)
end

-- mine: for the user's own reminders, which need no Edit.
function ns.ShowSpells(name, mine)
    if not spells then
        spells = window("GNAssignmentsSpells", 452, 300)
        spells.icons, spells.labels = {}, {}
        spells.hint = ns.Label(spells, "GameFontDisableSmall")
        spells.hint:SetPoint("TOPLEFT", 14, -36)
        spells.hint:SetWidth(424)
        spells.text = ns.Button(spells, "Text reminders", 120, function() pick(0) end, "A line for reminders without a spell.")
        spells.text:SetPoint("BOTTOMLEFT", 14, 12)
        local other = ns.Button(spells, "Other spell", 140, function()
            ns.SpellPrompt("Spell ID or name", function(id)
                if not ns.IndexOf(ns.PickedSpells(target(), spells.name), id) then pick(id) end
            end)
        end)
        other:SetPoint("BOTTOMLEFT", 140, 12)
        local close = ns.Button(spells, CLOSE, 90, function() spells:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -14, 12)
    end
    spells.name, spells.mine = name, mine
    spells:Show()
    ns.DrawSpells()
end

---------------------------------------------------------------------------
-- Options of one cooldown, or of a row linked to casts. Nothing changes until Save.
---------------------------------------------------------------------------

local options

local function seconds(text)
    local t = ns.ParseTime(text)
    return t and t > 0 and t or nil
end
local function plain(t) return (("%.2f"):format(t):gsub("0+$", ""):gsub("%.$", "")) end

local function save()
    local o = options
    local boss, event, name, line = o.boss, o.event, o.name, o.line
    if ns.GetBoss() ~= (boss.of or boss) or not (line and ns.FindLine(boss, o.section.id, line.id) == line or event and ns.IndexOf(boss.events, event)) then
        o.hint:SetText(("|cffff9040Somebody changed this %s in the meantime. Close this and open it again.|r"):format(line and "row" or "cooldown"))
        return
    end
    local tl = ns.GetTimeline(boss)
    local at = ns.ParseTime(o.at:GetText())
    local text = ns.trim((o.text:GetText():gsub("[|;]", "")))
    local say = ns.trim((o.say:GetText():gsub("[|;]", "")))
    local sound = ns.trim((o.sound:GetText():gsub("[|;]", "")))
    -- Words typed in the box are meant to be read out, even with "Their setting" still picked.
    if say ~= "" and o.tts == nil then o.tts = "own" end
    -- Without a spell it needs something to show, read out or play.
    if event and text == "" and not event.spell and not (o.tts == "own" and say ~= "") and sound == "" then
        o.hint:SetText("|cffff9040A reminder without a spell needs a text, words to read out or a sound.|r")
        return
    end
    local sidText = ns.trim(o.sid:GetText())
    local cd, len, ch, sid = seconds(o.cd:GetText()), seconds(o.len:GetText()), tonumber(o.ch:GetText()), tonumber(sidText)
    -- A spell can be given by name too.
    if not sid and sidText ~= "" then
        local found = ns.FindSpells(sidText, 1)[1]
        if not found and ns.Scanning() then o.hint:SetText("|cffff9040Still looking through every spell. Save again in a moment.|r") return end
        if not found then o.hint:SetText(("|cffff9040No spell found for \"%s\". Use its ID or part of its name.|r"):format(sidText)) return end
        sid = found.id
    end
    if event and cd == ns.CooldownOf(event.spell) then cd = nil end
    if ch then ch = math.max(1, math.min(10, math.floor(ch))) end
    if ch == 1 then ch = nil end
    if sid and (sid < 1 or event and sid == event.spell) then sid = nil end
    local glow = {}
    for _, b in ipairs(o.glows) do if b.on and b:IsShown() then glow[#glow + 1] = b.unit end end
    for _, unit in ipairs(o.strangers) do glow[#glow + 1] = unit end
    local countdown, dur, timer = seconds(o.countdown:GetText()), seconds(o.dur:GetText()), seconds(o.timer:GetText())
    -- "Shows for 0": Northern Sky shows nothing and reads out at the fight time itself.
    if event and not dur and ns.ParseTime(ns.trim(o.dur:GetText())) == 0 then dur = 0 end
    local fields = {
        { "DisplayType", o.display }, { "TTS", o.tts == "own" and (say ~= "" and say or "true") or o.tts }, { "countdown", countdown and ("%d"):format(math.max(1, countdown)) }, { "dur", dur and plain(dur) },
        { "TTSTimer", timer and plain(timer) }, { "colors", o.color }, { "sound", sound ~= "" and sound or nil }, { "glowunit", #glow > 0 and table.concat(glow, " ") or nil },
    }
    if line then
        local section = o.section
        local function set(l)
            for _, f in ipairs(fields) do if f[1] ~= "dur" then l.x = ns.SetField(l.x, f[1], f[2]) end end
            l.sid = sid and math.floor(sid)
            l.lead = dur and math.max(1, math.min(60, math.floor(dur))) or nil
            l.mute, l.job = not o.remind or nil, o.job or nil
        end
        o:Hide()
        change(boss, function()
            line.say = nil
            if text ~= "" and text ~= ns.ReminderText(section, line) then line.say = text end
            set(line)
            if o.same then for _, l in ipairs(section.lines) do if l.links then set(l) end end end
        end)
        return
    end
    local function apply(e)
        e.cd, e.len, e.ch, e.sid = cd, len, ch, sid
        for _, f in ipairs(fields) do e.x = ns.SetField(e.x, f[1], f[2]) end
    end
    o:Hide()
    change(boss, function()
        event = ns.OwnEvent(boss, event, name)
        event.text = text ~= "" and text or nil
        event.job = o.job or nil
        event.hide = o.hide or nil
        if at and ns.TimeText(at) ~= o.was then ns.MoveEvent(event, tl, at) end
        apply(event)
        for _, e in ipairs(ns.EventsOf(boss, name)) do
            if e ~= event and (o.allJobs or o.same and event.spell and e.spell == event.spell) then
                e = ns.OwnEvent(boss, e, name)
                if o.allJobs then e.job = o.job or nil end
                if o.same and event.spell and e.spell == event.spell then apply(e) end
            end
        end
    end)
end

local function buildOptions()
    local o = window("GNAssignmentsOptions", 560, 640)
    options = o
    o.hint = ns.Label(o, "GameFontHighlightSmall")
    o.hint:SetPoint("TOPLEFT", 14, -34)
    o.hint:SetWidth(532)
    local y = 54
    local function title(text)
        local fs = ns.Label(o, "GameFontNormal")
        fs:SetPoint("TOPLEFT", 14, -y)
        fs:SetText(text)
        y = y + 18
        return fs
    end
    local function name(text, x)
        local fs = ns.Label(o, "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", x, -y - 6)
        fs:SetText(text)
        return fs
    end
    local function input(x, width)
        local box = ns.Panel(o, 0.03, 0.03, 0.05, 1)
        box:SetPoint("TOPLEFT", x, -y)
        box:SetSize(width, 22)
        local edit = CreateFrame("EditBox", nil, box)
        edit:SetPoint("TOPLEFT", 6, 0)
        edit:SetPoint("BOTTOMRIGHT", -6, 0)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal)
        edit:SetMaxLetters(120)
        edit:SetScript("OnEnterPressed", save)
        edit:SetScript("OnEscapePressed", function() o:Hide() end)
        return edit
    end
    -- One of several. key = field of o, values = { { value, text, width } }
    local function choice(key, x, values)
        local buttons = {}
        for i, v in ipairs(values) do
            local b = ns.Button(o, v[2], v[3], function()
                o[key] = v[1]
                -- Words only go with "These words".
                if key == "tts" and v[1] ~= "own" then o.say:SetText("") end
                o.mark()
            end)
            b:SetHeight(22)
            b:SetPoint("TOPLEFT", x, -y)
            b.value = v[1]
            buttons[i] = b
            x = x + v[3] + 4
        end
        o.choices[key] = buttons
        return x
    end
    local function toggle(key, text, x, width)
        local b = ns.Button(o, text, width, function()
            o[key] = not o[key]
            o.mark()
        end)
        b:SetHeight(22)
        b:SetPoint("TOPLEFT", x, -y)
        o.toggles[key] = b
    end
    o.choices, o.toggles, o.glows, o.strangers, o.swatches = {}, {}, {}, {}, {}

    -- A row has no time or cooldown of its own. It lists its casts here instead.
    o.casts = ns.Label(o, "GameFontHighlightSmall")
    o.casts:SetPoint("TOPLEFT", 14, -y)
    o.casts:SetSize(532, 42)
    o.casts:SetSpacing(2)
    o.timing = {
        title("Cooldown"),
        name("Fight time", 14), name("Cooldown", 162), name("Lasts", 298), name("Charges", 406),
    }
    o.at, o.cd, o.len, o.ch = input(90, 56), input(226, 56), input(334, 56), input(462, 40)
    for _, edit in ipairs({ o.at, o.cd, o.len, o.ch }) do o.timing[#o.timing + 1] = edit:GetParent() end
    y = y + 32
    title("Reminder")
    name("Text", 14) o.text = input(90, 250)
    name("Show spell ID", 356) o.sid = input(440, 106)

    o.sid:SetScript("OnTextChanged", function(self)
        local t = ns.trim(self:GetText())
        if t == "" or tonumber(t) then return end
        ns.ScanSpells(t, function() if o:IsShown() and ns.trim(self:GetText()) == t then self:GetScript("OnTextChanged")(self) end end)
        local found = ns.FindSpells(t, 1)[1]
        o.hint:SetText(found and ("Show spell: %s %s |cff9aa4b8(%d)|r"):format(ns.IconText(found.id), found.name, found.id) or ns.Scanning() and "|cff9aa4b8Looking through every spell...|r" or ("|cffff9040No spell found for \"%s\".|r"):format(t))
    end)    y = y + 26
    name("Looks like", 14) local hx = choice("display", 90, { { nil, "Their setting", 94 }, { "Icon", "Icon", 60 }, { "Text", "Text", 60 }, { "Bar", "Bar", 60 }, { "Circle", "Circle", 60 } })
    toggle("hide", "Hidden", hx + 6, 546 - hx - 6)
    ns.Tooltip(o.toggles.hide, "Hidden on screen", "Nothing shows; it only reads out its words or plays its sound. Northern Sky needs a text to take a reminder at all, so the note gets your words (or a dot) as an invisible text.")
    y = y + 26
    name("Read out", 14)
    local x = choice("tts", 90, { { nil, "Their setting", 94 }, { "false", "No", 50 }, { "true", "The text", 70 }, { "own", "These words:", 90 } })
    o.say = input(x, 546 - x)
    o.say:SetScript("OnTextChanged", function(self, typed)
        if typed and self:GetText() ~= "" and o.tts ~= "own" then o.tts = "own" o.mark() end
    end)
    y = y + 26
    name("Shows for", 14) o.dur = input(90, 44) name("sec", 138)
    name("Read out", 176) o.timer = input(232, 44) name("sec before", 280)
    name("Count down from", 356) o.countdown = input(462, 44) name("sec", 510)
    y = y + 26
    name("Color", 14)
    for i = 0, #COLORS do
        local value = COLORS[i]
        local b = CreateFrame("Button", nil, o)
        b:SetSize(20, 20)
        b:SetPoint("TOPLEFT", 92 + i * 26, -y - 1)
        b.edge = b:CreateTexture(nil, "BACKGROUND")
        b.edge:SetPoint("TOPLEFT", -2, 2)
        b.edge:SetPoint("BOTTOMRIGHT", 2, -2)
        b.fill = b:CreateTexture(nil, "ARTWORK")
        b.fill:SetAllPoints()
        local r, g, bl = (value or "0.1 0.1 0.12"):match("(%S+) (%S+) (%S+)")
        ns.Paint(b.fill, tonumber(r), tonumber(g), tonumber(bl), 1)
        if not value then
            local cross = ns.Label(b, "GameFontHighlightSmall", "CENTER")
            cross:SetPoint("CENTER")
            cross:SetText("-")
            ns.Tooltip(b, "No color", "Everybody's own setting.")
        end
        b.value = value
        b:SetScript("OnClick", function()
            o.color = value
            o.mark()
        end)
        o.swatches[#o.swatches + 1] = b
    end
    y = y + 28
    name("Sound", 14) o.sound = input(90, 200)
    local sounds = ns.Button(o, "Northern Sky sounds", 150, function(self)
        ns.Menu(self, function(root)
            for _, s in ipairs(ns.sounds) do root:CreateButton(s, function() o.sound:SetText(s) end) end
        end)
    end)
    sounds:SetHeight(22)
    sounds:SetPoint("TOPLEFT", 296, -y)
    y = y + 32
    title("Glow on the raid frames of")
    o.glowY = y
    function o.mark()
        for key, buttons in pairs(o.choices) do for _, b in ipairs(buttons) do b:SetOn(o[key] == b.value) end end
        for key, b in pairs(o.toggles) do b:SetOn(o[key]) end
        for _, b in ipairs(o.swatches) do
            local on = o.color == b.value
            ns.Paint(b.edge, on and 1 or 0.22, on and 1 or 0.24, on and 1 or 0.3, 1)
        end
        for _, b in ipairs(o.glows) do b:SetOn(b.on) end
    end
    toggle("job", "Show in Your jobs", 14, 130)
    toggle("allJobs", "Same for all of this player's", 150, 190)
    toggle("remind", "Remind these players", 150, 190)
    toggle("same", "", 14, 530)
    o.saveButton = ns.Button(o, "Save", 100, save)
    o.saveButton:SetBackdropColor(0.12, 0.42, 0.22, 1)
    o.saveButton:SetPoint("BOTTOMLEFT", 14, 12)
    local cancel = ns.Button(o, CANCEL, 90, function() o:Hide() end)
    cancel:SetPoint("BOTTOMRIGHT", -14, 12)
end

-- The part that is the same for a cooldown and a row. same = text of the button that copies it to others.
local function show(boss, x, same)
    local o = options
    for _, f in ipairs(o.timing) do f:SetShown(o.event ~= nil) end
    o.casts:SetShown(o.line ~= nil)
    o.display = ns.GetField(x, "DisplayType")
    local tts = ns.GetField(x, "TTS")
    o.tts = tts and (tts == "true" or tts == "false") and tts or tts and "own" or nil
    o.say:SetText(o.tts == "own" and tts or "")
    o.countdown:SetText(ns.GetField(x, "countdown") or "")
    o.timer:SetText(ns.GetField(x, "TTSTimer") or "")
    o.color = ns.GetField(x, "colors")
    o.sound:SetText(ns.GetField(x, "sound") or "")
    o.allJobs, o.same = false, false

    local lit = {}
    for unit in (ns.GetField(x, "glowunit") or ""):gmatch("%S+") do lit[unit:lower()] = unit end
    for _, b in ipairs(o.glows) do b:Hide() end
    local roster = ns.Sorted(boss.roster)
    for i, player in ipairs(roster) do
        local b = ns.Pooled(o.glows, i, function()
            local b = ns.Button(o, "", 103, function(self)
                self.on = not self.on
                self:SetOn(self.on)
            end)
            b:SetHeight(20)
            return b
        end)
        b.unit = (ns.Base(player))
        b.on = lit[b.unit:lower()] ~= nil
        lit[b.unit:lower()] = nil
        b:SetText(ns.ColorName(player))
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 14 + (i - 1) % 5 * 107, -o.glowY - math.floor((i - 1) / 5) * 23)
    end
    -- Names in the note that aren't on this boss are kept as they are.
    o.strangers = {}
    for _, unit in pairs(lit) do o.strangers[#o.strangers + 1] = unit end
    local y = o.glowY + math.ceil(#roster / 5) * 23 + 10
    o.toggles.job:SetPoint("TOPLEFT", 14, -y)
    o.toggles.allJobs:SetPoint("TOPLEFT", 150, -y)
    o.toggles.allJobs:SetShown(o.event ~= nil)
    o.toggles.hide:SetShown(o.event ~= nil)
    o.toggles.remind:SetPoint("TOPLEFT", 150, -y)
    o.toggles.remind:SetShown(o.line ~= nil)
    o.toggles.same:SetShown(same and true or false)
    o.toggles.same:SetPoint("TOPLEFT", 14, -y - 28)
    o.toggles.same:SetText(same or "")
    o:SetHeight(y + 28 + (same and 28 or 0) + 44)
    o.mark()
    o:Show()
end

function ns.ShowCooldownOptions(boss, event, name)
    if not options then buildOptions() end
    local o = options
    local tl = ns.GetTimeline(boss)
    o.boss, o.event, o.name, o.section, o.line = boss, event, name, nil, nil
    o.title:SetText(("%s %s, %s"):format(event.spell and ns.IconText(event.spell, 18) or "", kindName(event), ns.ColorName(name)))
    o.hint:SetText("|cff9aa4b8Empty means the usual: the spell's own name and cooldown, and each raider's own settings.|r")
    o.was = ns.TimeText((ns.FightTime(tl, event.ph, event.t)))
    o.at:SetText(o.was)
    local cd = ns.CooldownOf(event.spell, event)
    o.cd:SetText(cd and ns.TimeText(cd) or "")
    o.len:SetText(event.len and ns.TimeText(event.len) or "")
    o.ch:SetText(tostring(event.ch or 1))
    o.text:SetText(event.text or "")
    o.sid:SetText(event.sid and tostring(event.sid) or "")
    o.dur:SetText(ns.GetField(event.x, "dur") or "")
    o.job = event.job == true
    o.hide = event.hide == true
    show(boss, event.x, event.spell and ("Use all of this, except time and text, for every %s of %s"):format(ns.SpellName(event.spell) or "cast", (ns.Base(name))))
end

-- The same window for a row linked to casts. It counts for all of the row's casts.
function ns.ShowRowOptions(boss, section, line)
    if not options then buildOptions() end
    local o = options
    local tl = ns.GetTimeline(boss)
    o.boss, o.event, o.name, o.section, o.line = boss, nil, nil, section, line
    o.title:SetText(("%s %s"):format(ns.IconText(line.links[1].spell, 18), section.title .. (line.label and ": " .. line.label or "")))
    o.hint:SetText("|cff9aa4b8Empty means the usual: the spell's own icon, and each raider's own settings.|r")
    local casts = {}
    for i, link in ipairs(line.links) do
        if i == 3 and #line.links > 3 then
            casts[i] = ("and %d more"):format(#line.links - 2)
            break
        end
        casts[i] = ns.IconText(link.spell, 12) .. " |cff70b0ff" .. ns.LinkText(link, tl) .. "|r"
    end
    o.casts:SetText(table.concat(casts, "\n"))
    o.text:SetText(ns.ReminderText(section, line))
    o.sid:SetText(line.sid and tostring(line.sid) or "")
    o.dur:SetText(tostring(line.lead or 8))
    o.job, o.remind = line.job == true, not line.mute
    local linked = 0
    for _, l in ipairs(section.lines) do if l.links then linked = linked + 1 end end
    show(boss, line.x, linked > 1 and ("Use all of this, except the text, for all %d linked rows of %s"):format(linked, section.title))
end

function ns.HideCooldownWindows()
    if spells then spells:Hide() end
    if options then options:Hide() end
end

---------------------------------------------------------------------------
-- Close-up around the time a cooldown is dragged to
---------------------------------------------------------------------------

local zoom
local AROUND, LEFT, WIDTH = 15, 84, 620 -- seconds to each side, room for the row names, width

-- shown: what the timeline page drew, { casts = { { time, spell, edge } }, uses = { { time, e, name } } }
function ns.ShowZoom(page, shown, event, name, time, copy)
    if not zoom then
        zoom = ns.Panel(UIParent, 0.04, 0.045, 0.065, 0.98, "GNAssignmentsZoom")
        zoom:SetFrameStrata("TOOLTIP")
        zoom:SetWidth(WIDTH)
        zoom.icons, zoom.rows = {}, {}
        zoom.time = ns.Label(zoom, "GameFontNormalLarge", "CENTER")
        zoom.time:SetPoint("TOP", (LEFT - 12) / 2, -8)
        zoom.phase = ns.Label(zoom, "GameFontHighlightSmall", "CENTER")
        zoom.phase:SetPoint("TOP", (LEFT - 12) / 2, -28)
        zoom.before = ns.Label(zoom, "GameFontHighlightSmall")
        zoom.before:SetPoint("TOPLEFT", 12, -12)
        zoom.after = ns.Label(zoom, "GameFontHighlightSmall", "RIGHT")
        zoom.after:SetPoint("TOPRIGHT", -12, -12)
        zoom.line = zoom:CreateTexture(nil, "BORDER")
        ns.Paint(zoom.line, 1, 0.82, 0, 0.6)
    end
    for _, f in ipairs(zoom.icons) do f:Hide() end
    for _, f in ipairs(zoom.rows) do f:Hide() end
    local scale = (WIDTH - LEFT - 24) / (AROUND * 2)
    local ph, t = ns.PhaseAt(shown.tl, time)
    zoom.time:SetText(ns.TimeText(time) .. (copy and "  |cff40ff60copy|r" or ""))
    zoom.phase:SetText(("|cffffd100%s|r into %s"):format(ns.TimeText(t), ns.PhaseName(ph)))

    -- The same spell of the same player right before and after.
    local k, last, next = ns.Key(name), nil, nil
    local rows = { { title = "Boss" }, { title = "Player" }, { title = "Others" }, { title = "Reminders" } }
    for _, c in ipairs(shown.casts) do table.insert(rows[1], { time = c.time, spell = c.spell, edge = c.edge }) end
    for _, u in ipairs(shown.uses) do
        if u.e ~= event or copy then
            local mine = ns.Key(u.name) == k
            if mine and event.spell and u.e.spell == event.spell and not u.e.off then
                if u.time < time then last = math.max(last or u.time, u.time) elseif u.time > time then next = math.min(next or u.time, u.time) end
            end
            local r, g, b = ns.ClassRGB(u.name)
            table.insert(rows[not u.e.spell and 4 or mine and 2 or 3], { time = u.time, spell = u.e.spell, edge = { r, g, b, 1 }, off = u.e.off })
        end
    end
    table.insert(rows[2], { time = time, spell = event.spell, edge = { 1, 0.82, 0, 1 }, main = true })
    local function gap(label, from, to)
        local cd = event.spell and ns.CooldownOf(event.spell, event)
        if not from or not to then return label .. ": -" end
        local short = cd and to - from < cd and (event.ch or 1) == 1
        return label .. ": " .. (short and "|cffff6060" or "|cffffffff") .. ns.TimeText(to - from) .. "|r"
    end
    zoom.before:SetText("|cff9aa4b8" .. gap("Since the last one", last, last and time) .. "|r")
    zoom.after:SetText("|cff9aa4b8" .. gap("Until the next one", next and time, next) .. "|r")

    local y, n, r = 46, 0, 0
    for _, row in ipairs(rows) do
        local here = {}
        for _, item in ipairs(row) do if math.abs(item.time - time) <= AROUND then here[#here + 1] = item end end
        if #here > 0 then
            table.sort(here, function(a, b)
                if a.time ~= b.time then return a.time < b.time end
                return (a.main and 1 or 0) > (b.main and 1 or 0)
            end)
            r = r + 1
            local f = ns.Pooled(zoom.rows, r, function()
                local f = CreateFrame("Frame", nil, zoom)
                f.bar = f:CreateTexture(nil, "BACKGROUND")
                f.bar:SetPoint("TOPLEFT")
                f.bar:SetPoint("TOPRIGHT")
                f.bar:SetHeight(1)
                ns.Paint(f.bar, 1, 1, 1, 0.12)
                f.text = ns.Label(f, "GameFontHighlightSmall")
                f.text:SetPoint("TOPLEFT", 2, -16)
                return f
            end)
            f.text:SetText(row.title)
            -- Icons that would overlap go one line down.
            local ends, most = {}, 1
            for _, item in ipairs(here) do
                n = n + 1
                local x = LEFT + (item.time - time + AROUND) * scale
                local level = 1
                while ends[level] and x - ends[level] < 30 do level = level + 1 end
                ends[level], most = x, math.max(most, level)
                local b = ns.Pooled(zoom.icons, n, function()
                    local b = spellButton(zoom, 22)
                    b:EnableMouse(false)
                    b.time = ns.Label(b, "GameFontHighlightSmall", "CENTER")
                    b.time:SetPoint("BOTTOM", b, "TOP", 0, 3)
                    return b
                end)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", x - 11, -y - 16 - (level - 1) * 40)
                b.time:SetText(ns.TimeText(item.time))
                b.texture:SetTexture(ns.SpellIcon(item.spell))
                b.texture:SetDesaturated(item.off == true)
                b:SetAlpha(item.off and 0.5 or 1)
                ns.Paint(b.edge, unpack(item.edge))
            end
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", 10, -y)
            f:SetSize(WIDTH - 20, most * 40 + 4)
            y = y + most * 40 + 4
        end
    end
    zoom:SetHeight(y + 4)
    zoom.line:ClearAllPoints()
    zoom.line:SetPoint("TOPLEFT", LEFT + AROUND * scale, -46)
    zoom.line:SetSize(1, y - 46)
    -- Below the mouse, or above it when there is no room. Never on top of it.
    local cx, cy = GetCursorPosition()
    local s = zoom:GetEffectiveScale()
    cx, cy = cx / s, cy / s
    local x = math.max(4, math.min(UIParent:GetWidth() - WIDTH - 4, cx - LEFT - AROUND * scale))
    zoom:ClearAllPoints()
    if cy - 26 - y > 4 then zoom:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, cy - 26)
    else zoom:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, cy + 26) end
    zoom:Show()
end
function ns.HideZoom() if zoom then zoom:Hide() end end
