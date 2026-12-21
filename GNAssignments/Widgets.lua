-- Small shared UI pieces: panels, buttons, text dialogs, menus, dragging.
local ADDON, ns = ...

ns.MEDIA = "Interface\\AddOns\\GNAssignments\\Media\\"
local BACKDROP = { bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }

---------------------------------------------------------------------------
-- Colors. Everything is written in the classic slate colors; the GN theme
-- turns those greys into the logo's indigo and its blues into violet. Class
-- colors, green, gold and red stay as they are. Only on this computer.
---------------------------------------------------------------------------

local painted = setmetatable({}, { __mode = "k" })

local function toHsv(r, g, b)
    local hi, lo = math.max(r, g, b), math.min(r, g, b)
    local d, h = hi - lo, 0
    if d > 0 then
        if hi == r then h = ((g - b) / d) % 6 elseif hi == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
        h = h * 60
    end
    return h, hi > 0 and d / hi or 0, hi
end
local function fromHsv(h, s, v)
    local c = v * s
    local x, m = c * (1 - math.abs((h / 60) % 2 - 1)), v - c
    local r, g, b
    if h < 60 then r, g, b = c, x, 0 elseif h < 120 then r, g, b = x, c, 0 elseif h < 180 then r, g, b = 0, c, x
    elseif h < 240 then r, g, b = 0, x, c elseif h < 300 then r, g, b = x, 0, c else r, g, b = c, 0, x end
    return r + m, g + m, b + m
end

function ns.Theme() return GNAssignmentsDB and GNAssignmentsDB.theme == "gn" and "gn" or "classic" end

function ns.Tint(r, g, b, a)
    if ns.Theme() ~= "gn" or not (r and g and b) then return r, g, b, a end
    local h, s, v = toHsv(r, g, b)
    if s < 0.45 and v < 0.62 then
        -- The window's greys: the same brightness, in deep indigo.
        -- Lighter greys (borders, text-like marks) get less of it.
        local l = 0.3 * r + 0.59 * g + 0.11 * b
        if l < 0.25 then return math.min(1, l * 0.92), math.min(1, l * 0.8), math.min(1, l * 1.55), a end
        return math.min(1, l * 0.95), math.min(1, l * 0.88), math.min(1, l * 1.22), a
    end
    if s >= 0.35 and s <= 0.85 and h >= 195 and h <= 235 then
        -- Selected buttons, marks and lines: violet.
        local nr, ng, nb = fromHsv(266, s, v)
        return nr, ng, nb, a
    end
    return r, g, b, a
end

-- tex:SetColorTexture through the theme.
function ns.Paint(tex, r, g, b, a)
    painted[tex] = { "SetColorTexture", r, g, b, a }
    tex:SetColorTexture(ns.Tint(r, g, b, a))
    return tex
end
function ns.PaintBackdrop(f, r, g, b, a)
    painted[f] = { "SetBackdropColor", r, g, b, a }
    f:SetBackdropColor(ns.Tint(r, g, b, a))
end
function ns.PaintVertex(tex, r, g, b, a)
    painted[tex] = { "SetVertexColor", r, g, b, a }
    tex:SetVertexColor(ns.Tint(r, g, b, a))
    return tex
end

-- Switches the look and repaints what is already on screen.
function ns.SetTheme(theme)
    GNAssignmentsDB.theme = theme == "gn" and "gn" or nil
    for obj, c in pairs(painted) do
        if c.bg then obj:SetBackdropColor(unpack(c.bg)) obj:SetBackdropBorderColor(unpack(c.border))
        else obj[c[1]](obj, ns.Tint(c[2], c[3], c[4], c[5])) end
    end
    if ns.Refresh then ns.Refresh() end
end

local function setBg(self, r, g, b, a) painted[self].bg = { r, g, b, a } self:RealBackdropColor(ns.Tint(r, g, b, a)) end
local function setBorder(self, r, g, b, a) painted[self].border = { r, g, b, a } self:RealBorderColor(ns.Tint(r, g, b, a)) end

function ns.Panel(parent, r, g, b, a, name, kind)
    local f = CreateFrame(kind or "Frame", name, parent, "BackdropTemplate")
    f:SetBackdrop(BACKDROP)
    painted[f] = {}
    f.RealBackdropColor, f.RealBorderColor = f.SetBackdropColor, f.SetBackdropBorderColor
    f.SetBackdropColor, f.SetBackdropBorderColor = setBg, setBorder
    f:SetBackdropColor(r, g, b, a or 1)
    f:SetBackdropBorderColor(0.22, 0.24, 0.3, 1)
    return f
end

function ns.Label(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetJustifyV("TOP")
    return fs
end

function ns.Tooltip(f, title, text)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
end

-- Flat button. :SetText, :SetOn(true) marks it as the active choice.
function ns.Button(parent, text, width, onClick, tooltip)
    local b = ns.Panel(parent, 0.15, 0.17, 0.23, 1, nil, "Button")
    b:SetSize(width, 24)
    b.text = ns.Label(b, "GameFontHighlight", "CENTER")
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetWordWrap(false)
    local glow = b:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    ns.Paint(glow, 1, 1, 1, 0.08)
    b.SetText = function(self, t) self.text:SetText(t) end
    b.SetOn = function(self, on)
        if on then self:SetBackdropColor(0.16, 0.34, 0.55, 1) else self:SetBackdropColor(0.15, 0.17, 0.23, 1) end
    end
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    if tooltip then ns.Tooltip(b, text, tooltip) end
    return b
end

-- A close button in the window's style, for the top right corner.
function ns.CloseButton(parent, onClick, size)
    local b = ns.Button(parent, "X", size or 22, onClick or function() parent:Hide() end)
    b:SetHeight(size or 22)
    b.text:SetTextColor(0.8, 0.8, 0.88)
    b:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 0.4, 0.4) end)
    b:SetScript("OnLeave", function(self) self.text:SetTextColor(0.8, 0.8, 0.88) end)
    return b
end

-- What this player has minimized. Only on their own screen, never shared.
function ns.Folded(key) return GNAssignmentsDB.folded ~= nil and GNAssignmentsDB.folded[key] == true end

-- A small - / + next to a title. Set b.key, then call b:Show().
function ns.FoldButton(parent)
    local b = ns.Button(parent, "-", 20, function(self)
        local db = GNAssignmentsDB
        db.folded = db.folded or {}
        db.folded[self.key] = not db.folded[self.key] or nil
        ns.Refresh()
    end)
    b:SetHeight(18)
    b.Set = function(self, key)
        self.key = key
        self:SetText(ns.Folded(key) and "+" or "-")
    end
    ns.Tooltip(b, "Minimize or open", "Only changes your own view.")
    return b
end

function ns.Movable(f)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
end

-- Windows are laid out for a fixed size; shrink them on small screens.
function ns.Fit(f, width, height)
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if w > 0 and h > 0 then f:SetScale(math.min(1, (w - 10) / width, (h - 10) / height)) end
end

function ns.Pooled(pool, i, create)
    if not pool[i] then pool[i] = create() end
    pool[i]:Show()
    return pool[i]
end

-- A thin bar in the colors of the window, to the right of a ScrollFrame. It is
-- only there while something doesn't fit.
function ns.ScrollBar(scroll)
    local track = CreateFrame("Button", nil, scroll:GetParent())
    track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, 0)
    track:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 0)
    track:SetWidth(8)
    local back = track:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    ns.Paint(back, 0.12, 0.14, 0.19, 1)
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(8)
    thumb.color = thumb:CreateTexture(nil, "ARTWORK")
    thumb.color:SetAllPoints()
    ns.Paint(thumb.color, 0.34, 0.39, 0.52, 1)
    local glow = thumb:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    ns.Paint(glow, 1, 1, 1, 0.15)

    local function range() return math.max(0, scroll:GetVerticalScrollRange() or 0) end
    local function to(value) scroll:SetVerticalScroll(math.max(0, math.min(range(), value))) end
    local function place()
        local most, view = range(), scroll:GetHeight()
        track:SetShown(most > 0.5 and scroll:IsShown())
        if most <= 0.5 or view <= 0 then return end
        local height = math.max(24, view * view / (view + most))
        thumb:SetHeight(height)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPLEFT", 0, -(view - height) * math.min(1, scroll:GetVerticalScroll() / most))
    end
    thumb:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" then return end
        local _, y0 = ns.CursorIn(track)
        local from = scroll:GetVerticalScroll()
        ns.Drag(function()
            local _, y = ns.CursorIn(track)
            local room = scroll:GetHeight() - thumb:GetHeight()
            if room > 0 then to(from + (y - y0) * range() / room) end
        end)
    end)
    -- Beside the thumb: one page up or down.
    track:SetScript("OnClick", function()
        local _, y = ns.CursorIn(thumb)
        to(scroll:GetVerticalScroll() + (y < 0 and -1 or 1) * scroll:GetHeight() * 0.9)
    end)
    scroll:EnableMouseWheel(true)
    scroll.Wheel = function(_, delta) to(scroll:GetVerticalScroll() - delta * 60) end
    scroll:SetScript("OnMouseWheel", scroll.Wheel)
    scroll:SetScript("OnVerticalScroll", function()
        place()
        if scroll.onScroll then scroll.onScroll() end
    end)
    scroll:SetScript("OnScrollRangeChanged", function()
        if scroll:GetVerticalScroll() > range() then to(range()) end
        place()
    end)
    scroll:HookScript("OnSizeChanged", place)
    scroll:HookScript("OnShow", place)
    scroll:HookScript("OnHide", place)
    scroll.bar, scroll.thumb, scroll.PlaceBar = track, thumb, place
    place()
end

function ns.Scroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(10, 10)
    scroll:SetScrollChild(content)
    ns.ScrollBar(scroll)
    return scroll, content
end

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------

local function classColor(class)
    local c = class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[class]
    if c then return c.r, c.g, c.b end
    return 0.85, 0.85, 0.85
end

function ns.ClassOf(token)
    return (select(2, ns.Base(token))) or (ns.classByChar and ns.classByChar[ns.Key(token)])
end
function ns.ClassRGB(token) return classColor(ns.ClassOf(token)) end

function ns.ColorName(token)
    local r, g, b = ns.ClassRGB(token)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, (ns.Base(token)))
end

local present -- lower-case names in my raid, or nil outside a raid
function ns.ReadRaid()
    present = nil
    if not IsInRaid() then return end
    present = {}
    for i = 1, GetNumGroupMembers() do
        local name = GetRaidRosterInfo(i)
        -- Names can be hidden from addons during a pull.
        if name and not (issecretvalue and issecretvalue(name)) then present[(Ambiguate(name, "short")):lower()] = true end
    end
end

-- Mine stands out; a red star means "not in the raid right now". boxed: the
-- caller draws a box behind mine, so it keeps its class color as it is.
-- Otherwise mine gets >arrows< around it, in the class color too.
ns.ME_BOX = { exact = { 0.25, 0.85, 0.35, 0.32 }, alt = { 0.95, 0.85, 0.25, 0.28 } }
function ns.NameText(token, boxed)
    local me = ns.IsMe(token)
    if me then
        local text = ns.ColorName(token)
        if boxed then return text, me end
        local c = me == "exact" and "40ff60" or "ffe040"
        return "|cff" .. c .. ">|r" .. text .. "|cff" .. c .. "<|r", me
    end
    local text = ns.ColorName(token)
    if present and ns.Person(token) and not present[ns.Key(token)] then text = text .. "|cffff5050*|r" end
    return text
end

---------------------------------------------------------------------------
-- Dialogs
---------------------------------------------------------------------------

local dialog
-- checks = { parts = { { key, text } }, on = { key = true }, changed = fn }: a row of boxes to tick.
function ns.ShowDialog(title, hint, text, actionText, onAction, checks)
    if not dialog then
        dialog = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsDialog")
        dialog:SetSize(620, 420)
        dialog:SetPoint("CENTER")
        dialog:SetFrameStrata("FULLSCREEN_DIALOG")
        ns.Movable(dialog)
        tinsert(UISpecialFrames, "GNAssignmentsDialog")
        dialog.title = ns.Label(dialog, "GameFontNormalLarge")
        dialog.title:SetPoint("TOPLEFT", 14, -12)
        dialog.hint = ns.Label(dialog, "GameFontHighlight")
        dialog.hint:SetPoint("TOPLEFT", 14, -36)
        dialog.hint:SetPoint("TOPRIGHT", -14, -36)
        local box = ns.Panel(dialog, 0.03, 0.03, 0.05, 1)
        box:SetPoint("BOTTOMRIGHT", -12, 46)
        dialog.box, dialog.checks = box, {}
        local scroll = CreateFrame("ScrollFrame", nil, box)
        scroll:SetPoint("TOPLEFT", 6, -6)
        scroll:SetPoint("BOTTOMRIGHT", -26, 6)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal)
        edit:SetWidth(550)
        edit:SetScript("OnEscapePressed", function() dialog:Hide() end)
        scroll:SetScrollChild(edit)
        ns.ScrollBar(scroll)
        -- Keeps the text cursor in sight.
        edit:SetScript("OnCursorChanged", function(_, _, y, _, height)
            local top, view = scroll:GetVerticalScroll(), scroll:GetHeight()
            if -y < top then scroll:SetVerticalScroll(math.max(0, -y))
            elseif -y + height > top + view then scroll:SetVerticalScroll(-y + height - view) end
        end)
        box:EnableMouse(true)
        box:SetScript("OnMouseDown", function() edit:SetFocus() end)
        dialog.edit = edit
        dialog.action = ns.Button(dialog, "", 130, function() dialog.onAction(dialog.edit:GetText()) end)
        dialog.action:SetPoint("BOTTOMLEFT", 12, 12)
        dialog.close = ns.Button(dialog, CLOSE, 90, function() dialog:Hide() end)
        dialog.close:SetPoint("BOTTOMRIGHT", -12, 12)
    end
    dialog.box:SetPoint("TOPLEFT", 12, checks and -116 or -84)
    for _, b in ipairs(dialog.checks) do b:Hide() end
    for i, part in ipairs(checks and checks.parts or {}) do
        local b = ns.Pooled(dialog.checks, i, function()
            local f = CreateFrame("CheckButton", nil, dialog, "UICheckButtonTemplate")
            f:SetPoint("TOPLEFT", 10 + (i - 1) * 150, -86)
            f:SetHitRectInsets(0, -115, 0, 0)
            f.label = ns.Label(f)
            f.label:SetPoint("LEFT", f, "RIGHT", 2, 0)
            return f
        end)
        b.label:SetText(part[2])
        b:SetChecked(checks.on[part[1]] == true)
        b:SetScript("OnClick", function(self)
            checks.on[part[1]] = self:GetChecked() and true or nil
            if checks.changed then checks.changed() end
        end)
    end
    dialog.title:SetText(title)
    dialog.hint:SetText(hint)
    dialog.edit:SetText(text or "")
    dialog.onAction = onAction
    dialog.action:SetShown(onAction ~= nil)
    dialog.action:SetText(actionText or "")
    dialog:Show()
    dialog.edit:SetFocus()
    dialog.edit:HighlightText()
end
function ns.HideDialog() if dialog then dialog:Hide() end end
function ns.SetDialogText(text)
    dialog.edit:SetText(text)
    dialog.edit:SetFocus()
    dialog.edit:HighlightText()
end

-- A value to drag: a name, the bar, and the value as show(v) writes it. The mouse
-- wheel goes one step. onChange only runs for what the user does, not for Set.
function ns.Slider(parent, text, width, low, high, step, show, onChange)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 20)
    local name = ns.Label(f, "GameFontHighlightSmall")
    name:SetPoint("LEFT", 0, 0)
    name:SetText(text)
    f.value = ns.Label(f, "GameFontHighlightSmall", "RIGHT")
    f.value:SetPoint("RIGHT", 0, 0)
    local bar = CreateFrame("Slider", nil, f, "BackdropTemplate")
    f.bar = bar
    bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    ns.PaintBackdrop(bar, 0.15, 0.17, 0.23, 1)
    bar:SetOrientation("HORIZONTAL")
    bar:SetPoint("LEFT", 66, 0)
    bar:SetSize(width - 112, 12)
    bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    ns.PaintVertex(bar:GetThumbTexture(), 0.4, 0.5, 0.7, 1)
    bar:GetThumbTexture():SetSize(14, 12)
    bar:SetMinMaxValues(low, high)
    local now, quiet
    local function set(v, mine)
        v = math.max(low, math.min(high, math.floor(v / step + 0.5) * step))
        if v == now then return end
        now = v
        f.value:SetText(show(v))
        if mine then
            if f.before then f.before() end
            onChange(v)
        end
    end
    function f:Set(v)
        set(v)
        quiet = true
        bar:SetValue(now)
        quiet = nil
    end
    bar:SetScript("OnValueChanged", function(_, v) if not quiet then set(v, true) end end)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", function(_, delta) set(now + delta * step, true) f:Set(now) end)
    return f
end

function ns.ShowCopy(title, hint, text)
    -- Edit boxes swallow single pipes; doubling them keeps color codes intact.
    ns.ShowDialog(title, hint, (text:gsub("|", "||")))
end

-- One line of text. onDone gets the trimmed text ("" when cleared).
local prompt
-- suggest(text) -> { {label, value}... }: matches to click, shown as the user types.
function ns.Prompt(title, text, onDone, hint, suggest)
    if not prompt then
        prompt = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsPrompt")
        prompt:SetSize(380, 120)
        prompt:SetPoint("CENTER", 0, 120)
        prompt:SetFrameStrata("FULLSCREEN_DIALOG")
        ns.Movable(prompt)
        tinsert(UISpecialFrames, "GNAssignmentsPrompt")
        prompt.title = ns.Label(prompt, "GameFontNormal")
        prompt.title:SetPoint("TOPLEFT", 12, -10)
        local box = ns.Panel(prompt, 0.03, 0.03, 0.05, 1)
        box:SetPoint("TOPLEFT", 12, -30)
        box:SetPoint("TOPRIGHT", -12, -30)
        box:SetHeight(24)
        local edit = CreateFrame("EditBox", nil, box)
        edit:SetPoint("TOPLEFT", 6, 0)
        edit:SetPoint("BOTTOMRIGHT", -6, 0)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal)
        edit:SetMaxLetters(250)
        local function done()
            local value = ns.trim((edit:GetText():gsub("|", "")))
            prompt:Hide()
            prompt.onDone(value)
        end
        edit:SetScript("OnEnterPressed", done)
        prompt.picks = {}
        edit:SetScript("OnTextChanged", function(self)
            for _, b in ipairs(prompt.picks) do b:Hide() end
            local list = prompt.suggest and prompt.suggest(self:GetText()) or {}
            for i, s in ipairs(list) do
                local b = ns.Pooled(prompt.picks, i, function()
                    local b = ns.Button(prompt, "", 356, function(btn)
                        prompt:Hide()
                        prompt.onDone(btn.value)
                    end)
                    b:SetHeight(20)
                    b.text:SetJustifyH("LEFT")
                    return b
                end)
                b.value = s.value
                b:SetText(s.label)
                b:SetEnabled(s.value ~= nil)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", 12, -78 - (i - 1) * 22)
                b:Show()
            end
            prompt:SetHeight(120 + #list * 22)
        end)
        edit:SetScript("OnEscapePressed", function() prompt:Hide() end)
        prompt:HookScript("OnHide", function() if ns.PauseSpellScan then ns.PauseSpellScan() end end)
        prompt.edit, prompt.done = edit, done
        prompt.hint = ns.Label(prompt, "GameFontDisableSmall")
        prompt.hint:SetPoint("TOPLEFT", 12, -60)
        prompt.hint:SetPoint("TOPRIGHT", -12, -60)
        local ok = ns.Button(prompt, "OK", 80, done)
        ok:SetPoint("BOTTOMRIGHT", -12, 10)
        local cancel = ns.Button(prompt, CANCEL, 80, function() prompt:Hide() end)
        cancel:SetPoint("BOTTOMRIGHT", -98, 10)
    end
    prompt.title:SetText(title)
    prompt.hint:SetText(hint or "")
    prompt.onDone, prompt.suggest = onDone, suggest
    for _, b in ipairs(prompt.picks) do b:Hide() end
    prompt:SetHeight(120)
    prompt:Show()
    prompt.edit:SetText(text or "")
    prompt.edit:SetFocus()
    prompt.edit:HighlightText()
end

-- Draws the open prompt's matches again.
function ns.RefreshPrompt()
    if prompt and prompt:IsShown() and prompt.suggest then prompt.edit:GetScript("OnTextChanged")(prompt.edit) end
end

-- Continue / Cancel, for something that can't be taken back.
local confirm
function ns.Confirm(text, onContinue)
    if not confirm then
        confirm = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsConfirm")
        confirm:SetSize(400, 110)
        confirm:SetPoint("CENTER", 0, 180)
        confirm:SetFrameStrata("FULLSCREEN_DIALOG")
        confirm:EnableMouse(true)
        tinsert(UISpecialFrames, "GNAssignmentsConfirm")
        confirm.title = ns.Label(confirm, "GameFontNormal", "CENTER")
        confirm.title:SetPoint("TOP", 0, -10)
        confirm.title:SetText("GN Assignments")
        confirm.text = ns.Label(confirm, "GameFontHighlight", "CENTER")
        confirm.text:SetPoint("TOPLEFT", 16, -32)
        confirm.text:SetPoint("TOPRIGHT", -16, -32)
        confirm.text:SetWordWrap(true)
        confirm.go = ns.Button(confirm, "Continue", 140, function()
            confirm:Hide()
            local f = confirm.onContinue
            confirm.onContinue = nil
            if f then f() end
        end)
        confirm.go:SetBackdropColor(0.45, 0.12, 0.12, 1)
        confirm.go:SetPoint("BOTTOMRIGHT", confirm, "BOTTOM", -6, 12)
        confirm.cancel = ns.Button(confirm, CANCEL, 140, function() confirm:Hide() end)
        confirm.cancel:SetPoint("BOTTOMLEFT", confirm, "BOTTOM", 6, 12)
    end
    confirm.text:SetText(text)
    confirm.onContinue = onContinue
    confirm:SetHeight(math.max(110, (confirm.text:GetStringHeight() or 14) + 82))
    confirm:Show()
end

-- Something to read, with only OK.
local notice
function ns.Notice(title, text)
    if not notice then
        notice = ns.Panel(UIParent, 0.07, 0.08, 0.11, 0.98, "GNAssignmentsNotice")
        notice:SetWidth(420)
        notice:SetPoint("CENTER", 0, 220)
        notice:SetFrameStrata("FULLSCREEN_DIALOG")
        notice:SetToplevel(true)
        notice:SetFrameLevel(400) -- above the other dialogs
        ns.Movable(notice)
        tinsert(UISpecialFrames, "GNAssignmentsNotice")
        notice.title = ns.Label(notice, "GameFontNormal", "CENTER")
        notice.title:SetPoint("TOP", 0, -10)
        notice.text = ns.Label(notice, "GameFontHighlight")
        notice.text:SetPoint("TOPLEFT", 16, -32)
        notice.text:SetPoint("TOPRIGHT", -16, -32)
        notice.text:SetWordWrap(true)
        notice.text:SetSpacing(3)
        notice.ok = ns.Button(notice, "OK", 120, function() notice:Hide() end)
        notice.ok:SetPoint("BOTTOM", 0, 12)
    end
    notice.title:SetText(title)
    notice.text:SetText(text)
    notice:SetHeight((notice.text:GetStringHeight() or 14) + 82)
    notice:Show()
end

---------------------------------------------------------------------------
-- Menus
---------------------------------------------------------------------------

-- A menu in the colors of the window. build(root) adds the entries:
-- root:CreateTitle, CreateDivider, CreateButton(text, fn, data), and
-- CreateCheckbox / CreateRadio(text, isOn, fn, data). Buttons with entries of
-- their own open to the side.
local ROW, GAP, MOST = 24, 3, 540
local levels = {}
local Node = {}
Node.__index = Node
local function add(parent, kind, text, fn, data, sel)
    local n = setmetatable({ kind = kind, text = text, fn = fn, data = data, sel = sel, items = {} }, Node)
    table.insert(parent.items, n)
    return n
end
function Node:CreateTitle(text) return add(self, "title", text) end
function Node:CreateDivider() return add(self, "divider", "") end
function Node:CreateButton(text, fn, data) return add(self, "button", text, fn, data) end
function Node:CreateCheckbox(text, isOn, fn, data) return add(self, "check", text, fn, data, isOn) end
function Node:CreateRadio(text, isOn, fn, data) return add(self, "radio", text, fn, data, isOn) end

function ns.CloseMenus(from)
    for i = from or 1, #levels do levels[i]:Hide() end
end
local function overMenu()
    for _, m in ipairs(levels) do if m:IsShown() and m:IsMouseOver() then return true end end
    return false
end

local function marks(m)
    for _, r in ipairs(m.rows) do
        if r:IsShown() and r.node.sel then r.mark:SetShown(r.node.sel(r.node.data) and true or false) end
    end
end

local openLevel
local function entered(row)
    local m, n = row.menu, row.node
    if m.openRow == row then return end
    if m.openRow then m.openRow.open:Hide() end
    m.openRow = nil
    ns.CloseMenus(m.depth + 1)
    if #n.items > 0 then
        m.openRow = row
        row.open:Show()
        openLevel(m.depth + 1, n, row)
    end
end
local function clicked(row)
    local n = row.node
    if n.kind == "title" or n.kind == "divider" then return end
    if #n.items > 0 then return entered(row) end
    -- Checkboxes stay open, so several can be ticked in one go.
    if n.kind == "check" then
        n.fn(n.data)
        for _, m in ipairs(levels) do if m:IsShown() then marks(m) end end
        return
    end
    ns.CloseMenus()
    if n.fn then n.fn(n.data) end
end

local function newLevel(depth)
    local m = ns.Panel(UIParent, 0.05, 0.06, 0.085, 0.98)
    m.depth, m.rows = depth, {}
    m:SetFrameStrata("FULLSCREEN_DIALOG")
    m:SetFrameLevel(200 + depth * 20)
    m:SetBackdropBorderColor(0.29, 0.32, 0.4, 1)
    m:EnableMouse(true)
    m:Hide()
    m.scroll, m.content = ns.Scroll(m)
    if depth == 1 then
        -- Any click beside the menu closes it, and still does what it was for.
        m:SetScript("OnEvent", function(_, _, mouse)
            if overMenu() then return end
            m.closedBy = mouse == "LeftButton" and m.owner or nil
            m.closedAt = GetTime()
            ns.CloseMenus()
        end)
        m:SetScript("OnShow", function() m:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
        m:SetScript("OnHide", function() m:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
        m:SetScript("OnUpdate", function() if m.window and not m.window:IsVisible() then ns.CloseMenus() end end)
        -- Escape closes the menu only. Every other key goes on to the game.
        m:SetScript("OnKeyDown", function(_, key)
            if InCombatLockdown() then return end
            m:SetPropagateKeyboardInput(key ~= "ESCAPE")
            if key ~= "ESCAPE" then return end
            ns.CloseMenus()
            -- Back on at once: in combat it can't be changed, and a menu opened
            -- there must not swallow keys.
            C_Timer.After(0, function() if not InCombatLockdown() then m:SetPropagateKeyboardInput(true) end end)
        end)
    end
    return m
end

local function newRow(m)
    -- Looks like the boss buttons on the left of the window.
    local r = ns.Panel(m.content, 0.15, 0.17, 0.23, 1, nil, "Button")
    r.menu = m
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.open = r:CreateTexture(nil, "ARTWORK")
    r.open:SetPoint("TOPLEFT", 1, -1)
    r.open:SetPoint("BOTTOMRIGHT", -1, 1)
    ns.Paint(r.open, 0.16, 0.34, 0.55, 1)
    r.glow = r:CreateTexture(nil, "HIGHLIGHT")
    r.glow:SetAllPoints()
    ns.Paint(r.glow, 1, 1, 1, 0.08)
    r.box = ns.Panel(r, 0.03, 0.03, 0.05, 1)
    r.box:EnableMouse(false)
    r.box:SetSize(12, 12)
    r.box:SetPoint("LEFT", 9, 0)
    r.box:SetBackdropBorderColor(0.49, 0.53, 0.61, 1)
    r.mark = r.box:CreateTexture(nil, "OVERLAY")
    r.mark:SetPoint("TOPLEFT", 3, -3)
    r.mark:SetPoint("BOTTOMRIGHT", -3, 3)
    ns.Paint(r.mark, 1, 0.82, 0, 1)
    r.text = ns.Label(r, "GameFontHighlight")
    r.text:SetWordWrap(false)
    r.more = ns.Label(r, "GameFontHighlight", "RIGHT")
    r.more:SetPoint("RIGHT", -9, 0)
    r.more:SetText(">")
    r.more:SetTextColor(0.6, 0.64, 0.72, 1)
    r:SetScript("OnEnter", entered)
    r:SetScript("OnClick", clicked)
    return r
end

-- beside: the row this opens from. Without it the menu opens at the mouse.
function openLevel(depth, node, beside)
    levels[depth] = levels[depth] or newLevel(depth)
    local m, scale = levels[depth], levels[1].scale
    m.openRow = nil
    m:SetScale(scale)
    for _, r in ipairs(m.rows) do r:Hide() end
    local marked, sub = false, false
    for _, n in ipairs(node.items) do
        marked = marked or n.sel ~= nil
        sub = sub or #n.items > 0
    end
    local width, y = 130, 0
    for i, n in ipairs(node.items) do
        local r = ns.Pooled(m.rows, i, function() return newRow(m) end)
        local title, divider = n.kind == "title", n.kind == "divider"
        local left = title and 4 or marked and 29 or 10
        r.node = n
        r.open:Hide()
        local plain = (title or divider) and 0 or 1
        r:SetBackdropColor(0.15, 0.17, 0.23, plain)
        r:SetBackdropBorderColor(0.22, 0.24, 0.3, plain)
        r.glow:SetAlpha(plain)
        r.box:SetShown(n.sel ~= nil)
        r.more:SetShown(#n.items > 0)
        r.text:SetText(n.text)
        if title then r.text:SetTextColor(1, 0.82, 0, 1) else r.text:SetTextColor(1, 1, 1, 1) end
        r.text:ClearAllPoints()
        r.text:SetPoint("LEFT", left, 0)
        r.text:SetPoint("RIGHT", #n.items > 0 and -22 or -10, 0)
        width = math.max(width, left + r.text:GetUnboundedStringWidth() + (sub and 26 or 12))
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", 0, -y)
        local height = divider and 5 or ROW
        r:SetHeight(height)
        y = y + height + (divider and 0 or GAP)
    end
    width = math.min(width, 380)
    y = y - GAP
    -- In the menu's own units.
    local screenW, screenH = UIParent:GetWidth() / scale, UIParent:GetHeight() / scale
    local height = math.min(y, MOST, screenH - 20)
    local bar = y > height + 0.5 and 14 or 0
    m:SetSize(width + bar + 12, height + 12)
    m.scroll:ClearAllPoints()
    m.scroll:SetPoint("TOPLEFT", 6, -6)
    m.scroll:SetSize(width, height)
    m.content:SetSize(width, y)
    m.scroll:SetVerticalScroll(0)
    local x, top
    if beside then
        local from = beside.menu
        x, top = (from:GetLeft() or 0) + from:GetWidth() - 1, (beside:GetTop() or 0) + 6
        if x + m:GetWidth() > screenW then
            local other = (from:GetLeft() or 0) - m:GetWidth() + 1
            x = other > 0 and other or screenW - m:GetWidth()
        end
    else
        x, top = GetCursorPosition()
        x, top = x / m:GetEffectiveScale(), top / m:GetEffectiveScale()
    end
    x = math.max(0, math.min(x, screenW - m:GetWidth()))
    top = math.min(screenH, math.max(top, m:GetHeight()))
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top)
    m:Show()
    marks(m)
    m.scroll.PlaceBar()
end

function ns.Menu(owner, build)
    local root = setmetatable({ kind = "root", items = {} }, Node)
    build(root)
    levels[1] = levels[1] or newLevel(1)
    local m = levels[1]
    ns.CloseMenus()
    -- A second click on the button that opened it only closes it.
    local again = rawget(owner, "SetOn") and m.closedBy == owner and GetTime() - m.closedAt < 0.6
    m.closedBy = nil
    if again or #root.items == 0 then return root end
    GameTooltip:Hide()
    local top = owner
    while top:GetParent() and top:GetParent() ~= UIParent do top = top:GetParent() end
    m.owner, m.window = owner, top
    m.scale = top:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if not InCombatLockdown() then
        m:EnableKeyboard(true)
        m:SetPropagateKeyboardInput(true)
    end
    openLevel(1, root)
    return root
end

-- Every player with their characters. onPick(name)
function ns.PlayersMenu(root, onPick)
    for _, group in ipairs(ns.PlayersByRole()) do
        if #group.people > 0 then root:CreateTitle(group.label) end
        for _, person in ipairs(group.people) do
            if #person.chars == 1 and not person.nick then
                root:CreateButton(ns.ColorName(person.chars[1]), onPick, person.chars[1])
            elseif #person.chars > 0 then
                local sub = root:CreateButton(person.nick or (ns.Base(person.chars[1])))
                for _, char in ipairs(person.chars) do sub:CreateButton(ns.ColorName(char), onPick, char) end
            end
        end
    end
end

-- This boss's roster, the role groups, then everyone else. onPick(name)
function ns.AssignMenu(root, boss, onPick, withTokens)
    for _, name in ipairs((ns.Sorted(boss.roster))) do root:CreateButton(ns.ColorName(name), onPick, name) end
    if withTokens then
        root:CreateDivider()
        for _, token in ipairs(ns.tokens) do root:CreateButton(token, onPick, token) end
    end
    root:CreateDivider()
    ns.PlayersMenu(root:CreateButton("Not on this boss"), onPick)
end

-- Which place in another box an assignment follows. name = who it is now, own = its
-- row, if it's in one. set(nil or { sec, line, i })
function ns.FollowMenu(root, boss, name, now, own, set)
    local function is(sec, line, i) return function() return now ~= nil and now.sec == sec and now.line == line and now.i == i end end
    root:CreateRadio("Nothing", function() return now == nil end, function() set() end)
    local boxes, here = {}, {}
    for _, section in ipairs(boss.sections) do
        local places, many = {}, false
        for _, line in ipairs(section.lines or {}) do
            if not own or not ns.LeadsTo(boss, line, own) then
                if #line.names > 1 then many = true end
                for i = 1, math.max(1, #line.names) do
                    local place = { sec = section.id, line = line.id, i = i, row = line }
                    places[#places + 1] = place
                    if name and line.names[i] and ns.Key(line.names[i]) == ns.Key(name) then here[#here + 1] = place end
                end
            end
        end
        if #places > 0 then boxes[#boxes + 1] = { section = section, places = places, many = many } end
    end
    local function add(to, place, text)
        to:CreateRadio(text, is(place.sec, place.line, place.i), function() set({ sec = place.sec, line = place.line, i = place.i }) end)
    end
    if #here > 0 then
        root:CreateDivider()
        root:CreateTitle("Where " .. ns.Base(name) .. " is now")
        for _, place in ipairs(here) do add(root, place, ns.PlaceText(boss, place)) end
    end
    root:CreateDivider()
    if #boxes == 0 then root:CreateTitle("No other rows on this boss yet") return end
    for _, box in ipairs(boxes) do
        local section = box.section
        local sub = root:CreateButton((section.phase ~= "" and section.phase .. ": " or "") .. section.title)
        local parent, last = sub, nil
        for _, place in ipairs(box.places) do
            local line = place.row
            local row = line.label or #section.lines > 1 and "Row " .. ns.IndexOf(section.lines, line)
            if box.many and row and line ~= last then parent = sub:CreateButton(row) end
            last = line
            add(parent, place, ((box.many or not row) and "Place " .. place.i or row) .. "  " .. (line.names[place.i] and ns.ColorName(line.names[place.i]) or "|cff9aa4b8nobody yet|r"))
        end
    end
end

-- Makes everyone in a box or picture follow their place in another box.
function ns.FollowAllMenu(root, boss, players, own, go)
    local any
    for _, section in ipairs(boss.sections) do
        local n = ns.FollowBox(boss, section, players, own)
        if n > 0 then
            any = true
            root:CreateButton(("%s%s  |cff9aa4b8%d of %d|r"):format(section.phase ~= "" and section.phase .. ": " or "", section.title, n, #players), function()
                go(function() ns.FollowBox(boss, section, players, own, true) end)
            end)
        end
    end
    if not any then root:CreateTitle("Nobody here is in another box") end
    root:CreateDivider()
    root:CreateButton("Nothing", function() go(function() for _, p in ipairs(players) do p.set() end end) end)
end

-- Phase > spell > every cast / one cast. isOn(ability, n), onPick(ability, n).
-- Without isOn the entries are plain buttons that close the menu.
function ns.CastMenu(root, tl, isOn, onPick, extra)
    if #tl.abilities == 0 then
        if tl.source then
            root:CreateTitle("No casts known for this boss")
        else
            root:CreateTitle("Needs Northern Sky Raid Tools,")
            root:CreateTitle("or casts added on the Timeline tab")
        end
        return
    end
    for _, p in ipairs(tl.phases) do
        local parent = #tl.phases > 1 and root:CreateButton(ns.PhaseName(p.ph)) or root
        for _, a in ipairs(tl.abilities) do
            if a.ph == p.ph and #a.times > 0 then
                local sub = parent:CreateButton(ns.IconText(a.spell) .. " " .. a.name)
                if extra then extra(sub, a) end
                local function item(text, n)
                    if isOn then
                        sub:CreateCheckbox(text, function() return isOn(a, n) end, function() onPick(a, n) end)
                    else
                        sub:CreateButton(text, function() onPick(a, n) end)
                    end
                end
                item("Every cast", 0)
                for n, t in ipairs(a.times) do item(("Cast %d at %s"):format(n, ns.TimeText(t)), n) end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Dragging
---------------------------------------------------------------------------

local ghost
-- Each entry is called with the payload on drop; the first to return true wins.
ns.dropTargets = {}

function ns.Draggable(f, getPayload)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        local payload, text = getPayload(self)
        if not payload then return end
        if not ghost then
            ghost = ns.Panel(UIParent, 0.1, 0.12, 0.18, 0.95)
            ghost:SetFrameStrata("TOOLTIP")
            ghost.text = ns.Label(ghost, "GameFontHighlight")
            ghost.text:SetPoint("CENTER")
        end
        ghost.payload = payload
        ghost.text:SetText(text)
        ghost:SetSize(ghost.text:GetStringWidth() + 14, 22)
        local function follow()
            local x, y = GetCursorPosition()
            local scale = ghost:GetEffectiveScale()
            ghost:ClearAllPoints()
            ghost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x / scale + 14, y / scale)
        end
        follow()
        ghost:SetScript("OnUpdate", follow)
        ghost:Show()
    end)
    f:SetScript("OnDragStop", function()
        if not ghost or not ghost.payload then return end
        local payload = ghost.payload
        ghost.payload = nil
        ghost:Hide()
        for _, target in ipairs(ns.dropTargets) do
            if target(payload) then return end
        end
    end)
end

-- Calls onMove while the left button is held and the mouse has moved, then
-- onDone. It doesn't depend on the clicked frame, which may be redrawn meanwhile.
local driver
function ns.Drag(onMove, onDone)
    driver = driver or CreateFrame("Frame")
    local x0, y0 = GetCursorPosition()
    local moved
    driver:SetScript("OnUpdate", function()
        local x, y = GetCursorPosition()
        moved = moved or math.abs(x - x0) + math.abs(y - y0) > 4
        if moved then onMove() end
        if not IsMouseButtonDown("LeftButton") then
            driver:SetScript("OnUpdate", nil)
            if moved and onDone then onDone() end
        end
    end)
end

-- Cursor position inside a frame, in the frame's own units from its top left.
function ns.CursorIn(f)
    local x, y = GetCursorPosition()
    local scale = f:GetEffectiveScale()
    return x / scale - (f:GetLeft() or 0), (f:GetTop() or 0) - y / scale
end
