# Profession Steward

Pick the item you want to make. Profession Steward breaks it into steps, from smelting the ore to crafting the finished piece. Open a profession to browse recipes, see the materials you have and start crafting. **Use original window** takes you back to your usual crafting interface.

Profession Steward works on its own with the standard WoW UI. Drag the header to move the window and click a profession icon to switch books. If you use TradeSkillMaster, Profession Steward can read its market prices.

**Ready only** filters the list to recipes you can craft now. **Plan craft** saves a project if you still need ingredients or intermediate steps. Scroll the mouse wheel over the recipe list to change pages. The list shows difficulty, available crafts and estimated profit. Orange, yellow, green and gray show how likely a recipe is to grant a skill point. Select a recipe to compare what you have with what each craft costs. **Create all** makes the available batch. In Progress starts with materials this character can make. Turn on **Use alt stock first** if you prefer to request supplies. Use the **X** beside the project to stop tracking or **My orders** to review requests with Mail Steward.

![Cooking in Daylight with enough meat for 22 crafts and the Create all button](assets/cooking-daylight.png)

**Skill up** builds a training plan around your current skill and goal. The plan updates when you learn recipes. Lowest spend favors skill-ups you can make from your bags. Gray recipes remain available for crafting. Work through batches and return to **In Progress** to pick up where you left off.

When skill gains are uncertain, **Get materials** includes supplies for extra attempts and shows how many. The estimate aims to cover about 9 out of 10 runs using the available recipe difficulty data. You can still run short. Craft batches use the average estimate and stop when you reach the step goal.

When you reach a profession cap, a personal reminder can point you to a trainer who teaches the next rank in the capital you're visiting. You can turn reminders off in **Settings → AddOns → Profession Steward**.

Hover over a recipe icon to inspect the finished item and compare it with your gear. Buying or receiving materials updates the open review. When you have everything, the crafting steps return automatically.

**Help alts** uses Alt Steward's recorded characters to suggest crafts. With Mail Steward, you can request missing materials from an alt. Craft orders placed in Alt Steward appear here on the crafter, with items already carried or attached deducted from the amount to make.

**Profession icons in your bags** show which materials the next step of an active project needs. If several professions need the same material, the icon shows which one has the most reserved. With Bag Steward, spare stacks stay unmarked. You can turn the icons off in **Settings → AddOns → Profession Steward**.

Idea shamelessly stolen from [Glowey’s Recipes](https://www.curseforge.com/wow/addons/daylight-recipes). Thanks, [Glowey](https://www.curseforge.com/members/glowey_)! Check out [Glowey’s Fishing](https://www.curseforge.com/wow/addons/daylight-fishing) too.

## Quick disenchant

Turn spare gear into enchanting materials without opening your profession book. Shift-left-click the **Profession Steward** broker or type `/pstew disenchant`. Enchanters can also choose **Disenchant** on the Craft tab.

![Disenchant preview with the vendor price, binding and Skip button](https://raw.githubusercontent.com/bhuddleston42/ProfessionSteward/main/assets/disenchant.png)

Check the item and its vendor value, then click once per item. **Skip** sets that copy aside until you restore skipped items or close the panel. **Filters** can limit the queue to greens or unbound items. Blue, purple and soulbound gear can appear by default. Equipped gear stays out of the queue. WoW makes the final call on whether an item can be disenchanted.

### What's a broker?

Hover over **Profession Steward** on your data bar to see your profession ranks, when you can train next and up to four projects in progress. With trainer reminders enabled, the tooltip names nearby capital trainers who can teach you the next rank. Left-click to open crafting. Right-click for settings.

In Ellesmere UI, choose **Profession Steward** under **Data Bars → Broker Plugin**. In Daylight, choose it in an **Info Panel → Data Texts** slot. You can also use Broker Steward, Titan Panel or Bazooka.

### Trainer data

The capital trainer lookup uses rank information from SkillUpForever and NPC locations from the What's Training? Recipe Sources data for Forever.

## Named settings profiles

Open **Profiles** to save your trainer reminder and bag icon settings. Each character starts with a separate profile. Choose a profile under **Current profile** to share future edits. **Copy from** replaces the active settings once. Use **Save as** first if you want a separate copy. Switching profiles takes effect in game.

Projects, orders and recipe progress stay with each character.

## UI support

The crafting window automatically matches **Daylight**, **Ellesmere UI** or **ForeverForge UI**, from recipe text to buttons and panels. With the standard **Blizzard UI**, it uses Blizzard styling. You can switch back to your usual crafting window with **Use original window**.

## Report an issue

[Report an issue on GitHub](https://github.com/bhuddleston42/ProfessionSteward/issues). Include your addon version, what you did, and what happened. Remove personal details from screenshots and error messages.
