-- Generated from CHANGELOG.md by tools/release-notes.cjs --write.
local addon, ns = ...
local notes = {
    {"version", "0.11.0"},
    {"heading", "New"},
    {"item", "Open What's New in settings to read recent changes in game."},
    {"heading", "Improved"},
    {"item", "Skill-up shopping lists and orders include spare materials for missed skill-ups. The review shows how many extra attempts they cover. Your craft batch stays separate."},
    {"version", "0.10.0"},
    {"item", "Open Disenchant from the Craft page or Shift-click the broker. Preview one item at a time, skip gear and filter by quality or binding. Ready only shows recipes you can make now. Switching professions opens the right book, and training rechecks skills and materials."},
    {"item", "Profession Steward opens its own movable crafting window. Other recipe windows no longer determine its width."},
    {"item", "Choosing another profession opens its recipes and keeps unfinished projects saved. Using Next to make a component in a different profession keeps the project in view."},
    {"item", "Bag changes update the materials review, recipe counts and training plan. Lowest spend uses available skill-ups before shopping, even with alt stock enabled."},
    {"item", "Hover over a recipe icon to compare the finished item with your equipment. Help alts shows the remaining items for craft orders placed through Alt Steward."},
}
function ns.ShowWhatsNew()
    LibStub("StewardProfiles-1.0"):ShowNews(addon, "Profession Steward", notes)
end
