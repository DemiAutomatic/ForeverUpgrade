# Forever Upgrade

Hover a piece of gear to see if it is an upgrade for your spec. A higher score than what you have equipped counts as an upgrade.

Hold Shift on the tooltip for the stat breakdown. `/fu help` prints the command list.

## Everyday use

Open settings with `/fu`, the minimap button, or the addon compartment icon.

- Left-click the minimap button for settings. Right-click it for the auction list. Drag it to move it.
- `/fu minimap` hides or shows that button.
- `/fu off` hides the upgrade lines. `/fu on` brings them back.

Bags, loot, and quest rewards can show an arrow on a useful item. Turn each of those on or off under **Upgrade suggestions** in settings. **Other specializations** adds your other specs to the tooltip.

Bag and loot arrows compare against your equipped gear with your active spec's weights. On a quest, an arrow also appears when a reward beats the piece saved in one of your equipment sets. If nothing is an upgrade, a coin marks the choice that vendors for the most.

The character sheet marks the equipped piece that is helping the least.

If an active-spec upgrade has no bag arrow, open your bags and run `/fu bags`. It reports visible buttons, item links, upgrade results, rendered arrows, and item errors, then requests another paint. Hover the affected item while running it to include that item's bag comparison.

An item you cannot wear yet still shows the comparison, and says why. It is not marked as a pickup.

Healing gear is labeled on the tooltip. Specs that are not healing specs only treat a large gain on that piece as an upgrade.

## Spec and phase

The spec normally follows your talents. Leveling weights are used while you level, and level 60 weights at the cap.

In settings, pick a spec or leave it on Auto. Progression is Auto, Leveling, or Level 60.

**New spec** adds a specialization, such as Frost/Fire or Shockadin. Choose which built-in spec it starts from. That copies the leveling and level 60 weights, and you can edit them on **Stat weights**. While that spec is selected, rename it there or remove it. Removing it also clears it from any gear set that used it.

`/fu spec fury` forces a spec. `/fu spec add Frost/Fire from frost` adds one. `/fu spec rename Shockadin` renames the spec you are using, when you added it. `/fu spec remove` deletes it. `/fu auto` follows your talents again.

`/fu phase leveling`, `/fu phase max`, and `/fu phase auto` choose the weight row.

## Weights

Open `/fu` and go to **Stat weights**. A higher number makes that stat matter more. Editing a value turns on your own weights for the current spec and phase.

**Use my weights for this phase** keeps those numbers. **Reset this phase** restores the recommended row. Click it twice. Other phases stay as they are.

`/fu weight hit 16` sets one weight. `/fu list` prints the active row. `/fu export` and `/fu import str=1,hit=16` copy a row. `/fu reset` clears your weights for the current phase.

## Gear sets

Save a set in the equipment manager, then open `/fu` and go to **Gear sets**.

Give each set a specialization and a progression. Tooltips can then score that set's saved piece instead of only what you are wearing.

**Swap my weights when I equip a set** switches your spec and phase to the ones saved on that set. A set with no spec leaves your current weights alone.

## Compare two items

Hover an item and run `/fu pin`. Hover another item for the same slot to compare them. `/fu pin clear` removes the pin.

## Auction house

Open the auction house, then `/fu ah`, or right-click the minimap button.

Set a budget in gold and press Scan. Scan reads every listing. That read can run once every 15 minutes. While it is cooling down, Scan refreshes Auctionator's prices, and a named item you have not opened can be missing. Shift-click Scan tries a full read anyway. A budget of 0 has no limit. The list keeps the best upgrade for each slot that fits the budget.

**Shared budget** makes that gold the most for the whole shopping list. Off, it is the most you will pay for one item.

The sort is either the largest upgrade or the most upgrade per gold.

Use **Gear**, **Armor**, **Weapon**, and **Quality** to narrow the results. Gear chooses body armor, weapons (including off-hand items and relics), or accessories. Armor selects cloth, leather, mail, or plate; Weapon selects a weapon family or specific type, including shields and held off-hands. Armor and weapon preferences apply to their own categories, so you can keep plate armor and two-hand swords in the same list. Quality sets a minimum rarity.

Filters update the existing results and shared-budget picks without another scan, and are saved per character. **Reset filters** clears them while keeping your budget and scoring settings.

Click a slot to compare options. Click an option, or right-click a slot, to search it on the Buy tab. Shift-click links it in chat.

`/fu scan` starts a scan. `/fu ah budget 50` sets the budget to 50 gold.

## Performance checks

Bag scoring uses a single inventory snapshot and yields between items after about 2 ms, with a maximum of 12 items per callback. Results update after the complete pass. Gear-set discovery reads bags only when a saved link is missing, and equipment-swap tooltip refreshes coalesce into one callback. Unrelated item-load notifications do not clear the auction scoring context.

Visible bag arrows have a separate budgeted refresh, so a long inventory scan or one failing item cannot block the other visible markers.
