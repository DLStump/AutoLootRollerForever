-- Run from the repository root with Lua 5.1. Nothing here is loaded by WoW.
local function noop() end
ScrollingEdit_OnLoad = ScrollingEdit_OnLoad or noop
local assertions = 0
local function eq(actual, expected, description)
    assert(actual == expected, ("%s: expected %s, got %s"):format(description, tostring(expected), tostring(actual)))
    assertions = assertions + 1
end

local events, panel, dropdowns, edit, shifted, lastCategory
local window, separateEdit, openButton, doneButton, activeChat, blockClose, feedback
local Widget = {}
local function widget()
    return setmetatable({ scripts = {}, text = "", visible = true }, { __index = Widget })
end
function Widget:SetScript(key, fn) self.scripts[key] = fn end
Widget.HookScript = Widget.SetScript
function Widget:RegisterEvent(key) self[key] = true end
function Widget:UnregisterEvent(key) self[key] = nil end
function Widget:Hide()
    self.visible = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Widget:Show()
    self.visible = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Widget:IsVisible() return self.visible and (not self.parent or self.parent:IsVisible()) end
function Widget:SetFocus() self.focus = true end
function Widget:CreateFontString() return widget() end
function Widget:SetText(text)
    self.text = text
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function Widget:GetText() return self.text end
function Widget:SetChecked(value) self.checked = value end
function Widget:GetChecked() return self.checked end
function Widget:SetCursorPosition(index) self.pos = index end
function Widget:Insert(text)
    self:SetText(self.text:sub(1, self.pos) .. text .. self.text:sub(self.pos + 1))
    self.pos = self.pos + #text
end
function Widget:ClearFocus() self.focus = false end
function Widget:HasFocus() return self.focus end
function Widget:SetJustifyH(value) self.justify = value end
function Widget:SetupMenu(generator) self.generator = generator end
function Widget:GenerateMenu()
    local choices = {}
    self.generator(self, { CreateRadio = function(_, label, selected, select, key)
        choices[key] = function() select(key) end
        if selected(key) then self.selected = label end
    end })
    self.choices = choices
end
function Widget:Choose(key)
    self.choices[key]()
    self:GenerateMenu()
end
for _, method in ipairs({"SetSize", "SetWidth", "SetPoint", "SetFontObject", "SetMultiLine", "SetAutoFocus", "EnableMouse",
        "SetClampedToScreen", "SetMovable", "RegisterForDrag", "SetToplevel", "Raise"}) do
    Widget[method] = noop
end

UIParent = widget()
function CreateFrame(kind, name, parent, template)
    local f = widget()
    f.parent = parent
    if not name and kind == "Frame" then events = f
    elseif template == "BasicFrameTemplateWithInset" then
        window = f
        f.TitleText = widget()
    elseif kind == "Button" then
        if parent == window then doneButton = f else openButton = f end
    elseif kind == "DropdownButton" then
        assert(template == "WowStyle1DropdownTemplate")
        dropdowns[#dropdowns + 1] = f
        f.Text = widget()
    elseif kind == "CheckButton" then f.Text = widget()
    elseif kind == "ScrollFrame" then
        assert(template == "InputScrollFrameTemplate")
        f.EditBox, f.CharCount = widget(), widget()
        f.EditBox.parent = f
        if parent == window then separateEdit = f.EditBox else edit = f.EditBox end
    end
    return f
end
Settings = {
    RegisterCanvasLayoutCategory = function(frame, title)
        panel = frame
        return {GetID = function() return 127 end}
    end,
    RegisterAddOnCategory = noop,
    OpenToCategory = function(id) lastCategory = id; panel:Show(); panel:OnRefresh() end,
}
SettingsPanel = {
    Close = function(_, skipMenu)
        assert(skipMenu == true)
        if not blockClose then panel:Hide() end
    end,
    IsShown = function() return panel.visible end,
}
function hooksecurefunc(target, name, hook)
    local original = target[name]
    target[name] = function(...)
        local result = original(...)
        hook(...)
        return result
    end
end
function IsModifiedClick(key) return shifted and key == "CHATLINK" end
DEFAULT_CHAT_FRAME, SlashCmdList = { AddMessage = function(_, message) feedback = message end }, {}
C_Container = {GetContainerItemID = function() return 101 end}
local timers = {}
C_Timer = { After = function(delay, fn) table.insert(timers, {delay, fn}) end }
local function tick(limit)
    local jobs = timers
    timers = {}
    for _, job in ipairs(jobs) do
        if job[1] <= (limit or 0) then job[2]() else table.insert(timers, job) end
    end
end

local secret = {}
function canaccessvalue(value) return value ~= secret end
function canaccessallvalues(...)
    for i = 1, select("#", ...) do
        if not canaccessvalue(select(i, ...)) then return false end
    end
    return true
end
local function fire(event, ...)
    if events[event] then events.scripts.OnEvent(events, event, ...) end
end

local item, popup, calls, confirmations, pending, simulate
local function link(id, name)
    return "|cffa335ee|Hitem:" .. id .. ":0:0:0|h[" .. name .. "]|h|r"
end
function GetLootRollItemInfo(id)
    return 1, item.name, 1, item.q, item.binds, item.need, item.greed
end
function GetLootRollItemLink(id) return item.link end
function GetActiveLootRollIDs() return pending end
function StaticPopup_FindVisible(which) return popup end
function StaticPopup_Hide(which, id)
    assert(which == "CONFIRM_LOOT_ROLL" and popup.data == id)
    popup = nil
end
function RollOnLoot(id, choice)
    table.insert(calls, {id, choice})
    if simulate then return simulate(id, choice) end
end
function ConfirmLootRoll(id, choice)
    table.insert(confirmations, {id, choice})
end
function GroupLootContainer_RemoveFrame(container, frame)
    for i, active in pairs(container.rollFrames) do
        if active == frame then container.rollFrames[i] = nil end
    end
end

local db, slash
local function loadAddon(saved)
    calls, confirmations, pending, dropdowns, timers = {}, {}, {}, {}, {}
    UISpecialFrames, window, separateEdit, activeChat = {}, nil, nil, nil
    AutoLootRollerForeverDB = saved
    StackSplitFrame, ChatFrameUtil = widget(), {InsertLink = function() return false end}
    ChatFrameUtil.GetActiveWindow = function() return activeChat end
    GroupLootContainer = {rollFrames = {}, waitingRolls = {}}
    GamepadGroupLootRollFrame = {waitingRolls = {}, RemoveRoll = function(self, id)
        assert(self.waitingRolls[1].rollID == id)
        table.remove(self.waitingRolls, 1)
    end}
    assert(loadfile("AutoLootRollerForever.lua"))("AutoLootRollerForever")
    fire("ADDON_LOADED", "OtherAddon")
    eq(events.START_LOOT_ROLL, nil, "wait for own saved variables")
    fire("ADDON_LOADED", "AutoLootRollerForever")
    db, slash = AutoLootRollerForeverDB, SlashCmdList.AUTOLOOTROLLERFOREVER
end

AutoLootRollerDB = {enabled = false}
loadAddon()
eq(db.enabled, true, "default enabled")
eq(db.needList, "", "empty list")
eq(#dropdowns, 4, "quality rows")
eq(SLASH_AUTOLOOTROLLERFOREVER1, "/alr", "short slash command")
eq(SLASH_AUTOLOOTROLLERFOREVER2, "/autolootroller", "original long command")
slash("")
eq(lastCategory, 127, "open registered category")
for i, dropdown in ipairs(dropdowns) do
    eq(dropdown.selected, "Default Prompt", "initial selection")
    eq(dropdown.Text.justify, "LEFT", "left aligned")
    for _, key in ipairs({"NEED", "PASS", "GREED", "DEFAULT"}) do
        dropdown:Choose(key)
        eq(db.actions[i+1], key, "save to correct row")
    end
end
panel.enabled:SetChecked(false)
panel.enabled.scripts.OnClick(panel.enabled)
eq(db.enabled, false, "checkbox disabled")
slash(" ON ")
eq(panel.enabled.checked, true, "slash command refreshed checkbox")

local itemLink = link(101, "Linked Ring")
edit:SetText("  Typed Blade  \r\n[Silver Staff]\n103")
blockClose = true
openButton.scripts.OnClick()
eq(window, nil, "respect Options with unapplied settings")
blockClose = false
openButton.scripts.OnClick()
eq(panel.visible, false, "leave Options first")
eq(window.parent, UIParent, "editor is independent of Options")
eq(separateEdit:IsVisible(), true, "usable with Options hidden")
eq(separateEdit:GetText(), edit:GetText(), "same saved list")
eq(UISpecialFrames[1], "AutoLootRollerForeverNeedWindow", "Escape can close the window")
shifted = true
ChatFrameUtil.InsertLink(itemLink)
eq(db.needList, "  Typed Blade  \r\n[Silver Staff]\n103", "ignore unfocused click")
separateEdit:SetFocus()
ChatFrameUtil.InsertLink("|Hspell:42|h[Spell]|h")
ChatFrameUtil.InsertLink(secret)
eq(ChatFrameUtil.InsertLink(itemLink), false, "preserve chat return value")
ChatFrameUtil.InsertLink(itemLink)
eq(db.needList, "  Typed Blade  \r\n[Silver Staff]\n103\n" .. itemLink .. "\n", "insert once on own line")
eq(edit:GetText(), db.needList, "link also appears in Options")
StackSplitFrame.owner = {GetBagID = function() return 0 end, GetID = function() return 1 end}
StackSplitFrame.scripts.OnShow(StackSplitFrame)
eq(StackSplitFrame.visible, false, "split prompt for captured link suppressed")
tick()
ChatFrameUtil.InsertLink(link(101, "Different name"))
eq(db.needList:find("Different name"), nil, "separate editor skips existing item IDs")
tick()
activeChat = widget()
ChatFrameUtil.InsertLink(link(999, "For chat"))
eq(db.needList:find("999"), nil, "active chat keeps its link")
activeChat = nil
doneButton.scripts.OnClick()
ChatFrameUtil.InsertLink(link(999, "Other Ring"))
eq(separateEdit.focus, false, "hide releases focus")
eq(db.needList:find("999"), nil, "ignore hidden click")
local originalText = db.needList
slash("add")
eq(feedback:find("/alr add", 1, true) ~= nil, true, "empty add gives instructions")
slash("add |Hspell:42|h[Spell]|h")
slash("add " .. itemLink .. " " .. link(199, "Another"))
slash("add " .. link(101, "Same ID"))
slash("add Typed Blade")
eq(db.needList, originalText, "ignore invalid and duplicate additions")
slash("ADD   Case Sensitive Sword  ")
slash("add 104")
local newLink = "|cnIQ4:|Hitem:105:0:0|h[Ring of Light]|h|r"
slash("add " .. newLink)
eq(db.needList, originalText .. "Case Sensitive Sword\n104\n" .. newLink .. "\n", "chat adds name, ID and link verbatim")
slash("list")
eq(separateEdit:IsVisible(), true, "list command opens standalone editor")
eq(panel.visible, false, "list doesn't open Options")
eq(#UISpecialFrames, 1, "reuse same editor")
eq(separateEdit:GetText(), db.needList, "command additions visible")
separateEdit:SetText(db.needList .. "Standalone Blade")
slash("add Final Blade")
eq(separateEdit:GetText():match("Standalone Blade\nFinal Blade\n$") ~= nil, true, "separate appended lines")
slash("")
eq(window.visible, false, "Options closes floating editor")
eq(edit:GetText(), db.needList, "Options shows all changes")
dropdowns[1]:Choose("PASS")
dropdowns[2]:Choose("GREED")
dropdowns[3]:Choose("NEED")
local savedText = db.needList
loadAddon(db)
eq(edit:GetText(), savedText, "list restored after reload")
eq(dropdowns[1].selected, "Pass", "pass restored")
eq(dropdowns[2].selected, "Greed", "greed restored")
eq(dropdowns[3].selected, "Need", "need restored")
eq(dropdowns[4].selected, "Default Prompt", "manual restored")
eq(AutoLootRollerDB.enabled, false, "old settings untouched")

local nextID = 0
local function start(expected, description)
    nextID = nextID + 1
    local before = #calls
    fire("START_LOOT_ROLL", nextID, 60000)
    if expected == nil then
        eq(#calls, before, description)
    else
        eq(#calls, before + 1, description)
        eq(calls[#calls][1], nextID, description .. " id")
        eq(calls[#calls][2], expected, description .. " choice")
    end
    return nextID
end
item = {name = "Unlisted", need = true, greed = true}
for _, row in ipairs({{1}, {2, 0}, {3, 2}, {4, 1}, {5}, {6}}) do
    item.q = row[1]
    start(row[2], "quality " .. item.q)
end
item.q = 2
for _, case in ipairs({
    {"Typed Blade"}, {"Silver Staff"}, {"Linked Ring"},
    {"Different text", link(101, "Different text")}, {"Another", link(103, "Another")},
    {"Case Sensitive Sword"}, {"Standalone Blade"}, {"Final Blade"},
    {"Changed name", link(104, "Changed name")}, {"Changed name", link(105, "Changed name")},
}) do
    item.name, item.link = case[1], case[2]
    start(1, "override " .. case[1])
end
item.need = false
start(2, "listed Need falls back to Greed")
item.greed = false
start(0, "listed Need falls back to Pass")
item.link, item.q = nil, 3
start(0, "Greed falls back to Pass")
item.need, item.greed, item.q = true, true, 5
item.name = "Typed Blade"
start(1, "override manual quality")
edit:SetText("")
start(nil, "clearing invalidates cache")
slash("add Typed Blade")
start(1, "quick add invalidates cache immediately")
slash("list")
separateEdit:SetText("")
start(nil, "separate editor removal updates rolls immediately")
window:Hide()
item.q = 4
slash("off")
start(nil, "disabled")
slash("on")
item.link = secret
start(nil, "restricted item")
item.link, item.name = nil, nil
start(nil, "no item data")
item.name = "Unlisted"
tick()

local manual = {rollID = 900}
local container = GroupLootContainer
container.rollFrames[1] = manual
item.binds = true
popup = {data = 900, data2 = 1}
start(nil, "do not displace another confirmation")
fire("CONFIRM_LOOT_ROLL", 900, 1)
eq(#confirmations, 0, "manual confirmation")
eq(popup.data, 900, "manual popup remains")
popup = nil
simulate = function(id, choice)
    fire("CONFIRM_LOOT_ROLL", id, choice, "bind")
    -- Blizzard creates its dialog and frame after this addon's handler.
    popup = {data = id, data2 = choice}
    container.rollFrames[3] = {rollID = id}
end
local id = start(1, "synchronous confirmation")
simulate = nil
fire("START_LOOT_ROLL", id, 60000)
fire("CONFIRM_LOOT_ROLL", id, 1)
eq(#confirmations, 1, "only one confirmation")
eq(confirmations[1][1], id, "correct confirmation id")
eq(confirmations[1][2], 1, "correct confirmation action")
tick()
eq(popup, nil, "matching popup removed")
eq(container.rollFrames[3], nil, "answered frame removed")
eq(container.rollFrames[1], manual, "manual frame remains")

item.q = 3
id = start(2, "bind on pickup Greed")
fire("CONFIRM_LOOT_ROLL", id, 1)
fire("CONFIRM_DISENCHANT_ROLL", id, 3)
eq(#confirmations, 1, "ignore other actions")
fire("CONFIRM_LOOT_ROLL", id, 2)
eq(#confirmations, 2, "confirm Greed")
popup = {data = 901, data2 = 2}
tick()
eq(popup.data, 901, "new manual popup preserved")
popup = nil

for _, event in ipairs({"CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "PLAYER_LEAVING_WORLD"}) do
    id = start(2, "about to cancel")
    fire(event, id)
    fire("CONFIRM_LOOT_ROLL", id, 2)
    eq(#confirmations, 2, "reject after " .. event)
end
item.binds = false
id = start(2, "nonbinding")
fire("CONFIRM_LOOT_ROLL", id, 2)
eq(#confirmations, 2, "no nonbinding confirmation")
container.waitingRolls = {{rollID = id}, manual}
GamepadGroupLootRollFrame.waitingRolls = {{rollID = id}, manual}
tick()
eq(container.waitingRolls[1], manual, "only remove answered queued roll")
eq(GamepadGroupLootRollFrame.waitingRolls[1], manual, "only remove answered gamepad roll")
id = start(2, "cancel before deferred cleanup")
fire("CANCEL_LOOT_ROLL", id)
container.rollFrames[2] = {rollID = id}
tick()
eq(container.rollFrames[2].rollID, id, "cancelled timer cannot remove a new frame")
id = start(2, "delayed acceptance")
container.rollFrames[2] = {rollID = id}
pending = {id}
tick()
eq(container.rollFrames[2].rollID, id, "leave active roll visible")
pending = {}
tick(0.25)
eq(container.rollFrames[2], nil, "remove only after acceptance")
item.binds = true
id = start(2, "unconfirmed request")
tick()
fire("CONFIRM_LOOT_ROLL", id, 2)
eq(#confirmations, 2, "later manual action is not auto-confirmed")
item.binds = false
for _, blocked in ipairs({"error", "false", "unanswered"}) do
    simulate = function()
        if blocked == "error" then error("blocked by client") end
        if blocked == "false" then return false end
    end
    id = start(2, "attempted roll")
    container.rollFrames[2] = {rollID = id}
    pending = blocked == "unanswered" and {id} or {}
    tick()
    tick(1)
    eq(container.rollFrames[2].rollID, id, "preserve prompt on " .. blocked)
end
simulate = nil
edit:SetText("Unsaved Sword")
panel:OnDefault()
eq(AutoLootRollerForeverDB.needList, "", "defaults clear list")
eq(AutoLootRollerForeverDB.actions[3], "DEFAULT", "defaults restore prompt")
eq(dropdowns[2].selected, "Default Prompt", "defaults refresh visible choices")
loadAddon({actions = {[2] = "BAD", [3] = "NEED"}, enabled = false, needList = 12})
eq(db.actions[2], "DEFAULT", "invalid selection repaired")
eq(db.actions[3], "NEED", "valid selection kept")
eq(db.enabled, false, "disabled setting persists")
eq(db.needList, "", "invalid list repaired")
print(("Passed %d assertions"):format(assertions))
