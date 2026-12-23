# AutoLootRollerForever

Choose how to roll on group loot in World of Warcraft: Forever. Set a rule for each item quality and use the Need List for exceptions.

[Download AutoLootRollerForever.zip](https://github.com/DLStump/AutoLootRollerForever/raw/refs/heads/main/dist/AutoLootRollerForever.zip)

## Install

1. Close the game and extract the linked ZIP into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Check that the file is at `AddOns\AutoLootRollerForever\AutoLootRollerForever.toc`, with only one addon folder.
3. Start Forever, enable **Auto Loot Roller Forever** in AddOns, then type `/alr` or go to **Esc > Options > AddOns > Auto Loot Roller Forever**.

If you used GitHub's **Code > Download ZIP**, rename the extracted `AutoLootRollerForever-main` folder to `AutoLootRollerForever`. Only the Lua and TOC files are required.

## Set your rules

Automatic rolling starts enabled. Greens, Blues, Purples and Oranges all start on **Default Prompt**, and the Need List starts empty. You decide every roll until you change a rule or add an item.

| Choice | What happens |
| --- | --- |
| Default Prompt | Blizzard shows the normal roll window. |
| Pass | Pass on the item. |
| Need | Roll Need if available, then try Greed, then Pass. |
| Greed | Roll Greed if available, otherwise Pass. |

The addon accepts bind-on-pickup confirmations only for its own automatic Need or Greed rolls. It checks both the roll ID and the choice. Manual confirmations stay yours. When a manual confirmation is already open, another roll that could replace it is left to you. If the client restricts the item data or still needs your choice, the addon leaves the prompt alone.

## Need List

### Add one item from chat

1. Close Options and open your bags.
2. Press Enter and type `/alr add` followed by **one space**.
3. Shift-click an item in your bags or an item link in chat. Check that its link appears after the command.
4. Press Enter. The addon confirms the addition locally.

You can skip Shift-click entirely by typing a full item name or a numeric ID, for example `/alr add Righteous Orb` or `/alr add 12811`. Add one item per command. If the item ID is already listed, the addon skips the duplicate.

### Edit several items

Type `/alr list` to open a movable window alongside your bags and chat. You can also click **Open Separate Window** in the addon panel to leave Options and open the same editor.

Open your bags first, click inside the list, then Shift-click items to append their links. Drag the title bar to move the window. Delete a line to remove an item. Changes save immediately, and **Done** closes the window.

The box in Options shares the same list. Use it for typing and editing. Forever prevents access to other windows while Options is open.

Links match by item ID first, with the displayed name as a fallback. You can also enter a numeric item ID, a name in brackets, or a plain name. Match the spelling and capitalization in your client.

A match selects **Need** before any quality rule, including **Default Prompt** and **Pass**. The usual Greed and Pass fallbacks still apply. For example, set Greens to Greed and add a particular green ring to the list to roll Need on that ring.

## Commands and saved settings

- `/alr` opens the panel.
- `/alr add` followed by an item link, name or ID adds one item.
- `/alr list` opens the separate Need List window.
- `/alr on` enables automatic rolls.
- `/alr off` pauses all automatic rolls, including the Need List, without clearing your rules.

`/autolootroller` and `/autolootrollerforever` accept the same commands. Changes take effect immediately. WoW saves them account-wide in `AutoLootRollerForeverDB` on logout or UI reload. Restoring defaults resets all four rules, clears the list and enables the addon.

## Compatibility and checks

Version **1.1.2** adds the separate editor and the chat command. It keeps your existing Forever settings and Need List. This port of [AutoLootRoller 1.1.1](https://github.com/DLStump/AutoLootRoller/tree/494f691467ab3f55fe3d5f22797d685d7efc05ef) targets [Forever 1.60.1 build 71619](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/version.txt), [interface 16001](https://warcraft.wiki.gg/wiki/TOC_format).

Run `lua5.1 tests/forever.lua` from the repository root for offline tests with simulated WoW events. The install ZIP contains just the addon and both README files.

For an in-game check, add an item with `/alr add` and a second one in `/alr list`. Type `/reload` and check that both appear in `/alr`. Remove any test entries before joining a group.
