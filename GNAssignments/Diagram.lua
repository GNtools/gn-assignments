-- Diagrams: drawing them anywhere, and the window to build them in.
-- A diagram is a list of objects on a canvas 1000 units wide. "row" objects point
-- at an assignment row and always show whoever is in it, so a diagram never goes
-- out of date when the assignment changes.
local ADDON, ns = ...

ns.colors = {
    { 1, 1, 1 }, { 0.9, 0.15, 0.15 }, { 1, 0.55, 0.1 }, { 1, 0.9, 0.2 }, { 0.25, 0.85, 0.35 }, { 0.25, 0.6, 1 }, { 0.65, 0.3, 0.95 }, { 0.05, 0.05, 0.05 },
}
local COLOR_NAMES = { "White", "Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Black" }
local COLORED = { disc = true, ring = true, box = true, cone = true, arrow = true, num = true, text = true }
local TURNS = { box = true, cone = true, mark = true, boss = true, icon = true }
local SHAPES = { disc = true, ring = true, box = true, cone = true, arrow = true }
local SIDE, CANVAS_W, CANVAS_H = 196, 900, 600 -- the window's tools and its picture
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

---------------------------------------------------------------------------
-- What the Dungeon Journal knows about a boss: its creatures and its spells
---------------------------------------------------------------------------

local journal = {} -- encounter ID -> { creatures = { { name, display } }, spells = { { id, name, icon } } }

local function readJournal(enc)
    local found, root
    local old, tiers = EJ_GetCurrentTier(), EJ_GetNumTiers()
    for tier = tiers, math.max(1, tiers - 1), -1 do
        EJ_SelectTier(tier)
        local i = 1
        local instance = EJ_GetInstanceByIndex(i, true)
        while instance and not found do
            local k = 1
            local name, _, id, section, _, _, encounter = EJ_GetEncounterInfoByIndex(k, instance)
            while name do
                if encounter == enc then
                    found, root = id, section
                    break
                end
                k = k + 1
                name, _, id, section, _, _, encounter = EJ_GetEncounterInfoByIndex(k, instance)
            end
            i = i + 1
            instance = EJ_GetInstanceByIndex(i, true)
        end
        if found then break end
    end
    if old then EJ_SelectTier(old) end
    if not found then return end
    local out = { creatures = {}, spells = {} }
    for i = 1, 12 do
        local _, name, _, display = EJ_GetCreatureInfo(i, found)
        if not name then break end
        if display and display > 0 then table.insert(out.creatures, { name = name, display = display }) end
    end
    local left = 300
    local function walk(section)
        while section and section > 0 and left > 0 do
            left = left - 1
            local info = C_EncounterJournal.GetSectionInfo(section)
            if not info then return end
            if info.spellID and info.spellID > 0 and info.abilityIcon then
                table.insert(out.spells, { id = info.spellID, name = info.title or "?", icon = info.abilityIcon })
            end
            walk(info.firstChildSectionID)
            section = info.siblingSectionID
        end
    end
    walk(root)
    return out
end

-- The journal's creatures and spells, plus the spells on the timeline. One entry
-- per icon, since two spells with the same icon look the same on a picture.
function ns.BossIcons(boss)
    if not journal[boss.enc] then
        local ok, result = pcall(readJournal, boss.enc)
        journal[boss.enc] = ok and result or nil
    end
    local from = journal[boss.enc] or { creatures = {}, spells = {} }
    local spells, seen = {}, {}
    local function add(id, name, icon)
        if id > 0 and icon and not seen[icon] then
            seen[icon] = true
            spells[#spells + 1] = { id = id, name = name }
        end
    end
    for _, a in ipairs(ns.GetTimeline(boss).abilities) do add(a.spell, a.name, ns.SpellIcon(a.spell)) end
    for _, spell in ipairs(from.spells) do add(spell.id, spell.name, spell.icon) end
    return from.creatures, spells
end

-- The round portrait the Dungeon Journal shows.
local function portrait(texture, display)
    texture:SetTexCoord(0, 1, 0, 1)
    if not (SetPortraitTextureFromCreatureDisplayID and pcall(SetPortraitTextureFromCreatureDisplayID, texture, display)) then
        texture:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function pool(canvas, kind, i, create)
    canvas.pools = canvas.pools or {}
    canvas.pools[kind] = canvas.pools[kind] or {}
    return ns.Pooled(canvas.pools[kind], i, create)
end

local function drawBackground(canvas, pic, scale)
    if not canvas.bg then
        canvas.bg = CreateFrame("Frame", nil, canvas)
        canvas.base = canvas:CreateTexture(nil, "BACKGROUND")
        canvas.base:SetAllPoints()
    end
    canvas.bg:SetFrameLevel(canvas:GetFrameLevel() + 1)
    canvas.base:SetColorTexture(0.07, 0.09, 0.11, 1)
    for _, t in ipairs(canvas.pools and canvas.pools.tiles or {}) do t:Hide() end
    local count = 0
    local function tile(x, y, w, h)
        count = count + 1
        local t = pool(canvas, "tiles", count, function() return canvas.bg:CreateTexture(nil, "BACKGROUND") end)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", x, -y)
        t:SetSize(w, h)
        return t
    end
    local width = 1000 * (pic.z or 1) * scale
    canvas.bg:ClearAllPoints()
    canvas.bg:SetPoint("TOPLEFT", (pic.bx or 0) * scale, -(pic.by or 0) * scale)
    canvas.bg:SetSize(width, width)
    local image, map = ns.images[pic.bg], tonumber(pic.bg:match("^map:(%d+)$"))
    if image then
        tile(0, 0, width, width * image.h / image.w):SetTexture(ns.MEDIA .. pic.bg .. ".png")
    elseif map and C_Map and C_Map.GetMapArtLayers then
        local ok, layers = pcall(C_Map.GetMapArtLayers, map)
        local ok2, textures = pcall(C_Map.GetMapArtLayerTextures, map, 1)
        local layer = ok and layers and layers[1]
        if layer and ok2 and textures then
            local k = width / layer.layerWidth
            local across = math.ceil(layer.layerWidth / layer.tileWidth)
            for i, file in ipairs(textures) do
                tile(((i - 1) % across) * layer.tileWidth * k, math.floor((i - 1) / across) * layer.tileHeight * k, layer.tileWidth * k, layer.tileHeight * k):SetTexture(file)
            end
        end
    elseif pic.bg == "grid" then
        for i = 1, 9 do tile(i * 100 * scale, 0, 1, pic.h * scale):SetColorTexture(1, 1, 1, 0.12) end
        for i = 1, math.floor((pic.h - 1) / 100) do tile(0, i * 100 * scale, 1000 * scale, 1):SetColorTexture(1, 1, 1, 0.12) end
    end
end

local function newItem(canvas)
    local f = CreateFrame("Frame", nil, canvas)
    f.back = f:CreateTexture(nil, "BACKGROUND")
    f.back:SetAllPoints()
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.line = f:CreateLine(nil, "ARTWORK")
    f.head = f:CreateTexture(nil, "ARTWORK")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetJustifyH("CENTER")
    return f
end

-- Draws one object into an item frame. Everything with a size limit is measured as
-- in the window and then shrunk (k), so a small picture looks exactly like the big one.
local function drawItem(f, canvas, boss, o, scale, editing)
    local px, py, s = o.x * scale, o.y * scale, o.s * scale
    local c = ns.colors[o.c or 1] or ns.colors[1]
    local big = canvas.big or scale
    local k = scale / big
    local function setFont(units, least) f.text:SetFont(FONT, math.max(1, math.max(least or 7, math.min(64, units * big)) * k), "OUTLINE") end
    f.back:SetColorTexture(0, 0, 0, 0)
    f.tex:Hide()
    f.line:Hide()
    f.head:Hide()
    f.text:SetText("")
    f.text:ClearAllPoints()
    f.text:SetPoint("CENTER")
    f.tex:ClearAllPoints()
    f.tex:SetAllPoints()
    f.tex:SetRotation(0)
    f.tex:SetTexCoord(0, 1, 0, 1)
    f.tex:SetVertexColor(1, 1, 1, 1)
    f:ClearAllPoints()

    local function place(w, h)
        f:SetSize(w, h)
        f:SetPoint("CENTER", canvas, "TOPLEFT", px, -py)
    end
    local function picture(file)
        f.tex:SetTexture(file)
        f.tex:Show()
    end

    if o.r and TURNS[o.k] then f.tex:SetRotation(-math.rad(o.r)) end
    if o.k == "mark" then
        place(s, s)
        picture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. math.max(1, math.min(8, math.floor(o.n or 8))))
    elseif o.k == "boss" then
        place(s, s)
        picture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    elseif o.k == "npc" then
        place(s, s)
        portrait(f.tex, o.n or 0)
        f.tex:Show()
    elseif o.k == "icon" then
        place(s, s)
        picture(ns.SpellIcon(o.n))
        f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    elseif o.k == "num" then
        place(s, s)
        picture(ns.MEDIA .. "shape_disc.png")
        f.tex:SetVertexColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, 1)
        setFont(o.s * 0.6)
        f.text:SetText(tostring(math.floor(o.n or 1)))
    elseif o.k == "player" then
        -- What it follows is empty.
        if o.fol and not o.text and not editing then return place(1, 1) end
        local name = o.text or o.fol and "nobody" or "?"
        if canvas.mine and not ns.IsMe(name) then return place(1, 1) end
        local class = ns.ClassOf(name)
        setFont(o.f or o.s * 0.42, not o.f and 9)
        local nameText, me = ns.NameText(name, o.show == "name")
        if o.show ~= "icon" then f.text:SetText(nameText) end
        if o.show == "name" then
            place(f.text:GetUnboundedStringWidth() + 6 * k, f.text:GetStringHeight() + 4 * k)
            if me then f.back:SetColorTexture(ns.ME_BOX[me][1] * 0.6, ns.ME_BOX[me][2] * 0.6, ns.ME_BOX[me][3] * 0.6, 0.85)
            else f.back:SetColorTexture(0, 0, 0, o.a or 0.5) end
            return
        end
        place(s, s)
        if class then
            picture("Interface\\Icons\\ClassIcon_" .. class)
            f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        else
            picture(ns.MEDIA .. "shape_disc.png")
            f.tex:SetVertexColor(ns.ClassRGB(name))
        end
        f.text:ClearAllPoints()
        f.text:SetPoint("TOP", f, "BOTTOM", 0, 2 * k)
    elseif o.k == "text" then
        setFont(o.s * 0.6)
        f.text:SetText(("|cff%02x%02x%02x%s|r"):format(c[1] * 255, c[2] * 255, c[3] * 255, o.text or ""))
        place(f.text:GetUnboundedStringWidth() + 8 * k, f.text:GetStringHeight() + 4 * k)
        f.back:SetColorTexture(0, 0, 0, o.a or 0.6)
    elseif o.k == "row" then
        local line = ns.FindLine(boss, o.sec, o.line)
        local out = {}
        if line then
            for _, name in ipairs(line.names) do if not canvas.mine or ns.IsMe(name) then out[#out + 1] = ns.NameText(name) end end
            if line.label and not o.bare and (#out > 0 or not canvas.mine) then table.insert(out, 1, "|cffffd100" .. line.label .. "|r") end
            if #line.names == 0 and editing then out[#out + 1] = "|cffff9040nobody|r" end
        elseif editing then
            out[1] = "|cffff6060row deleted|r"
        end
        setFont(o.s * 0.6)
        f.text:SetText(table.concat(out, "\n"))
        if #out == 0 then place(1, 1) else
            place(f.text:GetUnboundedStringWidth() + 6 * k, f.text:GetStringHeight() + 4 * k)
            f.back:SetColorTexture(0, 0, 0, o.a or 0.65)
        end
    elseif o.k == "disc" or o.k == "ring" or o.k == "cone" then
        place(s, s)
        picture(ns.MEDIA .. "shape_" .. o.k .. ".png")
        f.tex:SetVertexColor(c[1], c[2], c[3], o.a or (o.k == "ring" and 1 or 0.45))
    elseif o.k == "box" then
        local w, h, r = (o.w or 200) * scale, (o.h or 100) * scale, math.rad(o.r or 0)
        local cos, sin = math.abs(math.cos(r)), math.abs(math.sin(r))
        place(w * cos + h * sin, w * sin + h * cos)
        if (o.r or 0) % 90 == 0 then
            f.tex:SetColorTexture(c[1], c[2], c[3], o.a or 0.45)
            f.tex:SetVertexColor(1, 1, 1, 1)
            f.tex:SetRotation(0) -- the frame already has the turned size
            f.tex:Show()
        else
            -- A thick line is a rectangle at any angle.
            local dx, dy = math.cos(r) * w / 2, math.sin(r) * w / 2
            f.line:SetStartPoint("TOPLEFT", canvas, px - dx, -(py - dy))
            f.line:SetEndPoint("TOPLEFT", canvas, px + dx, -(py + dy))
            f.line:SetThickness(h)
            f.line:SetColorTexture(c[1], c[2], c[3], o.a or 0.45)
            f.line:Show()
        end
    elseif o.k == "arrow" then
        local x2, y2 = (o.x2 or o.x + 100) * scale, (o.y2 or o.y) * scale
        local angle = math.atan2(-(y2 - py), x2 - px)
        local head = math.max(8 * k, s * 3)
        local pad = math.max(head, 16) / 2
        f:SetPoint("TOPLEFT", canvas, "TOPLEFT", math.min(px, x2) - pad, -(math.min(py, y2) - pad))
        f:SetSize(math.abs(x2 - px) + pad * 2, math.abs(y2 - py) + pad * 2)
        f.line:SetStartPoint("TOPLEFT", canvas, px, -py)
        f.line:SetEndPoint("TOPLEFT", canvas, x2 - math.cos(angle) * head * 0.6, -(y2 + math.sin(angle) * head * 0.6))
        f.line:SetThickness(math.max(2 * k, s))
        f.line:SetColorTexture(c[1], c[2], c[3], o.a or 1)
        f.line:Show()
        f.head:SetTexture(ns.MEDIA .. "shape_arrow.png")
        f.head:SetVertexColor(c[1], c[2], c[3], o.a or 1)
        f.head:SetSize(head, head)
        f.head:ClearAllPoints()
        f.head:SetPoint("CENTER", canvas, "TOPLEFT", x2 - math.cos(angle) * head * 0.4, -(y2 + math.sin(angle) * head * 0.4))
        f.head:SetRotation(angle)
        f.head:Show()
    end
end

-- Fills `canvas` (already sized) with a diagram. setup(item, object, index) lets
-- the editor add its mouse handling. canvas.mine leaves out everybody else.
function ns.DrawDiagram(canvas, boss, section, scale, setup)
    canvas.big = math.min(CANVAS_W / 1000, CANVAS_H / section.pic.h)
    drawBackground(canvas, section.pic, scale)
    for _, f in ipairs(canvas.pools and canvas.pools.items or {}) do f:Hide() end
    for i, o in ipairs(section.pic.objs) do
        local f = pool(canvas, "items", i, function() return newItem(canvas) end)
        f:SetFrameLevel(canvas:GetFrameLevel() + 1 + i)
        f:EnableMouse(setup ~= nil)
        f:EnableMouseWheel(setup ~= nil)
        drawItem(f, canvas, boss, o, scale, setup ~= nil)
        if setup then setup(f, o, i) end
    end
end

---------------------------------------------------------------------------
-- Editor window
---------------------------------------------------------------------------

local win

local function current()
    local ref = win and win.ref
    local boss = ref and ns.GetBoss(ref.group, ref.enc)
    for _, section in ipairs(boss and boss.sections or {}) do
        if section.id == ref.id and section.pic then return boss, section end
    end
end

-- win.sel = the selected object. win.also = every selected one, when it's more than one.
local function choose(index) win.sel, win.also = index, nil end
local function chooseMany(list)
    choose(list[1])
    if #list < 2 then return end
    win.also = {}
    for _, i in ipairs(list) do win.also[i] = true end
end
local function chosen()
    local out = {}
    for i in pairs(win.also or win.sel and { [win.sel] = true } or {}) do out[#out + 1] = i end
    table.sort(out)
    return out
end
local function isChosen(index) return win.sel == index or win.also ~= nil and win.also[index] == true end
local function toggle(index)
    local list, had = {}, isChosen(index)
    for _, i in ipairs(chosen()) do if i ~= index then list[#list + 1] = i end end
    if not had then table.insert(list, 1, index) end
    chooseMany(list)
end

local function edit(fn)
    local boss, section = current()
    if not boss then return end
    ns.Change({ boss }, function() fn(section.pic, boss) end)
end

local function addObject(o, x, y)
    edit(function(pic)
        -- New things fan out from the middle instead of covering each other.
        local step = (#pic.objs % 8) * 22
        o.x, o.y = x or 440 + step, y or math.min(pic.h - 40, pic.h / 2 - 60 + step)
        o.s = o.s or 60
        if o.k == "arrow" then o.x2, o.y2 = o.x + 160, o.y end
        table.insert(pic.objs, o)
        choose(#pic.objs)
    end)
end

local function resize(o, factor)
    if o.k == "box" then
        o.w, o.h = math.max(10, (o.w or 200) * factor), math.max(10, (o.h or 100) * factor)
    else
        o.s = math.max(8, math.min(1200, o.s * factor))
        -- With only a name there is nothing else to resize.
        if o.show == "name" and o.f then o.f = math.max(8, math.min(90, o.f * factor)) end
    end
end
-- The name's own size on the picture, also while it still follows the icon.
local function nameSize(o) return o.f or math.max(10, o.s * 0.42) end
local function resizeName(o, factor) o.f = math.max(8, math.min(90, math.floor(nameSize(o) * factor * 2 + 0.5) / 2)) end
local function rotate(o, degrees) o.r = ((o.r or 0) + degrees) % 360 end
local function canRotate(o) return TURNS[o.k] end

-- Takes the selected objects out of the picture, in their order.
local function takeSelected(pic)
    local taken, list = {}, chosen()
    for n = #list, 1, -1 do table.insert(taken, 1, table.remove(pic.objs, list[n])) end
    return taken
end
local function removeSelected()
    if win.sel then edit(function(pic) takeSelected(pic) choose() end) end
end
local function duplicateSelected()
    if not win.sel then return end
    edit(function(pic)
        local new = {}
        for _, i in ipairs(chosen()) do
            local copy = CopyTable(pic.objs[i])
            copy.x, copy.y = copy.x + 30, copy.y + 30
            if copy.x2 then copy.x2, copy.y2 = copy.x2 + 30, copy.y2 + 30 end
            if copy.k == "num" then copy.n = (copy.n or 1) + 1 end
            table.insert(pic.objs, copy)
            new[#new + 1] = #pic.objs
        end
        chooseMany(new)
    end)
end
local function reorder(front)
    if not win.sel then return end
    edit(function(pic)
        local taken, new = takeSelected(pic), {}
        for n, o in ipairs(taken) do
            new[n] = front and #pic.objs + 1 or n
            table.insert(pic.objs, new[n], o)
        end
        chooseMany(new)
    end)
end

-- For several at once.
local function manyMenu(root)
    root:CreateTitle(("%d selected"):format(#chosen()))
    root:CreateButton("Duplicate", duplicateSelected)
    root:CreateButton("Bring to front", function() reorder(true) end)
    root:CreateButton("Send to back", function() reorder(false) end)
    root:CreateButton("|cffff6060Delete|r", removeSelected)
end

local function objectMenu(o)
    return function(root)
        if o.k == "text" then
            root:CreateButton("Change text", function() ns.Prompt("Text", o.text, function(v) if v ~= "" then edit(function() o.text = v end) end end) end)
        elseif o.k == "num" then
            root:CreateButton("Change number", function() ns.Prompt("Number", tostring(o.n), function(v) if tonumber(v) then edit(function() o.n = tonumber(v) end) end end) end)
        elseif o.k == "player" then
            ns.AssignMenu(root:CreateButton("Change player"), (current()), function(name) edit(function() o.text, o.fol = name, nil end) end)
            local boss = current()
            ns.FollowMenu(root:CreateButton(o.fol and "Follows " .. ns.PlaceText(boss, o.fol) or "Follow"), boss, o.text, o.fol, nil, function(to) edit(function() o.fol = to end) end)
            ns.FollowAllMenu(root:CreateButton("Every player here follows"), boss, (function()
                local _, section = current()
                local out = {}
                for _, other in ipairs(section.pic.objs) do
                    if other.k == "player" then out[#out + 1] = { name = other.text, set = function(to) other.fol = to end } end
                end
                return out
            end)(), nil, edit)
            local show = root:CreateButton("Show")
            for _, v in ipairs({ { "Icon and name" }, { "Only the icon", "icon" }, { "Only the name", "name" } }) do
                show:CreateRadio(v[1], function() return o.show == v[2] end, function() edit(function() o.show = v[2] end) end)
            end
            if o.show ~= "icon" then
                local size = root:CreateButton("Name size")
                size:CreateRadio("Follows the icon", function() return o.f == nil end, function() edit(function() o.f = nil end) end)
                for _, v in ipairs({ 12, 16, 20, 24, 30, 36, 48, 64 }) do
                    size:CreateRadio(tostring(v), function() return o.f == v end, function() edit(function() o.f = v end) end)
                end
                size:CreateButton("Other", function()
                    ns.Prompt("Name size", tostring(math.floor(nameSize(o) + 0.5)), function(v)
                        local n = tonumber(v)
                        if n then edit(function() o.f = math.max(8, math.min(90, n)) end) end
                    end, "From 8 to 90. You can also hold Ctrl and turn the mouse wheel over a player.")
                end)
            end
            root:CreateButton("Use this look for every player here", function()
                edit(function(pic)
                    for _, other in ipairs(pic.objs) do if other.k == "player" then other.show, other.f, other.s = o.show, o.f, o.s end end
                end)
            end)
        elseif o.k == "row" then
            root:CreateCheckbox("Show the row's name too", function() return not o.bare end, function() edit(function() o.bare = not o.bare or nil end) end)
        end
        if COLORED[o.k] then
            local color = root:CreateButton("Color")
            for i, c in ipairs(ns.colors) do
                color:CreateRadio(("|TInterface\\Buttons\\WHITE8X8:12:24:0:0:8:8:0:8:0:8:%d:%d:%d|t %s"):format(c[1] * 255, c[2] * 255, c[3] * 255, COLOR_NAMES[i]),
                    function(v) return (o.c or 1) == v end, function(v) edit(function() o.c = v end) end, i)
            end
        end
        if SHAPES[o.k] then
            local alpha = root:CreateButton("See-through")
            for _, a in ipairs({ 0.15, 0.3, 0.45, 0.7, 1 }) do
                alpha:CreateRadio(("%d%% solid"):format(a * 100), function(v) return (o.a or 0.45) == v end, function(v) edit(function() o.a = v end) end, a)
            end
        end
        if canRotate(o) then
            local turn = root:CreateButton("Rotate to")
            for d = 0, 315, 45 do turn:CreateRadio(d .. " degrees", function(v) return (o.r or 0) == v end, function(v) edit(function() o.r = v end) end, d) end
        end
        root:CreateButton("Duplicate", duplicateSelected)
        root:CreateButton("Bring to front", function() reorder(true) end)
        root:CreateButton("Send to back", function() reorder(false) end)
        root:CreateButton("|cffff6060Delete|r", removeSelected)
    end
end

-- Follows the mouse with a copy of an object; the plan changes on release.
-- apply(copy, x, y) gets the cursor in diagram units.
local function dragObject(o, apply)
    local copy
    ns.Drag(function()
        local boss, section = current()
        if not section or not win:IsShown() or section.pic.objs[win.sel or 0] ~= o then return end
        local x, y = ns.CursorIn(win.canvas)
        copy = CopyTable(o)
        apply(copy, x / win.canvasScale, y / win.canvasScale)
        drawItem(win.canvas.pools.items[win.sel], win.canvas, boss, copy, win.canvasScale, true)
        win.PlaceHandles(copy)
    end, function()
        local _, section = current()
        if copy and section and section.pic.objs[win.sel or 0] == o then
            edit(function() for k, v in pairs(copy) do o[k] = v end end)
        end
    end)
end

local function selected()
    local _, section = current()
    return section and section.pic.objs[win.sel or 0]
end

-- Moves everything selected together, as far as all of it stays on the picture.
local function dragSelected()
    local _, section = current()
    local from, left, right, top, bottom = {}, math.huge, -math.huge, math.huge, -math.huge
    for n, i in ipairs(chosen()) do
        local o = section.pic.objs[i]
        from[n] = { i = i, o = o }
        left, right, top, bottom = math.min(left, o.x), math.max(right, o.x), math.min(top, o.y), math.max(bottom, o.y)
    end
    local x0, y0 = ns.CursorIn(win.canvas)
    local dx, dy
    local function same()
        local _, now = current()
        for _, e in ipairs(from) do if not now or now.pic.objs[e.i] ~= e.o then return false end end
        return true
    end
    local function within(d, low, high) return math.max(math.min(0, low), math.min(math.max(0, high), d)) end
    local function moved(o)
        local copy = CopyTable(o)
        copy.x, copy.y = o.x + dx, o.y + dy
        if o.x2 then copy.x2, copy.y2 = o.x2 + dx, o.y2 + dy end
        return copy
    end
    ns.Drag(function()
        if not win:IsShown() or not same() then return end
        win.dragged = true
        local x, y = ns.CursorIn(win.canvas)
        dx = within((x - x0) / win.canvasScale, -left, 1000 - right)
        dy = within((y - y0) / win.canvasScale, -top, section.pic.h - bottom)
        local boss = current()
        for _, e in ipairs(from) do drawItem(win.canvas.pools.items[e.i], win.canvas, boss, moved(e.o), win.canvasScale, true) end
        win.PlaceHandles(moved(from[1].o))
    end, function()
        if not dx or not same() then return end
        edit(function() for _, e in ipairs(from) do for k, v in pairs(moved(e.o)) do e.o[k] = v end end end)
    end)
end

-- Nothing here may redraw the diagram on mouse down: hiding the item under the
-- mouse makes the game drop the click.
local function setupItem(f, o, index)
    f:SetScript("OnMouseDown", function(_, mouse)
        local shift = mouse == "LeftButton" and IsShiftKeyDown()
        win.dragged, win.toggled = nil, shift
        if shift then toggle(index) elseif not isChosen(index) then choose(index) end
        win.PlaceHandles(selected())
        if mouse == "LeftButton" and isChosen(index) then dragSelected() end
    end)
    f:SetScript("OnMouseUp", function(_, mouse)
        if mouse == "RightButton" then
            ns.Menu(win.canvas, win.also and manyMenu or objectMenu(o))
        elseif win.also and not win.dragged and not win.toggled then
            -- A plain click on one of several selects only that one.
            choose(index)
            win.PlaceHandles(o)
        end
    end)
    f:SetScript("OnMouseWheel", function(_, delta)
        if not isChosen(index) then choose(index) end
        edit(function(pic)
            for _, i in ipairs(chosen()) do
                local it = pic.objs[i]
                if IsControlKeyDown() and it.k == "player" and it.show ~= "icon" then resizeName(it, delta > 0 and 1.1 or 1 / 1.1)
                elseif IsShiftKeyDown() and canRotate(it) then rotate(it, delta > 0 and -15 or 15) else resize(it, delta > 0 and 1.1 or 1 / 1.1) end
            end
        end)
    end)
end

local function rowsMenu(root)
    local boss = current()
    local any
    for _, section in ipairs(boss.sections) do
        if section.lines and #section.lines > 0 then
            any = true
            local sub = root:CreateButton((section.phase ~= "" and section.phase .. ": " or "") .. section.title)
            if #section.lines > 1 then
                sub:CreateButton("All rows", function()
                    edit(function(pic)
                        for i, line in ipairs(section.lines) do
                            table.insert(pic.objs, { k = "row", x = 120 + math.floor((i - 1) / 10) * 180, y = 50 + ((i - 1) % 10) * math.min(55, (pic.h - 60) / 10), s = 32, sec = section.id, line = line.id })
                        end
                        choose(#pic.objs)
                    end)
                end)
            end
            for i, line in ipairs(section.lines) do
                local names = {}
                for k = 1, math.min(3, #line.names) do names[k] = (ns.Base(line.names[k])) end
                sub:CreateButton((line.label or "Row " .. i) .. "  |cff9aa4b8" .. table.concat(names, ", ") .. "|r", function()
                    addObject({ k = "row", s = 36, sec = section.id, line = line.id })
                end)
            end
        end
    end
    if not any then root:CreateTitle("This boss has no assignment rows yet") end
end

local function backgroundMenu(root)
    local function set(bg, h)
        return function()
            edit(function(pic)
                pic.bg, pic.z, pic.bx, pic.by = bg, nil, nil, nil
                if h then pic.h = h end
            end)
        end
    end
    root:CreateButton("Plain", set("dark"))
    root:CreateButton("Grid", set("grid"))
    root:CreateButton("The map I'm standing in", function()
        local map = C_Map.GetBestMapForUnit("player")
        if not map then ns.Print("WoW has no map for where you are.") return end
        set("map:" .. map)()
        win.moveBackground = true
        ns.RefreshDiagram()
        ns.Print("Drag the map to place the room and use the mouse wheel to zoom. Then turn off Move background.")
    end)
    local boss = current()
    local mine, others = {}, {}
    for name, image in pairs(ns.images) do table.insert(image.enc == boss.enc and mine or others, name) end
    local function add(to, names)
        table.sort(names, function(a, b) return ns.images[a].label < ns.images[b].label end)
        for _, name in ipairs(names) do to:CreateButton(ns.images[name].label, set(name, math.floor(1000 * ns.images[name].h / ns.images[name].w + 0.5))) end
    end
    root:CreateDivider()
    root:CreateTitle(#mine > 0 and "Rooms of " .. boss.name or "No room pictures for " .. boss.name .. " yet")
    add(root, mine)
    if #others > 0 then
        local sub = root:CreateButton("Rooms of other bosses")
        add(sub, others)
    end
    root:CreateDivider()
    local shape = root:CreateButton("Shape")
    for _, s in ipairs({ { "Wide", 400 }, { "Normal", 600 }, { "Square", 1000 } }) do
        shape:CreateRadio(s[1], function(v) local _, section = current() return section and section.pic.h == v end, function(v) edit(function(pic) pic.h = v end) end, s[2])
    end
end

local function buildWindow()
    win = ns.Panel(UIParent, 0.07, 0.08, 0.11, 1, "GNAssignmentsDiagram")
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    ns.Movable(win)
    tinsert(UISpecialFrames, "GNAssignmentsDiagram")
    win.title = ns.Label(win, "GameFontNormalLarge")
    win.title:SetPoint("TOPLEFT", 12, -12)
    local close = ns.CloseButton(win)
    close:SetPoint("TOPRIGHT", -6, -6)

    -- The canvas sits in a frame of its own, which cuts it off when it's zoomed in.
    win.frame = CreateFrame("Frame", nil, win)
    win.frame:SetClipsChildren(true)
    win.canvas = CreateFrame("Button", nil, win.frame)
    win.canvas:SetClipsChildren(true)
    win.canvas:SetScript("OnMouseDown", function(self, mouse)
        if not ns.Arranging() then
            if mouse == "LeftButton" and win.view.z > 1 then win.Pan() end
            return
        end
        if win.sel and not IsShiftKeyDown() then
            choose()
            win.PlaceHandles()
        end
        local boss, section = current()
        if mouse ~= "LeftButton" or not win.moveBackground or not ns.Arranging() or not boss then return end
        local pic = section.pic
        local x0, y0 = ns.CursorIn(self)
        local bx, by = pic.bx or 0, pic.by or 0
        local nx, ny = bx, by
        ns.Drag(function()
            local x, y = ns.CursorIn(self)
            nx, ny = bx + (x - x0) / win.canvasScale, by + (y - y0) / win.canvasScale
            self.bg:SetPoint("TOPLEFT", nx * win.canvasScale, -ny * win.canvasScale)
        end, function() edit(function(p) p.bx, p.by = nx, ny end) end)
    end)
    win.canvas:EnableMouseWheel(true)
    win.canvas:SetScript("OnMouseWheel", function(self, delta)
        if not ns.Arranging() then return win.Zoom(delta) end
        if not win.moveBackground then return end
        local x, y = ns.CursorIn(self)
        x, y = x / win.canvasScale, y / win.canvasScale
        edit(function(pic)
            -- Zoom around the cursor.
            local old = pic.z or 1
            local new = math.max(0.2, math.min(12, old * (delta > 0 and 1.15 or 1 / 1.15)))
            pic.bx = x - (x - (pic.bx or 0)) * new / old
            pic.by = y - (y - (pic.by or 0)) * new / old
            pic.z = new
        end)
    end)

    -- Looking closer while Edit is off. view = zoom, and how far the canvas is moved.
    win.view = { z = 1, x = 0, y = 0 }
    function win.PlaceView(x, y)
        local v, w, h = win.view, win.frame:GetWidth(), win.frame:GetHeight()
        v.x, v.y = math.max(w * (1 - v.z), math.min(0, x)), math.max(h * (1 - v.z), math.min(0, y))
        win.canvas:ClearAllPoints()
        win.canvas:SetPoint("TOPLEFT", v.x, -v.y)
    end
    local function locked() local _, section = current() return section and section.view ~= nil end
    function win.Zoom(delta)
        if locked() then return end
        local v = win.view
        local x, y = ns.CursorIn(win.frame)
        local new = math.max(1, math.min(6, v.z * (delta > 0 and 1.2 or 1 / 1.2)))
        if new < 1.01 then new = 1 end
        if new == v.z then return end
        -- What is under the cursor stays there.
        v.x, v.y = x - (x - v.x) * new / v.z, y - (y - v.y) * new / v.z
        v.z = new
        ns.RefreshDiagram()
    end
    function win.Pan()
        if locked() then return end
        local v = win.view
        local x0, y0 = ns.CursorIn(win.frame)
        local fromX, fromY, z = v.x, v.y, v.z
        ns.Drag(function()
            if not win:IsShown() or ns.Arranging() or v.z ~= z then return end
            local x, y = ns.CursorIn(win.frame)
            win.PlaceView(fromX + x - x0, fromY + y - y0)
        end)
    end

    -- Selection: an outline, a square to pull for size, a round point to turn it,
    -- and a point on each end of an arrow. Not inside the canvas, so they stay
    -- reachable when something sits at the edge.
    win.over = CreateFrame("Frame", nil, win)
    win.over:SetAllPoints(win.canvas)
    win.outline = ns.Panel(win.over, 0, 0, 0, 0)
    win.outline:SetBackdropBorderColor(0.3, 1, 0.5, 1)
    win.outline:EnableMouse(false)
    win.outlines = {}
    win.stem = win.over:CreateLine(nil, "ARTWORK")
    win.stem:SetThickness(2)
    win.stem:SetColorTexture(0.3, 1, 0.5, 0.8)
    local function handle(size, round, tip, begin)
        local b = CreateFrame("Button", nil, win.over)
        b:SetSize(size, size)
        local dot = b:CreateTexture(nil, "OVERLAY")
        dot:SetAllPoints()
        if round then
            dot:SetTexture(ns.MEDIA .. "shape_disc.png")
            dot:SetVertexColor(0.3, 1, 0.5, 1)
        else
            dot:SetColorTexture(0.3, 1, 0.5, 1)
        end
        ns.Tooltip(b, tip)
        b:SetScript("OnMouseDown", function(_, mouse)
            local o = selected()
            if mouse == "LeftButton" and o then dragObject(o, begin(o)) end
        end)
        return b
    end
    win.size = handle(13, false, "Drag to resize", function(o)
        if o.k == "box" then
            -- Measured along the box's own sides, so it works at any angle.
            local cos, sin = math.cos(math.rad(o.r or 0)), math.sin(math.rad(o.r or 0))
            return function(copy, x, y)
                local dx, dy = x - o.x, y - o.y
                copy.w = math.max(10, math.min(1500, 2 * math.abs(dx * cos + dy * sin)))
                copy.h = math.max(10, math.min(1500, 2 * math.abs(dy * cos - dx * sin)))
            end
        end
        local x0, y0 = ns.CursorIn(win.canvas)
        local far = math.max(4, math.sqrt((x0 / win.canvasScale - o.x) ^ 2 + (y0 / win.canvasScale - o.y) ^ 2))
        return function(copy, x, y)
            local factor = math.sqrt((x - o.x) ^ 2 + (y - o.y) ^ 2) / far
            copy.s = math.max(8, math.min(1200, o.s * factor))
            if o.show == "name" and o.f then copy.f = math.max(8, math.min(90, o.f * factor)) end
        end
    end)
    win.turn = handle(16, true, "Drag to turn, Shift for steps of 15 degrees", function(o)
        return function(copy, x, y)
            local r = math.deg(math.atan2(x - o.x, o.y - y))
            local step = IsShiftKeyDown() and 15 or 1
            copy.r = (math.floor(r / step + 0.5) * step) % 360
        end
    end)
    win.tip = handle(14, true, "Drag to aim", function() return function(copy, x, y) copy.x2, copy.y2 = x, y end end)
    win.tail = handle(14, true, "Drag to aim", function() return function(copy, x, y) copy.x, copy.y = x, y end end)
    function win.PlaceHandles(o)
        for _, f in ipairs(win.outlines) do f:Hide() end
        if win.also and ns.Arranging() and win.canvas.pools then
            for _, f in ipairs({ win.outline, win.size, win.turn, win.stem, win.tip, win.tail }) do f:Hide() end
            win.over:SetFrameLevel(win.canvas:GetFrameLevel() + 200)
            for n, i in ipairs(chosen()) do
                local outline = ns.Pooled(win.outlines, n, function()
                    local f = ns.Panel(win.over, 0, 0, 0, 0)
                    f:SetBackdropBorderColor(0.3, 1, 0.5, 1)
                    f:EnableMouse(false)
                    return f
                end)
                outline:ClearAllPoints()
                outline:SetPoint("TOPLEFT", win.canvas.pools.items[i], -2, 2)
                outline:SetPoint("BOTTOMRIGHT", win.canvas.pools.items[i], 2, -2)
            end
            return
        end
        local item = win.canvas.pools and win.canvas.pools.items and win.canvas.pools.items[win.sel or 0]
        local on = item and o and ns.Arranging() and true or false
        local arrow = on and o.k == "arrow"
        win.outline:SetShown(on and not arrow and not (o.k == "box" and (o.r or 0) % 90 ~= 0))
        win.size:SetShown(on and not arrow)
        win.turn:SetShown(on and canRotate(o))
        win.stem:SetShown(on and canRotate(o))
        win.tip:SetShown(arrow)
        win.tail:SetShown(arrow)
        if not on then return end
        win.over:SetFrameLevel(win.canvas:GetFrameLevel() + 200)
        local scale = win.canvasScale
        local px, py = o.x * scale, o.y * scale
        local function put(f, x, y)
            f:ClearAllPoints()
            f:SetPoint("CENTER", win.over, "TOPLEFT", x, -y)
        end
        if arrow then
            put(win.tail, px, py)
            put(win.tip, o.x2 * scale, o.y2 * scale)
            return
        end
        win.outline:ClearAllPoints()
        win.outline:SetPoint("TOPLEFT", item, -2, 2)
        win.outline:SetPoint("BOTTOMRIGHT", item, 2, -2)
        local cos, sin = math.cos(math.rad(o.r or 0)), math.sin(math.rad(o.r or 0))
        local up = o.s / 2
        if o.k == "box" then
            local w, h = (o.w or 200) / 2, (o.h or 100) / 2
            up = h
            put(win.size, px + (w * cos - h * sin) * scale, py + (w * sin + h * cos) * scale)
        else
            put(win.size, px + item:GetWidth() / 2 + 2, py + item:GetHeight() / 2 + 2)
        end
        if canRotate(o) then
            local far = up * scale + 24
            put(win.turn, px + sin * far, py - cos * far)
            win.stem:SetStartPoint("TOPLEFT", win.over, px + sin * (far - 22), -(py - cos * (far - 22)))
            win.stem:SetEndPoint("TOPLEFT", win.over, px + sin * (far - 8), -(py - cos * (far - 8)))
        end
    end

    -- Tools
    win.tools = CreateFrame("Frame", nil, win)
    win.tools:SetPoint("TOPLEFT", 10, -44)
    win.tools:SetSize(SIDE - 16, CANVAS_H)
    local y = 0
    local function heading(text)
        local l = ns.Label(win.tools, "GameFontDisableSmall")
        l:SetPoint("TOPLEFT", 0, -y)
        l:SetText(text)
        y = y + 15
    end
    local column = 0
    local W = (SIDE - 16 - 4) / 2
    local function tool(text, onClick, tip, make)
        local b = ns.Button(win.tools, text, W, onClick, tip)
        b:SetPoint("TOPLEFT", column * (W + 4), -y)
        if make then ns.Draggable(b, function() return { object = make() }, text end) end
        column = column + 1
        if column == 2 then column, y = 0, y + 27 end
        return b
    end
    local function endRow() if column ~= 0 then column, y = 0, y + 27 end y = y + 6 end
    local function maker(text, tip, make) return tool(text, function() addObject(make()) end, tip, make) end

    heading("Click to add, or drag onto the picture")
    for i = 1, 8 do
        local b = CreateFrame("Button", nil, win.tools)
        b:SetSize(38, 38)
        b:SetPoint("TOPLEFT", ((i - 1) % 4) * 44, -y - math.floor((i - 1) / 4) * 42)
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i)
        local function make() return { k = "mark", n = i, s = 60 } end
        b:SetScript("OnClick", function() addObject(make()) end)
        ns.Draggable(b, function() return { object = make() }, ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:20|t"):format(i) end)
    end
    y = y + 90
    tool("Assignment", function(self) ns.Menu(self, rowsMenu) end, "Shows the players of an assignment row. Updates by itself when you change the assignment.")
    tool("Player", function(self)
        ns.Menu(self, function(root) ns.AssignMenu(root, (current()), function(name)
            -- New players look like the last one.
            local _, section = current()
            local like = {}
            for _, o in ipairs(section.pic.objs) do if o.k == "player" then like = o end end
            addObject({ k = "player", text = name, s = like.s or 44, show = like.show, f = like.f })
        end) end)
    end, "One fixed player. Right-click it on the picture for icon, name or both, the size of the name, and to let it follow a place in another box.")
    maker("Number", "Counts up by itself.", function()
        local _, section = current()
        local n = 0
        for _, o in ipairs(section.pic.objs) do if o.k == "num" then n = math.max(n, o.n or 0) end end
        return { k = "num", n = n + 1, s = 46, c = 3 }
    end)
    tool("Text", function() ns.Prompt("Text", "", function(v) if v ~= "" then addObject({ k = "text", text = v, s = 46 }) end end) end)
    maker("Circle", nil, function() return { k = "disc", s = 180, c = 6 } end)
    maker("Ring", nil, function() return { k = "ring", s = 180, c = 2 } end)
    maker("Box", nil, function() return { k = "box", w = 220, h = 100, s = 40, c = 5 } end)
    maker("Cone", nil, function() return { k = "cone", s = 220, c = 2 } end)
    maker("Arrow", "Drag the point on either end to aim it.", function() return { k = "arrow", s = 8, c = 1 } end)
    tool("Other spell", function()
        ns.SpellPrompt("Spell ID or name", function(id) addObject({ k = "icon", n = id, s = 60 }) end)
    end, "Any spell's icon, by its ID. This boss's own spells are below.")
    endRow()

    heading("Picture")
    tool("Background", function(self) ns.Menu(self, backgroundMenu) end)
    win.moveButton = tool("Move it", function()
        win.moveBackground = not win.moveBackground
        ns.RefreshDiagram()
    end, "While on: drag the background to move it, mouse wheel to zoom it.")
    win.undo = tool("Undo", function() ns.Undo() end)
    endRow()
    -- This boss's portraits and spells.
    win.icons = {}
    win.iconScroll, win.iconContent = ns.Scroll(win.tools)
    win.iconScroll:SetPoint("TOPLEFT", 0, -y)
    win.iconScroll:SetSize(160, CANVAS_H - y)
    win.iconContent:SetWidth(160)
    win.iconHead = ns.Label(win.iconContent, "GameFontDisableSmall")
    win.iconHead:SetPoint("TOPLEFT", 0, 0)
    win.iconHead:SetWidth(158)
    win.help = ns.Label(win, "GameFontDisableSmall", "RIGHT")
    win.help:SetPoint("TOPRIGHT", -222, -17)
    -- Keeps the zoom and place, also for the picture that pops up in the fight.
    win.lock = ns.Button(win, "Lock view", 92, function()
        local boss, section = current()
        if not boss then return end
        if section.view then
            ns.Change({ boss }, function() section.view = nil end)
            return
        end
        local v = win.view
        if v.z <= 1 then return ns.Print("Zoom in first with the mouse wheel and drag to the part you want. Then lock the view.") end
        local w, h = win.frame:GetWidth(), win.frame:GetHeight()
        ns.Change({ boss }, function() section.view = { z = v.z, x = v.x / w, y = v.y / h } end)
    end, "Keeps this zoom and place: the diagram always opens like this, also when it pops up in a fight. Click again to unlock.")
    win.lock:SetPoint("TOPRIGHT", -124, -10)
    win.edit = ns.Button(win, "Edit", 80, function()
        GNAssignmentsDB.edit = not GNAssignmentsDB.edit
        ns.Refresh()
    end)
    win.edit:SetPoint("TOPRIGHT", -36, -10)

    table.insert(ns.dropTargets, function(payload)
        if not payload.object or not win:IsShown() or not win.canvas:IsMouseOver() then return end
        local x, py = ns.CursorIn(win.canvas)
        addObject(payload.object, x / win.canvasScale, py / win.canvasScale)
        return true
    end)
end

local iconsFor
local function drawIcons(boss)
    if iconsFor == boss.enc then return end
    iconsFor = boss.enc
    for _, b in ipairs(win.icons) do b:Hide() end
    local creatures, spells = ns.BossIcons(boss)
    win.iconHead:SetText(#creatures + #spells > 0 and boss.name or "No icons known for this boss")
    local n, y, column = 0, 16, 0
    local function put(name, text, make, paint)
        n = n + 1
        local b = ns.Pooled(win.icons, n, function()
            local f = CreateFrame("Button", nil, win.iconContent)
            f:SetSize(29, 29)
            f.texture = f:CreateTexture(nil, "ARTWORK")
            f.texture:SetAllPoints()
            f:SetScript("OnClick", function(self) addObject(self.make()) end)
            f:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(self.name)
                GameTooltip:Show()
            end)
            f:SetScript("OnLeave", GameTooltip_Hide)
            ns.Draggable(f, function(self) return { object = self.make() }, self.drag end)
            return f
        end)
        b.name, b.drag, b.make = name, text, make
        paint(b.texture)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", column * 32, -y)
        column = column + 1
        if column == 5 then column, y = 0, y + 32 end
    end
    for _, c in ipairs(creatures) do
        put(c.name, c.name, function() return { k = "npc", n = c.display, text = c.name, s = 80 } end, function(t) portrait(t, c.display) end)
    end
    if column > 0 then column, y = 0, y + 32 end
    if #creatures > 0 then y = y + 6 end
    for _, spell in ipairs(spells) do
        put(spell.name, ns.IconText(spell.id, 20), function() return { k = "icon", n = spell.id, s = 60 } end, function(t)
            t:SetTexture(ns.SpellIcon(spell.id))
            t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end)
    end
    win.iconContent:SetHeight(y + 34)
    win.iconScroll:SetVerticalScroll(0)
end

-- The game drops rendered portraits now and then, and says so.
local watcher = CreateFrame("Frame")
pcall(watcher.RegisterEvent, watcher, "PORTRAITS_UPDATED")
watcher:SetScript("OnEvent", function()
    iconsFor = nil
    if win and win:IsShown() then ns.RefreshSoon() end
end)

function ns.OpenDiagram(boss, section)
    if not win then buildWindow() end
    win.ref = { group = ns.GroupOf(boss), enc = boss.enc, id = section.id }
    choose()
    win.moveBackground = nil
    win.view.z, win.view.x, win.view.y = 1, 0, 0
    win:Show()
    ns.RefreshDiagram()
end

function ns.RefreshDiagram()
    if not win or not win:IsShown() then return end
    local boss, section = current()
    if not boss then win:Hide() return end
    local editing = ns.Arranging()
    local pic = section.pic
    for _, i in ipairs(chosen()) do if not pic.objs[i] then choose() break end end
    win.title:SetText(("%s: %s"):format(boss.name, section.title))
    win.tools:SetShown(editing)
    win.help:SetText(editing and "Drag to move, Shift-click to select several. Square corner: size. Round point: turn. Right-click: more. Wheel: size, Shift: turn, Ctrl: name size."
        or "Mouse wheel: zoom. Drag: move the view.")
    win.edit:SetOn(editing)
    win.edit:SetText(editing and "Editing" or "Edit")
    if editing then drawIcons(boss) end
    win.undo:SetShown(ns.CanUndo())
    win.moveButton:SetOn(win.moveBackground)
    local scale = math.min(CANVAS_W / 1000, CANVAS_H / pic.h)
    local left = editing and SIDE or 10
    local width, height = left + CANVAS_W + 10, CANVAS_H + 56
    win:SetSize(width, height)
    ns.Fit(win, width, height)
    win.frame:SetSize(1000 * scale, pic.h * scale)
    win.frame:ClearAllPoints()
    win.frame:SetPoint("TOPLEFT", left + (CANVAS_W - 1000 * scale) / 2, -44 - (CANVAS_H - pic.h * scale) / 2)
    -- Editing always shows the whole picture. The zoom comes back afterwards.
    if editing then
        win.canvas:ClearAllPoints()
        win.canvas:SetPoint("TOPLEFT", 0, 0)
    else
        local view = section.view
        if view then win.view.z, win.view.x, win.view.y = view.z, view.x * 1000 * scale, view.y * pic.h * scale end
        win.PlaceView(win.view.x, win.view.y)
        scale = scale * win.view.z
    end
    win.lock:SetShown(not editing)
    win.lock:SetOn(section.view ~= nil)
    win.lock:SetText(section.view and "View locked" or "Lock view")
    win.canvasScale = scale
    win.canvas:SetSize(1000 * scale, pic.h * scale)
    -- While the background is being moved the things on top don't take the mouse.
    ns.DrawDiagram(win.canvas, boss, section, scale, editing and not win.moveBackground and setupItem or nil)
    win.PlaceHandles(pic.objs[win.sel or 0])
end

-- When a diagram pops up in a fight.
local LEADS, SHOWS = { 0, 2, 3, 5, 8, 10, 15, 20, 30 }, { 5, 8, 10, 15, 20, 30, 45, 60 }
ns.DIAGRAM_ICON = "Interface\\Icons\\INV_Misc_Map_01"
function ns.PopText(pop, tl)
    local length = ("shows %ds"):format(pop.dur)
    if pop.spell then
        local name = ns.SpellName(pop.spell) or ("Spell " .. pop.spell)
        return ("%s %s (%s), %s, %s"):format(ns.IconText(pop.spell, 14), name, pop.n > 0 and ("cast %d"):format(pop.n) or "every cast",
            pop.lead > 0 and ("%ds before"):format(pop.lead) or pop.lead < 0 and ("%ds after"):format(-pop.lead) or "on the cast", length)
    end
    local phase = tl and #tl.phases > 1 and ns.PhaseName(pop.ph) .. " " or ""
    return ("At %s%s, %s"):format(phase, ns.TimeText(pop.t), length)
end
-- What one pop-up does: when, how long, who sees it, whose names.
function ns.PopItemMenu(item, boss, section, pop)
    local function change(fn) ns.Change({ boss }, fn) end
    -- Only on this screen, for anyone.
    item:CreateCheckbox("Hide on my screen", function() return ns.PopHidden(boss, section, pop) end, function()
        local db = GNAssignmentsDB
        local key = ns.PopKey(boss, section, pop)
        db.hidePop = db.hidePop or {}
        db.hidePop[key] = not db.hidePop[key] or nil
        if not next(db.hidePop) then db.hidePop = nil end
        ns.Refresh()
    end)
    if not ns.Editing() then return end
    item:CreateDivider()
    local function other(title, hint, lo, hi, set)
        return function()
            ns.Prompt(title, "", function(v)
                v = tonumber(v)
                if v then change(function() set(math.max(lo, math.min(hi, math.floor(v + 0.5)))) end) end
            end, hint)
        end
    end
    local lead = item:CreateButton(pop.spell and "Seconds before the cast" or "Seconds early")
    for _, s in ipairs(LEADS) do lead:CreateRadio(s == 0 and "None" or s .. " sec", function(v) return pop.lead == v end, function(v) change(function() pop.lead = v end) end, s) end
    lead:CreateButton("Other...", other("Seconds before", pop.spell and "Up to 60. A minus number is after the cast." or "Up to 60.", pop.spell and -60 or 0, 60, function(v) pop.lead = v end))
    local shows = item:CreateButton("Stays up for")
    for _, s in ipairs(SHOWS) do shows:CreateRadio(s .. " sec", function(v) return pop.dur == v end, function(v) change(function() pop.dur = v end) end, s) end
    shows:CreateButton("Other...", other("Stays up for", "Seconds, 1 to 120.", 1, 120, function(v) pop.dur = v end))
    local who = item:CreateButton("Who sees it")
    who:CreateRadio("Everyone", function() return pop.box == nil end, function() change(function() pop.box = nil end) end, 0)
    for _, s in ipairs(boss.sections) do
        if s.lines and not s.pic then
            who:CreateRadio("Players in " .. (s.title ~= "" and s.title or "a box"), function(v) return pop.box == v end, function(v) change(function() pop.box = v end) end, s.id)
        end
    end
    local names = item:CreateButton("Names on the picture")
    names:CreateRadio("Everyone's", function() return not pop.mine end, function() change(function() pop.mine = nil end) end, 1)
    names:CreateRadio("Only each player's own", function() return pop.mine == true end, function() change(function() pop.mine = true end) end, 2)
    item:CreateDivider()
    -- The diagram stays; it only stops popping up here.
    item:CreateButton("|cffff6060Remove from the timeline|r", function()
        change(function()
            local i = ns.IndexOf(section.pops or {}, pop)
            if i then table.remove(section.pops, i) end
            if section.pops and #section.pops == 0 then section.pops = nil end
        end)
    end)
end

-- Adds a pop-up, at most 8 a diagram.
function ns.AddPop(boss, section, pop)
    if section.pops and #section.pops >= 8 then return ns.Print("A diagram can pop up at 8 moments at most.") end
    ns.Change({ boss }, function()
        section.pops = section.pops or {}
        local id = 0
        for _, p in ipairs(section.pops) do id = math.max(id, p.id or 0) end
        pop.id = id + 1
        table.insert(section.pops, pop)
    end)
end

function ns.PopMenu(root, boss, section)
    local tl = ns.GetTimeline(boss)
    local sub = root:CreateButton("Pop up in the fight")
    local function change(fn) ns.Change({ boss }, fn) end
    local function add(pop) ns.AddPop(boss, section, pop) end
    for _, pop in ipairs(section.pops or {}) do ns.PopItemMenu(sub:CreateButton(ns.PopText(pop, tl)), boss, section, pop) end
    if section.pops then sub:CreateDivider() end
    sub:CreateButton("At a fight time", function()
        ns.Prompt("Fight time", "", function(v)
            local time = ns.ParseTime(v)
            if not time then return end
            local ph, t = ns.PhaseAt(tl, time)
            add({ ph = ph, t = t, n = 0, lead = 0, dur = 8 })
        end, "As on the ruler of the timeline, for example 2:15.")
    end)
    local spells = sub:CreateButton("Before a boss spell")
    local any = false
    for _, a in ipairs(tl.abilities) do
        if a.spell > 0 and #a.times > 0 then
            any = true
            local s = spells:CreateButton(("%s %s%s"):format(ns.IconText(a.spell, 14), a.name, #tl.phases > 1 and "  |cff9aa4b8" .. ns.PhaseName(a.ph) .. "|r" or ""))
            s:CreateButton("Every cast", function() add({ spell = a.spell, ph = a.ph, n = 0, t = 0, lead = 3, dur = 8 }) end)
            for i, t in ipairs(a.times) do
                if i > 20 then break end
                s:CreateButton(("Cast %d  |cff9aa4b8%s|r"):format(i, ns.TimeText((ns.FightTime(tl, a.ph, t)))), function() add({ spell = a.spell, ph = a.ph, n = i, t = 0, lead = 3, dur = 8 }) end)
            end
        end
    end
    if not any then spells:CreateTitle("No boss spells on the timeline") end
end

-- The room picture a new diagram starts with.
function ns.FirstRoom(boss)
    local first
    for name, image in pairs(ns.images) do
        if image.enc == boss.enc and image.room and (not first or image.label < ns.images[first].label) then first = name end
    end
    return first
end
