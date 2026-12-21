-- Boss cast times, links from assignments to casts, and player cooldowns.
-- Cast times are read live from Northern Sky Raid Tools, never copied into this
-- addon, plus any casts you add yourself. All times count from the phase start.
local ADDON, ns = ...

-- spell ID, cooldown in seconds, kind
ns.kinds = { { "heal", "Healing" }, { "raid", "Raid defense" }, { "ext", "On other players" }, { "move", "Movement" }, { "util", "Utility" }, { "self", "Own defense" } }
ns.cooldowns = {
    DEATHKNIGHT = {
        { 51052, 180, "raid" },
        { 108199, 90, "util" }, { 61999, 600, "util" }, { 1263569, 120, "util" }, { 221562, 45, "util" }, { 49576, 15, "util" }, { 47528, 15, "util" },
        { 48707, 40, "self" }, { 48792, 120, "self" }, { 49039, 120, "self" }, { 48743, 90, "self" }, { 55233, 90, "self" }, { 49028, 120, "self" },
        { 1263824, 45, "self" },
    },
    DEMONHUNTER = {
        { 196718, 180, "raid" },
        { 202138, 60, "util" }, { 179057, 45, "util" }, { 207684, 120, "util" }, { 202137, 90, "util" }, { 1234195, 45, "util" }, { 183752, 15, "util" },
        { 198589, 60, "self" }, { 187827, 120, "self" }, { 204021, 60, "self" },
    },
    DRUID = {
        { 740, 180, "heal" }, { 33891, 125, "heal" }, { 391528, 120, "heal" }, { 132158, 60, "heal" },
        { 102342, 90, "ext" }, { 29166, 180, "ext" },
        { 106898, 60, "move" },
        { 20484, 600, "util" }, { 102793, 60, "util" }, { 132469, 30, "util" }, { 99, 30, "util" }, { 5211, 60, "util" }, { 78675, 60, "util" },
        { 22812, 60, "self" }, { 61336, 180, "self" }, { 22842, 36, "self" },
    },
    EVOKER = {
        { 374227, 120, "raid" },
        { 363534, 180, "heal" }, { 359816, 120, "heal" }, { 370537, 90, "heal" }, { 370553, 120, "heal" },
        { 357170, 60, "ext" }, { 406732, 180, "ext" }, { 360995, 24, "ext" },
        { 374968, 120, "move" }, { 370665, 60, "move" },
        { 390386, 300, "util" }, { 358385, 90, "util" }, { 374251, 60, "util" }, { 368970, 180, "util" }, { 357214, 180, "util" }, { 351338, 20, "util" },
        { 363916, 90, "self" },
    },
    HUNTER = {
        { 53480, 120, "ext" },
        { 34477, 30, "util" }, { 109248, 45, "util" }, { 19801, 10, "util" }, { 264667, 360, "util" }, { 187650, 30, "util" }, { 19577, 60, "util" },
        { 187698, 30, "util" }, { 147362, 24, "util" },
        { 186265, 120, "self" }, { 264735, 90, "self" }, { 109304, 60, "self" }, { 186257, 150, "self" },
    },
    MAGE = {
        { 80353, 300, "util" }, { 113724, 45, "util" }, { 157980, 45, "util" }, { 2139, 25, "util" },
        { 45438, 210, "self" }, { 414659, 210, "self" }, { 342245, 55, "self" }, { 110959, 120, "self" }, { 55342, 120, "self" },
    },
    MONK = {
        { 115310, 180, "heal" }, { 388615, 180, "heal" }, { 322118, 120, "heal" }, { 325197, 120, "heal" }, { 443028, 90, "heal" }, { 116680, 30, "heal" },
        { 116849, 120, "ext" },
        { 116841, 30, "move" },
        { 116844, 45, "util" }, { 119381, 60, "util" }, { 115078, 45, "util" }, { 198898, 30, "util" }, { 116705, 15, "util" },
        { 115203, 90, "self" }, { 122470, 90, "self" },
    },
    PALADIN = {
        { 31821, 180, "raid" },
        { 31884, 120, "heal" }, { 216331, 60, "heal" }, { 375576, 60, "heal" }, { 114165, 45, "heal" },
        { 6940, 120, "ext" }, { 1022, 300, "ext" }, { 204018, 300, "ext" }, { 471195, 600, "ext" }, { 1044, 25, "ext" },
        { 853, 45, "util" }, { 115750, 90, "util" }, { 391054, 600, "util" }, { 96231, 15, "util" },
        { 642, 300, "self" }, { 498, 42, "self" }, { 31850, 90, "self" }, { 86659, 180, "self" }, { 389539, 120, "self" },
    },
    PRIEST = {
        { 62618, 180, "raid" },
        { 64843, 120, "heal" }, { 421453, 240, "heal" }, { 472433, 90, "heal" }, { 200183, 120, "heal" }, { 15286, 120, "heal" }, { 120517, 60, "heal" },
        { 33206, 180, "ext" }, { 47788, 180, "ext" }, { 10060, 120, "ext" },
        { 73325, 90, "move" },
        { 32375, 120, "util" }, { 8122, 40, "util" }, { 15487, 30, "util" },
        { 47585, 120, "self" }, { 19236, 90, "self" }, { 586, 30, "self" },
    },
    ROGUE = {
        { 57934, 30, "util" }, { 2094, 120, "util" }, { 1856, 120, "util" }, { 1766, 15, "util" },
        { 31224, 120, "self" }, { 5277, 120, "self" }, { 1966, 15, "self" },
    },
    SHAMAN = {
        { 98008, 180, "raid" },
        { 108280, 180, "heal" }, { 114052, 180, "heal" }, { 378081, 60, "heal" }, { 443454, 30, "heal" },
        { 192077, 120, "move" },
        { 2825, 300, "util" }, { 32182, 300, "util" }, { 383013, 120, "util" }, { 8143, 60, "util" }, { 192058, 60, "util" }, { 51485, 30, "util" },
        { 198103, 180, "util" }, { 57994, 12, "util" },
        { 108271, 120, "self" }, { 79206, 120, "self" },
    },
    WARLOCK = {
        { 20707, 600, "util" }, { 111771, 120, "util" }, { 30283, 60, "util" }, { 6789, 45, "util" }, { 1271802, 120, "util" }, { 19647, 24, "util" },
        { 104773, 180, "self" }, { 108416, 45, "self" }, { 452930, 60, "self" },
    },
    WARRIOR = {
        { 97462, 180, "raid" },
        { 3411, 30, "ext" }, { 1244088, 30, "ext" },
        { 46968, 40, "util" }, { 107570, 30, "util" }, { 1160, 45, "util" }, { 64382, 180, "util" }, { 5246, 90, "util" }, { 386071, 90, "util" },
        { 6552, 15, "util" },
        { 871, 120, "self" }, { 23920, 25, "self" }, { 118038, 120, "self" }, { 184364, 120, "self" },
    },
}
local cooldownOf = {}
for _, spells in pairs(ns.cooldowns) do
    for _, s in ipairs(spells) do cooldownOf[s[1]] = s[2] end
end
-- A cooldown can have its own length, for talents.
function ns.CooldownOf(spell, event) return event and event.cd or cooldownOf[spell] end

function ns.SpellName(id)
    local info = id and id > 0 and C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    return info and info.name
end
function ns.SpellIcon(id)
    return id and id > 0 and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) or 134400
end
function ns.IconText(id, size)
    return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t"):format(tostring(ns.SpellIcon(id)), size or 14, size or 14)
end

function ns.TimeText(t)
    local sign = t < 0 and "-" or ""
    t = math.floor(math.abs(t) + 0.5)
    return ("%s%d:%02d"):format(sign, math.floor(t / 60), t % 60)
end

-- "1:23", "83" or "83.5" -> seconds
function ns.ParseTime(text)
    local m, s = (text or ""):match("^%s*(%d+):(%d+%.?%d*)%s*$")
    if m then return tonumber(m) * 60 + tonumber(s) end
    return tonumber(text)
end

function ns.PhaseName(ph) return "P" .. (ph % 1 == 0 and ("%d"):format(ph) or tostring(ph)) end

local important = {
    "raid damage", "raid aoe", "raid soak", "group soak", "raid debuff", "healing absorb", "intermission", "tankbuster", "tank debuff",
    "add spawn", "interrupt", "debuffs", "spread",
}
local function isImportant(category)
    for _, word in ipairs(important) do if category:find(word, 1, true) then return true end end
    return false
end

-- Returns { phases = { { ph, at, ends, len } }, stops, abilities = { ... }, total, source }
-- at = fight time the phase starts, ends = how long it lasts, len = room its own
-- entries need. stops also has the empty last phase NSRT marks the end with.
function ns.GetTimeline(boss)
    boss = boss.of or boss -- personal reminders follow the timeline of their boss
    local tl = { phases = {}, abilities = {} }
    local byPhase, byKey = {}, {}
    local function phase(ph, start)
        if not byPhase[ph] then
            byPhase[ph] = { ph = ph, start = start }
            table.insert(tl.phases, byPhase[ph])
        end
        return byPhase[ph]
    end
    local function add(spell, name, ph, times, category, duration, cast, color, custom)
        local k = spell .. ":" .. name .. ":" .. ph
        local a = byKey[k]
        if not a then
            a = { spell = spell, name = name, ph = ph, times = {}, category = category, dur = duration or 0, cast = cast or 0, color = color, custom = custom, important = custom ~= nil or isImportant(category) }
            byKey[k] = a
            table.insert(tl.abilities, a)
        end
        for _, t in ipairs(times) do table.insert(a.times, t) end
        table.sort(a.times)
    end

    local NSI = _G.NorthernSkyRaidTools
    local all = type(NSI) == "table" and type(NSI.BossTimelines) == "table" and NSI.BossTimelines[boss.enc]
    local source = all and (all[GNAssignmentsDB.data.difficulty] or all.Mythic or all.Heroic)
    if source and type(source.phases) == "table" and type(source.abilities) == "table" then
        tl.source = "nsrt"
        for ph, info in pairs(source.phases) do phase(ph, info.start or 0) end
        for _, a in ipairs(source.abilities) do
            local color
            if NSI.ParseCategoryForDisplay then
                local ok, c = pcall(NSI.ParseCategoryForDisplay, NSI, a.category)
                color = ok and c or nil
            end
            add(a.spellID or 0, a.name or "?", a.phase or 1, a.times or {}, (a.category or ""):lower(), a.duration, a.castTime, color)
        end
    end
    for _, c in ipairs(boss.custom) do add(c.spell, c.name, c.ph, c.times, "added by you", 0, 0, { 0.4, 0.8, 0.9 }, c) end
    for _, e in ipairs(boss.events) do phase(e.ph) end
    for _, a in ipairs(tl.abilities) do phase(a.ph) end
    if #tl.phases == 0 then phase(1, 0).used = true end
    table.sort(tl.phases, function(a, b) return a.ph < b.ph end)

    for _, p in ipairs(tl.phases) do
        local last = 50
        for _, a in ipairs(tl.abilities) do
            if a.ph == p.ph then
                last = math.max(last, a.times[#a.times] or 0)
                p.used = true
            end
        end
        for _, e in ipairs(boss.events) do
            if e.ph == p.ph then
                last = math.max(last, e.t)
                p.used = true
            end
        end
        p.len = last + 10
    end
    -- Where each phase starts: moved by hand, else NSRT's time, else after the one before.
    local moved = {}
    for _, m in ipairs(boss.phases or {}) do moved[m.ph] = m.at end
    for i, p in ipairs(tl.phases) do
        local before = tl.phases[i - 1]
        p.at = not before and 0 or moved[p.ph] or p.start or before.at + before.len
        p.moved = before and moved[p.ph] ~= nil
        if before then
            p.at = math.max(p.at, before.at + 1)
            before.ends = p.at - before.at
        end
    end
    tl.stops = {}
    for i, p in ipairs(tl.phases) do tl.stops[i] = p end
    local finish = tl.phases[#tl.phases]
    if #tl.phases > 1 and not finish.used then
        finish.finish = true
        table.remove(tl.phases)
    end
    for i = #tl.phases, 2, -1 do if not tl.phases[i].used then table.remove(tl.phases, i) end end
    tl.total = finish.at + (finish.finish and 5 or finish.len)
    table.sort(tl.abilities, function(a, b)
        if a.ph ~= b.ph then return a.ph < b.ph end
        local ta, tb = a.times[1] or 0, b.times[1] or 0
        if ta ~= tb then return ta < tb end
        return a.name < b.name
    end)
    return tl
end

-- Fight time of a moment in a phase, and whether that phase is over by then.
function ns.FightTime(tl, ph, t)
    for _, p in ipairs(tl.stops) do
        if p.ph == ph then return p.at + t, p.ends ~= nil and t >= p.ends end
    end
    return t, false
end

-- The phase and the time in it at a fight time.
function ns.PhaseAt(tl, time)
    local found = tl.phases[1]
    for _, p in ipairs(tl.phases) do if p.at <= time + 0.001 then found = p end end
    return found.ph, math.max(0, time - found.at)
end

---------------------------------------------------------------------------
-- Links: { spell, name, ph, n, at }. n = 0 means every cast.
---------------------------------------------------------------------------

function ns.MakeLink(ability, n)
    return { spell = ability.spell, name = ability.name, ph = ability.ph, n = n, at = n == 0 and CopyTable(ability.times) or { ability.times[n] } }
end

local function sameSpell(link, ability) return link.spell == ability.spell and link.name == ability.name and link.ph == ability.ph end

function ns.HasLink(line, ability, n)
    for i, link in ipairs(line.links or {}) do
        if sameSpell(link, ability) and link.n == n then return i end
    end
end

-- "Every cast" and single casts of the same spell replace each other.
function ns.ToggleLink(line, ability, n)
    local at = ns.HasLink(line, ability, n)
    line.links = line.links or {}
    if at then
        table.remove(line.links, at)
    else
        for i = #line.links, 1, -1 do
            local l = line.links[i]
            if sameSpell(l, ability) and (l.n == 0 or n == 0) then table.remove(line.links, i) end
        end
        table.insert(line.links, ns.MakeLink(ability, n))
    end
    if #line.links == 0 then line.links = nil end
end

-- The cast a cooldown is for: the one picked for it, else one within a second of it.
-- Returns the ability, the cast number and whether it was picked.
function ns.CastOf(event, tl)
    if event.on == false then return end
    if event.on then
        for _, a in ipairs(tl.abilities) do
            if sameSpell(event.on, a) then
                if a.times[event.on.n] then return a, event.on.n, true end
                return
            end
        end
        return
    end
    local best, bestN, bestGap
    for _, a in ipairs(tl.abilities) do
        if a.ph == event.ph then
            for n, t in ipairs(a.times) do
                local gap = math.abs(t - event.t) + (a.important and 0 or 0.5)
                if gap <= 1 and (not bestGap or gap < bestGap) then best, bestN, bestGap = a, n, gap end
            end
        end
    end
    return best, bestN, false
end

-- Phase and time of the whole second of the fight closest to `time`.
function ns.Second(tl, time)
    local ph, t = ns.PhaseAt(tl, math.max(0, math.floor(time + 0.5)))
    return ph, math.floor(t * 100 + 0.5) / 100
end

-- Puts a cooldown at a fight time, on a whole second. A cast picked for it stays
-- while it is still near; close to another cast the cooldown belongs to that one.
function ns.MoveEvent(event, tl, time)
    local on = event.on
    event.ph, event.t = ns.Second(tl, time)
    if not on then return end
    local a, n = ns.CastOf(event, tl)
    local gap = a and a.ph == event.ph and math.abs(a.times[n] - event.t) or math.huge
    if gap <= 5 then return end
    event.on = nil
    if gap <= 30 and not ns.CastOf(event, tl) then event.on = on end
end

-- A change in one player's row is only for that player. A cooldown that several
-- share is split first. Returns the one this player has now.
function ns.OwnEvent(boss, event, name)
    if #event.names < 2 then return event end
    local own = CopyTable(event)
    own.names = { name }
    for i = #event.names, 1, -1 do if ns.Key(event.names[i]) == ns.Key(name) then table.remove(event.names, i) end end
    table.insert(boss.events, ns.IndexOf(boss.events, event) + 1, own)
    return own
end

function ns.SwitchEvent(boss, event, name, on)
    if (not event.off) == on then return event end
    event = ns.OwnEvent(boss, event, name)
    event.off = not on or nil
    return event
end

-- Everything one player has on a boss.
function ns.EventsOf(boss, name)
    local out, k = {}, ns.Key(name)
    for _, e in ipairs(boss.events) do
        for _, n in ipairs(e.names) do
            if ns.Key(n) == k then
                out[#out + 1] = e
                break
            end
        end
    end
    return out
end

local function canCast(name, spell)
    for _, s in ipairs(ns.cooldowns[ns.ClassOf(name) or ""] or {}) do if s[1] == spell then return true end end
    return false
end

-- Cooldowns of a spell this character's class doesn't have, while another character
-- of the same player does. Older versions handed them over when characters were
-- switched. Returns a list of { name, events }.
function ns.Strays(boss, name)
    local person, out, byName = ns.Person(name), {}, {}
    if not person or not ns.ClassOf(name) then return out end
    for _, e in ipairs(ns.EventsOf(boss, name)) do
        if e.spell and not canCast(name, e.spell) then
            for _, char in ipairs(person.chars) do
                if canCast(char, e.spell) then
                    if not byName[char] then
                        byName[char] = { name = char, events = {} }
                        out[#out + 1] = byName[char]
                    end
                    table.insert(byName[char].events, e)
                    break
                end
            end
        end
    end
    return out
end

-- Reminder options are kept the way NSRT writes them: "TTS:true;dur:5".
function ns.GetField(x, field)
    for part in (x or ""):gmatch("[^;]+") do
        local k, v = part:match("^%s*(%a+):(.*)$")
        if k == field then return v end
    end
end
-- Words it reads out, or a sound: enough for a reminder without a spell or text.
function ns.SpokenWords(x)
    local tts = ns.GetField(x, "TTS")
    if tts and tts ~= "" and tts ~= "true" and tts ~= "false" then return tts end
end
function ns.Remindable(e)
    return e.spell or e.text or ns.SpokenWords(e.x) or (ns.GetField(e.x, "sound") or "") ~= ""
end
-- The text and options a cooldown writes into the note. Northern Sky skips a
-- line with neither text nor spell, so a hidden one, or one that only speaks
-- or plays a sound, gets the words it reads out (or a dot) as an invisible text.
function ns.NoteParts(e)
    if not e.hide and (e.text or e.spell) then return e.text, e.x end
    local x = ns.SetField(ns.SetField(e.x, "DisplayType", "Text"), "colors", "1 1 1 0")
    return e.text or ns.SpokenWords(e.x) or ".", x
end

-- Every spell in the game, looked through a slice per frame for a name.
-- Starts again for each new search of 3 letters or more; onUpdate is called
-- when it has found more.
ns.SPELL_SCAN_MAX, ns.SPELL_SCAN_STEP = 1500000, 25000
local scan = { found = {} }
local scanner = CreateFrame("Frame")
local function spellNameOf(id)
    if C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    local info = C_Spell.GetSpellInfo(id)
    return info and info.name
end
local function scanStep()
    local q, found, before = scan.query, scan.found, #scan.found
    local last = math.min(scan.next + ns.SPELL_SCAN_STEP - 1, ns.SPELL_SCAN_MAX)
    for id = scan.next, last do
        local name = spellNameOf(id)
        if name and #found < 60 then
            local at = name:lower():find(q, 1, true)
            if at then
                -- The same name with the same icon is one spell for us.
                local k = name .. ":" .. tostring(C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) or "")
                if not scan.seen[k] then
                    scan.seen[k] = true
                    found[#found + 1] = { id = id, name = name, start = at == 1 }
                end
            end
        end
    end
    scan.next = last + 1
    local done = scan.next > ns.SPELL_SCAN_MAX
    if done then scanner:SetScript("OnUpdate", nil) scan.done = true end
    if (#found > before or done) and scan.onUpdate then scan.onUpdate() end
end
function ns.ScanSpells(query, onUpdate)
    query = ns.trim(query or ""):lower()
    if #query < 3 or tonumber(query) then return ns.PauseSpellScan() end
    scan.onUpdate, scan.paused = onUpdate, nil
    if scan.query ~= query then scan.query, scan.found, scan.seen, scan.next, scan.done = query, {}, {}, 1, nil end
    if not scan.done then scanner:SetScript("OnUpdate", scanStep) end
end
-- Stops for now; what it found so far stays for the same search.
function ns.PauseSpellScan()
    scanner:SetScript("OnUpdate", nil)
    scan.paused, scan.onUpdate = true, nil
end
ns.ScanStep = scanStep -- for tests
function ns.Scanning() return scan.query ~= nil and not scan.done and not scan.paused end

-- Every spell the addon knows a name for, to look one up by name.
function ns.FindSpells(query, most)
    query = ns.trim(query or ""):lower()
    local out, seen = {}, {}
    if query == "" then return out end
    local function add(id)
        local name = id and not seen[id] and ns.SpellName(id)
        if not name then return end
        seen[id] = true
        local at = name:lower():find(query, 1, true)
        if at then out[#out + 1] = { id = id, name = name, start = at == 1 } end
    end
    local id = tonumber(query)
    if id then add(id) end
    -- The player's own spells by name, then every listed cooldown, then the boss casts.
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(query)
    if info and info.spellID then add(info.spellID) end
    for _, list in pairs(ns.cooldowns) do for _, c in ipairs(list) do add(c[1]) end end
    local boss = ns.GetBoss and ns.GetBoss()
    if boss then
        local tl = ns.GetTimeline(boss)
        for _, a in ipairs(tl and tl.abilities or {}) do add(a.spell) end
        for _, c in ipairs(boss.custom or {}) do if c.spell > 0 then add(c.spell) end end
    end
    -- Then what the search through every spell found so far.
    local known = #out
    if scan.query == query then for _, s in ipairs(scan.found) do add(s.id) end end
    for i = known + 1, #out do out[i].far = true end
    table.sort(out, function(a, b)
        if (a.far or false) ~= (b.far or false) then return not a.far end
        if a.start ~= b.start then return a.start end
        if #a.name ~= #b.name then return #a.name < #b.name end
        return a.id < b.id
    end)
    while #out > (most or 6) do table.remove(out) end
    return out
end

-- A prompt for a spell: its ID, or part of its name with matches to click.
function ns.SpellPrompt(title, onPick)
    ns.Prompt(title, "", function(v)
        local id = tonumber(v) or (ns.FindSpells(v, 1)[1] or {}).id
        if id and id > 0 then onPick(math.floor(id)) else ns.Print(("No spell found for \"%s\"."):format(v)) end
    end, "A spell ID (the number in its Wowhead address) or part of its name.", function(text)
        local list = {}
        for _, s in ipairs(ns.FindSpells(text, 8)) do list[#list + 1] = { label = ns.IconText(s.id) .. " " .. s.name .. "  |cff9aa4b8" .. s.id .. "|r", value = tostring(s.id) } end
        -- Every spell in the game is looked through too; the list grows as it finds them.
        ns.ScanSpells(text, function() ns.RefreshPrompt() end)
        if ns.Scanning() then list[#list + 1] = { label = "|cff9aa4b8Looking through every spell...|r" } end
        return list
    end)
end

-- What a cooldown or reminder is called in lists and tooltips.
function ns.EventLabel(e)
    local words = ns.SpokenWords(e.x)
    return e.text or ns.SpellName(e.spell) or (words and ('"' .. words .. '"')) or (ns.GetField(e.x, "sound") and "Sound only") or "Reminder"
end

function ns.SetField(x, field, value)
    local out, done = {}, false
    for part in (x or ""):gmatch("[^;]+") do
        if part:match("^%s*(%a+):") ~= field then out[#out + 1] = part
        elseif value and not done then
            out[#out + 1] = field .. ":" .. value
            done = true
        end
    end
    if value and not done then out[#out + 1] = field .. ":" .. value end
    return #out > 0 and table.concat(out, ";") or nil
end

-- Marks the uses of one spell, sorted by time, that come before it is ready.
-- uses: { e, time, over }
function ns.MarkEarly(uses)
    local left, nextAt
    for _, use in ipairs(uses) do
        local e = use.e
        use.early = nil
        use.cd = e.spell and ns.CooldownOf(e.spell, e)
        if use.cd and not use.over and not e.off then
            local most = e.ch or 1
            left = nextAt and math.min(left, most) or most
            while left < most and nextAt <= use.time do
                left, nextAt = left + 1, nextAt + use.cd
            end
            if left == 0 then
                use.early = true
            else
                if left == most then nextAt = use.time + use.cd end
                left = left - 1
            end
        end
    end
end

-- Spells picked for a character on one boss, so their line is there before
-- anything is planned on it. 0 stands for text reminders.
function ns.PickedSpells(boss, name)
    for _, row in ipairs(boss.rows or {}) do
        if ns.Key(row.name) == ns.Key(name) then return row.spells, row end
    end
    return {}
end
function ns.PickSpell(boss, name, spell, on)
    ns.Change({ boss }, function()
        boss.rows = boss.rows or {}
        local _, row = ns.PickedSpells(boss, name)
        if not row then
            row = { name = (ns.Base(name)), spells = {} }
            table.insert(boss.rows, row)
        end
        local at = ns.IndexOf(row.spells, spell)
        if on and not at then table.insert(row.spells, spell)
        elseif not on and at then table.remove(row.spells, at) end
        if #row.spells == 0 then table.remove(boss.rows, ns.IndexOf(boss.rows, row)) end
        if #boss.rows == 0 then boss.rows = nil end
    end)
end

-- Cast times of a link now. Without NSRT's timeline the times saved when the
-- link was made are used.
function ns.LinkTimes(link, tl)
    for _, a in ipairs(tl.abilities) do
        if sameSpell(link, a) then
            if link.n == 0 then return a.times end
            return { a.times[link.n] }
        end
    end
    return link.at
end

function ns.LinkText(link, tl)
    local times = ns.LinkTimes(link, tl)
    local where = link.n == 0 and "every cast" or ("cast %d%s"):format(link.n, times[1] and " at " .. ns.TimeText(times[1]) or "")
    return ("%s %s, %s"):format(ns.PhaseName(link.ph), link.name, where)
end

-- What the reminder says when the row has no text of its own.
function ns.ReminderText(section, line)
    return line.say or (section.title .. (line.label and " " .. line.label or ""))
end
