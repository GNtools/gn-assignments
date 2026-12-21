-- Builds the Northern Sky Raid Tools note for a boss and sends it.
local ADDON, ns = ...

local function bareNames(line)
    local out = {}
    for i, name in ipairs(line.names) do out[i] = (ns.Base(name)) end
    return table.concat(out, " ")
end

-- Reads WoWUtils / NSRT reminder lines into timeline events. The text can hold
-- several bosses, each starting with an "EncounterID:" line; text without one
-- goes to `enc`. Lines that aren't reminders are kept as extra note text.
-- Replaces the cooldowns of every boss in the text.
-- Returns the number of bosses, reminders and bosses skipped as unknown.
function ns.ImportCooldowns(groupIndex, enc, text)
    text = ns.trim((text or ""):gsub("\r\n", "\n"):gsub("\r", "\n"))
    local blocks, order, current = {}, {}, enc
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local id = tonumber(line:match("EncounterID:(%d+)"))
        if id then current = id end
        if line ~= "" and not id and not line:match("^Name:[^;]+") then
            if not blocks[current] then
                blocks[current] = { events = {}, extra = {} }
                order[#order + 1] = current
            end
            local t, tag = line:match("time:(%-?%d*%.?%d+)"), line:match("tag:([^;]+)")
            local spell, say = tonumber(line:match("spellid:(%d+)") or ""), line:match("text:([^;]+)")
            if t and tag and (spell or say) then
                local event = { t = tonumber(t), ph = tonumber(line:match("ph:(%d*%.?%d+)") or "") or 1, names = {}, spell = spell, text = say and (say:gsub("|", "")) }
                for name in tag:gmatch("%S+") do event.names[#event.names + 1] = name end
                -- Sounds, colors and so on are passed through untouched.
                local rest = {}
                for field in line:gmatch("[^;]+") do
                    field = ns.trim(field)
                    local k = field:match("^(%a+):")
                    if k and k ~= "time" and k ~= "ph" and k ~= "tag" and k ~= "spellid" and k ~= "text" then rest[#rest + 1] = (field:gsub("|", "")) end
                end
                if #rest > 0 then event.x = table.concat(rest, ";") end
                table.insert(blocks[current].events, event)
            else
                table.insert(blocks[current].extra, line)
            end
        end
    end
    local bosses, skipped, reminders = {}, 0, 0
    for _, id in ipairs(order) do
        local boss = ns.GetBoss(groupIndex, id)
        if boss then bosses[#bosses + 1] = boss else skipped = skipped + 1 end
    end
    if #bosses > 0 then
        ns.Change(bosses, function()
            for _, boss in ipairs(bosses) do
                boss.events = blocks[boss.enc].events
                if #blocks[boss.enc].extra > 0 then boss.extra = table.concat(blocks[boss.enc].extra, "\n") end
                reminders = reminders + #boss.events
            end
        end)
    end
    return #bosses, reminders, skipped
end

local function number(v) return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", "")) end
local function plain(text) return (text:gsub("[;|\n]", " ")) end

-- One NSRT reminder per linked cast. Rows that say the same thing at the same
-- moment share a line.
function ns.LinkedReminders(boss, tl)
    tl = tl or ns.GetTimeline(boss)
    local out, byKey = {}, {}
    for _, section in ipairs(boss.sections) do
        for _, line in ipairs(section.lines or {}) do
            if line.links and not line.mute and #line.names > 0 then
                for _, link in ipairs(line.links) do
                    for _, t in ipairs(ns.LinkTimes(link, tl)) do
                        local text = ns.ReminderText(section, line)
                        -- sid and x: the row's own look, from its options window.
                        local spell = line.sid or link.spell
                        local k = table.concat({ link.ph, t, text, spell, line.lead or 8, line.x or "" }, "^")
                        local r = byKey[k]
                        if not r then
                            r = { t = t, ph = link.ph, text = text, spell = spell, lead = line.lead or 8, x = line.x, names = {}, has = {} }
                            byKey[k] = r
                            out[#out + 1] = r
                        end
                        for _, name in ipairs(line.names) do
                            name = (ns.Base(name))
                            if not r.has[name] then
                                r.has[name] = true
                                r.names[#r.names + 1] = name
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.ph ~= b.ph then return a.ph < b.ph end
        if a.t ~= b.t then return a.t < b.t end
        return a.text < b.text
    end)
    return out
end

-- Timeline cooldowns as NSRT reminders.
local function addEvents(out, from)
    local events = {}
    for i, e in ipairs(from) do events[i] = e end
    table.sort(events, function(a, b)
        if a.ph ~= b.ph then return a.ph < b.ph end
        return a.t < b.t
    end)
    for _, e in ipairs(events) do
        if not e.off and #e.names > 0 and ns.Remindable(e) then
            local names = {}
            for i, n in ipairs(e.names) do names[i] = (ns.Base(n)) end
            local text, x = ns.NoteParts(e)
            out[#out + 1] = ("time:%s;ph:%s;tag:%s;%s%s%s"):format(number(e.t), number(e.ph), table.concat(names, " "),
                text and "text:" .. plain(text) .. ";" or "", e.spell and ("spellid:%d;"):format(e.sid or e.spell) or "", x and x ~= "" and x .. ";" or "")
        end
    end
end

-- Our kick and soak blocks come first: NSRT stops reading at the first
-- "intend" / "transitionEnd", so these win over any copy in the extra text.
function ns.BuildNote(groupIndex, boss)
    local db = GNAssignmentsDB
    local name = boss.name .. " " .. db.data.groups[groupIndex].name
    local out = { ("EncounterID:%d;Name:%s;Difficulty:%s"):format(boss.enc, name, db.data.difficulty) }

    local function block(sectionType, first, last)
        local lines = {}
        for _, section in ipairs(boss.sections) do
            if section.type == sectionType then
                for _, line in ipairs(section.lines) do
                    if #line.names > 0 then
                        lines[#lines + 1] = bareNames(line)
                    elseif sectionType == "soakgroups" then
                        -- Soak groups count by position, so an empty one keeps its place.
                        lines[#lines + 1] = "-"
                    end
                end
            end
        end
        if #lines == 0 then return end
        out[#out + 1] = first
        for _, line in ipairs(lines) do out[#out + 1] = line end
        out[#out + 1] = last
    end
    block("kicks", "intstart", "intend")
    block("soakgroups", "transitionStart", "transitionEnd")

    for _, section in ipairs(boss.sections) do
        if section.type == "note" then
            out[#out + 1] = section.title
            for _, line in ipairs(section.lines) do
                if #line.names > 0 or line.note then
                    out[#out + 1] = (line.label and line.label .. " - " or "") .. bareNames(line) .. (line.note and " (" .. line.note .. ")" or "")
                end
            end
        end
    end

    for _, r in ipairs(ns.LinkedReminders(boss)) do
        out[#out + 1] = ("time:%s;ph:%s;tag:%s;text:%s;%sdur:%d;%s"):format(number(math.max(1, r.t)), number(r.ph), table.concat(r.names, " "), plain(r.text),
            r.spell > 0 and ("spellid:%d;"):format(r.spell) or "", r.lead, r.x and r.x .. ";" or "")
    end
    addEvents(out, boss.events)

    if boss.extra ~= "" then out[#out + 1] = boss.extra end
    return table.concat(out, "\n") .. "\n", name
end

---------------------------------------------------------------------------
-- Reminders a raider doesn't want to see. Only on their own screen: NSRT
-- skips them when it reads the note. A reminder is known by boss, phase,
-- time, text and spell, as the note writes them, so a moved one shows again.
---------------------------------------------------------------------------

local function trim(s) return s and (tostring(s):match("^%s*(.-)%s*$")) or "" end
function ns.ReminderKey(enc, ph, t, text, spell)
    return table.concat({ tostring(tonumber(enc) or 0), number(tonumber(ph) or 1), number(tonumber(t) or 0), trim(text), spell and tostring(tonumber(spell) or "") or "" }, "|")
end
function ns.ReminderHidden(key)
    local hidden = GNAssignmentsDB.hideRem
    return hidden and hidden[key] and true or false
end
function ns.HideReminder(key, hide)
    ns.HideReminders({ key }, hide)
end
function ns.HideReminders(keys, hide)
    local db = GNAssignmentsDB
    db.hideRem = db.hideRem or {}
    for _, key in ipairs(keys) do db.hideRem[key] = hide and true or nil end
    -- NSRT reads the note again, as it does when one comes in. Never in a pull.
    local NSI = _G.NorthernSkyRaidTools
    if type(NSI) == "table" and NSI.ProcessReminder and not NSI.EncounterID and not (IsEncounterInProgress and IsEncounterInProgress()) then
        pcall(NSI.ProcessReminder, NSI)
    end
end

-- What this boss's note reminds me of: { key, ph, t, spell, text }.
function ns.MyNoteReminders(boss)
    local out = {}
    local function mine(names)
        for _, n in ipairs(names) do if ns.IsMe(n) == "exact" then return true end end
    end
    for _, r in ipairs(ns.LinkedReminders(boss)) do
        if mine(r.names) then
            out[#out + 1] = { key = ns.ReminderKey(boss.enc, r.ph, math.max(1, r.t), plain(r.text), r.spell > 0 and r.spell or nil), ph = r.ph, t = r.t, spell = r.spell > 0 and r.spell or nil, text = r.text }
        end
    end
    for _, e in ipairs(boss.events) do
        if not e.off and #e.names > 0 and ns.Remindable(e) and mine(e.names) then
            out[#out + 1] = { key = ns.EventKey(boss, e), ph = e.ph, t = e.t, spell = e.sid or e.spell, text = ns.EventLabel(e) }
        end
    end
    table.sort(out, function(a, b)
        if a.ph ~= b.ph then return a.ph < b.ph end
        return a.t < b.t
    end)
    return out
end
function ns.EventKey(boss, e)
    local text = ns.NoteParts(e)
    return ns.ReminderKey(boss.enc, e.ph, e.t, text and plain(text), e.sid or e.spell)
end

-- NSRT adds the note's reminders one at a time through AddToReminder.
function ns.HookNSRT()
    local NSI = _G.NorthernSkyRaidTools
    if type(NSI) ~= "table" or type(NSI.AddToReminder) ~= "function" or ns.hookedNSRT then return end
    ns.hookedNSRT = true
    local add = NSI.AddToReminder
    NSI.AddToReminder = function(self, info, ...)
        local hidden = GNAssignmentsDB and GNAssignmentsDB.hideRem
        if hidden and next(hidden) and type(info) == "table"
            and hidden[ns.ReminderKey(info.encID, info.phase, info.time, info.text, info.spellID)] then
            return
        end
        return add(self, info, ...)
    end
end

-- WoW blocks addon messages during encounters, M+ and similar.
function ns.CommsBlocked()
    return (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) and true or false
end

function ns.CanLead()
    return IsInRaid() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) and true or false
end

-- Returns "sent", "lead" (only the leader or an assistant may), "copy" (NSRT not usable)
-- or "blocked".
function ns.SendNote(groupIndex, boss)
    local text, name = ns.BuildNote(groupIndex, boss)
    if ns.CommsBlocked() then return "blocked", text end
    if not ns.CanLead() then return "lead", text end
    local NSI = _G.NorthernSkyRaidTools
    if type(NSI) ~= "table" or not (NSI.ImportReminder and NSI.Broadcast and NSI.SetReminder) then
        return "copy", text
    end
    -- name, text, make active, personal note?, overwrite the same name, difficulty
    local ok, err = pcall(NSI.ImportReminder, NSI, name, text, true, false, true, GNAssignmentsDB.data.difficulty)
    if not ok then
        ns.Print("NSRT did not accept the note: " .. tostring(err))
        return "copy", text
    end
    ok, err = pcall(NSI.Broadcast, NSI, "NSI_REM_SHARE", "RAID", text, nil, true)
    if not ok then
        ns.Print("NSRT could not send the note: " .. tostring(err))
        return "copy", text
    end
    ns.SendShowBoss(groupIndex, boss)
    return "sent", text
end

---------------------------------------------------------------------------
-- Personal reminders. NSRT keeps one personal note per boss next to the shared
-- one and shows both, so the raid's note never replaces this one.
---------------------------------------------------------------------------

-- The lines of a note that are for this boss, without its header.
local function bodyFor(text, enc)
    local out, current = {}, enc
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local id = tonumber(line:match("EncounterID:(%d+)"))
        if id then current = id
        elseif line ~= "" and current == enc and not line:match("^Name:[^;]+") then out[#out + 1] = line end
    end
    return out
end

function ns.PersonalNote(boss, other)
    local mine = ns.Personal(boss)
    local name = ("%s %s GN"):format(mine.name, (UnitName("player")))
    local out = { ("EncounterID:%d;Name:%s;Difficulty:%s"):format(mine.enc, name, GNAssignmentsDB.data.difficulty) }
    -- Every character gets its own note with its own reminders.
    local events = {}
    for _, e in ipairs(mine.events) do
        for _, n in ipairs(e.names) do
            if ns.Key(n) == UnitName("player"):lower() then
                events[#events + 1] = e
                break
            end
        end
    end
    addEvents(out, events)
    local any = #out > 1
    for _, line in ipairs(other and bodyFor(other, mine.enc) or {}) do out[#out + 1] = line end
    return table.concat(out, "\n") .. "\n", name, any
end

-- Returns false when NSRT can't take it now.
local function sendPersonal(NSI, boss, saved)
    local saves = _G.NSRT
    local difficulty = GNAssignmentsDB.data.difficulty
    local _, name, some = ns.PersonalNote(boss)
    if not some and not saved.full then return end
    local full = name .. " - " .. difficulty
    local active = NSI:GetPersonalReminderForEncounter(boss.enc)
    -- A personal note made in NSRT itself stays, and its lines come along in ours.
    if some and active and active ~= full and active ~= saved.full and saves.PersonalReminders[active] then
        if saved.join ~= active then ns.Print(("Your own NSRT note \"%s\" stays and is used together with your reminders here."):format(active)) end
        saved.join = active
    end
    local other = saved.join and saves.PersonalReminders[saved.join]
    if not other then saved.join = nil end
    local text, _, any = ns.PersonalNote(boss, other)
    if saved.full and (saved.full ~= full or not any) then NSI:RemoveReminder(saved.full, true) end
    if any then
        NSI:ImportReminder(name, text, true, true, true, difficulty)
        saved.full = full
        if NSI:GetPersonalReminderForEncounter(boss.enc) == full then saved.told = nil
        elseif not saved.told then
            saved.told = true
            ns.Print(("NSRT uses your note for this spec on %s instead of your reminders here. Remove the spec from that note in NSRT to get both."):format(boss.name))
        end
    else
        if saved.full and saved.join then NSI:SetReminder(saved.join, true) end
        saved.full, saved.join = nil, nil
    end
end

local personalTimer
function ns.SendPersonal()
    local NSI = _G.NorthernSkyRaidTools
    if not GNAssignmentsDB.data then return end
    if type(NSI) ~= "table" or type(_G.NSRT) ~= "table" or type(_G.NSRT.PersonalReminders) ~= "table"
        or not (NSI.ImportReminder and NSI.SetReminder and NSI.RemoveReminder and NSI.GetPersonalReminderForEncounter) then return end
    local sent = ns.SentReminders()
    for enc, reminders in pairs(ns.MyReminders()) do
        local saved = sent[enc] or {}
        if saved.sent ~= reminders.rev then
            if InCombatLockdown() or IsEncounterInProgress and IsEncounterInProgress() then return ns.SendPersonalSoon(5) end
            local boss = ns.GetBoss(nil, enc)
            for g in ipairs(GNAssignmentsDB.data.groups) do boss = boss or ns.GetBoss(g, enc) end
            if boss then
                sent[enc], saved.sent = saved, reminders.rev
                local ok, err = pcall(sendPersonal, NSI, boss, saved)
                if not ok then ns.Print("NSRT did not accept your own reminders: " .. tostring(err)) end
            end
        end
    end
end

-- A moment later, so a row of changes is written once.
function ns.SendPersonalSoon(wait)
    if personalTimer then personalTimer:Cancel() end
    personalTimer = C_Timer.NewTimer(wait or 1, function()
        personalTimer = nil
        ns.SendPersonal()
    end)
end

---------------------------------------------------------------------------
-- Playing the timeline: what NSRT would show this character in the fight.
---------------------------------------------------------------------------

-- The shared note as the plan is now, and the personal note that would be active.
function ns.PlayNotes(groupIndex, boss)
    local shared = ns.BuildNote(groupIndex, boss)
    local NSI, saves = _G.NorthernSkyRaidTools, type(_G.NSRT) == "table" and _G.NSRT.PersonalReminders or {}
    local saved = ns.SentReminders()[boss.enc] or {}
    local active = type(NSI) == "table" and NSI.GetPersonalReminderForEncounter and NSI:GetPersonalReminderForEncounter(boss.enc)
    if active == saved.full then active = nil end
    if saved.told and active and saves[active] then return shared, saves[active] end
    local other = saved.join or active
    return shared, (ns.PersonalNote(boss, other and saves[other]))
end

-- Lets NSRT read both notes, with its own rules and this user's settings, and
-- then puts back what it had. Returns its reminders as { at, ends, info } in
-- fight time, or nil and why there are none.
function ns.PlayReminders(groupIndex, boss, tl)
    local NSI = _G.NorthernSkyRaidTools
    if type(NSI) ~= "table" or not (NSI.ProcessReminder and NSI.DisplayReminder and NSI.HideAllReminders) then
        return nil, "Northern Sky Raid Tools isn't loaded, so only the line moves and no reminders show."
    end
    if NSI.IsUsingTLReminders and NSI:IsUsingTLReminders() then
        return nil, "NSRT is set to show reminders through TimelineReminders, so only the line moves here."
    end
    local shared, own = ns.PlayNotes(groupIndex, boss)
    local had, reminder, personal = NSI.ProcessedReminder, NSI.Reminder, NSI.PersonalReminder
    NSI.Reminder, NSI.PersonalReminder = shared, own
    local ok, err = pcall(NSI.ProcessReminder, NSI)
    local read = ok and NSI.ProcessedReminder and NSI.ProcessedReminder[boss.enc] or {}
    NSI.Reminder, NSI.PersonalReminder = reminder, personal
    local back = pcall(NSI.ProcessReminder, NSI)
    if not had or not back then NSI.ProcessedReminder = had end
    if not ok then return nil, "NSRT could not read the plan: " .. tostring(err) end
    local out = {}
    for _, p in ipairs(tl.phases) do
        for _, info in ipairs(read[p.ph] or {}) do
            local dur = info.dur or 8
            -- NSRT drops what hasn't started when a phase ends.
            if not p.ends or info.time - dur < p.ends then
                out[#out + 1] = { at = p.at + math.max(0, info.time - dur), ends = p.at + math.max(info.time, dur), info = info }
            end
        end
    end
    if #out == 0 then
        return out, _G.NSRT.ReminderSettings.enabled == false and "Reminders are turned off in NSRT, so none show."
            or ("Nothing on this boss is assigned to %s, so only the line moves."):format((UnitName("player")))
    end
    return out
end
