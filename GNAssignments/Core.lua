-- Data model, edits with undo, name matching and player swaps.
local ADDON, ns = ...

ns.MAX_GROUPS = 8

-- Room pictures shipped with the addon, used as diagram backgrounds.
-- w/h are the original proportions.
ns.images = {}

local classBySuffix = {
    dk = "DEATHKNIGHT", dh = "DEMONHUNTER", dr = "DRUID", ev = "EVOKER", h = "HUNTER",
    ma = "MAGE", mo = "MONK", pa = "PALADIN", pr = "PRIEST", ro = "ROGUE", sh = "SHAMAN",
    wa = "WARLOCK", war = "WARRIOR",
}

ns.classes = {
    { "DEATHKNIGHT", "Dk" }, { "DEMONHUNTER", "Dh" }, { "DRUID", "Dr" }, { "EVOKER", "Ev" }, { "HUNTER", "H" },
    { "MAGE", "Ma" }, { "MONK", "Mo" }, { "PALADIN", "Pa" }, { "PRIEST", "Pr" }, { "ROGUE", "Ro" },
    { "SHAMAN", "Sh" }, { "WARLOCK", "Wa" }, { "WARRIOR", "War" },
}
local suffixByClass = {}
for _, c in ipairs(ns.classes) do suffixByClass[c[1]] = c[2] end

-- The order players are listed in everywhere.
ns.roles = { { "tank", "Tanks" }, { "melee", "Melee" }, { "range", "Ranged" }, { "healer", "Healers" } }
local roleIndex = {}
for i, r in ipairs(ns.roles) do roleIndex[r[1]] = i end
-- The guild's own split, by one character of each player.
local knownRoles = {
    tank = "sensationdk sillydubu",
    melee = "foreverslam uglyshrimp sixgripz springzpirit dude shindigw phungku doczw",
    range = "shaamm notlegitevo arcimone printvoke jengoboom skylinex andymagey kivoke babayaa kbhr",
    healer = "jnxi trinkyp draksparrow drsweaty deebers jdotbop",
}
local roleOf = {}
for role, chars in pairs(knownRoles) do for c in chars:gmatch("%S+") do roleOf[c] = role end end
local meleeClass = { DEATHKNIGHT = true, DEMONHUNTER = true, MONK = true, PALADIN = true, ROGUE = true, WARRIOR = true }

-- Groups NSRT also understands as a reminder target.
ns.tokens = { "Everyone", "Tank", "Healer", "Damager" }
local tokenSet = { everyone = true, tank = true, healer = true, damager = true }

-- Boss name and encounter ID, in the order of the list on the left.
ns.SEASONS = {
    { name = "Midnight Season 2", bosses = {
        { "Nek'zali", 3470 }, { "Lost Explorers", 3497 }, { "Sentinels", 3445 }, { "Sszorak", 3420 }, { "Vashnik", 3455 },
        { "Twin Fangs", 3421 }, { "Coiled Altar", 3429 }, { "Ula'tek", 3492 }, { "Wavecaller", 3379 }, { "Kith'ix", 3513 },
    } },
    { name = "Midnight Season 3", bosses = {
        { "Noctinaxx", 3549 }, { "Azhemoth", 3540 }, { "Keth'rezar", 3541 }, { "Eccutus", 3542 }, { "Vixilath", 3543 },
        { "Gemellus Prime", 3545 }, { "The Oracle", 3544 }, { "Archaedas", 3546 }, { "Xal'atath", 3547 },
    } },
}
local seasonOf = {}
for i, season in ipairs(ns.SEASONS) do for _, b in ipairs(season.bosses) do seasonOf[b[2]] = i end end

-- Bosses that aren't in the lists belong to the season they were added in.
function ns.SeasonOf(boss) return seasonOf[boss.enc] or ns.SEASONS[boss.season or 1] and boss.season or 1 end

-- The bosses of one season in a group, without removed ones.
-- In the order the planner gave them (data.order, the same for every group).
-- Bosses without a place there come after, as they are in the plan.
-- normal = the raid's own order, for the list on the left.
function ns.SeasonBosses(group, season, normal)
    local out, at = {}, {}
    local order = not normal and GNAssignmentsDB.data and GNAssignmentsDB.data.order or {}
    for i, enc in ipairs(order) do at[enc] = at[enc] or i end
    for i, boss in ipairs(group.bosses) do
        at[boss.enc] = at[boss.enc] or #order + i
        if not boss.gone and ns.SeasonOf(boss) == season then out[#out + 1] = boss end
    end
    table.sort(out, function(a, b) return at[a.enc] < at[b.enc] end)
    return out
end

-- Puts a boss where another one is now; that one and those between move over.
function ns.MoveBoss(group, boss, to)
    local season = ns.SeasonBosses(group, ns.SeasonOf(boss))
    local from = ns.IndexOf(season, boss)
    to = math.max(1, math.min(#season, to))
    if not from or from == to then return end
    local target = season[to].enc
    ns.Change({}, function()
        local data = GNAssignmentsDB.data
        local order, has = {}, {}
        local function add(enc)
            if has[enc] then return end
            has[enc] = true
            order[#order + 1] = enc
        end
        for _, enc in ipairs(data.order or {}) do add(enc) end
        for _, b in ipairs(group.bosses) do add(b.enc) end
        for _, g in ipairs(data.groups) do for _, b in ipairs(g.bosses) do add(b.enc) end end
        table.remove(order, ns.IndexOf(order, boss.enc))
        table.insert(order, ns.IndexOf(order, target) + (to > from and 1 or 0), boss.enc)
        data.order = order
    end, false, true)
end

function ns.Print(msg)
    print("|cff8fd3ffGN Assignments:|r " .. msg)
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
ns.trim = trim

-- "Bearlygay(Dr)" -> "Bearlygay", "DRUID"
function ns.Base(token)
    local name, suffix = token:match("^(.-)%((%a+)%)$")
    if name and name ~= "" and classBySuffix[suffix:lower()] then
        return name, classBySuffix[suffix:lower()]
    end
    return token, nil
end

local function key(token) return (ns.Base(token)):lower() end
ns.Key = key

function ns.IsToken(name) return tokenSet[key(name)] or false end

-- A first guess for someone new, from what they are in the raid or their class.
function ns.GuessRole(name, raidRole)
    if roleOf[key(name)] then return roleOf[key(name)] end
    if raidRole == "TANK" then return "tank" elseif raidRole == "HEALER" then return "healer" end
    return meleeClass[select(2, ns.Base(name)) or ""] and "melee" or "range"
end

-- Gives every player without a role one. Returns whether anything changed.
function ns.FillRoles(data)
    local changed = false
    for _, person in ipairs(data.players) do
        if not roleIndex[person.role or ""] then
            for _, char in ipairs(person.chars) do person.role = person.role or roleOf[key(char)] end
            person.role = person.role or ns.GuessRole(person.chars[1] or "?")
            changed = true
        end
    end
    return changed
end

-- "Kivoke-Area52", "EVOKER" -> "Kivoke(Ev)"
function ns.MakeName(name, class)
    name = trim((name or ""):gsub("%-.*", ""):gsub("[%s|;%^~`%+=%(%)]", ""))
    if name == "" then return end
    return suffixByClass[class or ""] and name .. "(" .. suffixByClass[class] .. ")" or name
end

local function now() return GetServerTime and GetServerTime() or time() end

---------------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------------

local function newId(boss)
    boss.nextId = (boss.nextId or 0) + 1
    return boss.nextId
end
ns.NewId = newId

function ns.NewLine(boss, label, names)
    return { id = newId(boss), label = label, names = names or {} }
end

function ns.NewSection(boss, kind, title, phase)
    local section = { id = newId(boss), type = kind, title = title, phase = phase or "" }
    if kind == "diagram" then section.pic = { bg = "dark", h = 600, objs = {} }
    elseif kind == "link" then section.value = ""
    else section.lines = { ns.NewLine(boss) } end
    return section
end

-- The headings on the Assignments tab, top to bottom. Planners name and order
-- them (boss.segments); a box says which one it is in with section.phase.
-- "" is for boxes outside any segment and only there while it has boxes.
function ns.Segments(boss)
    local used, out, seen = {}, {}, {}
    for _, section in ipairs(boss.sections) do used[section.phase] = true end
    local function add(name)
        if seen[name] or name == "" and not used[name] then return end
        seen[name] = true
        out[#out + 1] = name
    end
    for _, name in ipairs(boss.segments or {}) do add(name) end
    for _, section in ipairs(boss.sections) do add(section.phase) end
    return out
end
function ns.SegmentTitle(name) return name ~= "" and name or "Whole fight" end

function ns.NewBoss(name, enc)
    return { name = name, enc = enc, rev = 1, nextId = 0, roster = {}, sections = {}, events = {}, custom = {}, extra = "" }
end

local function randomId()
    local out = {}
    for i = 1, 10 do out[i] = string.char(math.random(97, 122)) end
    return table.concat(out)
end
ns.RandomId = randomId

function ns.NewPlan()
    local data = { v = 2, id = randomId(), difficulty = "Mythic", players = {}, playersRev = 1, groups = {} }
    for g = 1, 2 do
        data.groups[g] = { name = "G" .. g, bosses = {} }
    end
    ns.FillBosses(data)
    return data
end

-- Gives every group the bosses of every season. Ones that were removed stay removed.
function ns.FillBosses(data)
    for _, group in ipairs(data.groups) do
        local has = {}
        for _, boss in ipairs(group.bosses) do has[boss.enc] = true end
        for _, season in ipairs(ns.SEASONS) do
            for _, b in ipairs(season.bosses) do
                if not has[b[2]] then table.insert(group.bosses, ns.NewBoss(b[1], b[2])) end
            end
        end
    end
end

-- Brings version 1 data to the current layout.
function ns.Upgrade(data)
    ns.FillRoles(data)
    -- Until 2.5.1 picked spells had a line on every boss.
    for _, p in ipairs(data.players) do p.rows = nil end
    if data.v == 2 then return data end
    data.v, data.id, data.playersRev, data.swaps = 2, data.id or randomId(), data.playersRev or 1, nil
    for _, group in ipairs(data.groups) do
        for _, boss in ipairs(group.bosses) do
            boss.rev, boss.nextId = boss.rev or 1, boss.nextId or 0
            boss.events, boss.custom, boss.extra = boss.events or {}, boss.custom or {}, boss.extra or ""
            for _, section in ipairs(boss.sections) do
                section.id = newId(boss)
                if section.type == "names" and #section.lines > 1 then
                    -- One name per row with no labels is really one list.
                    local plain, all = true, {}
                    for _, line in ipairs(section.lines) do
                        if line.label or #line.names ~= 1 then plain = false break end
                        all[#all + 1] = line.names[1]
                    end
                    if plain then section.lines = { { names = all } } end
                end
                for _, line in ipairs(section.lines or {}) do line.id = newId(boss) end
            end
            for _, section in ipairs(boss.sections) do
                if section.type == "image" then
                    section.type = "diagram"
                    section.pic = { bg = "dark", h = 600, objs = {} }
                    section.value = nil
                end
            end
        end
    end
    return data
end

-- Received tables are rebuilt field by field, so a malformed or hostile
-- message can't put unexpected types (or chat escape codes) into the UI.
local function str(v, max)
    if type(v) ~= "string" then return nil end
    return (v:gsub("|", ""):gsub("%c", " "):sub(1, max or 200))
end
local function num(v, low, high)
    if type(v) ~= "number" or v ~= v then return nil end
    return math.max(low, math.min(high, v))
end
local function list(t, max, fn)
    local out = {}
    if type(t) == "table" then
        for i = 1, math.min(#t, max) do
            local v = fn(t[i])
            if v ~= nil then out[#out + 1] = v end
        end
    end
    return out
end
local function names(t, max) return list(t, max, function(v) return str(v, 60) end) end
local function of(t) return type(t) == "table" and t or {} end

local objectKinds = { mark = true, player = true, row = true, text = true, num = true, disc = true, ring = true, box = true, cone = true, arrow = true, icon = true, boss = true, npc = true }
local sectionTypes = { names = true, note = true, kicks = true, soakgroups = true, link = true, diagram = true, immune = true }
local BIG = 2 ^ 31

-- A place in another box that an assignment follows.
local function cleanFollow(f)
    if type(f) ~= "table" then return end
    local sec, line, i = num(f.sec, 0, BIG), num(f.line, 0, BIG), num(f.i, 1, 60)
    if not (sec and line and i) then return end
    return { sec = sec, line = line, i = math.floor(i), name = str(f.name, 60), at = f.at and math.floor(num(f.at, 1, 60) or 1) or nil }
end

local function cleanLine(sl)
    if type(sl) ~= "table" then return end
    local line = {
        id = num(sl.id, 0, BIG) or 0, label = str(sl.label, 80), names = names(sl.names, 60), note = str(sl.note, 300),
        say = str(sl.say, 120), lead = num(sl.lead, 1, 60), x = str(sl.x, 600), sid = num(sl.sid, 1, BIG), mute = sl.mute == true or nil, job = sl.job == true or nil,
        fol = type(sl.fol) == "table" and #sl.fol > 0 and list(sl.fol, 60, cleanFollow) or nil,
    }
    if type(sl.links) == "table" and #sl.links > 0 then
        line.links = list(sl.links, 20, function(l)
            if type(l) ~= "table" then return end
            return { spell = num(l.spell, 0, BIG) or 0, name = str(l.name, 60) or "?", ph = num(l.ph, 0, 50) or 1, n = num(l.n, 0, 200) or 0,
                at = list(l.at, 60, function(v) return num(v, 0, 7200) end) }
        end)
    end
    return line
end

local function cleanPic(sp)
    sp = of(sp)
    return {
        bg = str(sp.bg, 40) or "dark", h = num(sp.h, 200, 1400) or 600, z = num(sp.z, 0.2, 12), bx = num(sp.bx, -20000, 20000), by = num(sp.by, -20000, 20000),
        objs = list(sp.objs, 150, function(o)
            if type(o) ~= "table" or not objectKinds[o.k] then return end
            return {
                k = o.k, x = num(o.x, -200, 1200) or 500, y = num(o.y, -200, 1600) or 300, x2 = num(o.x2, -200, 1200), y2 = num(o.y2, -200, 1600),
                s = num(o.s, 8, 1200) or 40, w = num(o.w, 4, 1500), h = num(o.h, 4, 1500), r = num(o.r, -720, 720), c = num(o.c, 1, 20), a = num(o.a, 0.05, 1),
                n = num(o.n, 0, BIG), text = str(o.text, 120), sec = num(o.sec, 0, BIG), line = num(o.line, 0, BIG), bare = o.bare == true or nil,
                show = (o.show == "icon" or o.show == "name") and o.show or nil, f = num(o.f, 4, 200),
                fol = o.k == "player" and cleanFollow(o.fol) or nil,
            }
        end),
    }
end

-- Segment -> the fight time it starts at.
local function cleanStarts(t)
    local out, n = {}, 0
    for name, at in pairs(of(t)) do
        name, at = type(name) == "string" and str(name, 40), num(at, 0, 7200)
        if name and at and n < 40 then out[name], n = at, n + 1 end
    end
    return n > 0 and out or nil
end

function ns.CleanBoss(sb)
    if type(sb) ~= "table" or type(sb.enc) ~= "number" then return end
    return {
        name = str(sb.name, 40) or "?", enc = num(sb.enc, 0, BIG), rev = num(sb.rev, 0, BIG * 4) or 1, nextId = num(sb.nextId, 0, BIG) or 0, gone = sb.gone == true or nil, season = num(sb.season, 1, 50),
        roster = names(sb.roster, 60),
        -- This boss's own raid groups: player, group, place in it. Without it: the ones
        -- in the player list, which were the same for every boss before 3.0.2.
        subs = type(sb.subs) == "table" and list(sb.subs, 150, function(e)
            local n, g, at = type(e) == "table" and str(e.n, 60), type(e) == "table" and num(e.g, 1, 8), type(e) == "table" and num(e.at, 1, 5)
            if n and n ~= "" and g then return { n = n, g = math.floor(g), at = at and math.floor(at) or nil } end
        end) or nil,
        segments = type(sb.segments) == "table" and #sb.segments > 0 and list(sb.segments, 40, function(v) return str(v, 40) end) or nil,
        starts = cleanStarts(sb.starts),
        extra = type(sb.extra) == "string" and sb.extra:sub(1, 8000):gsub("[^\n%C]", "") or "",
        sections = list(sb.sections, 80, function(ss)
            if type(ss) ~= "table" then return end
            local section = { id = num(ss.id, 0, BIG) or 0, phase = str(ss.phase, 40) or "", title = str(ss.title, 120) or "", type = sectionTypes[ss.type] and ss.type or "names" }
            if section.type == "link" then section.value = str(ss.value, 300) or ""
            elseif section.type == "diagram" then
                section.pic = cleanPic(ss.pic)
                -- A locked zoom: how far in, and how far the picture is moved (parts of its size, 0 or less).
                local v = ss.view
                if type(v) == "table" and num(v.z, 1, 6) then section.view = { z = num(v.z, 1, 6), x = num(v.x, -5, 0) or 0, y = num(v.y, -5, 0) or 0 } end
                -- When it pops up in a fight: before a boss spell (every cast, or cast n of its phase), or at a time.
                section.pops = type(ss.pops) == "table" and #ss.pops > 0 and list(ss.pops, 8, function(p)
                    if type(p) ~= "table" then return end
                    return { spell = num(p.spell, 1, BIG), n = math.floor(num(p.n, 0, 200) or 0), ph = num(p.ph, 0, 50) or 1, t = num(p.t, -60, 7200) or 0,
                        lead = num(p.lead, -60, 60) or 0, dur = num(p.dur, 1, 120) or 8,
                        -- box: only the players in that box see it. mine: the picture shows only each player's own name.
                        box = num(p.box, 1, BIG) and math.floor(num(p.box, 1, BIG)) or nil, mine = p.mine == true or nil,
                        id = num(p.id, 1, BIG) and math.floor(num(p.id, 1, BIG)) or nil }
                end) or nil
            else section.lines = list(ss.lines, 80, cleanLine) end
            section.hide = ss.hide == true or nil
            if type(ss.lay) == "table" then
                local lay = ss.lay
                section.lay = { x = math.floor(num(lay.x, 0, 20) or 0), y = num(lay.y, 0, 20000) or 0, w = math.floor(num(lay.w, 4, 24) or 8), h = num(lay.h, 0, 4000) }
                section.lay.x = math.min(section.lay.x, 24 - section.lay.w)
            end
            return section
        end),
        events = list(sb.events, 400, function(e)
            if type(e) ~= "table" then return end
            local on = e.on
            if type(on) == "table" then
                on = { spell = num(on.spell, 0, BIG) or 0, name = str(on.name, 60) or "?", ph = num(on.ph, 0, 50) or 1, n = num(on.n, 1, 200) or 1 }
            elseif on ~= false then on = nil end
            return { on = on, t = num(e.t, -60, 7200) or 0, ph = num(e.ph, 0, 50) or 1, names = names(e.names, 40), spell = num(e.spell, 1, BIG), text = str(e.text, 120), x = str(e.x, 600),
                job = e.job == true or nil, off = e.off == true or nil, hide = e.hide == true or nil, cd = num(e.cd, 0, 3600), len = num(e.len, 0, 600), ch = num(e.ch, 1, 10), sid = num(e.sid, 1, BIG) }
        end),
        phases = type(sb.phases) == "table" and #sb.phases > 0 and list(sb.phases, 30, function(p)
            if type(p) == "table" then return { ph = num(p.ph, 0, 50) or 1, at = num(p.at, 0, 7200) or 0 } end
        end) or nil,
        rows = type(sb.rows) == "table" and #sb.rows > 0 and list(sb.rows, 60, function(row)
            if type(row) == "table" and type(row.name) == "string" then return { name = str(row.name, 60), spells = list(row.spells, 80, function(v) return num(v, 0, BIG) end) } end
        end) or nil,
        custom = list(sb.custom, 60, function(c)
            if type(c) ~= "table" then return end
            return { spell = num(c.spell, 0, BIG) or 0, name = str(c.name, 60) or "?", ph = num(c.ph, 0, 50) or 1, times = list(c.times, 60, function(v) return num(v, 0, 7200) end) }
        end),
    }
end

function ns.CleanData(t)
    if type(t) ~= "table" or t.v ~= 2 or type(t.groups) ~= "table" then return nil end
    local data = { v = 2, id = str(t.id, 40) or "?", difficulty = t.difficulty == "Heroic" and "Heroic" or "Mythic", groups = {}, playersRev = num(t.playersRev, 0, BIG * 4) or 1 }
    for g = 1, math.max(2, math.min(#t.groups, ns.MAX_GROUPS)) do
        local src = t.groups[g]
        if type(src) ~= "table" or type(src.bosses) ~= "table" then return nil end
        data.groups[g] = { name = str(src.name, 20) or ("G" .. g), bosses = list(src.bosses, 40, ns.CleanBoss) }
    end
    if #data.groups[1].bosses == 0 then return nil end
    data.players = list(t.players, 150, function(p)
        if type(p) ~= "table" then return end
        return { nick = str(p.nick, 40), role = roleIndex[p.role] and p.role or nil, chars = names(p.chars, 12), sub = num(p.sub, 1, 8) and math.floor(num(p.sub, 1, 8)) or nil, at = num(p.at, 1, 5) and math.floor(num(p.at, 1, 5)) or nil }
    end)
    if type(t.order) == "table" then
        data.order = list(t.order, 80, function(enc) return num(enc, 1, BIG) end)
        data.orderRev = num(t.orderRev, 0, BIG * 4) or 1
    end
    ns.FillRoles(data)
    return data
end

---------------------------------------------------------------------------
-- Replacing, merging and editing the plan
---------------------------------------------------------------------------

local undo = {}

---------------------------------------------------------------------------
-- Saved layouts: what isn't in one gets a warning before it is replaced.
---------------------------------------------------------------------------

local NOT_PAGE = { name = true, enc = true, season = true, rev = true, gone = true }

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- The same boxes, rows, cooldowns, roster... (name and revision don't count).
function ns.SameBoss(a, b)
    for k, v in pairs(a) do if not NOT_PAGE[k] and not same(v, b[k]) then return false end end
    for k in pairs(b) do if not NOT_PAGE[k] and a[k] == nil then return false end end
    return true
end

local function hasPage(b) return #(b.sections or {}) > 0 or #(b.events or {}) > 0 end

-- Of these bosses, the ones with a page that no saved layout has. Only for
-- someone who edits: a plan that only came from the raid leader is theirs.
function ns.Unsaved(bosses)
    local db, out, seen = GNAssignmentsDB, {}, {}
    if not db.mine then return out end
    for _, b in ipairs(bosses) do
        if b and not seen[b] and hasPage(b) then
            seen[b] = true
            local saved = false
            for _, l in ipairs(db.layouts or {}) do
                if l.bosses[b.enc] and ns.SameBoss(b, l.bosses[b.enc]) then saved = true break end
            end
            if not saved then out[#out + 1] = b end
        end
    end
    return out
end

-- Every boss of the plan, or of one group.
function ns.AllBosses(group)
    local out, data = {}, GNAssignmentsDB.data
    for g, grp in ipairs(data and data.groups or {}) do
        if not group or g == group then for _, b in ipairs(grp.bosses) do if not b.gone then out[#out + 1] = b end end end
    end
    return out
end

-- Runs go() at once, or after Continue when it would replace unsaved pages.
-- ask: a question to put first even when nothing is unsaved.
function ns.WarnUnsaved(bosses, go, ask)
    local lost = ns.Unsaved(bosses)
    if #lost == 0 and not ask then return go() end
    local text = ask or ""
    if #lost > 0 then
        local names = {}
        for i, b in ipairs(lost) do
            if i > 4 then names[#names] = ("%d more"):format(#lost - 3) break end
            names[i] = b.name
        end
        text = text .. (ask and "\n\n" or "") .. ("You will lose changes that aren't saved in a layout on %s if you continue."):format(table.concat(names, ", "))
    end
    ns.Confirm(text, go)
end

local function settle()
    ns.FillBosses(GNAssignmentsDB.data)
    ns.RebuildNames()
    ns.PickDefaults()
    if ns.Refresh then ns.Refresh() end
end

function ns.SetData(data, by, mine, reminders)
    local db = GNAssignmentsDB
    db.backups = nil -- from before layouts
    wipe(undo)
    db.data, db.by, db.mine, db.dirty = data, by, mine or false, nil
    settle()
end

-- Newest version of each boss wins. Used between people who both edit.
function ns.Merge(incoming)
    local data = GNAssignmentsDB.data
    for g, group in ipairs(incoming.groups) do
        data.groups[g] = data.groups[g] or { name = group.name, bosses = {} }
        for _, boss in ipairs(group.bosses) do ns.MergeBoss(g, boss, true) end
        data.groups[g].name = group.name
    end
    if incoming.playersRev > data.playersRev then
        data.players, data.playersRev, data.difficulty = incoming.players, incoming.playersRev, incoming.difficulty
    end
    if (incoming.orderRev or 0) > (data.orderRev or 0) then data.order, data.orderRev = incoming.order, incoming.orderRev end
    settle()
end

-- A plan that comes back from the browser. The newest version of each boss wins.
function ns.TakeBack(incoming, reminders)
    local db = GNAssignmentsDB
    if not db.data or db.data.id ~= incoming.id then
        ns.SetData(incoming, UnitName("player"), true, reminders)
    else
        local had = {}
        for g, group in ipairs(db.data.groups) do
            for _, boss in ipairs(group.bosses) do had[g .. ":" .. boss.enc] = boss.rev end
        end
        wipe(undo)
        ns.Merge(incoming)
        local changed = 0
        for g, group in ipairs(db.data.groups) do
            for _, boss in ipairs(group.bosses) do if had[g .. ":" .. boss.enc] ~= boss.rev then changed = changed + 1 end end
        end
        db.mine = true
        db.dirty = { all = true }
        ns.Refresh()
        ns.ShareSoon()
        return changed
    end
    db.dirty = { all = true }
    ns.ShareSoon()
end

---------------------------------------------------------------------------
-- Exports with only some of the plan. parts = { assign, group, personal, roster }
---------------------------------------------------------------------------

ns.PARTS = { { "assign", "Assignments" }, { "group", "Group reminders" }, { "personal", "My reminders" }, { "roster", "Rosters" } }
local function shared(parts) return parts.assign or parts.group or parts.roster end
local function whole(parts) return parts.assign and parts.group and parts.roster end
ns.WholePlan = whole

-- Puts the parts of one boss on another. A boss that is empty there changes
-- nothing. Returns whether something came along.
local function giveParts(from, to, parts)
    local got = false
    if parts.assign and (#from.sections > 0 or from.extra ~= "") then
        to.sections, to.segments, to.starts, to.extra = from.sections, from.segments, from.starts, from.extra
        to.nextId = math.max(to.nextId or 0, from.nextId or 0)
        got = true
    end
    if parts.group and (#from.events > 0 or from.rows) then
        to.events, to.rows = from.events, from.rows
        got = true
    end
    if got then
        -- Boss casts added by hand and moved phases belong to both.
        for _, c in ipairs(from.custom) do
            local has = false
            for _, mine in ipairs(to.custom) do has = has or mine.spell == c.spell and mine.name == c.name and mine.ph == c.ph end
            if not has then table.insert(to.custom, c) end
        end
        to.phases = from.phases or to.phases
    end
    if parts.roster and #from.roster > 0 then
        to.roster, to.subs = from.roster, from.subs
        got = true
    end
    if got and not from.gone then to.gone = nil end
    return got
end

-- The plan with only some parts in it.
function ns.PartOf(data, parts)
    local out = { v = 2, id = data.id, difficulty = data.difficulty, players = {}, playersRev = data.playersRev, groups = {} }
    if parts.roster then out.players, out.order, out.orderRev = data.players, data.order, data.orderRev end
    for g, group in ipairs(data.groups) do
        out.groups[g] = { name = group.name, bosses = {} }
        for i, boss in ipairs(group.bosses) do
            local new = ns.NewBoss(boss.name, boss.enc)
            giveParts(boss, new, parts)
            new.rev, new.season, new.gone = boss.rev, boss.season, boss.gone
            out.groups[g].bosses[i] = new
        end
    end
    return out
end

-- One of the user's own characters: this one, or another of the same player.
local function myOwnChar(name)
    if tokenSet[key(name)] then return false end
    return key(name) == ns.myName or ns.IsMe(name) == "alt"
end
-- Only the reminders for the user's own characters.
local function onlyMine(events)
    local out = {}
    for _, e in ipairs(events or {}) do
        local names = {}
        for _, n in ipairs(e.names or {}) do if myOwnChar(n) then names[#names + 1] = n end end
        if #names > 0 then
            local copy = CopyTable(e)
            copy.names = names
            out[#out + 1] = copy
        end
    end
    return out
end

-- Sets the user's own reminders on the bosses in it: encounter -> { events, rows }.
-- Anything for somebody else's characters is left out, also what came in before.
function ns.TakeReminders(reminders)
    local all, n = ns.MyReminders(), 0
    for enc, new in pairs(reminders) do
        local rows = {}
        for _, r in ipairs(new.rows or {}) do if myOwnChar(r.name) then rows[#rows + 1] = r end end
        all[enc] = { events = onlyMine(new.events), rows = #rows > 0 and rows or nil, rev = (all[enc] and all[enc].rev or 0) + 1 }
    end
    for _, mine in pairs(all) do
        local kept = onlyMine(mine.events)
        if #kept ~= #mine.events then mine.events, mine.rev = kept, (mine.rev or 0) + 1 end
        if mine.rows then
            local rows = {}
            for _, r in ipairs(mine.rows) do if myOwnChar(r.name) then rows[#rows + 1] = r end end
            mine.rows = #rows > 0 and rows or nil
        end
    end
    for enc in pairs(reminders) do if #all[enc].events > 0 then n = n + 1 end end
    wipe(undo)
    if ns.SendPersonalSoon then ns.SendPersonalSoon() end
    if ns.Refresh then ns.Refresh() end
    return n
end

-- data, info: from ns.WebImport. want = the parts to take. Returns whether it was
-- done, and what to tell the user.
-- The pages an import would change, to warn about the unsaved ones.
function ns.ImportTargets(data, info, want)
    local db, parts, out = GNAssignmentsDB, {}, {}
    for _, part in ipairs(ns.PARTS) do if info.parts[part[1]] and want[part[1]] then parts[part[1]] = true end end
    if not (db.data and shared(parts)) then return out end
    if whole(parts) and data.id ~= db.data.id then return ns.AllBosses() end -- another plan replaces this one
    for g, group in ipairs(data.groups or {}) do
        for _, boss in ipairs(group.bosses or {}) do
            local mine = ns.GetBoss(g, boss.enc)
            if mine and not ns.SameBoss(mine, boss) and (not whole(parts) or (boss.rev or 0) > (mine.rev or 0)) then out[#out + 1] = mine end
        end
    end
    return out
end

function ns.TakeExport(data, info, want)
    local db, parts, n = GNAssignmentsDB, {}, 0
    for _, part in ipairs(ns.PARTS) do if info.parts[part[1]] and want[part[1]] then parts[part[1]] = true end end
    if not next(parts) then return false, "Nothing you ticked is in that text." end
    if not db.data and not shared(parts) then return false, "Import a plan first, then your own reminders." end
    local said = {}
    if shared(parts) and (not db.data or whole(parts)) then
        local changed = ns.TakeBack(whole(parts) and data or ns.PartOf(data, parts), parts.personal)
        said[1] = changed and ("%d boss page(s) updated."):format(changed) or "Plan imported."
    else
        wipe(undo)
    end
    if shared(parts) and #said == 0 then
        local touched = {}
        for g, group in ipairs(data.groups) do
            if not db.data.groups[g] then db.data.groups[g] = { name = group.name, bosses = {} } end
            local bosses = db.data.groups[g].bosses
            for _, boss in ipairs(group.bosses) do
                local mine
                for _, b in ipairs(bosses) do if b.enc == boss.enc then mine = b end end
                local to = mine or ns.NewBoss(boss.name, boss.enc)
                if giveParts(boss, to, parts) then
                    if not mine then
                        to.season = boss.season
                        table.insert(bosses, to)
                    end
                    ns.Follow(to)
                    touched[#touched + 1] = to
                end
            end
        end
        if parts.roster and #data.players > 0 then db.data.players = data.players end
        if parts.roster and data.order then db.data.order = data.order end
        ns.FillBosses(db.data)
        db.dirty = db.dirty or {}
        db.dirty.all = true
        ns.Touched(touched, parts.roster and #data.players > 0, parts.roster and data.order ~= nil)
        ns.RebuildNames()
        said[1] = ("%d boss page(s) updated."):format(#touched)
    end
    if parts.personal then
        n = ns.TakeReminders(info.personal)
        said[#said + 1] = ("Your own reminders are in on %d boss(es)."):format(n)
    end
    return true, table.concat(said, " ")
end

function ns.MergeBoss(g, boss, newestOnly)
    local group = GNAssignmentsDB.data.groups[g]
    if not group then return false end
    local bosses = group.bosses
    for i, mine in ipairs(bosses) do
        if mine.enc == boss.enc then
            if not newestOnly or boss.rev > mine.rev then bosses[i] = boss return true end
            return false
        end
    end
    table.insert(bosses, boss)
    return true
end

-- Another raid group. from = index of the group to copy, or nil for empty bosses.
function ns.AddGroup(from)
    local data = GNAssignmentsDB.data
    if #data.groups >= ns.MAX_GROUPS then return end
    local group = { name = "G" .. (#data.groups + 1), bosses = {} }
    for i, boss in ipairs(data.groups[from or 1].bosses) do
        local new = from and CopyTable(boss) or ns.NewBoss(boss.name, boss.enc)
        new.gone, new.rev = boss.gone, now()
        group.bosses[i] = new
    end
    table.insert(data.groups, group)
    GNAssignmentsDB.group = #data.groups
    ns.Touched({}, true)
end

-- Only the last one, because everything else refers to groups by number.
function ns.RemoveLastGroup()
    local data = GNAssignmentsDB.data
    if #data.groups <= 2 then return end
    wipe(undo)
    table.remove(data.groups)
    GNAssignmentsDB.group = math.min(GNAssignmentsDB.group or 1, #data.groups)
    ns.Touched({}, true)
end

function ns.GroupOf(boss)
    for g, group in ipairs(GNAssignmentsDB.data.groups) do
        if ns.IndexOf(group.bosses, boss) then return g end
    end
end

-- Every edit goes through here: it can be undone, gets a new revision and is
-- queued for sharing. `bosses` is a list of boss tables; players = true when
-- the player list changes too, order = true when the order of the bosses does.
function ns.Change(bosses, fn, players, order)
    local db = GNAssignmentsDB
    if bosses[1] and bosses[1].personal then return ns.ChangePersonal(bosses[1], fn) end
    local step = { bosses = {}, players = players and CopyTable(db.data.players) or nil, data = db.data }
    if order then step.order = { was = db.data.order } end
    for i, boss in ipairs(bosses) do
        step.bosses[i] = { group = ns.GroupOf(boss), enc = boss.enc, was = CopyTable(boss) }
    end
    local result = fn()
    for _, boss in ipairs(bosses) do ns.Follow(boss) end
    table.insert(undo, step)
    if #undo > 50 then table.remove(undo, 1) end
    ns.Touched(bosses, players, order)
    return result
end

function ns.Touched(bosses, players, order)
    local db = GNAssignmentsDB
    -- My own edits are no news to me.
    if ns.CheckMySpots and not ns.taking then ns.CheckMySpots(true) end
    db.mine, db.by = true, UnitName("player")
    db.dirty = db.dirty or {}
    for _, boss in ipairs(bosses) do
        boss.rev = math.max(now(), (boss.rev or 0) + 1)
        local g = ns.GroupOf(boss)
        if g then db.dirty[g .. ":" .. boss.enc] = true end
    end
    if players then
        db.data.playersRev = math.max(now(), db.data.playersRev + 1)
        db.dirty.all = true
        ns.RebuildNames()
    end
    if order then
        db.data.orderRev = math.max(now(), (db.data.orderRev or 0) + 1)
        db.dirty.all = true
    end
    if ns.ShareSoon then ns.ShareSoon() end
    if ns.Refresh then ns.Refresh() end
end

function ns.CanUndo() return #undo > 0 end
function ns.Undo()
    local step = table.remove(undo)
    if not step or step.data ~= GNAssignmentsDB.data then return false end
    if step.personal then
        local mine = step.personal
        wipe(mine.events)
        for i, e in ipairs(step.was) do mine.events[i] = e end
        mine.rows = step.rows or nil
        ns.PersonalChanged(mine)
        return true
    end
    local bosses = {}
    for _, entry in ipairs(step.bosses) do
        -- Looked up again: a share may have replaced the table since.
        for _, boss in ipairs(entry.group and step.data.groups[entry.group].bosses or {}) do
            if boss.enc == entry.enc then
                local rev = boss.rev
                wipe(boss)
                for k, v in pairs(entry.was) do boss[k] = v end
                boss.rev = rev
                bosses[#bosses + 1] = boss
            end
        end
    end
    if step.players then GNAssignmentsDB.data.players = step.players end
    if step.order then GNAssignmentsDB.data.order = step.order.was end
    ns.Touched(bosses, step.players ~= nil, step.order ~= nil)
    return true
end

---------------------------------------------------------------------------
-- The user's own reminders, for any of their characters. They live outside the
-- plan, so nothing that is shared or received touches them. They are only in an
-- export when the user ticks them.
---------------------------------------------------------------------------

local personal = {} -- encounter -> what ns.Personal returns

-- encounter -> { events, rows, rev }
local function myReminders()
    local db = GNAssignmentsDB
    if not db.reminders then
        db.reminders = {}
        -- 2.6.0 kept them apart for each character.
        for _, bosses in pairs(db.personal or {}) do
            for enc, old in pairs(bosses) do
                local to = db.reminders[enc] or { events = {}, rev = 1 }
                db.reminders[enc] = to
                for _, e in ipairs(old.events or {}) do table.insert(to.events, e) end
                old.events, old.unsent = nil, nil
            end
        end
    end
    return db.reminders
end
ns.MyReminders = myReminders

-- What NSRT has of them on the character that is logged in: encounter -> { sent, full, join }
function ns.SentReminders()
    local db = GNAssignmentsDB
    local me = UnitName("player") .. "-" .. (GetRealmName and GetRealmName() or "")
    db.personal = db.personal or {}
    db.personal[me] = db.personal[me] or {}
    return db.personal[me]
end

-- Looks enough like a boss for everything that edits cooldowns.
function ns.Personal(boss)
    boss = boss.of or boss
    local mine = personal[boss.enc] or { personal = true, enc = boss.enc, sections = {} }
    personal[boss.enc] = mine
    local saved = myReminders()[boss.enc]
    mine.events, mine.rows = saved and saved.events or mine.events or {}, saved and saved.rows
    mine.of, mine.name, mine.roster = boss, boss.name, boss.roster
    return mine
end

function ns.MyName() return ns.MakeName(UnitName("player"), (select(2, UnitClass("player")))) end

-- The user's characters, the one that is logged in first, then whoever else still
-- has a reminder on this boss.
function ns.MyChars(boss)
    local out, seen = {}, {}
    local function add(name)
        if seen[key(name)] then return end
        seen[key(name)] = true
        out[#out + 1] = name
    end
    local chars = ns.myPerson and ns.myPerson.chars or {}
    for _, name in ipairs(chars) do if key(name) == ns.myName then add(name) end end
    add(ns.MyName())
    for _, name in ipairs(chars) do add(name) end
    local mine = ns.Personal(boss)
    for _, e in ipairs(mine.events) do for _, name in ipairs(e.names) do add(name) end end
    return out
end

function ns.PersonalChanged(mine)
    local all = myReminders()
    local saved = all[mine.enc] or { rev = 0 }
    all[mine.enc] = saved
    saved.events, saved.rows, saved.rev = mine.events, mine.rows, saved.rev + 1
    if ns.SendPersonalSoon then ns.SendPersonalSoon() end
    if ns.Refresh then ns.Refresh() end
end

function ns.ChangePersonal(mine, fn)
    local step = { personal = mine, was = CopyTable(mine.events), rows = mine.rows and CopyTable(mine.rows), data = GNAssignmentsDB.data }
    local result = fn()
    table.insert(undo, step)
    if #undo > 50 then table.remove(undo, 1) end
    ns.PersonalChanged(mine)
    return result
end

---------------------------------------------------------------------------
-- Who is who
---------------------------------------------------------------------------

function ns.RebuildNames()
    ns.personByChar, ns.personByNick, ns.classByChar = {}, {}, {}
    local data = GNAssignmentsDB.data
    if data then
        for _, person in ipairs(data.players) do
            for _, char in ipairs(person.chars) do
                ns.personByChar[key(char)] = person
                ns.classByChar[key(char)] = select(2, ns.Base(char))
            end
            if person.nick then ns.personByNick[person.nick:lower()] = person end
        end
    end
    ns.charOrder = {}
    for i, person in ipairs(data and data.players or {}) do
        local at = (roleIndex[person.role] or 9) * 1000 + i
        for c, char in ipairs(person.chars) do ns.charOrder[key(char)] = at + c / 100 end
    end
    local me = UnitName("player")
    ns.myName = me and me:lower() or ""
    ns.myPerson = ns.personByChar[ns.myName]
end

-- Names in the order of the Players tab. The second list says which role each is.
function ns.Sorted(names)
    local out, roles = {}, {}
    for i, name in ipairs(names) do out[i] = { name = name, at = ns.charOrder[key(name)] or 9e6, i = i } end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.i < b.i end)
    for i, o in ipairs(out) do out[i], roles[i] = o.name, math.floor(o.at / 1000) end
    return out, roles
end

-- Raid groups: 4 in Mythic (20 players), 6 in Heroic (30).
function ns.MaxGroups() return GNAssignmentsDB.data.difficulty == "Heroic" and 6 or 4 end

-- The raid groups given on a boss: a function, name -> group, place.
function ns.GroupSpots(boss)
    if not (boss and boss.subs) then
        return function(name)
            local person = ns.Person(name)
            if person then return person.sub, person.at end
        end
    end
    local spots = {}
    for _, e in ipairs(boss.subs) do spots[ns.Person(e.n) or key(e.n)] = e end
    return function(name)
        local e = spots[ns.Person(name) or key(name)]
        if e then return e.g, e.at end
    end
end

-- A boss starts with the groups that were the same everywhere. As a list of its own.
function ns.OwnSpots(boss)
    if boss.subs then return CopyTable(boss.subs) end
    local out = {}
    for _, person in ipairs(GNAssignmentsDB.data.players) do
        if person.sub and person.chars[1] then out[#out + 1] = { n = person.chars[1], g = person.sub, at = person.at } end
    end
    return out
end

-- Gives a player a group (and place) on one boss, or none. Inside ns.Change.
function ns.SetGroupSpot(boss, name, g, at)
    boss.subs = ns.OwnSpots(boss)
    local who = ns.Person(name) or key(name)
    for i = #boss.subs, 1, -1 do
        local n = boss.subs[i].n
        if (ns.Person(n) or key(n)) == who then table.remove(boss.subs, i) end
    end
    if g then table.insert(boss.subs, { n = name, g = g, at = at or nil }) end
end

-- Puts names into raid groups of five. Whoever was given a group stands there,
-- the others fill the free places in role order: tanks, melee, ranged, healers.
-- The same goes for the places in a group. boss: whose groups, see ns.GroupSpots.
-- Returns the groups, with whoever doesn't fit in one more at the end, and the
-- group of each name by its key.
function ns.RaidGroups(names, boss)
    local max, spot = ns.MaxGroups(), ns.GroupSpots(boss)
    local groups, where, rest = {}, {}, {}
    for g = 1, max + 1 do groups[g] = {} end
    local sorted = ns.Sorted(names)
    local function put(name, g)
        table.insert(groups[g], name)
        where[key(name)] = g
    end
    for _, name in ipairs(sorted) do
        local g = spot(name)
        if g and g <= max and #groups[g] < 5 then put(name, g) else rest[#rest + 1] = name end
    end
    local g = 1
    for _, name in ipairs(rest) do
        while g <= max and #groups[g] >= 5 do g = g + 1 end
        put(name, g)
    end
    for i, list in ipairs(groups) do
        list = ns.Sorted(list)
        if i <= max then
            local place, free = {}, {}
            for _, name in ipairs(list) do
                local _, at = spot(name)
                if at and not place[at] then place[at] = name else free[#free + 1] = name end
            end
            list = {}
            for at = 1, 5 do
                local name = place[at] or table.remove(free, 1)
                if name then list[#list + 1] = name end
            end
        end
        groups[i] = list
    end
    return groups, where
end

-- Moves a player to a raid group on this boss, or trades places with `other`, also inside a group.
function ns.MoveToGroup(boss, name, g, other)
    local groups, where = ns.RaidGroups(boss.roster, boss)
    local max, from = ns.MaxGroups(), where[key(name)]
    if not from or other == name or from == g and (not other or g > max) then return end
    local place = {}
    for _, names in ipairs(groups) do for i, who in ipairs(names) do place[who] = i end end
    if not other and (g > max or #groups[g] >= 5) then
        if g <= max then ns.Print(("Group %d is full. Drop on a player to trade places."):format(g)) end
        return
    end
    local spot = ns.GroupSpots(boss)
    ns.Change({ boss }, function()
        local function set(who, sub, at)
            local _, had = spot(who)
            ns.SetGroupSpot(boss, who, sub <= max and sub or nil, at or had and place[who])
        end
        -- Places given earlier, maybe for another roster, become the ones on screen.
        for _, i in ipairs({ from, g }) do
            for _, who in ipairs(i <= max and groups[i] or {}) do
                local sub, at = spot(who)
                if at then ns.SetGroupSpot(boss, who, sub, place[who]) end
            end
        end
        -- A trade leaves the others where they are by itself. Anything else would
        -- let them move up, so they are all kept where they stand now.
        if not other or from > max or g > max then
            for i = 1, max do for _, who in ipairs(groups[i]) do set(who, i) end end
        end
        set(name, g, other and place[other] or #groups[g] + 1)
        if other then set(other, from, place[name]) end
    end)
end

-- { { role, label, people = { person, ... } }, ... }
function ns.PlayersByRole()
    local out = {}
    for i, r in ipairs(ns.roles) do out[i] = { role = r[1], label = r[2], people = {} } end
    for _, person in ipairs(GNAssignmentsDB.data.players) do table.insert(out[roleIndex[person.role] or #out].people, person) end
    return out
end

-- A character name wins over a nickname, because some nicknames are also
-- another raider's character name.
function ns.Person(token)
    local k = key(token)
    return ns.personByChar[k] or ns.personByNick[k]
end

-- "exact": this character. "alt": another of my characters, or my nickname.
function ns.IsMe(token)
    local k = key(token)
    if k == ns.myName or k == "everyone" then return "exact" end
    if tokenSet[k] then
        return UnitGroupRolesAssigned and UnitGroupRolesAssigned("player"):lower() == k and "exact" or nil
    end
    if ns.myPerson and ns.Person(token) == ns.myPerson then return "alt" end
end

-- Picks the group whose roster has this character, then any of my characters.
function ns.PickDefaults()
    local db = GNAssignmentsDB
    if not db.data then return end
    local best, bestScore = db.data.groups[db.group or 1] and db.group or 1, 0
    for g, group in ipairs(db.data.groups) do
        for _, boss in ipairs(group.bosses) do
            for _, name in ipairs(boss.gone and {} or boss.roster) do
                local me = ns.IsMe(name)
                local score = me == "exact" and 2 or me == "alt" and 1 or 0
                if score > bestScore then best, bestScore = g, score end
            end
        end
    end
    db.group = best
    if not ns.GetBoss() then
        local bosses = db.data.groups[db.group].bosses
        for _, boss in ipairs(bosses) do
            if not boss.gone then db.enc = boss.enc break end
        end
        for _, boss in ipairs(bosses) do
            if not boss.gone and #boss.sections > 0 then db.enc = boss.enc break end
        end
    end
end

function ns.GetBoss(group, enc)
    local db = GNAssignmentsDB
    local g = db.data and db.data.groups[group or db.group or 1]
    if not g then return end
    for _, boss in ipairs(g.bosses) do
        if boss.enc == (enc or db.enc) and not boss.gone then return boss, g end
    end
end

-- Plain list of what this player does on a boss.
-- Only rows flagged with "Show in Your jobs".
function ns.MyJobs(boss)
    local jobs, order = {}, {}
    for _, segment in ipairs(ns.Segments(boss)) do
        for _, section in ipairs(boss.sections) do if section.phase == segment then order[#order + 1] = section end end
    end
    for _, section in ipairs(order) do
        for _, line in ipairs(section.lines or {}) do
            local level, slots, others = nil, {}, {}
            for i, name in ipairs(line.names) do
                local me = line.job and ns.IsMe(name)
                if me then
                    level = (me == "exact" or level == "exact") and "exact" or "alt"
                    slots[#slots + 1] = i
                else
                    others[#others + 1] = name
                end
            end
            if level then
                jobs[#jobs + 1] = {
                    phase = section.phase, title = section.title, type = section.type, label = line.label,
                    slots = slots, of = #line.names, others = others, level = level, note = line.note, links = line.links,
                }
            end
        end
    end
    return jobs
end

-- Classes with a spell that makes them immune: Ice Block, Divine Shield,
-- Aspect of the Turtle, Cloak of Shadows.
-- A pop-up linked to a box is only for the players in it. A box that's gone: everyone.
function ns.PopForMe(boss, pop)
    if not pop.box then return true end
    for _, s in ipairs(boss.sections) do
        if s.id == pop.box and s.lines then
            for _, line in ipairs(s.lines) do
                for _, name in ipairs(line.names) do if ns.IsMe(name) then return true end end
            end
            return false
        end
    end
    return true
end
-- Hidden on this screen only, as with reminders.
function ns.PopKey(boss, section, pop)
    if pop.id then return table.concat({ boss.enc, section.id, "p" .. pop.id }, "|") end
    return table.concat({ boss.enc, section.id, pop.spell or 0, pop.n or 0, pop.ph or 1, pop.t or 0 }, "|")
end
function ns.PopHidden(boss, section, pop) return GNAssignmentsDB.hidePop and GNAssignmentsDB.hidePop[ns.PopKey(boss, section, pop)] or false end
function ns.PopBox(boss, pop)
    for _, s in ipairs(pop.box and boss.sections or {}) do if s.id == pop.box and s.lines then return s end end
end

ns.IMMUNE = { MAGE = true, PALADIN = true, HUNTER = true, ROGUE = true }
-- Players in an immunity box whose class has no immunity. Unknown classes pass.
function ns.NoImmunity(boss)
    local out, seen = {}, {}
    for _, section in ipairs(boss.sections) do
        if section.type == "immune" then
            for _, line in ipairs(section.lines or {}) do
                for _, name in ipairs(line.names) do
                    local class = ns.ClassOf(name)
                    if class and not ns.IMMUNE[class] and not seen[key(name)] then
                        seen[key(name)] = true
                        out[#out + 1] = { name = name, where = section.title .. (line.label and line.label ~= "" and ": " .. line.label or "") }
                    end
                end
            end
        end
    end
    return out
end

-- Names that have a job on this boss while that player isn't on its roster,
-- or is on it with another character.
-- Where a name is assigned on a boss, one entry per box: "Egg dodges: 6, Kicks".
-- A short row label only when it is the one row of theirs in that box.
function ns.PlacesOf(boss, name)
    local k, out = key(name), {}
    for _, section in ipairs(boss.sections) do
        local labels = {}
        for _, line in ipairs(section.lines or {}) do
            for _, n in ipairs(line.names) do
                if key(ns.Base(n)) == k then labels[#labels + 1] = line.label or "" break end
            end
        end
        if #labels == 1 and labels[1] ~= "" and #labels[1] <= 14 then out[#out + 1] = section.title .. ": " .. labels[1]
        elseif #labels > 0 then out[#out + 1] = section.title end
    end
    if #out > 3 then return table.concat(out, ", ", 1, 3) .. (", %d more"):format(#out - 3) end
    return table.concat(out, ", ")
end

function ns.CheckBoss(boss)
    local onRoster, personOnRoster = {}, {}
    for _, name in ipairs(boss.roster) do
        onRoster[key(name)] = true
        local person = ns.Person(name)
        if person then personOnRoster[person] = name end
    end
    local missing, wrongChar, seen, assigned = {}, {}, {}, {}
    if #boss.roster == 0 then return missing, wrongChar, {} end
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            for _, name in ipairs(line.names) do
                local k = key(name)
                local person = ns.Person(name)
                assigned[k] = true
                if person then assigned[person] = true end
                if not seen[k] and not tokenSet[k] and not onRoster[k] then
                    seen[k] = true
                    local rosterChar = person and personOnRoster[person]
                    if not rosterChar then
                        missing[#missing + 1] = (ns.Base(name))
                    elseif ns.personByChar[k] and not (person.nick and person.nick:lower() == k) then
                        wrongChar[#wrongChar + 1] = { (ns.Base(name)), (ns.Base(rosterChar)) }
                    end
                end
            end
        end
    end
    local idle = {}
    if #boss.sections > 0 then
        for _, name in ipairs(boss.roster) do
            local person = ns.Person(name)
            if not assigned[key(name)] and not (person and assigned[person]) then idle[#idle + 1] = (ns.Base(name)) end
        end
    end
    return missing, wrongChar, idle
end

---------------------------------------------------------------------------
-- Swapping players
---------------------------------------------------------------------------

-- Replaces `out` with `in_` on one boss. If both are on the boss's roster they
-- trade jobs; otherwise `in_` takes the roster spot and every job. Cooldowns
-- belong to the character they were planned for, so they are left alone.
-- how = "take" (in_ gets out's jobs on top of their own) or "trade" (both ways):
-- only the jobs move, the roster stays as it is.
function ns.SwapOnBoss(boss, out, in_, how)
    local outKey, inKey = key(out), key(in_)
    if outKey == inKey then return 0 end
    local function rosterHas(k)
        for _, name in ipairs(boss.roster) do if key(name) == k then return true end end
    end
    local trade = how == "trade" or not how and rosterHas(outKey) and rosterHas(inKey)
    local outPerson, inPerson = ns.Person(out), ns.Person(in_)
    local count = 0

    local function matches(token, k, person)
        local tk = key(token)
        if tk == k then return true end
        -- Hand-typed kick lines use nicknames.
        return person and person.nick and tk == person.nick:lower() and not ns.personByChar[tk]
    end
    local function convert(token)
        local target
        if matches(token, outKey, outPerson) then target = in_
        elseif trade and matches(token, inKey, inPerson) then target = out end
        if not target then return token end
        count = count + 1
        local hadClass = select(2, ns.Base(token))
        return hadClass and target or (ns.Base(target))
    end

    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            for i, name in ipairs(line.names) do line.names[i] = convert(name) end
            local n = count
            for _, f in ipairs(line.fol or {}) do f.name = f.name and convert(f.name) end
            count = n
        end
    end
    if not trade and not how then
        for i, name in ipairs(boss.roster) do
            if key(name) == outKey then boss.roster[i] = in_ count = count + 1 end
        end
        -- The new one also stands where the old one stood.
        if boss.subs then
            local g, at = ns.GroupSpots(boss)(out)
            ns.SetGroupSpot(boss, out)
            ns.SetGroupSpot(boss, in_, g, at)
        end
    end

    for _, section in ipairs(boss.sections) do
        for _, obj in ipairs(section.pic and section.pic.objs or {}) do
            if obj.k == "player" and obj.text then obj.text = convert(obj.text) end
        end
    end
    return count
end

-- Everybody with a place in a box or a diagram on this boss, in roster order:
-- { name, n = how many places, on = on the boss's roster }. Places that follow
-- another one aren't counted, they come along.
function ns.JobHolders(boss)
    local byKey, names = {}, {}
    local function add(token)
        local k = key(token)
        if tokenSet[k] then return end
        local name, person = token, ns.Person(token)
        if person and not ns.personByChar[k] then
            -- A nickname stands for the character that is on the boss.
            name = person.chars[1] or token
            for _, char in ipairs(person.chars) do if ns.OnRoster(boss, char) then name = char end end
            k = key(name)
        end
        if not byKey[k] then
            byKey[k] = { name = name, n = 0, on = ns.OnRoster(boss, name) ~= nil }
            names[#names + 1] = name
        end
        byKey[k].n = byKey[k].n + 1
    end
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            for i, name in ipairs(line.names) do if not ns.FollowOf(line, i) then add(name) end end
        end
        for _, obj in ipairs(section.pic and section.pic.objs or {}) do
            if obj.k == "player" and obj.text and not obj.fol then add(obj.text) end
        end
    end
    local out = {}
    for i, name in ipairs(ns.Sorted(names)) do out[i] = byKey[key(name)] end
    return out, byKey
end

-- The bosses where name can take over from `from`: name is on the roster and
-- from has jobs. Someone who left this boss keeps the bosses they are still on.
function ns.TakeOverBosses(groupIndex, boss, from, name)
    local out = {}
    for _, b in ipairs(GNAssignmentsDB.data.groups[groupIndex].bosses) do
        if not b.gone and ns.OnRoster(b, name) and (ns.OnRoster(boss, from) or not ns.OnRoster(b, from)) then
            local _, byKey = ns.JobHolders(b)
            if byKey[key(from)] then out[#out + 1] = b end
        end
    end
    return out
end

function ns.Swap(groupIndex, enc, out, in_)
    local bosses, total, touched = {}, 0, 0
    for _, boss in ipairs(GNAssignmentsDB.data.groups[groupIndex].bosses) do
        if not boss.gone and (not enc or boss.enc == enc) then bosses[#bosses + 1] = boss end
    end
    ns.Change(bosses, function()
        for _, boss in ipairs(bosses) do
            local n = ns.SwapOnBoss(boss, out, in_)
            if n > 0 then total, touched = total + n, touched + 1 end
        end
    end)
    return total, touched
end

---------------------------------------------------------------------------
-- Looking things up while editing
---------------------------------------------------------------------------

function ns.IndexOf(t, value)
    for i, v in ipairs(t) do if v == value then return i end end
end

function ns.FindLine(boss, sectionId, lineId)
    for _, section in ipairs(boss.sections) do
        if section.id == sectionId then
            for _, line in ipairs(section.lines or {}) do
                if line.id == lineId then return line, section end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Assignments that follow another one. A follower points at a place in another
-- box (box, row, position) and always shows whoever is there. The name is also
-- kept in the follower itself, so everything else reads it like any other.
--   diagram player: o.fol = { sec, line, i }
--   row:            line.fol = list of { sec, line, i, name, at }; name and at say
--                   which name in the row it is. No name = nobody is there now.
---------------------------------------------------------------------------

local function nameAt(boss, f)
    local line = ns.FindLine(boss, f.sec, f.line)
    return line and line.names[f.i]
end

-- Runs after every edit.
function ns.Follow(boss)
    local rows = {}
    for _, section in ipairs(boss.sections or {}) do
        for _, line in ipairs(section.lines or {}) do
            if line.fol then rows[#rows + 1] = line end
        end
    end
    -- Someone put in or taken out by hand ends it. So does deleting the other row.
    for _, line in ipairs(rows) do
        local keep, used = {}, {}
        for _, f in ipairs(line.fol) do
            local at
            if f.name then
                for i, name in ipairs(line.names) do
                    if not used[i] and key(name) == key(f.name) and (not at or i == f.at) then at = i end
                end
            end
            local there = ns.FindLine(boss, f.sec, f.line) ~= nil
            if at then
                used[at], f.at = true, at
            elseif f.name then
                local now = nameAt(boss, f)
                -- Gone from both, for example taken off the boss.
                if now and key(now) == key(f.name) then there = false end
                f.name = nil
            end
            if there then keep[#keep + 1] = f end
        end
        line.fol = #keep > 0 and keep or nil
    end
    -- More than once, for followers of followers.
    for _ = 1, 8 do
        local again
        for _, line in ipairs(rows) do
            local mine, waiting = {}, {}
            for _, f in ipairs(line.fol or {}) do if f.name then mine[f.at] = f else waiting[#waiting + 1] = f end end
            local slots = {}
            for i, name in ipairs(line.names) do slots[i] = { name = name, f = mine[i] } end
            table.sort(waiting, function(a, b) return (a.at or 99) < (b.at or 99) end)
            for _, f in ipairs(waiting) do table.insert(slots, math.min(f.at or 99, #slots + 1), { f = f }) end
            local names = {}
            for _, slot in ipairs(slots) do
                local f, name = slot.f, slot.name
                if f then
                    name = nameAt(boss, f)
                    if name ~= f.name then again = true end
                    f.name = name
                    if name then f.at = #names + 1 end
                end
                if name then names[#names + 1] = name end
            end
            line.names = names
        end
        if not again then break end
    end
    for _, section in ipairs(boss.sections or {}) do
        for _, o in ipairs(section.pic and section.pic.objs or {}) do
            if o.fol then
                if ns.FindLine(boss, o.fol.sec, o.fol.line) then o.text = nameAt(boss, o.fol) else o.fol = nil end
            end
        end
    end
end

-- The link of the name at this place in a row.
function ns.FollowOf(line, index)
    for k, f in ipairs(line.fol or {}) do if f.name and f.at == index then return f, k end end
end

-- to = { sec, line, i } or nil. Inside ns.Change.
function ns.SetFollow(line, index, to)
    local _, k = ns.FollowOf(line, index)
    line.fol = line.fol or {}
    if k then table.remove(line.fol, k) end
    if to then table.insert(line.fol, { sec = to.sec, line = to.line, i = to.i, name = line.names[index], at = index }) end
    if #line.fol == 0 then line.fol = nil end
end

-- Whether following this row would lead back to `own`.
function ns.LeadsTo(boss, line, own, depth)
    if line == own then return true end
    if (depth or 0) > 8 then return true end
    for _, f in ipairs(line.fol or {}) do
        local next = ns.FindLine(boss, f.sec, f.line)
        if next and ns.LeadsTo(boss, next, own, (depth or 0) + 1) then return true end
    end
    return false
end

-- "Egg dodges: 3" or "Soaks: left, place 2"
function ns.PlaceText(boss, f)
    local line, section = ns.FindLine(boss, f.sec, f.line)
    if not line then return "?" end
    local text = section.title
    if line.label then text = text .. ": " .. line.label
    elseif #section.lines > 1 then text = text .. ": row " .. ns.IndexOf(section.lines, line) end
    if #line.names > 1 or f.i > 1 then text = text .. ", place " .. f.i end
    return text
end

-- Makes players follow their own place in a box. players = { { name, set = function(to) } }.
-- Returns how many are in it; without `go` it only counts.
function ns.FollowBox(boss, section, players, own, go)
    local used, n = {}, 0
    for _, p in ipairs(players) do
        local found
        for _, line in ipairs(section.lines or {}) do
            if not found and not (own and own(line)) then
                for i, name in ipairs(line.names) do
                    local id = line.id .. ":" .. i
                    if not found and not used[id] and p.name and key(name) == key(p.name) then
                        used[id], found = true, { sec = section.id, line = line.id, i = i }
                    end
                end
            end
        end
        if found then
            n = n + 1
            if go then p.set(found) end
        end
    end
    return n
end

-- How many rows each roster player is on.
function ns.JobCounts(boss)
    local counts = {}
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            local seen = {}
            for _, name in ipairs(line.names) do
                local k = key(name)
                if not seen[k] then
                    seen[k] = true
                    counts[k] = (counts[k] or 0) + 1
                end
            end
        end
    end
    return counts
end

function ns.OnRoster(boss, name)
    for i, n in ipairs(boss.roster) do if key(n) == key(name) then return i end end
end

-- Adds a character nobody has listed yet as a new player.
function ns.AddCharacter(name, nick, role)
    if ns.personByChar[key(name)] then return false end
    local person = { nick = nick, role = role or ns.GuessRole(name), chars = { name } }
    table.insert(GNAssignmentsDB.data.players, person)
    ns.personByChar[key(name)] = person
    ns.classByChar[key(name)] = select(2, ns.Base(name))
    return true
end

-- Copies boxes to a boss table (often the other raid group) with new ids, and
-- keeps diagrams and followers pointing at the copied rows. What they follow stays
-- the same when only they are copied on the same boss; on another one it ends.
function ns.CopySections(sections, boss, at)
    local newSection, newLine, copies = {}, {}, {}
    local same = ns.IndexOf(boss.sections, sections[1]) ~= nil
    for i, section in ipairs(sections) do
        local copy = CopyTable(section)
        copies[i] = copy
        copy.id = newId(boss)
        if #sections == 1 then copy.lay = nil end
        newSection[section.id] = copy.id
        for _, line in ipairs(copy.lines or {}) do
            local old = line.id
            line.id = newId(boss)
            newLine[old] = line.id
        end
        table.insert(boss.sections, at and at + i - 1 or #boss.sections + 1, copy)
    end
    local function follow(f)
        if f and newLine[f.line] then f.sec, f.line = newSection[f.sec], newLine[f.line] return f end
        return same and f or nil
    end
    for _, copy in ipairs(copies) do
        for _, line in ipairs(copy.lines or {}) do
            local keep = {}
            for _, f in ipairs(line.fol or {}) do keep[#keep + 1] = follow(f) end
            line.fol = #keep > 0 and keep or nil
        end
        for _, obj in ipairs(copy.pic and copy.pic.objs or {}) do
            obj.fol = follow(obj.fol)
            if obj.k == "row" and newLine[obj.line] then obj.sec, obj.line = newSection[obj.sec], newLine[obj.line] end
        end
    end
    return copies
end
