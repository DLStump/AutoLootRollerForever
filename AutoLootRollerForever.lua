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

local function RebuildNeedList()
    needIDs, needNames = {}, {}
    for line in db.needList:gmatch("[^\r\n]+") do
        local id = ItemID(line)
        if id then
            needIDs[id] = true
        end

        -- Keep the displayed name as a fallback when a link isn't available.
        local name = line:match("%[([^%]]+)%]")
        if not name and not id then
            name = line:match("^%s*(.-)%s*$")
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

local function InstallLinkHook(edit)
    -- Item clicks in bags and chat both go through ChatFrameUtil. A secure
    -- post-hook leaves the client's link handler and return value intact.
    local insertedID
    hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
        if not edit:IsVisible() or not edit:HasFocus() or not IsModifiedClick("CHATLINK")
            or not canaccessvalue(link) or type(link) ~= "string" then
            return
        end
        local id = link:match("|Hitem:(%d+)")
        if not id or insertedID == id then return end

        -- An unhandled chat click can reach InsertLink twice in the same frame.
        insertedID = id
        C_Timer.After(0, function() insertedID = nil end)

        local text = edit:GetText()
        local separator = text ~= "" and not text:match("[\r\n]$") and "\n" or ""
        edit:SetCursorPosition(#text)
        edit:Insert(separator .. link .. "\n")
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
    local help = Label("Click the box, then type item names or Shift-click items to add links. Use one item per line. Listed items roll Need before the quality rules apply.",
        "GameFontHighlightSmall", heading, 0, -6, 510)

    local scroll = CreateFrame("ScrollFrame", "AutoLootRollerForeverNeedList", panel, "InputScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 5, -14)
    scroll:SetSize(500, 132)
    scroll:EnableMouse(true)
    scroll.CharCount:Hide()
    local edit = scroll.EditBox
    edit:SetWidth(482)
    edit:SetFontObject(ChatFontNormal)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:EnableMouse(true)
    ScrollingEdit_OnLoad(edit)
    edit:HookScript("OnTextChanged", function(self)
        local text = self:GetText()
        if text ~= db.needList then
            db.needList = text
            needIDs, needNames = nil, nil
        end
    end)
    panel:SetScript("OnHide", function() edit:ClearFocus() end)
    InstallLinkHook(edit)

    function panel:OnRefresh()
        enabled:SetChecked(db.enabled)
        for _, dropdown in ipairs(dropdowns) do dropdown:GenerateMenu() end
        if edit:GetText() ~= db.needList then
            edit:SetText(db.needList)
            edit:SetCursorPosition(0)
        end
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
    if not db then return end
    local command = (message or ""):lower():match("^%s*(.-)%s*$")
    if command == "on" or command == "off" then
        db.enabled = command == "on"
        panel.enabled:SetChecked(db.enabled)
        DEFAULT_CHAT_FRAME:AddMessage(TITLE .. (db.enabled and " enabled." or " disabled."))
    else
        Settings.OpenToCategory(category:GetID())
    end
end
