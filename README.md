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

Click inside the box, then type an item name or Shift-click an item in your bags or a link in chat. Each Shift-click appends a link on its own line. Use one item per line and press Escape when finished.

Links match by item ID first, with the displayed name as a fallback. You can also enter a numeric item ID, a name in brackets, or a plain name. Match the spelling and capitalization in your client.

A match selects **Need** before any quality rule, including **Default Prompt** and **Pass**. The usual Greed and Pass fallbacks still apply. For example, set Greens to Greed and add a particular green ring to the list to roll Need on that ring.

## Commands and saved settings

- `/alr` opens the panel.
- `/alr on` enables automatic rolls.
- `/alr off` pauses all automatic rolls, including the Need List, without clearing your rules.

`/autolootroller` and `/autolootrollerforever` accept the same commands. Changes take effect immediately. WoW saves them account-wide in `AutoLootRollerForeverDB` on logout or UI reload. Restoring defaults resets all four rules, clears the list and enables the addon.

## Compatibility and checks

Version **1.1.1** is the Forever port of [AutoLootRoller 1.1.1](https://github.com/DLStump/AutoLootRoller/tree/494f691467ab3f55fe3d5f22797d685d7efc05ef). It uses its own settings and targets [Forever 1.60.1 build 71619](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/version.txt), [interface 16001](https://warcraft.wiki.gg/wiki/TOC_format).

Run `lua5.1 tests/forever.lua` from the repository root for offline tests with simulated WoW events. The install ZIP contains just the addon and both README files.

For an in-game check, set one quality rule and add a typed name and a Shift-clicked link. Type `/reload` and reopen `/alr` to check persistence. In a group, verify a normal prompt, a list override, and both manual and automatic bind-on-pickup confirmations with items your group agrees to test.
