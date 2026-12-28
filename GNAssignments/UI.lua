-- Main window, swap dialog and slash commands.
local ADDON, ns = ...

local WIDTH, HEIGHT = 1200, 750
local SIDE = 170
local ui, swap
local refreshPending

---------------------------------------------------------------------------
-- Swap dialog
---------------------------------------------------------------------------

function ns.ShowSwap(outName)
    if not ns.GetBoss() then return end
    if not swap then
        swap = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsSwap")
        swap:SetSize(420, 226)
        swap:SetPoint("CENTER")
        swap:SetFrameStrata("DIALOG")
        swap:SetFrameLevel(100)
        ns.Movable(swap)
        tinsert(UISpecialFrames, "GNAssignmentsSwap")
        swap.title = ns.Label(swap, "GameFontNormalLarge")
        swap.title:SetPoint("TOPLEFT", 14, -12)
        local hint = ns.Label(swap, "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 14, -36)
        hint:SetPoint("TOPRIGHT", -14, -36)
        hint:SetText("The new player takes every job, the roster spot and diagram spots. If both are already on the boss, they trade. Timeline cooldowns stay with the character they were made for.")
        local function chooser(text, y, build)
            local l = ns.Label(swap, "GameFontNormal")
            l:SetPoint("TOPLEFT", 14, y - 5)
            l:SetText(text)
            local b = ns.Button(swap, "Choose", 280, function(self) ns.Menu(self, build) end)
            b:SetPoint("TOPLEFT", 110, y)
            return b
        end
        swap.out = chooser("Take out", -76, function(root)
            for _, name in ipairs(swap.outNames) do
                root:CreateButton(ns.ColorName(name), function(v)
                    swap.outName = v
                    swap.out:SetText(ns.ColorName(v))
                end, name)
            end
        end)
        swap.into = chooser("Put in", -108, function(root)
            ns.PlayersMenu(root, function(v)
                swap.inName = v
                swap.into:SetText(ns.ColorName(v))
            end)
        end)
        swap.all = CreateFrame("CheckButton", nil, swap, "UICheckButtonTemplate")
        swap.all:SetPoint("TOPLEFT", 108, -136)
        local allText = ns.Label(swap)
        allText:SetPoint("LEFT", swap.all, "RIGHT", 2, 0)
        allText:SetText("On every boss, not only this one")
        swap.go = ns.Button(swap, "Swap", 110, function()
            if not (swap.outName and swap.inName) then ns.Print("Choose both players first.") return end
            local db = GNAssignmentsDB
            local n, bosses = ns.Swap(db.group, not swap.all:GetChecked() and db.enc or nil, swap.outName, swap.inName)
            ns.Print(n == 0 and "Nothing to swap: that player has no job there." or
                ("%s is now %s in %d place(s) on %d boss(es)."):format((ns.Base(swap.outName)), (ns.Base(swap.inName)), n, bosses))
            if n > 0 then swap:Hide() end
        end)
        swap.go:SetPoint("BOTTOMLEFT", 12, 12)
        local close = ns.Button(swap, CLOSE, 90, function() swap:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -12, 12)
    end
    local boss, group = ns.GetBoss()
    swap.title:SetText(("Swap a player: %s %s"):format(boss.name, group.name))
    swap.outName, swap.inName = outName, nil
    swap.outNames = {}
    local seen = {}
    local function add(name)
        local k = ns.Key(name)
        if not seen[k] and not ns.IsToken(name) then
            seen[k] = true
            swap.outNames[#swap.outNames + 1] = name
        end
    end
    for _, name in ipairs(boss.roster) do add(name) end
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            for _, name in ipairs(line.names) do add(name) end
        end
    end
    swap.out:SetText(outName and ns.ColorName(outName) or "Choose")
    swap.into:SetText("Choose")
    swap:Show()
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

local function sendNote()
    local boss = ns.GetBoss()
    if not boss then return end
    local result, text = ns.SendNote(GNAssignmentsDB.group, boss)
    if result == "sent" then
        ns.Print(("NSRT note for %s sent to the raid."):format(boss.name))
    elseif result == "lead" then
        ns.Print("Only the raid leader or an assistant can send the note. Copy note under Note still works.")
    elseif result == "blocked" then
        ns.Print("WoW is blocking addon messages right now. Try again when the pull is over.")
    else
        ns.ShowCopy("Copy the note", "NSRT isn't available, so press Ctrl+C and paste this wherever you need it.", text)
    end
end

local function share()
    local ok, err = ns.ShareData()
    ns.Print(ok and "Sending the plan..." or err)
end

-- An empty page for this boss: boxes and cooldowns go, the roster and the
-- players stay. Undo takes it back.
local function startBlank()
    local boss = ns.GetBoss()
    if not boss then return end
    ns.WarnUnsaved({ boss }, function()
        local fresh = ns.NewBoss(boss.name, boss.enc)
        ns.Change({ boss }, function()
            for k in pairs(boss) do
                if k ~= "name" and k ~= "enc" and k ~= "season" and k ~= "rev" and k ~= "roster" and k ~= "subs" and k ~= "gone" then boss[k] = nil end
            end
            for k, v in pairs(fresh) do if boss[k] == nil then boss[k] = v end end
        end)
        GNAssignmentsDB.edit = true
        ns.Refresh()
        ns.Print(("%s is blank. The roster and players stay. Undo takes it back."):format(boss.name))
    end)
end

-- Tick what goes along. The last choice is kept.
local function showWebExport()
    local db = GNAssignmentsDB
    db.exports = db.exports or { assign = true, group = true, roster = true }
    local function text() return ns.WebExport(db.exports) or "" end
    ns.ShowDialog("Export", "Tick what you want to send along, then press Ctrl+C. It can be imported on the web page or by anyone with the addon.", text(), nil, nil, {
        parts = ns.PARTS, on = db.exports, changed = function() ns.SetDialogText(text()) end,
    })
end

local function showWebImport()
    local on = { assign = true, group = true, personal = true, roster = true }
    ns.ShowDialog("Import",
        "Paste an export and tick what to take from it. A whole plan updates each boss where it is newer. Single parts replace yours on the bosses in it. Save a layout first to keep what you have.",
        "", "Import", function(text)
            local data, info = ns.WebImport(text)
            if not info then ns.Print("That isn't an exported plan, or part of it is missing. Copy it again.") return end
            ns.WarnUnsaved(ns.ImportTargets(data, info, on), function()
                ns.taking = true
                local ok, done, message = pcall(ns.TakeExport, data, info, on)
                ns.taking = nil
                if not ok then error(done) end
                if done then ns.HideDialog() end
                ns.Print(message)
                if done then ns.CheckMySpots() end
            end)
        end, { parts = ns.PARTS, on = on })
end

function ns.ShowCooldownImport()
    local boss, group = ns.GetBoss()
    if not boss then return end
    local groupIndex = GNAssignmentsDB.group
    ns.ShowDialog(("Paste cooldowns: %s %s"):format(boss.name, group.name),
        "In WoWUtils press COPY CDs, then paste here. They land on the timeline, where you can move and change them. This replaces the cooldowns already on that boss.",
        "", "Add", function(text)
            local bosses, reminders, skipped = ns.ImportCooldowns(groupIndex, boss.enc, (text:gsub("||", "|")))
            ns.HideDialog()
            ns.Print(("%d cooldown(s) added on %d boss(es)."):format(reminders, bosses))
            if skipped > 0 then ns.Print(skipped .. " boss(es) in that text are not in this plan, so they were skipped.") end
        end)
end

local function showExtra(boss)
    boss = boss or ns.GetBoss()
    if not boss then return end
    ns.ShowDialog("Extra note text: " .. boss.name, "Added to the end of this boss's note exactly as typed.", (boss.extra:gsub("|", "||")), "Save", function(text)
        ns.HideDialog()
        ns.Change({ boss }, function() boss.extra = ns.trim((text:gsub("||", "|"))) end)
    end)
end

local function shareMenu(root)
    if ns.CanLead() then
        root:CreateButton("Send everything to the raid", share)
    else
        root:CreateTitle("Only the raid leader or an assistant can share")
    end
    root:CreateDivider()
    root:CreateCheckbox("Send my edits to the raid as I make them", function() return GNAssignmentsDB.live end, function()
        GNAssignmentsDB.live = not GNAssignmentsDB.live
        if GNAssignmentsDB.live then ns.ShareSoon() end
    end)
end

---------------------------------------------------------------------------
-- Layouts: versions of a boss (or of every boss in a group) saved under a name,
-- like "Prog" and "Farm". Only on this computer. Loading one is a normal change:
-- it is shared like any edit and Undo takes it back.
---------------------------------------------------------------------------

local KEEP = { name = true, enc = true, season = true, rev = true, gone = true }

local function saveLayout(name, bosses)
    local db = GNAssignmentsDB
    db.layouts = db.layouts or {}
    -- The players come along, so a layout always has the names its rosters use.
    local saved = { name = name, at = time(), bosses = {}, players = CopyTable(db.data.players), order = db.data.order and CopyTable(db.data.order) }
    for _, b in ipairs(bosses) do saved.bosses[b.enc] = CopyTable(b) end
    for i, l in ipairs(db.layouts) do
        -- The same name over the same bosses replaces it.
        local same = l.name:lower() == name:lower()
        for enc in pairs(l.bosses) do if not saved.bosses[enc] then same = false end end
        for enc in pairs(saved.bosses) do if not l.bosses[enc] then same = false end end
        if same then table.remove(db.layouts, i) break end
    end
    table.insert(db.layouts, 1, saved)
    ns.Print(("Saved layout \"%s\" (%s)."):format(name, #bosses == 1 and bosses[1].name or #bosses .. " bosses"))
end

local function loadLayout(layout)
    local db, targets = GNAssignmentsDB, {}
    for enc in pairs(layout.bosses) do
        local b = ns.GetBoss(db.group, enc)
        if b then targets[#targets + 1] = b end
    end
    if #targets == 0 then return ns.Print("None of the bosses in that layout are in this group.") end
    ns.WarnUnsaved(targets, function()
    ns.Change(targets, function()
        -- Players the layout knows that this plan lacks come back; nobody is removed.
        local added = 0
        for _, p in ipairs(layout.players or {}) do
            local known = false
            for _, q in ipairs(db.data.players) do
                for _, c in ipairs(q.chars or {}) do for _, d in ipairs(p.chars or {}) do if c == d then known = true end end end
            end
            if not known then db.data.players[#db.data.players + 1] = CopyTable(p) added = added + 1 end
        end
        if added > 0 then
            if (not db.data.order or not next(db.data.order)) and layout.order then db.data.order = CopyTable(layout.order) end
            ns.Touched({}, true, true)
            ns.RebuildNames()
        end
        for _, b in ipairs(targets) do
            local from = CopyTable(layout.bosses[b.enc])
            for k in pairs(b) do if not KEEP[k] then b[k] = nil end end
            for k, v in pairs(from) do if not KEEP[k] then b[k] = v end end
            ns.CleanBoss(b)
        end
    end)
    ns.Print(("Loaded layout \"%s\" on %s. Undo takes it back."):format(layout.name, #targets == 1 and targets[1].name or #targets .. " bosses"))
    end)
end

local function layoutMenu(root)
    local db = GNAssignmentsDB
    local boss, group = ns.GetBoss()
    if ns.CanUndo() then root:CreateButton("Undo", function() ns.Undo() end) else root:CreateTitle("Nothing to undo") end
    if db.data and boss then
        root:CreateDivider()
        local save = root:CreateButton("Save layout")
        save:CreateButton("Only " .. boss.name, function()
            ns.Prompt("Name for this layout of " .. boss.name, "", function(v) if v ~= "" then saveLayout(v, { boss }) end end, "Like Prog or Farm. Saving under a name you used replaces that one.")
        end)
        save:CreateButton("Every boss in " .. group.name, function()
            local all = {}
            for _, b in ipairs(group.bosses) do if not b.gone then all[#all + 1] = b end end
            ns.Prompt("Name for this layout of every boss", "", function(v) if v ~= "" then saveLayout(v, all) end end, "Like Prog or Farm. Saving under a name you used replaces that one.")
        end)
        local list = {}
        for _, l in ipairs(db.layouts or {}) do if l.bosses[boss.enc] then list[#list + 1] = l end end
        local load = root:CreateButton("Load layout")
        if #list == 0 then load:CreateTitle("None saved with " .. boss.name .. " yet") end
        for _, l in ipairs(list) do
            local n = 0
            for _ in pairs(l.bosses) do n = n + 1 end
            local item = load:CreateButton(("%s  |cff9aa4b8%s, %s|r"):format(l.name, n == 1 and "this boss" or n .. " bosses", date("%b %d", l.at)))
            item:CreateButton("Load", function() loadLayout(l) end)
            item:CreateButton("|cffff6060Delete|r", function() table.remove(db.layouts, ns.IndexOf(db.layouts, l)) ns.Print(("Deleted layout \"%s\"."):format(l.name)) end)
        end
    end
    root:CreateDivider()
    root:CreateButton("Blank page for this boss", startBlank)
    root:CreateDivider()
    local look = root:CreateButton("Colors")
    for _, t in ipairs({ { "classic", "Classic (slate)" }, { "gn", "GN (indigo and violet)" } }) do
        look:CreateRadio(t[2], function(v) return ns.Theme() == v end, function(v) ns.SetTheme(v) end, t[1])
    end
end

---------------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------------

local TABS = { { "boss", "Assignments" }, { "timeline", "Timeline" }, { "roster", "Roster" }, { "players", "Players" } }

local function addBossMenu(root)
    local group = GNAssignmentsDB.data.groups[GNAssignmentsDB.group]
    local function add(name, enc)
        local boss
        for _, b in ipairs(group.bosses) do if b.enc == enc then boss = b end end
        if not boss then
            boss = ns.NewBoss(name, enc)
            boss.gone, boss.season = true, ns.Season()
            table.insert(group.bosses, boss)
        end
        GNAssignmentsDB.enc = enc
        ns.Change({ boss }, function() boss.gone = nil end)
    end
    local NSI = _G.NorthernSkyRaidTools
    local list = {}
    for enc, name in pairs(type(NSI) == "table" and type(NSI.BossNames) == "table" and NSI.BossNames or {}) do
        if not ns.GetBoss(nil, enc) then list[#list + 1] = { name, enc } end
    end
    for _, b in ipairs(group.bosses) do
        if b.gone and not (NSI and NSI.BossNames and NSI.BossNames[b.enc]) then list[#list + 1] = { b.name, b.enc } end
    end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    for _, b in ipairs(list) do root:CreateButton(b[1], function() add(b[1], b[2]) end) end
    root:CreateButton("By encounter ID", function()
        ns.Prompt("Encounter ID", "", function(v)
            local enc = tonumber(v)
            if not enc then return end
            ns.Prompt("Boss name", "", function(name) if name ~= "" then add(name, enc) end end)
        end)
    end)
end

-- The season of the selected boss.
function ns.Season()
    local boss = ns.GetBoss()
    return boss and ns.SeasonOf(boss) or 1
end

local lastBoss = {} -- season -> the boss that was open there
local function turnSeason(by)
    local db = GNAssignmentsDB
    local from = ns.Season()
    local season = ns.SEASONS[from + by]
    if not season then return end
    local bosses = ns.SeasonBosses(db.data.groups[db.group], from + by, true)
    if #bosses == 0 then ns.Print("All bosses of " .. season.name .. " were removed from this group.") return end
    lastBoss[from] = db.enc
    local old = ns.GetBoss(nil, lastBoss[from + by] or 0)
    db.enc = (old or bosses[1]).enc
    ns.BossPageTop()
    ns.Refresh()
end

local function bossMenu(boss)
    return function(root)
        root:CreateTitle(boss.name)
        root:CreateButton("Copy note", function()
            ns.ShowCopy("Copy the note", "Press Ctrl+C. Addons can't write to the clipboard themselves.", (ns.BuildNote(GNAssignmentsDB.group, boss)))
        end)
        root:CreateButton("Extra note text", function() showExtra(boss) end)
        root:CreateDivider()
        root:CreateButton("Rename", function()
            ns.Prompt("Boss name", boss.name, function(v) if v ~= "" then ns.Change({ boss }, function() boss.name = v end) end end)
        end)
        local flag = root:CreateButton("Your jobs")
        for _, f in ipairs({ { "Show every row", true }, { "Show none" } }) do
            flag:CreateButton(f[1], function()
                ns.Change({ boss }, function()
                    for _, section in ipairs(boss.sections) do
                        for _, line in ipairs(section.lines or {}) do line.job = f[2] end
                    end
                end)
            end)
        end
        for g, group in ipairs(GNAssignmentsDB.data.groups) do
            local target = g ~= GNAssignmentsDB.group and ns.GetBoss(g, boss.enc)
            if target then
                root:CreateButton(("Copy all boxes to %s"):format(group.name), function()
                    ns.Change({ target }, function()
                        local segments = ns.Segments(target)
                        for _, name in ipairs(ns.Segments(boss)) do if not ns.IndexOf(segments, name) then segments[#segments + 1] = name end end
                        for name, t in pairs(boss.starts or {}) do
                            target.starts = target.starts or {}
                            target.starts[name] = target.starts[name] or t
                        end
                        ns.CopySections(boss.sections, target)
                        target.segments = segments
                    end)
                    ns.Print(("Copied %d boxes to %s."):format(#boss.sections, group.name))
                end)
            end
        end
        root:CreateButton("|cffff6060Remove boss|r", function() ns.Change({ boss }, function() boss.gone = true end) end)
    end
end

local function groupMenu(root)
    local db = GNAssignmentsDB
    for g, group in ipairs(db.data.groups) do
        root:CreateRadio(group.name, function(v) return db.group == v end, function(v)
            db.group = v
            ns.Refresh()
        end, g)
    end
    if not ns.Editing() then return end
    root:CreateDivider()
    if #db.data.groups < ns.MAX_GROUPS then
        local add = root:CreateButton("Add G" .. (#db.data.groups + 1))
        add:CreateButton("Empty", function() ns.AddGroup() end)
        for g, group in ipairs(db.data.groups) do add:CreateButton("Copy of " .. group.name, function() ns.AddGroup(g) end) end
    end
    local group = db.data.groups[db.group]
    root:CreateButton("Rename " .. group.name, function()
        ns.Prompt("Group name", group.name, function(v)
            if v == "" then return end
            group.name = v:gsub("|", ""):sub(1, 20)
            ns.Touched({}, true)
        end)
    end)
    local last = db.data.groups[#db.data.groups]
    if #db.data.groups > 2 then
        root:CreateButton("|cffff6060Remove " .. last.name .. "|r", function()
            ns.WarnUnsaved(ns.AllBosses(#db.data.groups), function()
                ns.RemoveLastGroup()
                ns.Print(last.name .. " removed.")
            end, ("Remove %s and everything planned for it?"):format(last.name))
        end)
    end
end

local function buildMain()
    ui = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsFrame")
    ui:SetSize(WIDTH, HEIGHT)
    ui:SetPoint("CENTER")
    ui:SetFrameStrata("HIGH")
    ui:SetToplevel(true)
    ns.Movable(ui)
    ns.Fit(ui, WIDTH, HEIGHT)
    tinsert(UISpecialFrames, "GNAssignmentsFrame")
    ns.ui = ui
    local close = ns.CloseButton(ui, nil, 24)
    close:SetPoint("TOPRIGHT", -10, -12)

    ui.brand = ns.Label(ui, "GameFontNormal")
    ui.brand:SetPoint("TOPLEFT", 14, -17)
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local version = meta and meta(ADDON, "Version")
    ui.brand:SetText("GN Assignments" .. (version and "  |cff9aa4b8" .. version .. "|r" or ""))

    -- A line under the top bar.
    ui.rule = ui:CreateTexture(nil, "ARTWORK")
    ns.Paint(ui.rule, 0.3, 0.33, 0.42, 1)
    ui.rule:SetPoint("TOPLEFT", 8, -41)
    ui.rule:SetPoint("TOPRIGHT", -8, -41)
    ui.rule:SetHeight(1)

    ui.bossButtons = {}
    -- Difficulty, above the bosses.
    ui.diff = {}
    for i, d in ipairs({ { "Mythic", "M" }, { "Heroic", "H" } }) do
        local b = ns.Button(ui, d[1], (SIDE - 24) / 2, function()
            GNAssignmentsDB.data.difficulty = d[1]
            ns.Touched({}, true)
            ns.Refresh()
        end, "Difficulty of the plan: the note and the number of raid groups go by it.")
        b:SetPoint("TOPLEFT", 10 + (i - 1) * ((SIDE - 24) / 2 + 4), -78)
        b.value = d[1]
        ui.diff[i] = b
    end
    ui.group = ns.Button(ui, "", SIDE - 20, function(self) ns.Menu(self, groupMenu) end)
    ui.group:SetPoint("TOPLEFT", 10, -46)
    ui.title = ns.Label(ui, "GameFontNormalHuge")
    ui.title:SetPoint("TOPLEFT", SIDE + 10, -48)

    ui.tabs = {}
    for i, t in ipairs(TABS) do
        local b = ns.Button(ui, t[2], 102, function()
            GNAssignmentsDB.tab = t[1]
            ns.Refresh()
        end)
        b:SetPoint("TOPLEFT", 500 + (i - 1) * 106, -46)
        ui.tabs[t[1]] = b
    end
    ui.edit = ns.Button(ui, "Edit", 86, function()
        GNAssignmentsDB.edit = not GNAssignmentsDB.edit
        ns.Refresh()
    end, "While on, left-click works: fill rows from the roster, drag names, boxes, cooldowns and phases. Right-click menus always work.")
    ui.edit:SetPoint("TOPRIGHT", -40, -12)
    -- Every button sits in the top bar with Edit.
    local right = -132
    local function top(label, width, onClick, tooltip)
        local b = ns.Button(ui, label, width, onClick, tooltip)
        b:SetPoint("TOPRIGHT", right, -12)
        right = right - width - 6
        return b
    end
    ui.layout = top("Layout", 70, function(self) ns.Menu(self, layoutMenu) end, "Undo and layouts saved under a name.")
    ui.import = top("Import", 66, showWebImport, "Paste a plan or part of one: from the website, another raid leader or your own export.")
    ui.export = top("Export", 66, showWebExport, "Pick what to take along, then copy it for the website or another player.")
    ui.jobs = top("My jobs", 74, function() ns.ShowMyJobs() end, "A small window with only your own jobs on this boss.")
    ui.share = top("Share", 64, function(self) ns.Menu(self, shareMenu) end, "Needs raid leader or assistant.")
    ui.send = top("Send note", 100, sendNote, "Sends this boss's note through Northern Sky Raid Tools and shows everyone with this addon their own jobs. Needs raid leader or assistant.")
    ui.send:SetBackdropColor(0.12, 0.42, 0.22, 1)

    ui.pages = {}
    for _, t in ipairs(TABS) do
        local page = CreateFrame("Frame", nil, ui)
        page:SetPoint("TOPLEFT", SIDE + 8, -80)
        page:SetSize(WIDTH - SIDE - 18, HEIGHT - 122)
        ui.pages[t[1]] = page
    end
    ns.BuildBossPage(ui.pages.boss)
    ns.BuildTimelinePage(ui.pages.timeline)
    ns.BuildRosterPage(ui.pages.roster)
    ns.BuildPlayersPage(ui.pages.players)

    ui.empty = ns.Panel(ui, 0.11, 0.12, 0.16, 1)
    ui.empty:SetPoint("CENTER")
    ui.empty:SetSize(440, 170)
    local text = ns.Label(ui.empty, "GameFontHighlight", "CENTER")
    text:SetPoint("TOPLEFT", 20, -20)
    text:SetPoint("TOPRIGHT", -20, -20)
    text:SetText("No plan yet.\n\nIf someone else makes the plans, wait for them to share it.\nIf that's you, choose where to start.")
    local seed = ns.Button(ui.empty, "Import", 195, showWebImport, "If you were given the plan as text.")
    seed:SetPoint("BOTTOMLEFT", 20, 20)
    local blank = ns.Button(ui.empty, "Start blank", 195, startBlank, "Empty bosses. Add your players first, then build.")
    blank:SetPoint("BOTTOMRIGHT", -20, 20)

    ui.status = ns.Label(ui, "GameFontDisableSmall", "RIGHT")
    ui.status:SetPoint("BOTTOMRIGHT", -12, 18)

    ui.before = ns.Button(ui, "<", 20, function() turnSeason(-1) end)
    ui.before:SetPoint("BOTTOMLEFT", 10, 12)
    ui.after = ns.Button(ui, ">", 20, function() turnSeason(1) end)
    ui.after:SetPoint("BOTTOMLEFT", SIDE - 30, 12)
    ui.season = ns.Button(ui, "", SIDE - 64, function(self, mouse)
        if mouse == "RightButton" and ns.Editing() then ns.Menu(self, addBossMenu) end
    end)
    ui.season:RegisterForClicks("RightButtonUp")
    ui.season.text:SetFontObject("GameFontHighlightSmall")
    ui.season:SetPoint("BOTTOMLEFT", 32, 12)
    ns.Tooltip(ui.season, "Season", "The arrows switch between seasons. Right-click to add a boss that isn't listed or bring back a removed one.")
end

function ns.RefreshStatus()
    if not ui then return end
    local db = GNAssignmentsDB
    local text = db.data and ("Last change by %s"):format(db.by or "?") or ""
    if db.dirty and next(db.dirty) and ns.CanLead() then text = text .. "  |cffffb040not sent to the raid yet|r" end
    ui.status:SetText(text)
end

-- Can this player change the plan? Planners always can. Someone who only
-- received it has to press Edit first, so raiders don't change it by accident.
function ns.Editing() return GNAssignmentsDB.data and (GNAssignmentsDB.mine or GNAssignmentsDB.edit) and true or false end
-- Edit is on: everything the left mouse button changes. Right-click menus only need Editing.
function ns.Arranging() return GNAssignmentsDB.data and GNAssignmentsDB.edit and true or false end

function ns.Refresh()
    ns.RefreshMyJobs()
    ns.RefreshDiagram()
    if not ui or not ui:IsShown() then return end
    ns.ReadRaid()
    local db = GNAssignmentsDB
    for _, b in ipairs(ui.bossButtons) do b:Hide() end
    -- The open page stays up: hiding it would stop Play and close its windows.
    local open = db.data and (ui.pages[db.tab or "boss"] and db.tab or "boss")
    for id, page in pairs(ui.pages) do if id ~= open then page:Hide() end end
    ui.empty:SetShown(not db.data)
    for _, b in ipairs({ ui.before, ui.after, ui.season }) do b:SetShown(db.data ~= nil) end
    ui.share:SetAlpha(ns.CanLead() and 1 or 0.45)
    ui.send:SetAlpha(ns.CanLead() and 1 or 0.45)
    for _, b in ipairs({ ui.send, ui.export, ui.jobs, ui.share, ui.diff[1], ui.diff[2] }) do b:SetShown(db.data ~= nil) end
    for _, b in ipairs(ui.diff) do b:SetOn(db.data and db.data.difficulty == b.value) end
    ui.edit:SetShown(db.data ~= nil)
    ui.edit:SetOn(db.edit)
    ui.edit:SetText(db.edit and "Editing" or "Edit")
    ui.group:SetShown(db.data ~= nil)
    for _, b in pairs(ui.tabs) do b:SetShown(db.data ~= nil) end
    ns.RefreshStatus()
    if not db.data then
        ui.title:SetText("GN Assignments")
        return
    end
    if not ns.GetBoss() then ns.PickDefaults() end
    ui.group:SetText(db.data.groups[db.group].name .. "  |TInterface\\Buttons\\Arrow-Down-Up:12:12:0:-3|t")
    local n, season = 0, ns.Season()
    ui.season:SetText(ns.SEASONS[season].name)
    ui.before:SetAlpha(ns.SEASONS[season - 1] and 1 or 0.3)
    ui.after:SetAlpha(ns.SEASONS[season + 1] and 1 or 0.3)
    for _, boss in ipairs(ns.SeasonBosses(db.data.groups[db.group], season, true)) do
        do
            n = n + 1
            local index = n
            local b = ns.Pooled(ui.bossButtons, n, function()
                local created = ns.Button(ui, "", SIDE - 20, function(self, mouse)
                    if mouse == "RightButton" then
                        if ns.Editing() then ns.Menu(self, bossMenu(self.boss)) end
                        return
                    end
                    GNAssignmentsDB.enc = self.boss.enc
                    ns.BossPageTop()
                    ns.Refresh()
                end)
                created:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                created:SetPoint("TOPLEFT", 10, -108 - (index - 1) * 27)
                return created
            end)
            b.boss = boss
            b:SetText(#boss.sections > 0 and boss.name or "|cff909090" .. boss.name .. "|r")
            b:SetOn(boss.enc == db.enc)
        end
    end
    -- The season switcher sits under the last boss.
    local below = -108 - n * 27 - 4
    ui.before:ClearAllPoints() ui.before:SetPoint("TOPLEFT", 10, below)
    ui.season:ClearAllPoints() ui.season:SetPoint("TOPLEFT", 32, below)
    ui.after:ClearAllPoints() ui.after:SetPoint("TOPLEFT", SIDE - 30, below)
    local boss, group = ns.GetBoss()
    local tab = ui.pages[db.tab or "boss"] and db.tab or "boss"
    for id, b in pairs(ui.tabs) do b:SetOn(id == tab) end
    ui.title:SetText(boss and boss.name .. "  |cff9aa4b8" .. group.name .. "|r" or "No bosses")
    if not boss then ui.pages[tab]:Hide() return end
    ui.pages[tab]:Show()
    if tab == "boss" then ns.DrawBossPage(boss)
    elseif tab == "timeline" then ns.DrawTimelinePage(boss)
    elseif tab == "roster" then ns.DrawRosterPage(boss)
    else ns.DrawPlayersPage(boss) end
end

-- Roster events arrive in bursts.
function ns.RefreshSoon()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(1, function()
        refreshPending = false
        ns.Refresh()
    end)
end

function ns.Open()
    if not ui then buildMain() end
    ui:Show()
    ns.Refresh()
end

function ns.Toggle()
    if ui and ui:IsShown() then ui:Hide() else ns.Open() end
end

GNAssignments_OnCompartmentClick = function() ns.Toggle() end

SLASH_GNASSIGNMENTS1 = "/gna"
SlashCmdList["GNASSIGNMENTS"] = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "me" then
        if ns.GetBoss() then ns.ShowMyJobs() else ns.Print("No assignments yet.") end
    elseif msg == "send" then sendNote()
    elseif msg == "import" then ns.Open() showWebImport()
    else ns.Toggle() end
end
