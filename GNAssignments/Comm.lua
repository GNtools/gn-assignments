-- Sharing between raiders who have the addon.
local ADDON, ns = ...
local AceComm = LibStub("AceComm-3.0")
local PREFIX = "GNASSIGN"

local function encode(payload)
    local packed = C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(payload), Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize)
    return C_EncodingUtil.EncodeBase64(packed)
end

local function decode(text)
    local ok, payload = pcall(function()
        return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(text), Enum.CompressionMethod.Deflate))
    end)
    if ok and type(payload) == "table" then return payload end
end

local function send(payload, channel, callback)
    AceComm:SendCommMessage(PREFIX, encode(payload), channel, nil, "NORMAL", callback)
end

-- The plan as text for the browser page. It gets names for spell IDs, every boss's
-- phases and casts and the pictures its diagrams can use, because a browser can't
-- ask the game.
-- A text without the whole plan starts differently, so that versions before 2.8
-- refuse it instead of taking the rest as deleted.
-- parts: see ns.PARTS. Without it, everything that is shared. Returns nil for nothing.
local WEB, PARTIAL = "GNW1:", "GNW2:"
function ns.WebExport(parts)
    parts = parts or { assign = true, group = true, roster = true }
    if not next(parts) then return end
    local all = ns.WholePlan(parts)
    local data = all and GNAssignmentsDB.data or (parts.assign or parts.group or parts.roster) and ns.PartOf(GNAssignmentsDB.data, parts) or nil
    local out = { data = data, parts = CopyTable(parts), made = time(), spells = {}, cds = {}, times = {}, casts = {}, art = {} }
    local function spell(id) if id and id > 0 then out.spells[tostring(id)] = ns.SpellName(id) end end
    if parts.personal then
        out.personal = {}
        for enc, mine in pairs(ns.MyReminders()) do
            -- A boss without any must not empty the other side's.
            if #mine.events > 0 or mine.rows and #mine.rows > 0 then out.personal[tostring(enc)] = { events = mine.events, rows = mine.rows } end
            for _, e in ipairs(mine.events) do spell(e.spell) end
            for _, row in ipairs(mine.rows or {}) do for _, id in ipairs(row.spells) do spell(id) end end
        end
    end
    local planned = parts.assign or parts.group -- the rest only needs names
    for class, list in pairs(planned and ns.cooldowns or {}) do
        out.cds[class] = {}
        for i, s in ipairs(list) do
            out.cds[class][i] = s[1]
            spell(s[1])
        end
    end
    for _, group in ipairs(planned and data.groups or {}) do
        for _, boss in ipairs(group.bosses) do
            for _, e in ipairs(boss.events) do spell(e.spell) end
            for _, row in ipairs(boss.rows or {}) do for _, id in ipairs(row.spells) do spell(id) end end
            for _, section in ipairs(boss.sections) do
                for _, o in ipairs(section.pic and section.pic.objs or {}) do if o.k == "icon" then spell(o.n) end end
            end
            local id = tostring(boss.enc)
            if not out.casts[id] then
                local plain = { enc = boss.enc, events = {}, custom = {} }
                local tl = ns.GetTimeline(plain)
                out.casts[id] = {}
                for i, a in ipairs(tl.abilities) do
                    spell(a.spell)
                    local c, at = a.color or { 0.7, 0.7, 0.7 }, {}
                    for n, t in ipairs(a.times) do at[n] = { n = n, t = t } end
                    out.casts[id][i] = { spell = a.spell, name = a.name, ph = a.ph, of = #at, at = at, color = { c[1], c[2], c[3] }, dur = a.dur, cast = a.cast, less = not a.important or nil }
                end
                if tl.source then
                    out.times[id] = {}
                    for i, p in ipairs(tl.stops) do out.times[id][i] = { ph = p.ph, at = p.at, finish = p.finish } end
                end
                local creatures, spells = ns.BossIcons(plain)
                local art = { npcs = {}, spells = {} }
                for i, c in ipairs(creatures) do art.npcs[i] = { n = c.display, text = c.name } end
                for i, s in ipairs(spells) do
                    art.spells[i] = s.id
                    out.spells[tostring(s.id)] = ns.SpellName(s.id) or s.name
                end
                out.art[id] = art
            end
        end
    end
    local packed = C_EncodingUtil.CompressString(C_EncodingUtil.SerializeJSON(out), Enum.CompressionMethod.Gzip, Enum.CompressionLevel.OptimizeForSize)
    return (all and WEB or PARTIAL) .. C_EncodingUtil.EncodeBase64(packed)
end

-- Returns a clean plan and { parts, personal = encounter -> { events, rows } }, or
-- nothing. A text with only the user's own reminders has no plan.
function ns.WebImport(text)
    text = text:gsub("%s", "")
    local kind = text:sub(1, #WEB)
    if kind ~= WEB and kind ~= PARTIAL then return end
    local ok, payload = pcall(function()
        return C_EncodingUtil.DeserializeJSON(C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(text:sub(#WEB + 1)), Enum.CompressionMethod.Gzip))
    end)
    if not ok or type(payload) ~= "table" then return end
    local info = { parts = {}, personal = {} }
    for _, part in ipairs(ns.PARTS) do
        -- Before 2.8 it was always the whole plan.
        if type(payload.parts) == "table" then info.parts[part[1]] = payload.parts[part[1]] == true or nil
        elseif kind == WEB and part[1] ~= "personal" then info.parts[part[1]] = true end
    end
    local data
    if info.parts.assign or info.parts.group or info.parts.roster then
        data = ns.CleanData(payload.data)
        if not data then return end
    end
    for enc, mine in pairs(info.parts.personal and type(payload.personal) == "table" and payload.personal or {}) do
        local clean = type(mine) == "table" and tonumber(enc) and ns.CleanBoss({ enc = tonumber(enc), events = mine.events, rows = mine.rows })
        if clean then info.personal[clean.enc] = { events = clean.events, rows = clean.rows } end
    end
    if not next(info.parts) then return end
    return data, info
end

-- Raid rank of a sender: 2 leader, 1 assistant, 0 member, nil not in the raid.
local function raidRank(sender)
    local short = Ambiguate(sender, "none")
    for i = 1, GetNumGroupMembers() do
        local name, rank = GetRaidRosterInfo(i)
        if name and not (issecretvalue and issecretvalue(name)) and Ambiguate(name, "none") == short then return rank end
    end
end

-- Sends the whole plan to the raid. Returns true, or false and the reason.
function ns.ShareData(quiet)
    local db = GNAssignmentsDB
    if not db.data then return false, "There is no plan to share yet." end
    if ns.CommsBlocked() then return false, "WoW is blocking addon messages right now. Try again when the pull is over." end
    if not ns.CanLead() then return false, "You need to be raid leader or assistant to share with the raid." end
    db.mine, db.dirty = true, nil
    send({ t = "DATA", data = db.data, by = db.by }, "RAID", function(_, sent, total)
        if sent == total and not quiet then ns.Print("Plan shared with the raid.") end
    end)
    if ns.RefreshStatus then ns.RefreshStatus() end
    return true
end

local function sendBoss(group, boss)
    send({ t = "BOSS", id = GNAssignmentsDB.data.id, group = group, boss = boss, by = UnitName("player") }, "RAID")
end

-- Sends what changed since the last share. Returns false when it has to wait.
function ns.ShareChanges()
    local db = GNAssignmentsDB
    if not db.data or not db.dirty or not next(db.dirty) then return true end
    if not ns.CanLead() or ns.CommsBlocked() then return false end
    if db.dirty.all then return (ns.ShareData(true)) end
    local dirty = db.dirty
    db.dirty = nil
    for g, group in ipairs(db.data.groups) do
        for _, boss in ipairs(group.bosses) do
            if dirty[g .. ":" .. boss.enc] then sendBoss(g, boss) end
        end
    end
    ns.RefreshStatus()
    return true
end

-- Live sharing: a few seconds after the last edit.
local shareTimer
function ns.ShareSoon()
    if not GNAssignmentsDB.live then return end
    if shareTimer then shareTimer:Cancel() end
    shareTimer = C_Timer.NewTimer(3, function()
        shareTimer = nil
        ns.ShareChanges()
    end)
end

-- Opens this boss for everyone who has the addon, with its latest version.
function ns.SendShowBoss(groupIndex, boss)
    if not ns.CanLead() or ns.CommsBlocked() then return end
    ns.ShareChanges()
    sendBoss(groupIndex, boss)
    send({ t = "SHOW", id = GNAssignmentsDB.data.id, group = groupIndex, enc = boss.enc }, "RAID")
end

-- Tells others who set the groups after a kill that it's being done.
function ns.SendSorting()
    if not ns.CommsBlocked() then send({ t = "SORT" }, "RAID") end
end

local function newest(data)
    local rev = data and math.max(data.playersRev, data.orderRev or 0) or 0
    for _, group in ipairs(data and data.groups or {}) do
        for _, boss in ipairs(group.bosses) do rev = math.max(rev, boss.rev) end
    end
    return rev
end

local lastRequest = -60
local function requestData()
    if IsInRaid() and not ns.CommsBlocked() and GetTime() - lastRequest > 20 then
        lastRequest = GetTime()
        send({ t = "REQ", id = GNAssignmentsDB.data and GNAssignmentsDB.data.id, rev = newest(GNAssignmentsDB.data) }, "RAID")
    end
end

local function byName(payload) return type(payload.by) == "string" and payload.by:gsub("|", ""):sub(1, 60) or "?" end

local showWhenReady
local function show(group, enc)
    if not ns.GetBoss(group, enc) then return end
    GNAssignmentsDB.group, GNAssignmentsDB.enc = group, enc
    ns.Refresh()
    ns.JobsFromNote()
end

local function accept(payload, data)
    ns.SetData(data, byName(payload), false)
    ns.Print(("Assignments updated (from %s)."):format(GNAssignmentsDB.by))
    ns.CheckMySpots()
    if showWhenReady and showWhenReady.id == data.id then show(showWhenReady.group, showWhenReady.enc) end
    showWhenReady = nil
end


-- Someone who also edits keeps their own newer bosses; everyone else follows
-- whoever leads the raid.
local function isEditor() return GNAssignmentsDB.mine and ns.CanLead() end

local replyTimer
function ns.OnComm(_, text, channel, sender)
    if Ambiguate(sender, "none") == UnitName("player") then return end
    local payload = decode(text)
    if not payload then return end
    local db = GNAssignmentsDB
    -- Plans only count from the raid leader or an assistant.
    if channel ~= "RAID" then return end
    local leads = (raidRank(sender) or 0) >= 1

    if payload.t == "DATA" then
        local data = ns.CleanData(payload.data)
        if not data or not leads then return end
        local same = db.data and db.data.id == data.id
        if same and replyTimer then
            replyTimer:Cancel()
            replyTimer = nil
        end
        if same and isEditor() then
            ns.Merge(data)
            ns.Print(("Plan merged with %s's, newest version of each boss kept."):format(byName(payload)))
            ns.CheckMySpots()
        elseif db.data and db.mine and not same then
            ns.WarnUnsaved(ns.AllBosses(), function() accept(payload, data) end, ("%s shared a raid plan. Replace yours?"):format(Ambiguate(sender, "none")))
        else
            accept(payload, data)
        end
    elseif payload.t == "BOSS" and leads then
        local boss, group = ns.CleanBoss(payload.boss), payload.group
        if not boss or type(group) ~= "number" then return end
        if not db.data or db.data.id ~= payload.id or not db.data.groups[group] then
            if not db.mine or db.data and db.data.id == payload.id then requestData() end
            return
        end
        if ns.MergeBoss(group, boss, isEditor()) then
            db.by = byName(payload)
            ns.Refresh()
            ns.CheckMySpots()
        end
    elseif payload.t == "SHOW" and leads then
        local group, enc = tonumber(payload.group), tonumber(payload.enc)
        if not db.data or db.data.id ~= payload.id then
            showWhenReady = { id = payload.id, group = group, enc = enc }
        elseif group and enc then
            show(group, enc)
        end
    elseif payload.t == "SORT" and leads then
        ns.OthersSort()
    elseif payload.t == "REQ" and db.data and db.mine and ns.CanLead() and not replyTimer
        and (payload.id ~= db.data.id or (tonumber(payload.rev) or 0) < newest(db.data)) then
        -- One reply serves everyone who joined in the last few seconds. The
        -- leader answers first; assistants only if the leader didn't.
        replyTimer = C_Timer.NewTimer(UnitIsGroupLeader("player") and 4 or 12, function()
            replyTimer = nil
            ns.ShareData(true)
        end)
    end
end
AceComm:RegisterComm(PREFIX, function(...) ns.OnComm(...) end)

-- Version 1 kept pasted cooldowns apart from the plan.
local function upgradeSaved(db)
    local cds = db.cds
    db.cds, db.stamp, db.sharedStamp = nil, nil, nil
    db.classSpells = nil -- from 2.9.2, which read each class's spells in the raid
    if not db.data then return end
    -- New in 2.2: roles. Planners pass theirs on with the next share.
    local changed = ns.FillRoles(db.data)
    ns.Upgrade(db.data)
    ns.FillBosses(db.data)
    if changed and db.mine then
        db.data.playersRev = math.max(GetServerTime(), db.data.playersRev + 1)
        db.dirty = db.dirty or {}
        db.dirty.all = true
    end
    for g, bosses in pairs(cds or {}) do
        for enc, text in pairs(bosses) do ns.ImportCooldowns(g, enc, text) end
    end
end

local wasInRaid
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("ENCOUNTER_END")
frame:SetScript("OnEvent", function(_, event, arg1, _, _, _, killed)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        if not (ns.Panel and ns.GetTimeline and ns.DrawDiagram and ns.ShowMyJobs) then
            -- Updated while WoW was running: a reload doesn't load newly added files.
            -- Leave the saved plan alone until the restart.
            frame:UnregisterAllEvents()
            local function restart() ns.Print("The addon was updated. Close WoW completely and start it again.") end
            ns.OnComm = function() end
            SlashCmdList["GNASSIGNMENTS"], ns.Toggle = restart, restart
            C_Timer.After(5, restart)
            return
        end
        GNAssignmentsDB = GNAssignmentsDB or {}
        if GNAssignmentsDB.live == nil then GNAssignmentsDB.live = true end
    elseif event == "ENCOUNTER_END" then
        -- Edits made during the pull couldn't be sent then.
        if GNAssignmentsDB.live then C_Timer.After(4, ns.ShareChanges) end
        if killed == 1 then ns.BossKilled(arg1) end
    else
        if event == "PLAYER_LOGIN" then
            ns.RebuildNames()
            upgradeSaved(GNAssignmentsDB)
            ns.RebuildNames()
            ns.PickDefaults()
            ns.SendPersonalSoon(10)
            ns.HookNSRT()
        end
        local inRaid = IsInRaid()
        if inRaid and not wasInRaid then C_Timer.After(8, requestData) end
        wasInRaid = inRaid
        if event == "GROUP_ROSTER_UPDATE" and ns.RefreshSoon then ns.RefreshSoon() end
    end
end)
