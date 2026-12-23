local ADDON_NAME = ...
local TITLE = "Auto Loot Roller Forever"
local ROLL_PASS, ROLL_NEED, ROLL_GREED = 0, 1, 2

local qualities = {
    { id = 2, label = "Greens",  color = "ff1eff00" },
    { id = 3, label = "Blues",   color = "ff559dff" },
    { id = 4, label = "Purples", color = "ffc189ff" },
    { id = 5, label = "Oranges", color = "ffff8000" },
}

local actions = {
    { key = "DEFAULT", label = "Default Prompt" },
    { key = "PASS",    label = PASS or "Pass" },
    { key = "NEED",    label = NEED or "Need" },
    { key = "GREED",   label = GREED or "Greed" },
}

local validActions = {}
for _, action in ipairs(actions) do
    validActions[action.key] = true
end

local db, panel, category
local rolls = {}
local needIDs, needNames
local needWindow
local needEditors = {}

local function InitializeDatabase()
    if type(AutoLootRollerForeverDB) ~= "table" then
        AutoLootRollerForeverDB = {}
    end
    db = AutoLootRollerForeverDB

    if type(db.enabled) ~= "boolean" then db.enabled = true end
    if type(db.needList) ~= "string" then db.needList = "" end
    if type(db.actions) ~= "table" then db.actions = {} end
    for _, row in ipairs(qualities) do
        if not validActions[db.actions[row.id]] then
            db.actions[row.id] = "DEFAULT"
        end
    end
    needIDs, needNames = nil, nil
end

local function ItemID(text)
    return text and (text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$"))
end

local function ParseNeedEntry(line)
    local id = ItemID(line)
    -- Keep the displayed name as a fallback when a link isn't available.
    local name = line:match("%[([^%]]+)%]")
    if not name and not id then
        name = line:match("^%s*(.-)%s*$")
    end
    return id, name
end

local function RebuildNeedList()
    needIDs, needNames = {}, {}
    for line in db.needList:gmatch("[^\r\n]+") do
        local id, name = ParseNeedEntry(line)
        if id then
            needIDs[id] = true
        end

        if name and name ~= "" then
            needNames[name] = true
        end
    end
end

local function IsNeedListed(link, name)
    if not needIDs then RebuildNeedList() end
    return needIDs[ItemID(link)] or needNames[name]
end

local function ChooseRoll(action, canNeed, canGreed)
    if action == "NEED" and canNeed then return ROLL_NEED end
    if action == "NEED" or action == "GREED" then
        return canGreed and ROLL_GREED or ROLL_PASS
    end
    if action == "PASS" then return ROLL_PASS end
    -- Default Prompt and unknown qualities stay with Blizzard.
end

local function RemoveAnsweredPrompt(id)
    local container = GroupLootContainer
    if container then
        -- A fifth simultaneous item can still be in the waiting queue.
        for i = #container.waitingRolls, 1, -1 do
            if container.waitingRolls[i].rollID == id then
                table.remove(container.waitingRolls, i)
            end
        end
        for _, frame in pairs(container.rollFrames) do
            if frame.rollID == id then
                -- Let Blizzard reflow the remaining frames and promote a queued roll.
                GroupLootContainer_RemoveFrame(container, frame)
                break
            end
        end
    end

    local gamepad = GamepadGroupLootRollFrame
    if gamepad and gamepad.waitingRolls then
        for _, entry in ipairs(gamepad.waitingRolls) do
            if entry.rollID == id then
                gamepad:RemoveRoll(id)
                break
            end
        end
    end
end

local function CleanupRoll(id, roll, retry)
    if rolls[id] ~= roll then return end

    -- A successful Lua call alone doesn't prove the client accepted a roll.
    -- Never take away a choice that the client still considers outstanding.
    for _, activeID in ipairs(GetActiveLootRollIDs()) do
        if not canaccessvalue(activeID) then return end
        if activeID == id then
            if not retry then
                C_Timer.After(0.25, function() CleanupRoll(id, roll, true) end)
            end
            return
        end
    end

    if roll.confirmed then
        local popup = StaticPopup_FindVisible("CONFIRM_LOOT_ROLL")
        if popup and canaccessallvalues(popup.data, popup.data2)
            and popup.data == id and popup.data2 == roll.choice then
            StaticPopup_Hide("CONFIRM_LOOT_ROLL", id)
        end
    end
    RemoveAnsweredPrompt(id)
end

local function ConfirmRoll(id, choice)
    local roll = rolls[id]
    if not db.enabled or not roll or not roll.pending or choice ~= roll.choice then
        return
    end
    roll.pending = false
    local ok, result = pcall(ConfirmLootRoll, id, choice)
    roll.confirmed = ok and result ~= false
end

local function StartRoll(id, duration)
    if not db.enabled or rolls[id] then return end

    local _, name, _, quality, binds, canNeed, canGreed = GetLootRollItemInfo(id)
    local link = GetLootRollItemLink(id)
    if not canaccessallvalues(name, quality, binds, canNeed, canGreed, link)
        or not name or not quality then
        return
    end

    local action = IsNeedListed(link, name) and "NEED" or db.actions[quality]
    local choice = ChooseRoll(action, canNeed, canGreed)
    if choice == nil then return end

    local pending = binds and choice ~= ROLL_PASS
    if pending then
        -- Blizzard reuses one exclusive dialog. Don't replace a manual decision.
        local popup = StaticPopup_FindVisible("CONFIRM_LOOT_ROLL")
        if popup then
            if not canaccessallvalues(popup.data, popup.data2) then return end
            local previous = rolls[popup.data]
            if not previous or not previous.confirmed or previous.choice ~= popup.data2 then
                return
            end
        end
    end

    -- CONFIRM_LOOT_ROLL can fire inside RollOnLoot. Arm only this ID and choice.
    local roll = { choice = choice, pending = pending }
    rolls[id] = roll
    local ok, result = pcall(RollOnLoot, id, choice)
    if not ok or result == false then
        rolls[id] = nil
        return
    end

    -- Wait for all of Blizzard's event handlers, in either registration order.
    C_Timer.After(0, function()
        roll.pending = false
        if not pending or roll.confirmed then
            CleanupRoll(id, roll)
        end
    end)
    C_Timer.After((duration or 60000) / 1000 + 1, function()
        if rolls[id] == roll then rolls[id] = nil end
    end)
end

local function RefreshNeedEditors()
    for _, edit in ipairs(needEditors) do
        if edit:GetText() ~= db.needList then
            edit:SetText(db.needList)
            edit:SetCursorPosition(0)
        end
    end
end

local function SaveNeedList(text)
    if text == db.needList then return end
    db.needList = text
    needIDs, needNames = nil, nil
    RefreshNeedEditors()
end

local function AddNeedItem(entry, edit)
    if entry == "" or entry:find("[\r\n]") or entry:find("|H.-|H")
        or (entry:find("|", 1, true) and not entry:match("|Hitem:%d+[^|]*|h%[.-%]|h")) then
        DEFAULT_CHAT_FRAME:AddMessage("Type /alr add followed by a space, then Shift-click one item or type its name or ID.")
        return
    end

    if not needIDs then RebuildNeedList() end
    local id, name = ParseNeedEntry(entry)
    if (id and needIDs[id]) or (not id and needNames[name]) then
        DEFAULT_CHAT_FRAME:AddMessage(entry .. " is already on the Need List.")
        return
    end
    local text = db.needList
    local separator = text ~= "" and not text:match("[\r\n]$") and "\n" or ""
    local line = separator .. entry .. "\n"
    if edit then
        -- Keep the caret at the new line and let OnTextChanged save the edit.
        edit:SetCursorPosition(#text)
        edit:Insert(line)
    else
        SaveNeedList(text .. line)
        DEFAULT_CHAT_FRAME:AddMessage("Added " .. entry .. " to the Need List.")
    end
end

local function InstallLinkHook()
    -- Item clicks in bags and chat both go through ChatFrameUtil. A secure
    -- post-hook leaves the client's link handler and return value intact.
    local insertedID
    hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
        if not IsModifiedClick("CHATLINK") or not canaccessvalue(link) or type(link) ~= "string" then
            return
        end
        -- Let the chat box collect links for /alr add and normal messages.
        if ChatFrameUtil.GetActiveWindow() then return end
        local edit
        for _, candidate in ipairs(needEditors) do
            if candidate:IsVisible() and candidate:HasFocus() then
                edit = candidate
                break
            end
        end
        if not edit then return end
        local id = link:match("|Hitem:(%d+)")
        if not id or insertedID == id then return end

        -- An unhandled chat click can reach InsertLink twice in the same frame.
        insertedID = id
        C_Timer.After(0, function() insertedID = nil end)

        AddNeedItem(link, edit)
    end)

    -- Shift-click on a bag stack also requests a split if chat didn't consume it.
    if StackSplitFrame then
        StackSplitFrame:HookScript("OnShow", function(self)
            local owner = self.owner
            if insertedID and owner and owner.GetBagID
                and C_Container.GetContainerItemID(owner:GetBagID(), owner:GetID()) == tonumber(insertedID) then
                self:Hide()
            end
        end)
    end
end

local function Label(text, font, anchor, x, y, width)
    local label = panel:CreateFontString(nil, "ARTWORK", font)
    label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, y)
    label:SetJustifyH("LEFT")
    if width then label:SetWidth(width) end
    label:SetText(text)
    return label
end

local function CreateDropdown(row, previous)
    local dropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", previous == panel.enabled and 118 or 0, -10)
    dropdown:SetWidth(174)
    dropdown.Text:SetJustifyH("LEFT")

    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("LEFT", dropdown, "LEFT", -114, 0)
    label:SetJustifyH("LEFT")
    label:SetWidth(105)
    label:SetText("|c" .. row.color .. row.label .. "|r")

    local function Selected(key) return db.actions[row.id] == key end
    local function Select(key) db.actions[row.id] = key end
    dropdown:SetupMenu(function(_, root)
        for _, action in ipairs(actions) do
            root:CreateRadio(action.label, Selected, Select, action.key)
        end
    end)
    return dropdown
end

local function CreateNeedEditor(parent, name, width, height)
    local scroll = CreateFrame("ScrollFrame", name, parent, "InputScrollFrameTemplate")
    scroll:SetSize(width, height)
    scroll:EnableMouse(true)
    scroll.CharCount:Hide()
    local edit = scroll.EditBox
    edit:SetWidth(width - 18)
    edit:SetFontObject(ChatFontNormal)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:EnableMouse(true)
    ScrollingEdit_OnLoad(edit)
    edit:HookScript("OnTextChanged", function(self) SaveNeedList(self:GetText()) end)
    parent:HookScript("OnHide", function() edit:ClearFocus() end)
    needEditors[#needEditors + 1] = edit
    return scroll
end

local function CreateNeedWindow()
    -- A normal UIParent frame can stay open alongside bags and chat.
    local name = "AutoLootRollerForeverNeedWindow"
    local window = CreateFrame("Frame", name, UIParent, "BasicFrameTemplateWithInset")
    window:Hide()
    window:SetSize(426, 306)
    window:SetPoint("CENTER", UIParent, "CENTER", -120, 30)
    window.TitleText:SetText(TITLE .. " - Need List")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    table.insert(UISpecialFrames, name)

    local help = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    help:SetPoint("TOPLEFT", 18, -36)
    help:SetWidth(390)
    help:SetJustifyH("LEFT")
    help:SetText("Open your bags, click the box, then Shift-click items or chat links. You can also type one item name or ID per line.")
    local scroll = CreateNeedEditor(window, name .. "Scroll", 380, 170)
    scroll:SetPoint("TOPLEFT", 23, -82)

    local status = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    status:SetPoint("BOTTOMLEFT", 18, 20)
    status:SetText("Changes save automatically.")
    local done = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    done:SetSize(86, 23)
    done:SetPoint("BOTTOMRIGHT", -14, 13)
    done:SetText(DONE or "Done")
    done:SetScript("OnClick", function() window:Hide() end)
    return window
end

local function OpenNeedWindow()
    if not needWindow then needWindow = CreateNeedWindow() end
    RefreshNeedEditors()
    needWindow:Show()
    needWindow:Raise()
end

local function CreateOptions()
    panel = CreateFrame("Frame", "AutoLootRollerForeverOptionsPanel", UIParent)
    panel:Hide()
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(TITLE)

    local enabled = CreateFrame("CheckButton", "AutoLootRollerForeverEnabledCheck", panel, "UICheckButtonTemplate")
    enabled:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -4, -12)
    enabled.Text:SetText("Enable automatic loot rolling")
    enabled:SetScript("OnClick", function(self) db.enabled = self:GetChecked() end)
    panel.enabled = enabled

    local dropdowns = {}
    local previous = enabled
    for i, row in ipairs(qualities) do
        previous = CreateDropdown(row, previous)
        dropdowns[i] = previous
    end
    local note = Label("Default Prompt leaves the choice to you. If Need is unavailable, the addon tries Greed. If Greed is unavailable, it passes.",
        "GameFontHighlightSmall", previous, -114, -18, 510)
    local heading = Label("Need List", "GameFontNormal", note, 0, -22)
    local help = Label("Type one item name or ID per line. Listed items roll Need before quality rules. To add links from your bags or chat, open the separate window or use /alr add outside Options.",
        "GameFontHighlightSmall", heading, 0, -6, 510)

    local scroll = CreateNeedEditor(panel, "AutoLootRollerForeverNeedList", 500, 132)
    scroll:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 5, -14)
    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", -5, -16)
    open:SetSize(199, 24)
    open:SetText("Open Separate Window")
    open:SetScript("OnClick", function()
        -- Use the normal close path so WoW can handle any unapplied settings.
        SettingsPanel:Close(true)
        if not SettingsPanel:IsShown() then OpenNeedWindow() end
    end)
    Label("or type /alr list outside Options", "GameFontHighlightSmall", open, 211, 18)
    panel:SetScript("OnShow", function()
        if needWindow then needWindow:Hide() end
    end)
    InstallLinkHook()

    function panel:OnRefresh()
        enabled:SetChecked(db.enabled)
        for _, dropdown in ipairs(dropdowns) do dropdown:GenerateMenu() end
        RefreshNeedEditors()
    end

    function panel:OnDefault()
        AutoLootRollerForeverDB = {}
        InitializeDatabase()
        self:OnRefresh()
    end

    category = Settings.RegisterCanvasLayoutCategory(panel, TITLE)
    Settings.RegisterAddOnCategory(category)
    panel:OnRefresh()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, id, arg)
    if event == "ADDON_LOADED" then
        if id ~= ADDON_NAME then return end
        self:UnregisterEvent(event)
        InitializeDatabase()
        CreateOptions()
        self:RegisterEvent("START_LOOT_ROLL")
        self:RegisterEvent("CONFIRM_LOOT_ROLL")
        self:RegisterEvent("CANCEL_LOOT_ROLL")
        self:RegisterEvent("CANCEL_ALL_LOOT_ROLLS")
        self:RegisterEvent("PLAYER_LEAVING_WORLD")
    elseif event == "CANCEL_ALL_LOOT_ROLLS" or event == "PLAYER_LEAVING_WORLD" then
        rolls = {}
    elseif canaccessallvalues(id, arg) and id then
        if event == "START_LOOT_ROLL" then
            StartRoll(id, arg)
        elseif event == "CONFIRM_LOOT_ROLL" then
            ConfirmRoll(id, arg)
        elseif event == "CANCEL_LOOT_ROLL" then
            rolls[id] = nil
        end
    end
end)

SLASH_AUTOLOOTROLLERFOREVER1 = "/alr"
SLASH_AUTOLOOTROLLERFOREVER2 = "/autolootroller"
SLASH_AUTOLOOTROLLERFOREVER3 = "/autolootrollerforever"
SlashCmdList.AUTOLOOTROLLERFOREVER = function(message)
    if not db or not canaccessvalue(message) then return end
    local command, entry = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    command = command:lower()
    if command == "add" then
        AddNeedItem(entry)
    elseif command == "list" and entry == "" then
        OpenNeedWindow()
    elseif (command == "on" or command == "off") and entry == "" then
        db.enabled = command == "on"
        panel.enabled:SetChecked(db.enabled)
        DEFAULT_CHAT_FRAME:AddMessage(TITLE .. (db.enabled and " enabled." or " disabled."))
    else
        Settings.OpenToCategory(category:GetID())
    end
end
