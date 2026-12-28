-- Assignments tab (view and builder), the roster panel and the Players tab.
local ADDON, ns = ...

local GRID, GAP, ROSTER = 24, 8, 186 -- boxes sit on a grid 24 units wide
local page, players
local arranging -- { section, lay, phase } while a box is dragged
local drawn = {} -- section -> where it is on screen now
local tops = {} -- { phase, y } of each phase on screen
local selected -- { enc, group, sec, line } ids of the row that clicks on the roster go to

-- A hidden box (section.hide) isn't on the page. While editing it is only its title,
-- until it's opened. That lasts for this session and is nobody else's business.
local opened = {}
local function openKey(boss, section) return GNAssignmentsDB.group .. ":" .. boss.enc .. ":" .. section.id end
local function closed(boss, section) return section.hide and not opened[openKey(boss, section)] end

local TYPES = {
    { "names", "Normal" },
    { "note", "Normal, and printed as text in the note" },
    { "kicks", "Kick order for NSRT's kick display" },
    { "soakgroups", "Ula'tek intermission soaks for NSRT (rows = group 1, 2, 3)" },
    { "immune", "Immunities (warns about classes without one)" },
}
local TYPE_MARK = { note = "in note", kicks = "kicks, in note", soakgroups = "soak groups, in note", immune = "immunities" }

---------------------------------------------------------------------------
-- Edits
---------------------------------------------------------------------------

-- Every segment on screen is kept from the first edit on, so one doesn't vanish
-- with its last box.
local function change(boss, fn)
    return ns.Change({ boss }, function()
        boss.segments = ns.Segments(boss)
        return fn()
    end)
end

local function isSelected(boss, section, line)
    return selected and selected.enc == boss.enc and selected.group == GNAssignmentsDB.group and selected.sec == section.id and selected.line == line.id
end
local function select(boss, section, line)
    selected = { enc = boss.enc, group = GNAssignmentsDB.group, sec = section.id, line = line.id }
end
local function selectedLine(boss)
    if selected and selected.enc == boss.enc and selected.group == GNAssignmentsDB.group then
        local line, section = ns.FindLine(boss, selected.sec, selected.line)
        -- Nobody should fill a row they can't see.
        if line and not closed(boss, section) then return line, section end
    end
end

-- Kick orders may list someone several times, other rows only once.
local function addName(section, line, name, at)
    if section.type ~= "kicks" then
        for _, n in ipairs(line.names) do if ns.Key(n) == ns.Key(name) then return end end
    end
    table.insert(line.names, at or #line.names + 1, name)
end

function ns.ToggleName(boss, section, line, name)
    change(boss, function()
        if section.type ~= "kicks" then
            for i, n in ipairs(line.names) do
                if ns.Key(n) == ns.Key(name) then table.remove(line.names, i) return end
            end
        end
        addName(section, line, name)
    end)
end

-- A box made from a spell. mode: "each" = one row per cast, 0 = one row for
-- every cast, n = one row for that cast.
function ns.NewFromCast(boss, ability, mode, names, segment)
    return change(boss, function()
        local section = ns.NewSection(boss, "names", ability.name .. (type(mode) == "number" and mode > 0 and " " .. mode or ""), segment)
        if mode == "each" then
            section.lines = {}
            for n in ipairs(ability.times) do
                local line = ns.NewLine(boss, tostring(n))
                line.links = { ns.MakeLink(ability, n) }
                table.insert(section.lines, line)
            end
        else
            section.lines[1].links = { ns.MakeLink(ability, mode) }
            section.lines[1].names = names or {}
        end
        table.insert(boss.sections, section)
        select(boss, section, section.lines[1])
        return section
    end)
end

---------------------------------------------------------------------------
-- Segments
---------------------------------------------------------------------------

local function segmentName(v) return ns.trim((v:gsub("[|%c]", ""))):sub(1, 40) end

-- Asks for a name and adds a segment, below `after` or at the end. done(name)
local function newSegment(boss, after, done)
    ns.Prompt("Segment name", "", function(v)
        local name = segmentName(v)
        if name == "" then return end
        if not ns.IndexOf(ns.Segments(boss), name) then
            change(boss, function()
                local at = after and ns.IndexOf(boss.segments, after)
                table.insert(boss.segments, at and at + 1 or #boss.segments + 1, name)
            end)
        end
        if done then done(name) end
    end, "For example P1, Intermission or Downstairs group.")
end

-- An entry that asks which segment the new box goes in. Without a choice to
-- make it does it right away. done(segment)
function ns.SegmentMenu(root, text, boss, done)
    local segments = ns.Segments(boss)
    if #segments < 2 then
        root:CreateButton(text, function() done(segments[1] or "") end)
        return
    end
    local sub = root:CreateButton(text)
    for _, name in ipairs(segments) do sub:CreateButton(ns.SegmentTitle(name), function() done(name) end) end
    sub:CreateDivider()
    sub:CreateButton("New segment", function() newSegment(boss, nil, done) end)
end

local function segmentMenu(boss, name)
    return function(root)
        local segments = ns.Segments(boss)
        local at, boxes = ns.IndexOf(segments, name), 0
        for _, s in ipairs(boss.sections) do if s.phase == name then boxes = boxes + 1 end end
        if not at then return end
        root:CreateTitle(ns.SegmentTitle(name))
        root:CreateButton("Rename", function()
            ns.Prompt("Segment name", name, function(v)
                v = segmentName(v)
                if v == "" or v == name then return end
                change(boss, function()
                    local i = ns.IndexOf(boss.segments, name)
                    -- Two with the same name become one.
                    if ns.IndexOf(boss.segments, v) then table.remove(boss.segments, i) else boss.segments[i] = v end
                    if boss.starts then boss.starts[v], boss.starts[name] = boss.starts[v] or boss.starts[name], nil end
                    for _, s in ipairs(boss.sections) do if s.phase == name then s.phase = v end end
                end)
            end, "For example P1, Intermission or Downstairs group.")
        end)
        local function move(by)
            change(boss, function()
                local i = ns.IndexOf(boss.segments, name)
                table.insert(boss.segments, i + by, table.remove(boss.segments, i))
            end)
        end
        if at > 1 then root:CreateButton("Move up", function() move(-1) end) end
        if at < #segments then root:CreateButton("Move down", function() move(1) end) end
        root:CreateButton("New segment below", function() newSegment(boss, name) end)
        -- Only where Northern Sky has no phases to go by.
        if name ~= "" and not ns.HasPhases(boss) then
            local now = boss.starts and boss.starts[name]
            root:CreateButton("Starts at" .. (now and "  |cff9aa4b8" .. ns.TimeText(now) .. "|r" or ""), function()
                ns.Prompt(name .. " starts at", now and ns.TimeText(now) or "", function(v)
                    local t = ns.ParseTime(v)
                    if v ~= "" and not t then return end
                    change(boss, function()
                        boss.starts = boss.starts or {}
                        boss.starts[name] = t and math.max(0, math.min(7200, t))
                        if not next(boss.starts) then boss.starts = nil end
                    end)
                end, "Fight time, for example 2:45. My jobs uses it to show only the current phase in a fight. Empty = no time.")
            end)
        end
        root:CreateDivider()
        local function remove(to)
            change(boss, function()
                for i = #boss.sections, 1, -1 do
                    local s = boss.sections[i]
                    if s.phase == name then if to then s.phase = to else table.remove(boss.sections, i) end end
                end
                table.remove(boss.segments, ns.IndexOf(boss.segments, name))
                if boss.starts then boss.starts[name] = nil end
            end)
        end
        if boxes == 0 then
            root:CreateButton("|cffff6060Remove segment|r", function() remove() end)
            return
        end
        local sub = root:CreateButton("|cffff6060Remove segment|r")
        for _, other in ipairs(segments) do
            if other ~= name then sub:CreateButton("Move its boxes to " .. ns.SegmentTitle(other), function() remove(other) end) end
        end
        if name ~= "" and not ns.IndexOf(segments, "") then sub:CreateButton("Keep its boxes without a segment", function() remove("") end) end
        sub:CreateButton(("|cffff6060Delete its %d %s too|r"):format(boxes, boxes == 1 and "box" or "boxes"), function() remove() end)
    end
end

---------------------------------------------------------------------------
-- Right-click menus
---------------------------------------------------------------------------

local function rowMenu(boss, section, line)
    return function(root)
        local tl = ns.GetTimeline(boss)
        root:CreateTitle(section.title .. (line.label and ": " .. line.label or ""))
        if line.links then root:CreateButton("Options", function() ns.ShowRowOptions(boss, section, line) end) end
        root:CreateButton(line.note and "Change note" or "Add note", function()
            ns.Prompt("Note for this row", line.note, function(v) change(boss, function() line.note = v ~= "" and v or nil end) end, "Shown under the names and in those players' jobs.")
        end)
        ns.CastMenu(root:CreateButton("Link to a spell"), tl,
            function(a, n) return ns.HasLink(line, a, n) ~= nil end,
            function(a, n) change(boss, function() ns.ToggleLink(line, a, n) end) end)
        if line.links then
            local unlink = root:CreateButton("Remove link")
            for i, link in ipairs(line.links) do
                unlink:CreateButton(ns.IconText(link.spell) .. " " .. ns.LinkText(link, tl), function()
                    change(boss, function()
                        table.remove(line.links, i)
                        if #line.links == 0 then line.links = nil end
                    end)
                end)
            end
            root:CreateCheckbox("Remind these players in the note", function() return not line.mute end, function()
                change(boss, function() line.mute = not line.mute or nil end)
            end)
        end
        root:CreateCheckbox("Show in Your jobs", function() return line.job == true end, function()
            change(boss, function() line.job = not line.job or nil end)
        end)
        root:CreateDivider()
        root:CreateButton(line.label and "Rename row" or "Name this row", function()
            ns.Prompt("Row name", line.label, function(v) change(boss, function() line.label = v ~= "" and v or nil end) end)
        end)
        local i = ns.IndexOf(section.lines, line)
        if i and i > 1 then root:CreateButton("Move up", function() change(boss, function() table.insert(section.lines, i - 1, table.remove(section.lines, i)) end) end) end
        if i and i < #section.lines then root:CreateButton("Move down", function() change(boss, function() table.insert(section.lines, i + 1, table.remove(section.lines, i)) end) end) end
        root:CreateButton("Duplicate row", function()
            change(boss, function()
                local copy = CopyTable(line)
                copy.id = ns.NewId(boss)
                table.insert(section.lines, (i or #section.lines) + 1, copy)
            end)
        end)
        local waiting = 0
        for _, f in ipairs(line.fol or {}) do if not f.name then waiting = waiting + 1 end end
        if waiting > 0 then
            root:CreateButton(("Stop following %d empty %s"):format(waiting, waiting == 1 and "place" or "places"), function()
                change(boss, function() for k = #line.fol, 1, -1 do if not line.fol[k].name then table.remove(line.fol, k) end end end)
            end)
        end
        if #line.names > 0 then root:CreateButton("Clear players", function() change(boss, function() line.names = {} end) end) end
        root:CreateButton("|cffff6060Delete row|r", function() change(boss, function() table.remove(section.lines, i) end) end)
    end
end

ns.RowMenu = rowMenu

local function chipMenu(boss, section, line, index)
    local name = line.names[index]
    return function(root)
        root:CreateTitle(ns.ColorName(name))
        local now = ns.FollowOf(line, index)
        ns.FollowMenu(root:CreateButton(now and "Follows " .. ns.PlaceText(boss, now) or "Follow"), boss, name, now, line, function(to)
            change(boss, function() ns.SetFollow(line, index, to) end)
        end)
        root:CreateButton("Remove from this row", function() change(boss, function() table.remove(line.names, index) end) end)
        root:CreateDivider()
        rowMenu(boss, section, line)(root)
    end
end

local function moveSection(boss, section, step)
    -- Moves past the next box of the same segment, since those are drawn together.
    local from = ns.IndexOf(boss.sections, section)
    local to = from + step
    while boss.sections[to] and boss.sections[to].phase ~= section.phase do to = to + step end
    if not boss.sections[to] then return end
    change(boss, function() table.insert(boss.sections, to, table.remove(boss.sections, from)) end)
end

local function boxMenu(boss, section)
    return function(root)
        root:CreateTitle(section.title)
        root:CreateButton("Rename", function()
            ns.Prompt("Box title", section.title, function(v) if v ~= "" then change(boss, function() section.title = v end) end end)
        end)
        root:CreateCheckbox(section.lines and "Hide this box (it stays in the note)" or "Hide this box", function() return section.hide == true end, function()
            opened[openKey(boss, section)] = nil
            change(boss, function() section.hide = not section.hide or nil end)
            if section.hide and not ns.Arranging() then ns.Print(("\"%s\" is hidden. Press Edit to see its title and bring it back."):format(section.title)) end
        end)
        local segment = root:CreateButton("Segment")
        local function put(v) change(boss, function() section.phase = v end) end
        for _, name in ipairs(ns.Segments(boss)) do
            if name ~= "" then segment:CreateRadio(name, function(v) return section.phase == v end, put, name) end
        end
        segment:CreateRadio("None", function() return section.phase == "" end, put, "")
        segment:CreateButton("New segment", function() newSegment(boss, section.phase, put) end)
        if section.lines then
            root:CreateButton("Add row", function() change(boss, function() table.insert(section.lines, ns.NewLine(boss)) end) end)
            local function all()
                for _, line in ipairs(section.lines) do if not line.job then return false end end
                return #section.lines > 0
            end
            root:CreateCheckbox("Show all rows in Your jobs", all, function()
                local on = not all() or nil
                change(boss, function() for _, line in ipairs(section.lines) do line.job = on end end)
            end)
            ns.FollowAllMenu(root:CreateButton("Everyone here follows"), boss, (function()
                local out = {}
                for _, line in ipairs(section.lines) do
                    for i, name in ipairs(line.names) do out[#out + 1] = { name = name, set = function(to) ns.SetFollow(line, i, to) end } end
                end
                return out
            end)(), function(line)
                for _, mine in ipairs(section.lines) do if ns.LeadsTo(boss, line, mine) then return true end end
            end, function(fn) change(boss, fn) end)
            local kind = root:CreateButton("Type")
            for _, t in ipairs(TYPES) do
                kind:CreateRadio(t[2], function(v) return section.type == v end, function(v) change(boss, function() section.type = v end) end, t[1])
            end
            local tl = ns.GetTimeline(boss)
            ns.CastMenu(root:CreateButton("Link all rows to a spell"), tl, nil, function(a, n)
                change(boss, function()
                    for _, line in ipairs(section.lines) do
                        if not ns.HasLink(line, a, n) then ns.ToggleLink(line, a, n) end
                    end
                end)
            end, function(sub, a)
                sub:CreateButton("In order: row 1 = cast 1, row 2 = cast 2", function()
                    change(boss, function()
                        for i, line in ipairs(section.lines) do
                            if a.times[i] and not ns.HasLink(line, a, i) then ns.ToggleLink(line, a, i) end
                        end
                    end)
                end)
            end)
        elseif section.type == "link" then
            root:CreateButton("Change link", function() ns.Prompt("Web link", section.value, function(v) change(boss, function() section.value = v end) end) end)
        else
            root:CreateButton("Open diagram", function() ns.OpenDiagram(boss, section) end)
            ns.PopMenu(root, boss, section)
        end
        root:CreateDivider()
        if section.lay then
            root:CreateButton("Reset the layout of this segment", function()
                change(boss, function() for _, s in ipairs(boss.sections) do if s.phase == section.phase then s.lay = nil end end end)
            end)
        else
            root:CreateButton("Move earlier", function() moveSection(boss, section, -1) end)
            root:CreateButton("Move later", function() moveSection(boss, section, 1) end)
        end
        root:CreateButton("Duplicate", function() change(boss, function() ns.CopySections({ section }, boss, ns.IndexOf(boss.sections, section) + 1) end) end)
        for g, group in ipairs(GNAssignmentsDB.data.groups) do
            local target = g ~= GNAssignmentsDB.group and ns.GetBoss(g, boss.enc)
            if target then
                root:CreateButton("Copy to " .. group.name, function()
                    change(target, function() ns.CopySections({ section }, target) end)
                    ns.Print(("Copied \"%s\" to %s."):format(section.title, group.name))
                end)
            end
        end
        root:CreateButton("|cffff6060Delete box|r", function() change(boss, function() table.remove(boss.sections, ns.IndexOf(boss.sections, section)) end) end)
    end
end

local function newBoxMenu(boss, phase)
    return function(root)
        local segments = ns.Segments(boss)
        local into = phase or segments[#segments] or ""
        local folded = GNAssignmentsDB.folded
        local function open() if folded then folded[boss.enc .. ":" .. into] = nil end end
        local function add(kind, title)
            local section
            open()
            change(boss, function()
                section = ns.NewSection(boss, kind, title, into)
                table.insert(boss.sections, section)
                if section.lines then select(boss, section, section.lines[1]) end
            end)
            return section
        end
        local function ask(kind, label, default)
            root:CreateButton(label, function()
                ns.Prompt("Title", default, function(v) if v ~= "" then add(kind, v) end end)
            end)
        end
        ns.CastMenu(root:CreateButton("From a boss spell"), ns.GetTimeline(boss), nil, function(a, n) open() ns.NewFromCast(boss, a, n, nil, into) end, function(sub, a)
            if #a.times > 1 then sub:CreateButton("One row for each cast", function() open() ns.NewFromCast(boss, a, "each", nil, into) end) end
        end)
        ask("names", "Empty box", "")
        ask("kicks", "Kick order", "Kick order")
        root:CreateButton("Diagram", function()
            ns.Prompt("Diagram title", "Positions", function(v) if v ~= "" then
                local section = add("diagram", v)
                local room = ns.FirstRoom(boss)
                if room then change(boss, function() section.pic.bg, section.pic.h = room, math.floor(1000 * ns.images[room].h / ns.images[room].w + 0.5) end) end
                GNAssignmentsDB.edit = true -- it's empty, so the next step is drawing
                ns.OpenDiagram(boss, section)
                ns.Refresh()
            end end)
        end)
        root:CreateButton("Web link", function()
            ns.Prompt("Web link", "https://", function(v)
                if v == "" then return end
                local section = add("link", "Link")
                change(boss, function() section.value = v end)
            end)
        end)
    end
end

---------------------------------------------------------------------------
-- Roster panel, used by both tabs
---------------------------------------------------------------------------

-- "Raid group" entry: which of the raid's groups a player stands in on this boss.
local function raidGroupMenu(root, boss, person)
    local max, groups, where = ns.MaxGroups(), ns.RaidGroups(boss.roster, boss)
    local who, now = person.chars[1]
    if not who then return end
    local function given() return (ns.GroupSpots(boss)(who)) end
    for _, char in ipairs(person.chars) do now = now or where[ns.Key(char)] end
    local sub = root:CreateButton("Raid group on " .. boss.name .. (now and now <= max and "  |cff9aa4b8" .. now .. "|r" or ""))
    for i = 1, max do
        sub:CreateRadio(("Group %d%s"):format(i, #groups[i] > 0 and ("  |cff9aa4b8%d of 5 on this boss|r"):format(#groups[i]) or ""), function(v) return given() == v end,
            function(v) change(boss, function() ns.SetGroupSpot(boss, who, v) end) end, i)
    end
    sub:CreateRadio("Automatic", function() return (given() or 99) > max end, function() change(boss, function() ns.SetGroupSpot(boss, who) end) end)
end

-- "Take over from" and "Trade assignments with": only the jobs move.
local function jobsMenu(root, boss, name)
    local holders, byKey = ns.JobHolders(boss)
    local mine = byKey[ns.Key(name)]
    local function label(name, n) return ("%s  |cff9aa4b8%d %s|r"):format(ns.ColorName(name), n, n == 1 and "place" or "places") end
    local function take(from, bosses)
        ns.Change(bosses, function() for _, b in ipairs(bosses) do ns.SwapOnBoss(b, from, name, "take") end end)
        ns.Print(("%s took over %s's assignments on %s."):format((ns.Base(name)), (ns.Base(from)), #bosses == 1 and bosses[1].name or #bosses .. " bosses"))
    end
    -- Whoever left the boss comes first, that is what it's mostly for.
    local parts = { {}, {} }
    for _, h in ipairs(holders) do if h ~= mine then table.insert(parts[h.on and 2 or 1], h) end end
    -- Only for someone with nothing yet: the one who came in.
    if not mine and #parts[1] + #parts[2] > 0 then
        local sub = root:CreateButton("Take over from")
        for i, part in ipairs(parts) do
            if #part > 0 then sub:CreateTitle(i == 1 and "No longer on this boss" or "On this boss") end
            for _, h in ipairs(part) do
                local bosses = ns.TakeOverBosses(GNAssignmentsDB.group, boss, h.name, name)
                if #bosses > 1 then
                    local where = sub:CreateButton(label(h.name, h.n))
                    where:CreateButton("On " .. boss.name, function() take(h.name, { boss }) end)
                    where:CreateButton(("On all %d bosses with both"):format(#bosses), function() take(h.name, bosses) end)
                else
                    sub:CreateButton(label(h.name, h.n), function() take(h.name, { boss }) end)
                end
            end
        end
    end
    local others = {}
    for _, other in ipairs((ns.Sorted(boss.roster))) do
        local h = byKey[ns.Key(other)]
        if ns.Key(other) ~= ns.Key(name) and (h or mine) then others[#others + 1] = { name = other, n = h and h.n or 0 } end
    end
    if #others > 0 then
        local sub = root:CreateButton("Trade assignments with")
        for _, o in ipairs(others) do
            sub:CreateButton(label(o.name, o.n), function()
                change(boss, function() ns.SwapOnBoss(boss, o.name, name, "trade") end)
                ns.Print(("%s and %s traded assignments on %s."):format((ns.Base(name)), (ns.Base(o.name)), boss.name))
            end)
        end
    end
end

local function rosterMenu(boss, name)
    return function(root)
        root:CreateTitle(ns.ColorName(name))
        jobsMenu(root, boss, name)
        root:CreateButton("Swap this player out", function() ns.ShowSwap(name) end)
        local person = ns.Person(name)
        if person and #person.chars > 1 then
            local alt = root:CreateButton("Play another character here")
            for _, char in ipairs(person.chars) do
                if ns.Key(char) ~= ns.Key(name) then
                    alt:CreateButton(ns.ColorName(char), function() change(boss, function() ns.SwapOnBoss(boss, name, char) end) end)
                end
            end
        end
    end
end

local function raidMembers()
    local out, roles = {}, {}
    for i = 1, GetNumGroupMembers() do
        local name, _, _, _, _, class, _, _, _, _, _, role = GetRaidRosterInfo(i)
        if name and not (issecretvalue and issecretvalue(name)) then
            out[#out + 1] = ns.MakeName(name, class)
            roles[out[#out]] = role
        end
    end
    return out, roles
end

---------------------------------------------------------------------------
-- Moving the raid into its groups, one player per roster update
---------------------------------------------------------------------------

-- The game lists a group in the order of its own raid list, and so do raid frames
-- that sort by group. Trading two players of different groups trades their places
-- in that list too. The raid leader always comes first.
local sorting -- { moves, tries, waiting = { name, sub, at }, home, odd, loose }

-- { { i, name, sub, at } ... } and how many are in each group
local function readGroups()
    local list, count = {}, {}
    for i = 1, 8 do count[i] = 0 end
    for i = 1, GetNumGroupMembers() do
        local name, rank, sub = GetRaidRosterInfo(i)
        if not name or issecretvalue and issecretvalue(name) then return end
        count[sub] = count[sub] + 1
        list[i] = { i = i, name = name, sub = sub, at = count[sub], leader = rank == 2 }
    end
    return list, count
end

-- Gives everyone in the raid their place: want (group) and place. People go where
-- the boss's roster shows them by group. Without a roster the raid itself is
-- filled the same way. Others stay where they are if there is room.
local function givePlaces(list, home)
    local boss = ns.GetBoss(sorting.group, sorting.enc)
    local names = boss and boss.roster or {}
    if #names == 0 then names = raidMembers() end
    local byName, byPerson, rows = {}, {}, {}
    for _, m in ipairs(list) do
        local base = (m.name:gsub("%-.*", ""))
        byName[ns.Key(base)] = byName[ns.Key(base)] or m
        local person = ns.Person(base)
        if person then byPerson[person] = byPerson[person] or m end
    end
    for g = 1, 8 do rows[g] = {} end
    for g, group in ipairs((ns.RaidGroups(names, boss))) do
        for _, name in ipairs(g <= ns.MaxGroups() and group or {}) do
            local m = byName[ns.Key(name)]
            if not m and ns.Person(name) then m = byPerson[ns.Person(name)] end
            if m and not m.want then
                m.want = g
                table.insert(rows[g], m)
            end
        end
    end
    -- home remembers where the others go, so that doesn't change with every move.
    local others = {}
    for _, m in ipairs(list) do
        if not m.want then
            home[m.name] = home[m.name] or { sub = m.sub, order = m.sub * 10 + m.at }
            others[#others + 1] = m
        end
    end
    table.sort(others, function(a, b)
        local x, y = home[a.name].order, home[b.name].order
        if x ~= y then return x < y end
        return a.name < b.name
    end)
    local function stay(m, g)
        m.want, home[m.name].sub = g, g
        table.insert(rows[g], m)
    end
    for _, m in ipairs(others) do
        local g = home[m.name].sub
        if #rows[g] < 5 then stay(m, g) end
    end
    for _, m in ipairs(others) do
        for g = 8, 1, -1 do if not m.want and #rows[g] < 5 then stay(m, g) end end
    end
    local moved -- the leader, if the roster has them further down
    for _, row in ipairs(rows) do
        for i, m in ipairs(row) do
            if m.leader and i > 1 then
                table.insert(row, 1, table.remove(row, i))
                moved = m
                break
            end
        end
        for i, m in ipairs(row) do m.place = i end
    end
    return rows, moved
end

-- The next move: a player, and another one to trade with or a group with room.
local function nextMove(list, count, rows, loose)
    -- First every group gets as many people as it should have.
    for g = 1, 8 do
        if count[g] < #rows[g] then
            local best
            for _, m in ipairs(list) do
                if count[m.sub] > #rows[m.sub] and m.want ~= m.sub and (not best or m.want == g and best.want ~= g) then best = m end
            end
            if best then return best, nil, g end
        end
    end
    local slot = {}
    for g = 1, 8 do slot[g] = {} end
    for _, m in ipairs(list) do slot[m.sub][m.at] = m end
    -- Then trades between groups, each putting one player in their place. Best when
    -- the other one gets there too. Worst when they end up in their own group in the
    -- wrong place: that could also undo the last trade.
    for pass = 1, 2 do
        local best, partner, most
        for _, m in ipairs(list) do
            if m.want ~= m.sub and (m.leader or pass == 2) then
                local other = slot[m.want][m.place]
                if m.leader or loose or not other or other.leader then
                    other = nil
                    for _, o in ipairs(list) do
                        if o.sub == m.want and o.want ~= o.sub and not o.leader and (not other or o.want == m.sub) then other = o end
                    end
                end
                if other then
                    local good = other.want ~= m.sub and 1 or (loose or other.place == m.at) and 2 or 0
                    if not most or good > most then best, partner, most = m, other, good end
                end
            end
        end
        if best then return best, partner end
    end
    if loose then return end
    -- Only places inside a group are left. Those go through someone from another group.
    for _, m in ipairs(list) do
        if m.at ~= m.place and not m.leader then
            local other
            for _, o in ipairs(list) do
                if o.sub ~= m.sub and not o.leader and (not other or o.at ~= o.place and other.at == other.place) then other = o end
            end
            if other then return m, other end
        end
    end
end

local waitForCalm
local coming -- { group, enc, name, till, calm }: groups to set after a kill
local function stopSorting(text, combat)
    sorting:UnregisterAllEvents()
    sorting.timer:Cancel()
    sorting.on = nil
    -- After a kill it goes on as soon as the fighting stops.
    if combat and sorting.auto then return waitForCalm(sorting.auto) end
    ns.Print(text)
end

local function sortStep()
    local s = sorting
    if not s.on then return end
    if not IsInRaid() then return stopSorting("You are not in a raid anymore.") end
    if InCombatLockdown() then return stopSorting("Stopped sorting the raid: you are in combat.", true) end
    local list, count = readGroups()
    if not list then return stopSorting("The game doesn't say who is in which group right now. Try again later.") end
    -- The last move hasn't arrived yet.
    if s.waiting then
        for _, m in ipairs(list) do
            if m.name == s.waiting.name then
                if m.sub ~= s.waiting.sub then return end
                if s.waiting.at and m.at ~= s.waiting.at then s.odd = s.odd + 1 end
            end
        end
        s.waiting, s.tries, s.moves = nil, 0, s.moves + 1
    end
    -- If the game doesn't keep places as expected, the groups alone have to do.
    if s.odd >= 3 or s.moves >= 120 then s.loose = true end
    local rows, leader = givePlaces(list, s.home)
    local m, other, sub = nextMove(list, count, rows, s.loose)
    if m and s.moves < 160 then
        if UnitAffectingCombat("raid" .. m.i) or other and UnitAffectingCombat("raid" .. other.i) then return stopSorting("Stopped sorting the raid: someone is in combat.", true) end
        s.waiting = { name = m.name, sub = other and other.sub or sub, at = other and not m.leader and other.at or nil }
        s.timer:Cancel()
        s.timer = C_Timer.NewTimer(3, function()
            s.tries, s.waiting = s.tries + 1, nil
            if s.tries >= 3 then return stopSorting("The game didn't move " .. m.name .. ". You need raid leader or assistant.") end
            sortStep()
        end)
        if other then SwapRaidSubgroup(m.i, other.i) else SetRaidSubgroup(m.i, sub) end
        return
    end
    stopSorting((s.moves == 0 and "Everyone already stands in their place." or ("Raid groups are set, %d %s."):format(s.moves, s.moves == 1 and "move" or "moves"))
        .. (s.loose and " The game didn't keep the order inside the groups." or leader and (" %s is raid leader, and the game always lists the leader first in the group."):format((leader.name:gsub("%-.*", ""))) or ""))
end

-- For the open boss. auto = what BossKilled waits with, for the boss in it.
function ns.SortRaid(auto)
    if sorting and sorting.on then return end
    if not IsInRaid() then return ns.Print("You are not in a raid.") end
    if not ns.CanLead() then return ns.Print("Only the raid leader or an assistant can move players.") end
    coming = nil
    if not sorting then
        sorting = CreateFrame("Frame")
        sorting:SetScript("OnEvent", sortStep)
    end
    sorting.on, sorting.moves, sorting.tries, sorting.waiting = true, 0, 0, nil
    sorting.home, sorting.odd, sorting.loose, sorting.auto = {}, 0, nil, auto
    sorting.group, sorting.enc = GNAssignmentsDB.group, GNAssignmentsDB.enc
    if auto then sorting.group, sorting.enc = auto.group, auto.enc end
    sorting.timer = C_Timer.NewTimer(60, function() end)
    sorting:RegisterEvent("GROUP_ROSTER_UPDATE")
    sortStep()
end

---------------------------------------------------------------------------
-- After a kill: the groups of the next boss, once nobody is in combat
---------------------------------------------------------------------------

local function fighting()
    if InCombatLockdown() or IsEncounterInProgress and IsEncounterInProgress() then return true end
    for i = 1, GetNumGroupMembers() do if UnitAffectingCombat("raid" .. i) then return true end end
    return false
end

-- Several people may have this on. The leader goes first, then the assistants one by
-- one, and whoever starts tells the others to leave it to them.
local function myTurn()
    if UnitIsGroupLeader("player") then return 0 end
    local before = 1
    for i = 1, GetNumGroupMembers() do
        if UnitIsUnit("raid" .. i, "player") then break end
        if UnitIsGroupAssistant("raid" .. i) then before = before + 1 end
    end
    return before * 6
end

local function checkCalm(wait)
    if coming ~= wait then return end
    if not IsInRaid() or not ns.CanLead() or not GNAssignmentsDB.autoGroups then
        coming = nil
        return
    end
    if GetTime() > wait.till then
        coming = nil
        return ns.Print(("Someone stayed in combat, so the raid groups for %s weren't set. Open that boss and press Sort raid."):format(wait.name))
    end
    if fighting() or sorting and sorting.on then wait.calm = nil else wait.calm = wait.calm or GetTime() end
    if wait.calm and GetTime() - wait.calm >= myTurn() then
        coming = nil
        ns.SendSorting()
        return ns.SortRaid(wait)
    end
    C_Timer.After(2, function() checkCalm(wait) end)
end

function waitForCalm(wait)
    coming, wait.calm = wait, nil
    C_Timer.After(2, function() checkCalm(wait) end)
end

function ns.OthersSort() coming = nil end

-- Sends a boss's note as soon as WoW lets addons talk again after the pull.
local function sendLater(g, enc)
    local till = GetTime() + 300
    local function try()
        local boss = ns.GetBoss(g, enc)
        if not boss or not ns.CanLead() then return end
        if ns.CommsBlocked() or InCombatLockdown() then
            if GetTime() < till then C_Timer.After(2, try) end
            return
        end
        local result = ns.SendNote(g, boss)
        if result == "sent" then ns.Print(("Note for the next boss, %s, sent to the raid."):format(boss.name))
        else ns.Print(("The note for %s couldn't be sent. Northern Sky Raid Tools isn't loaded."):format(boss.name)) end
    end
    C_Timer.After(3, try)
end

function ns.BossKilled(enc)
    local db = GNAssignmentsDB
    if not (db.autoGroups or db.autoNote) or not db.data or not IsInRaid() or not ns.CanLead() then return end
    local g = db.group
    if not ns.GetBoss(g, enc) then
        g = nil
        for i in ipairs(db.data.groups) do if not g and ns.GetBoss(i, enc) then g = i end end
        if not g then return end
    end
    local boss, group = ns.GetBoss(g, enc)
    local bosses = ns.SeasonBosses(group, ns.SeasonOf(boss))
    local after = bosses[ns.IndexOf(bosses, boss) + 1]
    if not after then return end
    if db.autoNote then sendLater(g, after.enc) end
    if not db.autoGroups then return end
    if #after.roster == 0 then return ns.Print(("Next is %s. It has no roster yet, so the raid groups stay as they are."):format(after.name)) end
    ns.Print(("Next is %s (%s). Its raid groups are set once everyone is out of combat."):format(after.name, group.name))
    waitForCalm({ group = g, enc = after.enc, name = after.name, till = GetTime() + 300 })
end

local AUTO = "After a kill, sorts the raid into the groups of the next boss as soon as everyone is out of combat. The next boss is the one to the right on the Roster tab. Needs raid leader or assistant. Only for you, so one person in the raid has to turn it on."
local AUTONOTE = "After a kill, sends the note of the next boss to the raid as soon as WoW allows it again. The next boss is the one to the right on the Roster tab. Needs raid leader or assistant. Only for you."
local function toggleAutoNote()
    GNAssignmentsDB.autoNote = not GNAssignmentsDB.autoNote or nil
    ns.Refresh()
end
local function toggleAuto()
    GNAssignmentsDB.autoGroups = not GNAssignmentsDB.autoGroups or nil
    if not GNAssignmentsDB.autoGroups then coming = nil end
    ns.Refresh()
end

-- Remembers where everyone stands now, for the open boss.
local function takeGroups()
    if not IsInRaid() then return ns.Print("You are not in a raid.") end
    local list = readGroups()
    if not list then return ns.Print("The game doesn't say who is in which group right now. Try again later.") end
    local boss = ns.GetBoss()
    if not boss then return end
    change(boss, function()
        for _, m in ipairs(list) do ns.SetGroupSpot(boss, (m.name:gsub("%-.*", "")), m.sub, m.at) end
    end)
    ns.Print(("Remembered the raid group of %d players for %s."):format(#list, boss.name))
end

local function sortMenu(root)
    root:CreateTitle("Raid groups")
    root:CreateButton("Sort the raid now", function() ns.SortRaid() end)
    root:CreateCheckbox("Sort for the next boss after a kill", function() return GNAssignmentsDB.autoGroups == true end, toggleAuto)
    if not ns.Editing() then return end
    local boss, group = ns.GetBoss()
    if not boss then return end
    root:CreateDivider()
    root:CreateTitle("Only on " .. boss.name)
    root:CreateButton("Take over the groups as they are now", takeGroups)
    root:CreateButton("Back to automatic groups", function() change(boss, function() boss.subs = {} end) end)
    local others = {}
    for _, b in ipairs(ns.SeasonBosses(group, ns.SeasonOf(boss))) do if b ~= boss then others[#others + 1] = b end end
    if #others == 0 then return end
    local function go(targets)
        ns.Change(targets, function() for _, b in ipairs(targets) do b.subs = ns.OwnSpots(boss) end end)
        ns.Print(("Raid groups copied to %d boss(es)."):format(#targets))
    end
    local from = root:CreateButton("Copy groups from")
    for _, b in ipairs(others) do
        from:CreateButton(b.name, function()
            change(boss, function() boss.subs = ns.OwnSpots(b) end)
            ns.Print(("%s now has the raid groups of %s."):format(boss.name, b.name))
        end)
    end
    local copy = root:CreateButton("Copy these groups to")
    copy:CreateButton("Every boss", function() go(others) end)
    for _, b in ipairs(others) do copy:CreateButton(b.name, function() go({ b }) end) end
end

local function rosterPanel(parent)
    local f = ns.Panel(parent, 0.09, 0.1, 0.14, 1)
    f:SetSize(ROSTER, 626 + 34)
    f:SetPoint("TOPRIGHT", 0, 34) -- level with the tabs
    f.title = ns.Label(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 8, -7)
    f.scroll, f.content = ns.Scroll(f)
    f.scroll:SetPoint("TOPLEFT", 4, -26)
    f.scroll:SetPoint("BOTTOMRIGHT", -26, 92)
    f.content:SetWidth(ROSTER - 32)
    f.rows, f.heads = {}, {}
    f.order = ns.Button(f, "By role", 74, function()
        GNAssignmentsDB.byRaidGroup = not GNAssignmentsDB.byRaidGroup or nil
        ns.Refresh()
    end, "Lists the players by role or by raid group.")
    f.order:SetHeight(18)
    f.order:SetPoint("TOPRIGHT", -5, -4)
    f.order.text:SetFontObject("GameFontHighlightSmall")
    local sort = ns.Button(f, "Sort raid", ROSTER - 10, function(self, mouse)
        if mouse == "RightButton" then ns.Menu(self, sortMenu) else ns.SortRaid() end
    end, "Moves everyone in the raid to the group this boss's roster shows them in, in that order. Needs raid leader or assistant. Each boss has its own groups. Right-click to take over the groups as they are now, or to copy groups from or to another boss.")
    sort:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    sort:SetPoint("BOTTOMLEFT", 5, 5)
    f.sort = sort
    local add = ns.Button(f, "+ Player", (ROSTER - 14) / 2, function(self)
        local boss = ns.GetBoss()
        ns.Menu(self, function(root)
            ns.PlayersMenu(root, function(name)
                if not ns.OnRoster(boss, name) then change(boss, function() table.insert(boss.roster, name) end) end
            end)
        end)
    end, "Put a player from your player list on this boss.")
    add:SetPoint("BOTTOMLEFT", 5, 61)
    local raid = ns.Button(f, "Use raid", (ROSTER - 14) / 2, function()
        local boss = ns.GetBoss()
        if not IsInRaid() then ns.Print("You are not in a raid.") return end
        local names, roles = raidMembers()
        ns.Change({ boss }, function()
            for _, name in ipairs(names) do ns.AddCharacter(name, nil, ns.GuessRole(name, roles[name])) end
            boss.roster = names
        end, true)
    end, "Makes your current raid this boss's roster. New characters are added to the player list.")
    raid:SetPoint("BOTTOMRIGHT", -5, 61)
    local copy = ns.Button(f, "Copy roster to...", ROSTER - 10, function(self)
        local boss, group = ns.GetBoss()
        ns.Menu(self, function(root)
            local others = {}
            for _, b in ipairs(ns.SeasonBosses(group, ns.SeasonOf(boss))) do if b ~= boss then others[#others + 1] = b end end
            local function go(targets)
                ns.Change(targets, function() for _, b in ipairs(targets) do b.roster = CopyTable(boss.roster) end end)
                ns.Print(("Roster copied to %d boss(es)."):format(#targets))
            end
            root:CreateButton("Every boss", function() go(others) end)
            for _, b in ipairs(others) do root:CreateButton(b.name, function() go({ b }) end) end
        end)
    end, "Uses this boss's roster on other bosses too.")
    copy:SetPoint("BOTTOMLEFT", 5, 33)
    f.buttons = { add, raid, copy }
    -- By group: drop a player on another one to trade places, or on a group with room.
    table.insert(ns.dropTargets, function(payload)
        if not payload.name or payload.from or ns.IsToken(payload.name) or not GNAssignmentsDB.byRaidGroup then return end
        if not f:IsVisible() or not ns.Arranging() or not f.scroll:IsMouseOver() then return end
        local _, y = ns.CursorIn(f.content)
        for _, place in ipairs(f.places) do
            if y >= place.y and y < place.y + place.height then
                ns.MoveToGroup(ns.GetBoss(), payload.name, place.group, place.name)
                break
            end
        end
        return true
    end)
    return f
end

local function drawRoster(f, boss, withTokens)
    for _, row in ipairs(f.rows) do row:Hide() end
    for _, head in ipairs(f.heads) do head:Hide() end
    f.sort:SetShown(ns.Editing())
    local byGroup = GNAssignmentsDB.byRaidGroup
    f.order:SetText(byGroup and "By group" or "By role")
    for _, b in ipairs(f.buttons) do b:SetShown(ns.Arranging()) end
    local counts = ns.JobCounts(boss)
    local line = ns.Arranging() and selectedLine(boss)
    local inLine = {}
    for _, name in ipairs(line and withTokens and line.names or {}) do inLine[ns.Key(name)] = true end
    f.title:SetText(("Roster (%d)"):format(#boss.roster))
    local list, roles = ns.Sorted(boss.roster)
    -- What is listed: { name }, { head } or { free places in a group }.
    local items, max = {}, ns.MaxGroups()
    if byGroup then
        for g, names in ipairs((ns.RaidGroups(boss.roster, boss))) do
            if g <= max or #names > 0 then items[#items + 1] = { head = g <= max and "Group " .. g or ("|cffff6060More than %d players|r"):format(max * 5), group = g } end
            for _, name in ipairs(names) do items[#items + 1] = { name = name, group = g } end
            if g <= max and #names < 5 and ns.Arranging() then items[#items + 1] = { free = 5 - #names, group = g } end
        end
    else
        for i, name in ipairs(list) do items[i] = { name = name, gap = i > 1 and roles[i] ~= roles[i - 1] } end
    end
    if withTokens then for i, token in ipairs(ns.tokens) do items[#items + 1] = { name = token, gap = i == 1 } end end
    local y, rows, heads = 0, 0, 0
    f.places = {}
    for i, item in ipairs(items) do
        local name = item.name
        -- A small gap between tanks, melee, ranged, healers and the groups below.
        if item.gap or item.head and i > 1 then y = y + 7 end
        if item.group then f.places[#f.places + 1] = { y = y, height = item.head and 17 or 21, group = item.group, name = name } end
        if not name then
            heads = heads + 1
            local head = ns.Pooled(f.heads, heads, function() return ns.Label(f.content, "GameFontNormalSmall") end)
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", item.head and 4 or 6, -y - (item.head and 2 or 4))
            head:SetText(item.head or ("|cff6f7a8e%d free|r"):format(item.free))
            y = y + (item.head and 17 or 21)
        else
            rows = rows + 1
            local row = ns.Pooled(f.rows, rows, function()
                local b = ns.Button(f.content, "", ROSTER - 34, function(self, mouse)
                    local boss = ns.GetBoss()
                    if mouse == "RightButton" then
                        if ns.Editing() and not ns.IsToken(self.name) then ns.Menu(self, rosterMenu(boss, self.name)) end
                        return
                    end
                    if not ns.Arranging() then return end
                    local target, section = selectedLine(boss)
                    if not page:IsShown() then return end
                    if target then ns.ToggleName(boss, section, target, self.name)
                    else ns.Print("Click a row first, then click players to put them in it. Or drag a player onto a row.") end
                end)
                b:SetHeight(20)
                b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                b.text:SetJustifyH("LEFT")
                b.count = ns.Label(b, "GameFontDisableSmall", "RIGHT")
                b.count:SetPoint("RIGHT", -5, 0)
                ns.Draggable(b, function(self) if ns.Arranging() then return { name = self.name }, ns.ColorName(self.name) end end)
                return b
            end)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            y = y + 21
            row.name = name
            row:SetText(ns.ColorName(name))
            row:SetOn(inLine[ns.Key(name)])
            local jobs = counts[ns.Key(name)]
            row.count:SetText(ns.IsToken(name) and "" or jobs and tostring(jobs) or "|cffff9040no job|r")
        end
    end
    f.content:SetHeight(y + 4)
end

---------------------------------------------------------------------------
-- Assignments tab
---------------------------------------------------------------------------

function ns.BuildBossPage(parent)
    page = parent
    page.scroll, page.content = ns.Scroll(page)
    page.scroll:SetPoint("TOPLEFT", 0, 0)
    page.cards, page.rows, page.chips, page.spells, page.phases, page.plus, page.folds = {}, {}, {}, {}, {}, {}, {}
    -- Empty space: right-click for a new box, drag to move the window.
    page.content:EnableMouse(true)
    page.content:SetScript("OnMouseUp", function(self, mouse)
        if mouse ~= "RightButton" or not ns.Editing() then return end
        local _, y = ns.CursorIn(self)
        local phase
        for _, t in ipairs(tops) do if y >= t.y - 28 then phase = t.phase end end
        ns.Menu(self, function(root)
            root:CreateTitle("New box" .. (phase and phase ~= "" and " in " .. phase or ""))
            newBoxMenu(ns.GetBoss(), phase)(root)
            root:CreateDivider()
            root:CreateButton("New segment", function() newSegment(ns.GetBoss(), phase) end)
        end)
    end)
    page.content:RegisterForDrag("LeftButton")
    page.content:SetScript("OnDragStart", function() ns.ui:StartMoving() end)
    page.content:SetScript("OnDragStop", function() ns.ui:StopMovingOrSizing() end)
    page.roster = rosterPanel(page)
    page.hint = ns.Label(page.content, "GameFontDisableSmall")
    page.hint:SetPoint("TOPLEFT", 2, -3)

    -- Dropping a roster player or a name from another row.
    table.insert(ns.dropTargets, function(payload)
        if not payload.name or not page:IsVisible() or not ns.Arranging() or not page.scroll:IsMouseOver() then return end
        local boss = ns.GetBoss()
        local function from() return payload.from and payload.from.line.names[payload.from.index] == payload.name and payload.from end
        for _, chip in ipairs(page.chips) do
            if chip:IsShown() and chip:IsMouseOver() then
                local source = from()
                if source and source.line == chip.line and source.index == chip.index then return true end
                change(boss, function()
                    local other = chip.line.names[chip.index]
                    if source and source.line == chip.line then
                        -- Reordering inside a row.
                        table.remove(source.line.names, source.index)
                        table.insert(source.line.names, chip.index, payload.name)
                    else
                        chip.line.names[chip.index] = payload.name
                        if source then source.line.names[source.index] = other end
                    end
                end)
                return true
            end
        end
        for _, row in ipairs(page.rows) do
            if row:IsShown() and row:IsMouseOver() then
                change(boss, function()
                    local source = from()
                    if source then table.remove(source.line.names, source.index) end
                    addName(row.section, row.line, payload.name)
                end)
                return true
            end
        end
    end)
end

function ns.BossPageTop() if page then page.scroll:SetVerticalScroll(0) end end

local counts = {}
local function take(kind, create)
    counts[kind] = (counts[kind] or 0) + 1
    return ns.Pooled(page[kind], counts[kind], create)
end

local function newCard()
    local f = ns.Panel(page.content, 0.11, 0.12, 0.16, 1)
    f.head = CreateFrame("Button", nil, f)
    f.head:SetPoint("TOPLEFT", 0, 0)
    f.head:SetPoint("TOPRIGHT", 0, 0)
    f.head:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f.head:SetScript("OnClick", function(_, mouse)
        if f.onClick then f.onClick(mouse) end
    end)
    f.head:SetScript("OnMouseDown", function(_, mouse) if mouse == "LeftButton" and ns.Arranging() then ns.ArrangeBox(f.section, "move") end end)
    f.grip = CreateFrame("Button", nil, f)
    f.grip:SetSize(16, 16)
    f.grip:SetPoint("BOTTOMRIGHT", -1, 1)
    local arrow = f.grip:CreateTexture(nil, "OVERLAY")
    arrow:SetAllPoints()
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    f.grip:SetScript("OnMouseDown", function(_, mouse) if mouse == "LeftButton" then ns.ArrangeBox(f.section, "size") end end)
    f.title = ns.Label(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 8, -7)
    f.mark = ns.Label(f, "GameFontDisableSmall", "RIGHT")
    f.body = ns.Label(f, "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
    f.body:SetSpacing(3)
    f.add = ns.Button(f, "+ Row", 62, function() if f.onAdd then f.onAdd() end end)
    f.add:SetHeight(17)
    f.add:SetPoint("TOPRIGHT", -5, -5)
    f.peek = ns.Button(f, "Show", 50, function()
        local key = openKey(ns.GetBoss(), f.section)
        opened[key] = not opened[key] or nil
        ns.Refresh()
    end, "This box is hidden: raiders don't see it, and it stays in the note. Right-click its title to change that.")
    f.peek:SetHeight(17)
    return f
end

local function card(title, width, accent)
    local f = take("cards", newCard)
    f:SetWidth(width)
    f.title:SetWidth(width - 16)
    f.title:SetText(title)
    f.body:SetWidth(width - 16)
    f.body:SetText("")
    f.mark:SetText("")
    f.onClick, f.onAdd, f.section = nil, nil, nil
    f.grip:Hide()
    f.add:Hide()
    f.peek:Hide()
    -- Above the title bar, which would take their clicks otherwise.
    f.add:SetFrameLevel(f:GetFrameLevel() + 10)
    f.peek:SetFrameLevel(f:GetFrameLevel() + 10)
    f.head:EnableMouse(false)
    if f.canvas then f.canvas:Hide() end
    f:SetBackdropBorderColor(accent and 0.25 or 0.22, accent and 0.8 or 0.24, accent and 0.4 or 0.3, 1)
    return f
end

-- The icon of a spell a row is linked to. Hover it for the casts.
local function newSpell()
    local b = CreateFrame("Button", nil, page.content)
    b:SetSize(15, 15)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetScript("OnClick", function(self, mouse)
        if ns.Editing() then self.row:click(mouse) end
    end)
    b:SetScript("OnEnter", function(self)
        local tl = ns.GetTimeline(ns.GetBoss())
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.name)
        for _, link in ipairs(self.line.links or {}) do
            if link.spell == self.spell then GameTooltip:AddLine(ns.LinkText(link, tl), 0.44, 0.69, 1) end
        end
        if self.line.mute then GameTooltip:AddLine("No reminder", 0.6, 0.64, 0.72) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

-- Draws one row into a card and returns its height.
local function drawLine(f, boss, section, line, y, width, tl)
    local editing = ns.Editing()
    local row = take("rows", function()
        local r = ns.Panel(page.content, 0, 0, 0, 0, nil, "Button")
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.click = function(self, mouse)
            local boss = ns.GetBoss()
            if ns.Arranging() then
                select(boss, self.section, self.line)
                ns.Refresh()
            end
            if mouse == "RightButton" then ns.Menu(self, rowMenu(boss, self.section, self.line)) end
        end
        r:SetScript("OnClick", r.click)
        r.label = ns.Label(r, "GameFontHighlight")
        r.label:SetPoint("TOPLEFT", 5, -3)
        r.label:SetWordWrap(false)
        r.job = r:CreateTexture(nil, "ARTWORK")
        r.job:SetPoint("TOPLEFT", 0, -2)
        r.job:SetPoint("BOTTOMLEFT", 0, 2)
        r.job:SetWidth(3)
        ns.Paint(r.job, 0.25, 1, 0.4, 0.9)
        r.extra = ns.Label(r, "GameFontHighlightSmall")
        r.extra:SetSpacing(2)
        return r
    end)
    row.section, row.line = section, line
    row:SetParent(f)
    row:SetFrameLevel(f:GetFrameLevel() + 2)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 3, -y)
    row:SetWidth(width - 6)
    row:EnableMouse(editing)
    row.job:SetShown(editing and line.job == true)
    local on = ns.Arranging() and isSelected(boss, section, line)
    row:SetBackdropColor(0.16, 0.34, 0.55, on and 0.45 or ns.Arranging() and 0.12 or 0)
    row:SetBackdropBorderColor(0.3, 0.55, 0.85, on and 1 or 0)

    local inner = width - 14
    local x, top = 5, 2
    local indent = 5
    if line.label then
        row.label:SetText("|cff9aa4b8" .. line.label .. "|r")
        local w = math.min(row.label:GetUnboundedStringWidth(), inner * 0.5)
        row.label:SetWidth(w + 2)
        x = x + w + 8
        -- Short labels keep wrapped names in line with the first one.
        if w < 60 then indent = x end
    else
        row.label:SetText("")
    end
    for index, name in ipairs(line.names) do
        local chip = take("chips", function()
            local c = CreateFrame("Button", nil, page.content)
            c:SetHeight(17)
            c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            c.text = ns.Label(c, "GameFontHighlight")
            c.text:SetPoint("LEFT", 3, 0)
            c.text:SetWordWrap(false)
            c.me = c:CreateTexture(nil, "BACKGROUND")
            c.me:SetAllPoints()
            c.glow = c:CreateTexture(nil, "HIGHLIGHT")
            c.glow:SetAllPoints()
            ns.Paint(c.glow, 1, 1, 1, 0.12)
            c:SetScript("OnClick", function(self, mouse)
                local boss = ns.GetBoss()
                local section, line, index = self.section, self.line, self.index
                if ns.Arranging() then
                    select(boss, section, line)
                    ns.Refresh()
                end
                if mouse == "RightButton" then ns.Menu(self, chipMenu(boss, section, line, index)) end
            end)
            ns.Draggable(c, function(self)
                if not ns.Arranging() then return end
                local n = self.line.names[self.index]
                return { name = n, from = { line = self.line, index = self.index } }, ns.ColorName(n)
            end)
            return c
        end)
        chip.section, chip.line, chip.index = section, line, index
        chip:SetParent(row)
        chip:SetFrameLevel(row:GetFrameLevel() + 2)
        chip:EnableMouse(editing)
        local nameText, me = ns.NameText(name, true)
        chip.text:SetText((ns.Arranging() and ns.FollowOf(line, index) and "|cff70b0ff»|r " or "") .. nameText)
        chip.me:SetShown(me ~= nil)
        if me then chip.me:SetColorTexture(unpack(ns.ME_BOX[me])) end
        local w = chip.text:GetUnboundedStringWidth() + 6
        chip:SetWidth(w)
        if x + w > inner and x > indent then
            x = indent
            top = top + 18
        end
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", x, -top)
        x = x + w + 2
    end
    -- One icon per spell, however many of its casts are linked.
    local seen = {}
    for _, link in ipairs(line.links or {}) do
        if not seen[link.spell] then
            seen[link.spell] = true
            local icon = take("spells", newSpell)
            icon.row, icon.line, icon.spell, icon.name = row, line, link.spell, link.name
            icon:SetParent(row)
            icon:SetFrameLevel(row:GetFrameLevel() + 2)
            icon.icon:SetTexture(ns.SpellIcon(link.spell))
            icon:SetAlpha(line.mute and 0.45 or 1)
            if x + 17 > inner and x > indent then
                x = indent
                top = top + 18
            end
            icon:ClearAllPoints()
            icon:SetPoint("TOPLEFT", x + 2, -top - 1)
            x = x + 19
        end
    end
    local height = top + 19

    local extra = {}
    if editing and #line.names == 0 then extra[#extra + 1] = "|cff6f7a8eNobody yet|r" end
    if line.note then extra[#extra + 1] = "|cffd8c890" .. line.note .. "|r" end
    row.extra:ClearAllPoints()
    if #extra > 0 then
        -- An empty row has room for the hint beside its label.
        local beside = #line.names == 0
        row.extra:SetPoint("TOPLEFT", beside and x or 8, beside and -4 or -height)
        row.extra:SetWidth(inner - (beside and x or 8))
        row.extra:SetText(table.concat(extra, "\n"))
        height = beside and math.max(height, row.extra:GetStringHeight() + 8) or height + row.extra:GetStringHeight() + 4
    else
        row.extra:SetText("")
    end
    row:SetHeight(height)
    return height
end

local function drawSection(boss, section, width, tl)
    local editing = ns.Editing()
    local f = card(section.title, width)
    f.section = section
    if ns.Arranging() then
        f.grip:Show()
        f.grip:SetFrameLevel(f:GetFrameLevel() + 12)
        f:SetBackdropBorderColor(0.35, 0.5, 0.75, 1)
    end
    f.head:EnableMouse(editing)
    f.onClick = function(mouse) if mouse == "RightButton" and ns.Editing() then ns.Menu(f.head, boxMenu(ns.GetBoss(), section)) end end
    if ns.Arranging() then
        local fold = closed(boss, section)
        local row = section.lines and not fold
        if section.hide then
            f.peek:Show()
            f.peek:SetText(fold and "Show" or "Fold")
            f.peek:ClearAllPoints()
            -- Always in the same place, so a second click never lands on + Row.
            f.peek:SetPoint("TOPRIGHT", -5, -5)
        end
        f.title:SetWidth(width - (row and 80 or 16) - (section.hide and 56 or 0))
        if row then
            f.add:Show()
            f.add:ClearAllPoints()
            f.add:SetPoint("TOPRIGHT", section.hide and -59 or -5, -5)
            f.onAdd = function()
                change(boss, function()
                    local line = ns.NewLine(boss)
                    table.insert(section.lines, line)
                    select(boss, section, line)
                end)
            end
        end
    end
    local y = f.title:GetStringHeight() + 12
    local mark = TYPE_MARK[section.type]
    if section.hide then mark = mark and "hidden, " .. mark or "hidden" end
    if ns.Arranging() and mark then
        f.mark:ClearAllPoints()
        f.mark:SetPoint("TOPRIGHT", -8, -y)
        f.mark:SetText(mark)
        y = y + 14
    end
    f.head:SetHeight(y)
    if closed(boss, section) then
        f.grip:Hide()
        f:SetHeight(y + 5)
        return f, y + 5
    end

    if section.type == "link" then
        f.body:SetText("|cff70b0ff" .. section.value .. "|r\n|cff9aa4b8Click to copy|r")
        local height = y + f.body:GetStringHeight() + 10
        f.head:SetHeight(height)
        f.head:EnableMouse(true)
        f.onClick = function(mouse)
            if mouse == "RightButton" then
                if ns.Editing() then ns.Menu(f.head, boxMenu(ns.GetBoss(), section)) end
            else
                ns.ShowCopy("Link", "Press Ctrl+C and open it in your browser.", section.value)
            end
        end
        f:SetHeight(height)
        return f, height
    elseif section.type == "diagram" then
        if not f.canvas then
            f.canvas = CreateFrame("Button", nil, f)
            f.canvas:SetClipsChildren(true)
            f.canvas:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            f.canvas:SetScript("OnClick", function(_, mouse)
                if mouse == "RightButton" then f.onClick(mouse) else ns.OpenDiagram(ns.GetBoss(), f.section) end
            end)
        end
        f.canvas:Show()
        local scale = (width - 12) / 1000
        f.canvas:ClearAllPoints()
        f.canvas:SetPoint("TOPLEFT", 6, -y)
        f.canvas:SetSize(width - 12, section.pic.h * scale)
        ns.DrawDiagram(f.canvas, boss, section, scale)
        y = y + section.pic.h * scale + 6
        f:SetHeight(y)
        return f, y
    end
    for _, line in ipairs(section.lines) do y = y + drawLine(f, boss, section, line, y, width, tl) + 1 end
    y = y + 5
    f:SetHeight(y)
    return f, y
end

-- Draws one phase's boxes and returns the height they take. A box keeps its own
-- place (section.lay) unless something is already there; then it moves down.
local function placeBoxes(boss, list, top, unit, tl)
    local order = {}
    for i, section in ipairs(list) do
        local lay = section.lay
        local held = arranging and arranging.section == section
        order[i] = { section = section, lay = lay, sort = held and -1 or lay and lay.y or 1e6, i = i }
    end
    table.sort(order, function(a, b) if a.sort ~= b.sort then return a.sort < b.sort end return a.i < b.i end)
    local placed, bottom = {}, 0
    local function lowest(x, w)
        local y = 0
        for _, p in ipairs(placed) do if p.x < x + w and x < p.x + p.w then y = math.max(y, p.y + p.full + GAP) end end
        return y
    end
    for _, o in ipairs(order) do
        local section, lay = o.section, o.lay
        local p = { x = lay and lay.x, y = lay and lay.y, w = lay and lay.w or section.pic and section.pic.h < 480 and GRID or 8, h = lay and lay.h }
        local f, height = drawSection(boss, section, p.w * unit - GAP, tl)
        p.full, p.content = closed(boss, section) and height or math.max(height, p.h or 0), height
        f:SetHeight(p.full)
        if lay then
            local again = true
            while again do
                again = false
                for _, q in ipairs(placed) do
                    if q.x < p.x + p.w and p.x < q.x + q.w and q.y < p.y + p.full + GAP and p.y < q.y + q.full + GAP then
                        p.y = q.y + q.full + GAP
                        again = true
                    end
                end
            end
        else
            for x = 0, GRID - p.w, 8 do
                local y = lowest(x, p.w)
                if not p.y or y < p.y then p.x, p.y = x, y end
            end
        end
        placed[#placed + 1] = p
        drawn[section] = p
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", p.x * unit, -top - p.y)
        bottom = math.max(bottom, p.y + p.full + GAP)
    end
    return bottom
end

-- Moving or resizing a box with the mouse. The page is redrawn as it goes, the
-- plan itself changes once, on release.
function ns.ArrangeBox(section, how)
    local boss = ns.GetBoss()
    local start = drawn[section]
    if not start then return end
    local unit = (page.content:GetWidth() + GAP) / GRID
    local x0, y0 = ns.CursorIn(page.content)
    local startTops, startPhase, before = CopyTable(tops), section.phase, {}
    local startTop = 0
    for _, t in ipairs(startTops) do if t.phase == startPhase then startTop = t.y end end
    -- From here on every box of the phases involved has a fixed place.
    for _, s in ipairs(boss.sections) do before[s] = { lay = s.lay, phase = s.phase, place = drawn[s] } end
    local segments = boss.segments
    local function restore()
        for s, b in pairs(before) do s.lay, s.phase = b.lay, b.phase end
        boss.segments = segments
    end
    local function round(v) return math.floor(v + 0.5) end
    ns.Drag(function()
        if ns.GetBoss() ~= boss or not ns.IndexOf(boss.sections, section) then return end
        local x, y = ns.CursorIn(page.content)
        local lay = { x = start.x, y = start.y, w = start.w, h = start.h }
        local phase = startPhase
        if how == "size" then
            lay.w = math.max(4, math.min(GRID - lay.x, round(start.w + (x - x0) / unit)))
            if math.abs(y - y0) >= GAP then lay.h = math.max(0, round((start.full + y - y0) / GAP) * GAP) end
        else
            lay.x = math.max(0, math.min(GRID - lay.w, round(start.x + (x - x0) / unit)))
            local top = startTop
            for _, t in ipairs(startTops) do if y >= t.y - 14 then phase, top = t.phase, t.y end end
            lay.y = math.max(0, round((startTop + start.y + y - y0 - top) / GAP) * GAP)
        end
        local old = section.lay
        if arranging and old and old.x == lay.x and old.y == lay.y and old.w == lay.w and old.h == lay.h and section.phase == phase then return end
        for s, b in pairs(before) do
            if b.phase == startPhase or b.phase == phase then s.lay = { x = b.place.x, y = b.place.y, w = b.place.w, h = b.place.h } end
        end
        boss.segments = boss.segments or ns.Segments(boss)
        section.lay, section.phase = lay, phase
        arranging = { section = section }
        ns.DrawBossPage(boss)
    end, function()
        local held = arranging
        arranging = nil
        if not held or ns.GetBoss() ~= boss then restore() return end
        local after = {}
        for s in pairs(before) do
            local p = drawn[s]
            if s.lay and p then after[s] = { lay = { x = p.x, y = p.y, w = p.w, h = p.h and p.h > p.content and p.h or nil }, phase = s.phase } end
        end
        -- Undo has to remember how it was before the drag.
        restore()
        change(boss, function() for s, a in pairs(after) do s.lay, s.phase = a.lay, a.phase end end)
    end)
end

function ns.DrawBossPage(boss)
    for _, kind in ipairs({ "cards", "rows", "chips", "spells", "phases", "plus", "folds" }) do
        counts[kind] = 0
        for _, f in ipairs(page[kind]) do f:Hide() end
    end
    local editing = ns.Editing()
    local tl = ns.GetTimeline(boss)
    local arrange = ns.Arranging()
    wipe(drawn)
    wipe(tops)
    local width = page:GetWidth() - 26 - ROSTER - 8
    page.scroll:SetSize(width, page:GetHeight())
    page.content:SetWidth(width)
    page.hint:SetShown(editing)
    page.hint:SetText(arrange and "Click a row, then players on the right to add or remove them. Drag names, or a box by its title. Pull a box's bottom right corner to resize it."
        or "Right-click anything to change it. Press Edit to click and drag. Green bar = shows in Your jobs.")
    drawRoster(page.roster, boss, true)
    local unit = (width + GAP) / GRID
    local y = editing and 20 or 0

    local function fold(key, x, at)
        local b = take("folds", function() return ns.FoldButton(page.content) end)
        b:Set(key)
        b:SetFrameLevel(page.content:GetFrameLevel() + 20)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x, -at)
        return ns.Folded(key)
    end
    local function full(title, text, accent)
        local f = card(title, width, accent)
        f.body:SetText(text)
        local height = f.title:GetStringHeight() + f.body:GetStringHeight() + 22
        f:SetHeight(height)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        y = y + height + GAP
    end
    local function plus(text, x, at, phase)
        local b = take("plus", function()
            return ns.Button(page.content, "", 90, function(self)
                if self.segment then return newSegment(ns.GetBoss()) end
                ns.Menu(self, newBoxMenu(ns.GetBoss(), self.phase))
            end)
        end)
        b.phase, b.segment = phase, text == "+ Segment"
        b:SetText(text)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x, -at)
    end

    if #boss.sections > 0 and not arrange then
        local jobs = ns.JobsText(boss)
        local folded = fold("jobs", width - 26, y + 4)
        full("Your jobs" .. (folded and #jobs > 0 and "  |cff9aa4b8minimized|r" or ""), folded and "" or #jobs > 0 and table.concat(jobs, "\n") or "Nothing flagged for you on this boss.", true)
    end

    local missing, wrongChar = ns.CheckBoss(boss)
    local problems = {}
    if #missing > 0 then
        local named = {}
        for i, name in ipairs(missing) do named[i] = name .. " |cff9aa4b8(" .. ns.PlacesOf(boss, name) .. ")|r" end
        problems[#problems + 1] = "|cffff6060Assigned but not on this boss's roster:|r " .. table.concat(named, ", ")
    end
    if #wrongChar > 0 then
        local parts = {}
        for i, pair in ipairs(wrongChar) do parts[i] = pair[1] .. " (roster has " .. pair[2] .. ")" end
        problems[#problems + 1] = "|cffffb040Assigned on a different character:|r " .. table.concat(parts, ", ")
    end
    local noImmunity = ns.NoImmunity(boss)
    if #noImmunity > 0 then
        local parts = {}
        for i, x in ipairs(noImmunity) do parts[i] = ("%s |cff9aa4b8(%s)|r"):format(ns.ColorName(x.name), x.where) end
        problems[#problems + 1] = "|cffff6060On an immunity but their class has none:|r " .. table.concat(parts, ", ")
    end
    if #problems > 0 then full("Check", table.concat(problems, "\n")) end

    -- Boxes are grouped by segment. The ones without a place of their own fill up from the top.
    local phases, byPhase = {}, {}
    for _, segment in ipairs(ns.Segments(boss)) do
        byPhase[segment] = {}
        for _, section in ipairs(boss.sections) do
            if section.phase == segment and (arrange or not section.hide) then table.insert(byPhase[segment], section) end
        end
        -- An empty one only matters to whoever is building.
        if arrange or #byPhase[segment] > 0 then phases[#phases + 1] = segment end
    end
    for _, phase in ipairs(phases) do
        local key = boss.enc .. ":" .. phase
        local folded = ns.Folded(key)
        if phase ~= "" or arrange or folded or #phases > 1 then
            fold(key, 0, y + 3)
            local head = take("phases", function()
                local b = CreateFrame("Button", nil, page.content)
                b:SetHeight(24)
                b.text = ns.Label(b, "GameFontNormalLarge")
                b.text:SetPoint("LEFT", 4, 0)
                local glow = b:CreateTexture(nil, "HIGHLIGHT")
                glow:SetAllPoints()
                ns.Paint(glow, 1, 1, 1, 0.08)
                b:RegisterForClicks("RightButtonUp")
                b:SetScript("OnClick", function(self) if ns.Editing() then ns.Menu(self, segmentMenu(ns.GetBoss(), self.phase)) end end)
                b:SetScript("OnEnter", function(self)
                    if not ns.Editing() then return end
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    GameTooltip:SetText("Segment")
                    GameTooltip:AddLine("Right-click to rename, move or remove it.", 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                b:SetScript("OnLeave", GameTooltip_Hide)
                return b
            end)
            head.phase = phase
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 24, -y)
            head.text:SetText(ns.SegmentTitle(phase) .. (folded and ("  |cff9aa4b8%d %s|r"):format(#byPhase[phase], #byPhase[phase] == 1 and "box" or "boxes") or ""))
            local wide = head.text:GetUnboundedStringWidth() + 8
            head:SetWidth(wide)
            if arrange and not folded then plus("+ Box", wide + 32, y, phase) end
            y = y + 28
        end
        -- A minimized phase also isn't a place to drop boxes.
        if not folded then
            tops[#tops + 1] = { phase = phase, y = y }
            if #byPhase[phase] == 0 then
                local empty = card("|cff9aa4b8Nothing here yet. Press + Box, or drag a box here by its title.|r", width)
                empty:SetHeight(34)
                empty:ClearAllPoints()
                empty:SetPoint("TOPLEFT", 0, -y)
                y = y + 34 + GAP
            end
            y = y + placeBoxes(boss, byPhase[phase], y, unit, tl)
        end
    end

    if arrange then
        plus("+ New box", 0, y + 4)
        plus("+ Segment", 98, y + 4)
        y = y + 34
    end
    if #boss.sections == 0 and not arrange then
        local names = {}
        for i, name in ipairs((ns.Sorted(boss.roster))) do names[i] = ns.NameText(name) end
        full("Roster", #names > 0 and table.concat(names, "  ") or "Nobody yet.")
        full("Assignments", editing and "None yet for this boss. Press Edit, or right-click an empty spot." or "None yet for this boss.")
    end
    page.content:SetHeight(y + 10)
end

---------------------------------------------------------------------------
-- Players tab
---------------------------------------------------------------------------

local function changePlayers(fn) ns.Change({}, fn, true) end

-- Asks for class, then name. onDone(name)
local function newCharacterMenu(root, onDone)
    for _, c in ipairs(ns.classes) do
        local color = RAID_CLASS_COLORS[c[1]]
        local label = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c[1]] or c[1]
        root:CreateButton(("|cff%02x%02x%02x%s|r"):format(color.r * 255, color.g * 255, color.b * 255, label), function()
            ns.Prompt("Character name", "", function(v)
                local name = ns.MakeName(v, c[1])
                if not name then return end
                if ns.personByChar[ns.Key(name)] then ns.Print(v .. " is already in the player list.") return end
                onDone(name)
            end)
        end)
    end
end

local function personMenu(person)
    return function(root)
        root:CreateTitle(person.nick or (ns.Base(person.chars[1] or "?")))
        local role = root:CreateButton("Role")
        for _, info in ipairs(ns.roles) do
            role:CreateRadio(info[2], function(v) return person.role == v end, function(v) changePlayers(function() person.role = v end) end, info[1])
        end
        raidGroupMenu(root, ns.GetBoss(), person)
        for _, way in ipairs({ { "Move up", -1 }, { "Move down", 1 } }) do
            root:CreateButton(way[1], function()
                for _, group in ipairs(ns.PlayersByRole()) do
                    local i = ns.IndexOf(group.people, person)
                    local other = i and group.people[i + way[2]]
                    if other then
                        local list = GNAssignmentsDB.data.players
                        local a, b = ns.IndexOf(list, person), ns.IndexOf(list, other)
                        changePlayers(function() list[a], list[b] = other, person end)
                        return
                    end
                end
            end)
        end
        newCharacterMenu(root:CreateButton("Add character"), function(name) changePlayers(function() table.insert(person.chars, name) end) end)
        root:CreateButton("Nickname", function()
            ns.Prompt("Nickname", person.nick, function(v) changePlayers(function() person.nick = v ~= "" and v or nil end) end)
        end)
        root:CreateButton("|cffff6060Remove player|r", function()
            changePlayers(function()
                local list = GNAssignmentsDB.data.players
                table.remove(list, ns.IndexOf(list, person))
            end)
        end)
    end
end

local function characterMenu(person, index)
    local name = person.chars[index]
    return function(root)
        root:CreateTitle(ns.ColorName(name))
        for g, group in ipairs(GNAssignmentsDB.data.groups) do
            root:CreateButton(("Put on every %s boss"):format(group.name), function()
                local bosses = {}
                for _, boss in ipairs(group.bosses) do if not boss.gone and not ns.OnRoster(boss, name) then bosses[#bosses + 1] = boss end end
                ns.Change(bosses, function() for _, boss in ipairs(bosses) do table.insert(boss.roster, name) end end)
                ns.Print(("%s is on %d more %s boss(es)."):format((ns.Base(name)), #bosses, group.name))
            end)
            root:CreateButton(("Take off every %s boss"):format(group.name), function()
                local bosses = {}
                for _, boss in ipairs(group.bosses) do if ns.OnRoster(boss, name) then bosses[#bosses + 1] = boss end end
                ns.Change(bosses, function() for _, boss in ipairs(bosses) do table.remove(boss.roster, ns.OnRoster(boss, name)) end end)
            end)
        end
        root:CreateDivider()
        if #person.chars > 1 then
            root:CreateButton("Split off as another player", function()
                changePlayers(function() table.insert(GNAssignmentsDB.data.players, { role = person.role, chars = { table.remove(person.chars, index) } }) end)
            end)
        end
        local merge = root:CreateButton("Belongs to")
        for _, other in ipairs(GNAssignmentsDB.data.players) do
            if other ~= person then
                merge:CreateButton(other.nick or (ns.Base(other.chars[1] or "?")), function()
                    changePlayers(function()
                        table.insert(other.chars, table.remove(person.chars, index))
                        local list = GNAssignmentsDB.data.players
                        if #person.chars == 0 then table.remove(list, ns.IndexOf(list, person)) end
                    end)
                end)
            end
        end
        root:CreateButton("|cffff6060Remove character|r", function()
            changePlayers(function()
                table.remove(person.chars, index)
                local list = GNAssignmentsDB.data.players
                if #person.chars == 0 then table.remove(list, ns.IndexOf(list, person)) end
            end)
        end)
    end
end

local function guildMenu(root)
    local byClass, top = {}, 0
    for i = 1, GetNumGuildMembers() do
        local name, _, _, level, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
        if name and class then
            top = math.max(top, level)
            byClass[class] = byClass[class] or {}
            table.insert(byClass[class], { name = ns.MakeName(name, class), level = level })
        end
    end
    if top == 0 then root:CreateTitle("The guild list isn't loaded yet, try again") end
    for _, c in ipairs(ns.classes) do
        local members = byClass[c[1]]
        if members then
            table.sort(members, function(a, b) return (a.name or "") < (b.name or "") end)
            local sub = root:CreateButton(LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c[1]] or c[1])
            for _, m in ipairs(members) do
                if m.level == top and m.name then
                    sub:CreateCheckbox(ns.ColorName(m.name), function() return ns.personByChar[ns.Key(m.name)] ~= nil end, function()
                        if not ns.personByChar[ns.Key(m.name)] then changePlayers(function() ns.AddCharacter(m.name) end) end
                    end)
                end
            end
        end
    end
end

function ns.BuildPlayersPage(parent)
    players = parent
    players.scroll, players.content = ns.Scroll(players)
    players.scroll:SetPoint("TOPLEFT", 0, -52)
    players.rows, players.chips, players.heads = {}, {}, {}
    players.roster = rosterPanel(players)
    players.hint = ns.Label(players, "GameFontDisableSmall")
    players.hint:SetPoint("TOPLEFT", 2, -32)
    players.buttons = {}
    local x = 0
    local function add(text, width, onClick, tooltip)
        local b = ns.Button(players, text, width, onClick, tooltip)
        b:SetPoint("TOPLEFT", x, 0)
        x = x + width + 6
        table.insert(players.buttons, b)
    end
    add("+ My raid", 100, function()
        if not IsInRaid() then ns.Print("You are not in a raid.") return end
        local n = 0
        changePlayers(function() 
            local names, roles = raidMembers()
            for _, name in ipairs(names) do if ns.AddCharacter(name, nil, ns.GuessRole(name, roles[name])) then n = n + 1 end end
        end)
        ns.Print(("%d new character(s) added."):format(n))
    end, "Adds everyone in your raid who isn't in the list yet.")
    add("+ From guild", 110, function(self)
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        ns.Menu(self, guildMenu)
    end, "Pick max-level guild members by class.")

    -- Dropping a player on another one or on a role's title.
    table.insert(ns.dropTargets, function(payload)
        local person = payload.person
        if not person or not players:IsVisible() or not ns.Arranging() or not players.scroll:IsMouseOver() then return end
        local list = GNAssignmentsDB.data.players
        local function put(before, role)
            changePlayers(function()
                table.remove(list, ns.IndexOf(list, person))
                table.insert(list, before and ns.IndexOf(list, before) or #list + 1, person)
                person.role = role
            end)
            return true
        end
        for _, row in ipairs(players.rows) do
            if row:IsShown() and row:IsMouseOver() then return row.person == person or put(row.person, row.person.role) end
        end
        for _, head in ipairs(players.heads) do
            if head:IsShown() and head:IsMouseOver() then return put(nil, head.role) end
        end
    end)
end

function ns.DrawPlayersPage(boss)
    local arrange = ns.Arranging()
    for _, b in ipairs(players.buttons) do b:SetShown(arrange) end
    players.hint:SetText(arrange and ("Green = on the %s roster. Click a character to put it on or take it off. Drag a player's name to another place or role."):format(boss.name)
        or ("Green = on the %s roster. Right-click a player for their role. Press Edit to click and drag."):format(boss.name))
    players.roster:Show()
    drawRoster(players.roster, boss, false)
    local width = players:GetWidth() - 34 - ROSTER
    players.scroll:SetSize(width, players:GetHeight() - 52)
    players.content:SetWidth(width)
    for _, f in ipairs(players.rows) do f:Hide() end
    for _, f in ipairs(players.chips) do f:Hide() end
    for _, f in ipairs(players.heads) do f:Hide() end
    local y, chipCount, i = 0, 0, 0
    local function drawPerson(person)
        i = i + 1
        local row = ns.Pooled(players.rows, i, function()
            local r = ns.Panel(players.content, 0.11, 0.12, 0.16, 1, nil, "Button")
            r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            r:SetScript("OnClick", function(self, mouse) if mouse == "RightButton" and ns.Editing() then ns.Menu(self, personMenu(self.person)) end end)
            ns.Draggable(r, function(self) if ns.Arranging() then return { person = self.person }, self.name:GetText() end end)
            r.name = ns.Label(r, "GameFontNormal")
            r.name:SetPoint("TOPLEFT", 8, -7)
            r.name:SetWidth(110)
            r.name:SetWordWrap(false)
            return r
        end)
        row.person = person
        row.name:SetText(person.nick or (ns.Base(person.chars[1] or "?")))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetWidth(width)
        local x, top = 124, 3
        for c, char in ipairs(person.chars) do
            chipCount = chipCount + 1
            local chip = ns.Pooled(players.chips, chipCount, function()
                local b = ns.Button(players.content, "", 100, function(self, mouse)
                    if mouse == "RightButton" then
                        if ns.Editing() then ns.Menu(self, characterMenu(self.person, self.index)) end
                        return
                    end
                    if not ns.Arranging() then return end
                    local boss = ns.GetBoss()
                    local name, at = self.person.chars[self.index], ns.OnRoster(boss, self.person.chars[self.index])
                    change(boss, function()
                        if at then table.remove(boss.roster, at) else table.insert(boss.roster, name) end
                    end)
                end)
                b:SetHeight(20)
                b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                return b
            end)
            chip.person, chip.index = person, c
            chip:SetParent(row)
            chip:SetFrameLevel(row:GetFrameLevel() + 2)
            chip:SetText(ns.ColorName(char))
            local w = chip.text:GetUnboundedStringWidth() + 14
            chip:SetWidth(w)
            if x + w > width - 6 and x > 124 then
                x = 124
                top = top + 23
            end
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", x, -top)
            local on = ns.OnRoster(boss, char)
            chip:SetBackdropColor(on and 0.1 or 0.15, on and 0.34 or 0.17, on and 0.18 or 0.23, 1)
            x = x + w + 4
        end
        row:SetHeight(top + 23)
        y = y + top + 26
    end
    for g, group in ipairs(ns.PlayersByRole()) do
        local head = ns.Pooled(players.heads, g, function()
            local h = CreateFrame("Frame", nil, players.content)
            h:SetHeight(24)
            h.text = ns.Label(h, "GameFontNormalLarge")
            h.text:SetPoint("LEFT", 2, 0)
            h.add = ns.Button(h, "+ Player", 90, function(self)
                ns.Menu(self, function(root) newCharacterMenu(root, function(name) changePlayers(function() ns.AddCharacter(name, nil, h.role) end) end) end)
            end, "Choose the class, then type the name.")
            h.add:SetHeight(20)
            h.add:SetPoint("LEFT", 124, 0)
            return h
        end)
        head.role = group.role
        head.text:SetText(("%s  |cff9aa4b8%d|r"):format(group.label, #group.people))
        head.add:SetShown(arrange)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 0, -y)
        head:SetWidth(width)
        y = y + 28
        for _, person in ipairs(group.people) do drawPerson(person) end
        y = y + 8
    end
    players.content:SetHeight(y + 10)
end

---------------------------------------------------------------------------
-- Roster tab: who is in on which boss, all bosses of the season side by side
---------------------------------------------------------------------------

local WHO, LINE = 112, 21
local rosters

-- The character this player has on a boss, and whether it's more than one.
local function inOn(boss, person)
    local found, more
    for _, name in ipairs(boss.roster) do
        if ns.Person(name) == person then
            if found then more = true end
            found = found or name
        end
    end
    return found, more
end

-- Shift-click on the Roster tab copies a character: { person, char }.
local clip

-- Puts one character of a player on a boss, or none.
local function putIn(boss, person, char)
    change(boss, function()
        local at
        for i = #boss.roster, 1, -1 do
            if ns.Person(boss.roster[i]) == person then
                table.remove(boss.roster, i)
                at = i
            end
        end
        if char then table.insert(boss.roster, at or #boss.roster + 1, char) end
    end)
end

local function cellMenu(boss, person)
    return function(root)
        root:CreateTitle((person.nick or (ns.Base(person.chars[1] or "?"))) .. ", " .. boss.name)
        for _, char in ipairs(person.chars) do
            root:CreateRadio(ns.ColorName(char), function() return ns.OnRoster(boss, char) ~= nil end, function() putIn(boss, person, char) end)
        end
        root:CreateRadio("Not on this boss", function() return inOn(boss, person) == nil end, function() putIn(boss, person) end)
        root:CreateDivider()
        root:CreateButton("On every boss of this season", function()
            local bosses = {}
            for _, b in ipairs(ns.SeasonBosses(GNAssignmentsDB.data.groups[GNAssignmentsDB.group], ns.SeasonOf(boss))) do
                if not inOn(b, person) then bosses[#bosses + 1] = b end
            end
            local char = inOn(boss, person) or person.chars[1]
            if char and #bosses > 0 then ns.Change(bosses, function() for _, b in ipairs(bosses) do table.insert(b.roster, char) end end) end
        end)
    end
end

function ns.BuildRosterPage(parent)
    rosters = parent
    rosters.side = rosterPanel(rosters)
    rosters.hint = ns.Label(rosters, "GameFontDisableSmall")
    rosters.hint:SetPoint("TOPLEFT", 2, -3)
    rosters.scroll, rosters.content = ns.Scroll(rosters)
    rosters.scroll:SetPoint("TOPLEFT", 0, -66)
    rosters.column = rosters:CreateTexture(nil, "BACKGROUND")
    ns.Paint(rosters.column, 0.16, 0.34, 0.55, 0.25)
    rosters.tops, rosters.rows, rosters.cells, rosters.heads = {}, {}, {}, {}
    rosters.auto = ns.Button(rosters, "", 190, toggleAuto)
    ns.Tooltip(rosters.auto, "Groups for the next boss", AUTO)
    rosters.auto:SetHeight(18)
    rosters.auto:SetPoint("TOPRIGHT", -ROSTER - 30, 1)
    rosters.auto.text:SetFontObject("GameFontHighlightSmall")
    rosters.autoNote = ns.Button(rosters, "", 170, toggleAutoNote)
    ns.Tooltip(rosters.autoNote, "Note for next boss", AUTONOTE)
    rosters.autoNote:SetHeight(18)
    rosters.autoNote:SetPoint("RIGHT", rosters.auto, "LEFT", -6, 0)
    rosters.autoNote.text:SetFontObject("GameFontHighlightSmall")
    -- Dropping a boss on another one's column.
    table.insert(ns.dropTargets, function(payload)
        if not payload.boss then return end
        if rosters:IsVisible() and ns.Arranging() and rosters:IsMouseOver() then
            local x = ns.CursorIn(rosters)
            local group = GNAssignmentsDB.data.groups[GNAssignmentsDB.group]
            local boss = ns.GetBoss(nil, payload.boss)
            if boss and x >= WHO and x < WHO + rosters.step * rosters.count then ns.MoveBoss(group, boss, math.floor((x - WHO) / rosters.step) + 1) end
        end
        return true
    end)
end

function ns.DrawRosterPage(boss)
    local arrange = ns.Arranging()
    for _, kind in ipairs({ "tops", "rows", "cells", "heads" }) do for _, f in ipairs(rosters[kind]) do f:Hide() end end
    drawRoster(rosters.side, boss, false)
    if clip and not ns.Person(clip.char) then clip = nil end
    rosters.hint:SetWidth(rosters:GetWidth() - ROSTER - 30 - 190 - 6 - 170 - 12)
    rosters.hint:SetWordWrap(false)
    rosters.hint:SetText(arrange and (clip and ("Copied %s: click boxes in its row. Shift-click an empty one to stop."):format(ns.ColorName(clip.char))
        or "Click: in or out. Shift-click: copy along the row. Drag a boss to reorder. Right-click a boss: clear.")
        or "Who is in on which boss. Click a boss to see its roster on the right.")
    local width = rosters:GetWidth() - 34 - ROSTER
    rosters.scroll:SetSize(width, rosters:GetHeight() - 66)
    rosters.content:SetWidth(width)
    local bosses = ns.SeasonBosses(GNAssignmentsDB.data.groups[GNAssignmentsDB.group], ns.SeasonOf(boss))
    local step = math.min(110, (width - WHO) / math.max(1, #bosses))
    rosters.step, rosters.count = step, #bosses
    rosters.auto:SetShown(ns.Editing() or GNAssignmentsDB.autoGroups == true)
    rosters.auto:SetText("Groups for next boss: " .. (GNAssignmentsDB.autoGroups and "On" or "Off"))
    rosters.auto:SetOn(GNAssignmentsDB.autoGroups)
    rosters.autoNote:SetShown(ns.Editing() or GNAssignmentsDB.autoNote == true)
    rosters.autoNote:SetText("Note for next boss: " .. (GNAssignmentsDB.autoNote and "On" or "Off"))
    rosters.autoNote:SetOn(GNAssignmentsDB.autoNote)
    for i, b in ipairs(bosses) do
        local top = ns.Pooled(rosters.tops, i, function()
            local f = ns.Button(rosters, "", 60, function(self, mouse)
                if mouse == "RightButton" then
                    local b = ns.GetBoss(nil, self.enc)
                    if b and ns.Editing() then
                        ns.Menu(self, function(root)
                            root:CreateTitle(b.name)
                            if #b.roster == 0 then root:CreateTitle("Nobody is on it") return end
                            root:CreateButton(("|cffff6060Clear roster|r  |cff9aa4b8%d players|r"):format(#b.roster), function()
                                ns.Change({ b }, function() wipe(b.roster) end)
                                ns.Print(("Cleared the roster of %s. Assignments stay. Undo takes it back."):format(b.name))
                            end)
                        end)
                    end
                    return
                end
                GNAssignmentsDB.enc = self.enc
                ns.Refresh()
            end)
            f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            f:SetHeight(44)
            f.text:SetFontObject("GameFontHighlightSmall")
            f.text:SetWordWrap(true)
            ns.Draggable(f, function(self) if ns.Arranging() then return { boss = self.enc }, self.bossName end end)
            return f
        end)
        top.enc, top.bossName = b.enc, b.name
        top:SetText(("%s\n|cff9aa4b8%d|r"):format((b.name:gsub("%s*%(", "\n(")), #b.roster))
        top:SetOn(b == boss)
        top:SetWidth(step - 2)
        top:ClearAllPoints()
        top:SetPoint("TOPLEFT", WHO + (i - 1) * step, -20)
        if b == boss then
            rosters.column:ClearAllPoints()
            rosters.column:SetPoint("TOPLEFT", WHO + (i - 1) * step - 1, -64)
            rosters.column:SetSize(step, rosters:GetHeight() - 64)
        end
    end

    local y, rowCount, cellCount = 0, 0, 0
    for g, group in ipairs(ns.PlayersByRole()) do
        if #group.people > 0 then
            local head = ns.Pooled(rosters.heads, g, function() return ns.Label(rosters.content, "GameFontNormal") end)
            head:SetText(("%s  |cff9aa4b8%d|r"):format(group.label, #group.people))
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 2, -y - 6)
            y = y + 23
        end
        for _, person in ipairs(group.people) do
            rowCount = rowCount + 1
            local row = ns.Pooled(rosters.rows, rowCount, function()
                local f = CreateFrame("Frame", nil, rosters.content)
                f:SetHeight(LINE)
                f.back = f:CreateTexture(nil, "BACKGROUND")
                f.back:SetAllPoints()
                f.name = ns.Label(f, "GameFontHighlight")
                f.name:SetPoint("LEFT", 4, 0)
                f.name:SetWidth(WHO - 34)
                f.name:SetWordWrap(false)
                f.count = ns.Label(f, "GameFontDisableSmall", "RIGHT")
                f.count:SetPoint("RIGHT", f, "LEFT", WHO - 8, 0)
                return f
            end)
            local me = person == ns.myPerson
            row:SetWidth(width)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            ns.Paint(row.back, me and 0.25 or 1, 1, me and 0.4 or 1, me and 0.14 or rowCount % 2 == 0 and 0.035 or 0)
            row.name:SetText((me and "|cff40ff60" or "") .. (person.nick or (ns.Base(person.chars[1] or "?"))) .. (me and "|r" or ""))
            local count = 0
            for i, b in ipairs(bosses) do
                local char, more = inOn(b, person)
                if char then count = count + 1 end
                cellCount = cellCount + 1
                local cell = ns.Pooled(rosters.cells, cellCount, function()
                    local f = CreateFrame("Button", nil, rosters.content)
                    f:SetHeight(LINE - 2)
                    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                    f.back = f:CreateTexture(nil, "BACKGROUND")
                    f.back:SetAllPoints()
                    f.text = ns.Label(f, "GameFontHighlightSmall", "CENTER")
                    f.text:SetPoint("LEFT", 2, 0)
                    f.text:SetPoint("RIGHT", -2, 0)
                    f.text:SetWordWrap(false)
                    local glow = f:CreateTexture(nil, "HIGHLIGHT")
                    glow:SetAllPoints()
                    ns.Paint(glow, 1, 1, 1, 0.1)
                    f:SetScript("OnClick", function(self, mouse)
                        if mouse == "RightButton" then
                            if ns.Editing() then ns.Menu(self, cellMenu(self.boss, self.person)) end
                        elseif ns.Arranging() then
                            local here = inOn(self.boss, self.person)
                            if IsShiftKeyDown() then
                                clip = here and { person = self.person, char = here } or nil
                                ns.Refresh()
                            elseif clip and clip.person == self.person then
                                putIn(self.boss, self.person, not (here and ns.Key(here) == ns.Key(clip.char)) and clip.char or nil)
                            elseif #self.person.chars > 1 then ns.Menu(self, cellMenu(self.boss, self.person))
                            elseif #self.person.chars == 1 then putIn(self.boss, self.person, not inOn(self.boss, self.person) and self.person.chars[1] or nil) end
                        end
                    end)
                    return f
                end)
                cell.boss, cell.person = b, person
                cell:EnableMouse(ns.Editing())
                cell:SetWidth(step - 2)
                cell:ClearAllPoints()
                cell:SetPoint("TOPLEFT", WHO + (i - 1) * step, -y - 1)
                local copied = arrange and clip and clip.person == person
                if copied and not char then ns.Paint(cell.back, 0.45, 0.38, 0.05, 0.35)
                else ns.Paint(cell.back, char and 0.1 or 0, char and 0.34 or 0, char and 0.18 or 0, char and 0.75 or 0.25) end
                cell.text:SetText(char and ns.ColorName(char) .. (more and " +" or "") or "")
            end
            row.count:SetText(count > 0 and count .. "/" .. #bosses or "")
            y = y + LINE
        end
        if #group.people > 0 then y = y + 4 end
    end
    rosters.content:SetHeight(y + 8)
end
