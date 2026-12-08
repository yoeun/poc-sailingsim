# 90 Boatyard: buy boats, repaint and rename at a marina

Milestone: M13 Boats and liveries · Status: see README

## 1. Goal

Yoeun (2026-12-08): the player gets other boats and colours by buying them at a marina. Every new game starts in the Sloop 32 with the default livery; money from trading (24) buys a Day sailer 26 or Cruiser 40, or pays for a repaint and a new name.

## 2. Depends on

- 24 (economy, trade screen tabs), 23 (docking, marinas), 25 (save), 86, 87, 88, 89.

## 3. Files

- New Boatyard tab for the trade screen (`TradeScreen.register_tab`), shown only at marina docks (Port Calder, Port Harlow; the `<island>_visitor` or a new `<island>_yard` dock as the ticket builder sees fit)
- Boat preview: a small 3D turntable of the selected type and livery in the tab
- Economy: purchase, trade-in, repaint and rename prices in `data/economy.tres`
- Save: owned boat type and livery (86/87 already save them)

## 4. Interfaces

- `Boatyard.can_buy(type_id) -> String` (empty or the reason: "Not enough money", "Unload your cargo first", "Contracts in progress").

## 5. Behaviour

- **Buy a boat:** list of types with price, LOA, draft, cargo capacity and a short description; trade-in value of the current boat is 70% of its price, minus hull damage repair cost. Buying swaps the boat at the berth (fade), keeps the livery colours and name, carries over fuel up to the new tank size. Not allowed with cargo aboard or contracts in progress.
- **Repaint:** pick colours from the palette (87) for hull, boot stripe, sheer stripe, cove line, sail cloth and cover, with the live preview; price per item (e.g. hull $1,200, stripes $300 each, sails $800, cover $200), shown before confirming.
- **Rename:** text entry (controller: on-screen keyboard or a letter wheel; keyboard: type), 16 characters, $50.
- Money goes through `Events.charge` and the money display; buying is refused below $0 (no debt for boats).
- Strings via `tr()`; controller-first navigation like the other tabs.

## 6. Steps

1. Tab shell and preview. 2. Repaint and rename. 3. Buy and trade-in. 4. Save round trip. 5. Quality.

## 7. Tests

- Buying with enough money swaps type and keeps livery; refusals give their reasons; repaint and rename charge the right amounts; save/load keeps the owned boat.
- New tests go into a shard list in `tools/check.sh`.

## 8. Quality gates

New `boatyard` scenario: stills of the Boatyard tab (boat list, repaint with preview). Judge **HUD** at least 4; no image check fails. Never run `--accept`.

## 9. Out of scope

- Owning several boats at once, selling without buying, custom colours outside the palette.

## 10. Done when

- [ ] Player can buy, repaint and rename at a marina; saved.
- [ ] `tools/check.sh` prints `CHECK PASSED`; status done; squash-merged as "#90 Boatyard: buy boats, repaint and rename at a marina".
