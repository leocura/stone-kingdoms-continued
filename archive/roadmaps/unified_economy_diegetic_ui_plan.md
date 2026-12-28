# Stone Kingdoms — Unified Economy, Diegetic Building Controls & Feature-Gating Plan

## Overview & Locked Architecture Decisions

Resolve Stone Kingdoms' "two economies stapled together" problem so the player experiences **one** coherent storage, trade, production, rationing, and feudal obligation model—surfaced through diegetic parchment ActionBar panels, localized properly via `LanguageController`, and free of dead or unobtainable backend goods.

### Locked Product & Design Decisions

1. **Unified Market + Bidirectional Physical ↔ Ledger Sync (Remove Duplicate Trade Tab):**
   - Merge Neighboring Fief trading (`FiefTradeNetwork`) directly into the diegetic **Market** ActionBar (`market_trade_main.lua`, `market_trade.lua`, and new `market_fief_trade.lua`) alongside the classic Food / Materials / Weapons Royal Exchange.
   - Remove the duplicate `"trade"` tab from `LedgerOverlay` so the Ledger focuses cleanly on **1: Ledger** (inventory breakdown, productivity, biome/soil summary) and **2: Royal Levies**.
   - Introduce `objects/Economy/EconomySync.lua` so buying/selling in Classic Market, buying/selling with Neighboring Fiefs, fulfilling Royal Levies, and spending wood/stone on construction keep physical `Stockpile`/`Granary` and `LedgerController` synchronized atomically.
2. **Full Economy Localization (`LanguageController`):**
   - Keep internal fief IDs (`vale_do_trigo`, `abadia_dourada`, `porto_cinza`) and variant IDs stable for save compatibility.
   - Localize all player-facing names and strings via `locale/source/strings.yaml` (English: `"Wheatvale"`, `"Golden Abbey"`, `"Greyport"`) and `locale/por.yaml` (Portuguese: `"Vale do Trigo"`, `"Abadia Dourada"`, `"Porto Cinza"`), plus all active variant names, categories, biomes, levies, errors, and building-panel labels through a thin `objects/Economy/EconomyText.lua` helper.
3. **Clear HUD Discoverability for Ledger & Royal Levies:**
   - Add a dedicated **Economic Ledger** `ActionBarButton` in main-row **slot 9** (`states/ui/construction/level_1.lua`) with an `(L)` tooltip and live active-levy count badge rendered when levies are due.
   - Keep and localize the urgent top-left Royal Levy alert pill in `LedgerOverlay`.
   - Add a compact **Royal Levies** shortcut button inside the Keep parchment panel (`states/ui/keep/keep_tax.lua`) that opens the Ledger directly to `"levies"`.
4. **Diegetic Building ActionBar Panels & Granary Tier Rations:**
   - **WheatFarm (`states/ui/farms/wheat_farm_ui.lua`):** Dedicated parchment ActionBar panel for selecting plantable grains (`Rye`, `Barley`, `Fine Wheat`), toggling `Fallow (Rest Soil)`, and reading live soil fertility, projected yield multiplier, biome, and season.
   - **Bakery & Brewery (`states/ui/workshops/preserve_workshop_ui.lua`):** Shared tactile parchment ActionBar panel exposing Bakery `Fresh Bread` vs. `Hardtack` and Brewery `Standard Ale` vs. `Spiced Ale` preservation toggles with live morale/spoilage and stock readouts.
   - **Granary (`states/ui/granary/food_rations.lua`):** Preserve the iconic Commoners hand-pointer and 5 ration buttons while adding compact diegetic **Garrison** (combat strength) and **Elite** (court popularity/productivity) ration steppers plus the `NoRations` suspension cue.
5. **Explicit Feature-Gating & Full Base Gatherer Coverage:**
   - Create `objects/Economy/EconomyConfig.lua` defaulting `enableExtendedChains = false` (gating all 9 Flax/Roots/Sheep/Bees variants out of default live registration) and `enableDriedGrain = false` (shipping `hardtack` and `spiced_ale` live while gating `dried_grain` until a drying loop exists).
   - Wire existing base gatherers (`Hunter` → `venison`, `OrchardFarmer` → `orchard_apples`, `DairyFarmer` → `farm_cheese`, `Woodcutter` → `pine_timber`, `Ox` → `fieldstone`) into `LedgerController` and sync `LedgerController:recalculateCapacities()` with physical `Stockpile`/`Granary` counts so all 9 active ledger categories have complete, real loops.

---

## Cross-Phase Invariants & Audited Pitfalls

Every phase must preserve these invariants:

1. **Zero Dead Variants in Live Gameplay vs. Opt-In Unit Test Compatibility:**
   - Existing specs (`spec/biomes_agronomy_chains_spec.lua`, `spec/stage7_hardening_spec.lua`, `spec/ws1_single_source_economy_spec.lua`, `spec/seasons_spoilage_spec.lua`) explicitly invoke `ExtendedChains.registerVariants()` or `PreservationChains.registerVariants()`.
   - Therefore, module-load initialization and `State:destroy()` must call `PreservationChains.registerEnabledVariants()` (`hardtack` + `spiced_ale`, plus `dried_grain` only if `EconomyConfig.isDriedGrainEnabled()`) and `ExtendedChains.registerEnabledVariants()` (no-op unless `EconomyConfig.isExtendedChainsEnabled()`).
   - `VariantRegistry.getPlantableGrainVariants()` must return only variants flagged `plantable = true` (`rye`, `barley`, `fine_wheat`), preventing `WheatFarm` from ever planting or cycling onto `dried_grain` even when `enableDriedGrain` is toggled on.
2. **Headless Unit-Test Isolation for `EconomySync`:**
   - Existing headless tests (`spec/fief_trade_levies_spec.lua`, `spec/economy_wiring_levies_spec.lua`) pass synthetic `simState = { gold = 100 }` tables into `FiefTradeNetwork.executeOrder(...)` and `FeudalLevyController.fulfillLevy(...)` with no physical `Stockpile` or `Granary` buildings placed.
   - `EconomySync` must only enforce/mutate physical `stockpile`/`foodpile` when `targetState == _G.state` and physical storage buildings are active (`store and type(store.list) == "table" and #store.list > 0`), or when explicitly forced via `opts.syncPhysical == true`. This guarantees real gameplay is strictly 1:1 synced while pure ledger unit tests stay green.
   - Avoid attaching blind `OnResourceTake` listeners for construction spend (which would double-deduct during Market sells, Fief sells, Spoilage, and worker conversions); invoke `EconomySync.syncConstructionSpend(...)` explicitly at building-cost deduction sites instead.
3. **Avoid Circular `require` Between `VariantRegistry` and Preservation/Extended Modules:**
   - `PreservationChains.lua` and `ExtendedChains.lua` require `VariantRegistry.lua` at top level. Never `require` them at the top of `VariantRegistry.lua`; call `PreservationChains.registerEnabledVariants()` / `ExtendedChains.registerEnabledVariants()` from `State:destroy()` / `EconomyConfig` / `ProductionChains` or via a lightweight reset-hook callback list on `VariantRegistry`.
4. **YAML Localization Parser Constraint:**
   - `libraries/yaml/yaml.lua` closes `|` pipe blocks on blank lines. Keep all new entries in `locale/source/strings.yaml` and `locale/por.yaml` single-line quoted strings or `\n`-separated without blank lines inside blocks.
5. **ActionBar `Escape` & State Registration:**
   - Every new `STATE_*` constant added to `states/ui/states.lua` (`STATE_MARKET_FIEFS`, `STATE_WHEAT_FARM`, `STATE_PRESERVE_WORKSHOP`) must be registered in `ActionBar:switchMode(...)`, required by `states/ui/init.lua`, and included in the `Escape` switch-back list in `states/game.lua`.
6. **Headless Test & Lint Gates (Required at the End of Every Phase):**
   - Headless Busted: `HOME=/tmp/love_data XDG_DATA_HOME=/tmp/love_data XDG_RUNTIME_DIR=/tmp/love_rt love . --test` → `0 failures, 0 errors`.
   - CI `luacheck`: `luacheck . --exclude-files 'busted/*' 'libraries/*' --only 11 12 13 14 41 42 43` → `0 warnings, 0 errors`.
   - Strict `luacheck` on all newly created `.lua` files → `0 warnings, 0 errors`.

---

## Implementation Phases

### Phase 1: Economy Feature-Gating (`EconomyConfig`), Gatherer Ledger Coverage & `Brewery` Spiced Ale

**Goal:** Eliminate unobtainable/phantom variants from default live gameplay via `EconomyConfig`, fix `WheatFarm` plantable grain filtering, wire `Brewery` `spiced_ale` preservation mode + `Brewer.lua` hook, and wire existing base gatherers (`Hunter`, `OrchardFarmer`, `DairyFarmer`, `Woodcutter`, `Ox`) + storage capacity sync into `LedgerController`.

**Files in Scope:**
- `objects/Economy/EconomyConfig.lua` (new)
- `objects/Economy/VariantRegistry.lua`
- `objects/Economy/PreservationChains.lua`
- `objects/Economy/ExtendedChains.lua`
- `objects/Economy/ProductionChains.lua`
- `objects/Structures/WheatFarm.lua`
- `objects/Structures/Brewery.lua`
- `objects/Units/Brewer.lua`
- `objects/Units/Hunter.lua`
- `objects/Units/OrchardFarmer.lua`
- `objects/Units/DairyFarmer.lua`
- `objects/Units/Woodcutter.lua`
- `objects/Units/Ox.lua`
- `objects/State.lua`
- `spec/economy_phase1_gating_gatherers_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Market/Fief physical ↔ ledger trade sync and localization strings (Phase 2), UI panels/buttons (Phases 3–5).

**Technical Specifications:**
1. **`objects/Economy/EconomyConfig.lua`:**
   - Feature flags table with defaults: `enableExtendedChains = false`, `enableDriedGrain = false`.
   - API: `isExtendedChainsEnabled()`, `setExtendedChainsEnabled(flag)`, `isDriedGrainEnabled()`, `setDriedGrainEnabled(flag)`, `reset()`.
2. **Clean Variant Gating (`VariantRegistry.lua`, `PreservationChains.lua`, `ExtendedChains.lua`, `State.lua`):**
   - In `VariantRegistry.lua`: mark `rye`, `barley`, `fine_wheat` with `plantable = true` (preserved in `cloneVariant`), add `VariantRegistry.getPlantableGrainVariants()`, and add `VariantRegistry.registerResetHook(fn)` (invoked at the end of `VariantRegistry.reset(preserveCustom)` so enabled preservation/extended variants re-register cleanly without circular top-level `require`s).
   - In `PreservationChains.lua`: add `PreservationChains.registerEnabledVariants()` registering `hardtack` and `spiced_ale` always, and `dried_grain` only when `EconomyConfig.isDriedGrainEnabled()`. Call `registerEnabledVariants()` at module load and via `VariantRegistry.registerResetHook`. Keep `PreservationChains.registerVariants()` registering all 3 for explicit opt-in tests; in `dryGrain()`, if `not VariantRegistry.hasVariant("dried_grain")`, return `false, "feature_disabled"` when `not EconomyConfig.isDriedGrainEnabled()`.
   - In `ExtendedChains.lua`: add `ExtendedChains.registerEnabledVariants()` registering the 9 variants only when `EconomyConfig.isExtendedChainsEnabled()`. Call `registerEnabledVariants()` at module load and via `VariantRegistry.registerResetHook` (do NOT auto-register the 9 dead variants at load time). Keep `ExtendedChains.registerVariants()` for explicit opt-in tests.
   - In `objects/State.lua` (`destroy()`): call `VariantRegistry.reset(false)` so reset hooks restore the exact enabled set (`16` builtins + `hardtack` + `spiced_ale` = `18` active variants, `0` dead variants).
3. **`WheatFarm` Plantable Grain Guard (`objects/Structures/WheatFarm.lua`):**
   - Update `WheatFarm:setCropVariant(variantId)`, `WheatFarm:load(data)`, and `WheatFarm:cycleCropVariant()` to validate/iterate exclusively over `VariantRegistry.getPlantableGrainVariants()` (`rye`, `barley`, `fine_wheat`), never allowing `dried_grain`.
4. **`Brewery` Spiced Ale Preservation (`objects/Structures/Brewery.lua` & `objects/Units/Brewer.lua`):**
   - Mirror `Bakery.lua`: add `Brewery.static.VALID_PRESERVE_MODES = { ale = true, spiced_ale = true }`, initialize `self.preserveMode = "ale"`, implement `getPreserveMode()`, `setPreserveMode(mode)`, `togglePreserveMode()`, and persist `preserveMode` in `serialize()` / `load()` (defaulting safely to `"ale"` for legacy saves).
   - In `objects/Units/Brewer.lua`: capture `local ok, outputAle = ProductionChains.brewAle(1, false)`; when `ok and self.workplace and self.workplace.preserveMode == "spiced_ale"`, call `ProductionChains.Preservation.spiceAle(outputAle, 1)`.
5. **Base Gatherer Ledger Coverage & Capacity Sync (`ProductionChains.lua`, gatherer units, `State.lua`):**
   - Add `ProductionChains.recordGather(variantId, amount, ledger)` safely depositing gathered base variants when `_G.LedgerController` exists (ignoring capacity errors gracefully if physical storage was placed without prior capacity sync, or ensuring `recalculateCapacities()` has run).
   - Wire drop-offs:
     - `Hunter.lua`: deposit `1` `"venison"` on each `_G.foodpile:store('meat')` returning `true`.
     - `OrchardFarmer.lua`: count successful `_G.foodpile:store(FOOD.apples)` stores (up to 4) and deposit `"orchard_apples"`.
     - `DairyFarmer.lua`: deposit `1` `"farm_cheese"` when `_G.foodpile:store(FOOD.cheese)` returns `true`.
     - `Woodcutter.lua`: deposit `1` `"pine_timber"` on each `_G.stockpile:store('wood')` returning `true`.
     - `Ox.lua`: count successful `_G.stockpile:store("stone")` stores in `tryDeliverStone()` and deposit `"fieldstone"`.
   - Call `_G.LedgerController:recalculateCapacities()` inside `State:deserialize()` (after restoring stockpiles/granaries) and when `Stockpile`/`Granary` structures are initialized/destroyed.

**Phase 1 Tasks:**
- [x] Create `objects/Economy/EconomyConfig.lua` with default-off flags for `ExtendedChains` and `dried_grain`.
- [x] Add `plantable` metadata, `getPlantableGrainVariants()`, and reset hooks in `objects/Economy/VariantRegistry.lua`; update `PreservationChains.lua`, `ExtendedChains.lua`, and `State.lua` so default live boot registers exactly 18 active variants (0 `ExtendedChains`, 0 `dried_grain`).
- [x] Fix `WheatFarm.lua` (`setCropVariant`, `load`, `cycleCropVariant`) to use `getPlantableGrainVariants()`.
- [x] Add `preserveMode` (`"ale"` / `"spiced_ale"`), getters/setters/toggle, and save/load persistence to `objects/Structures/Brewery.lua` and wire `spiceAle` conversion into `objects/Units/Brewer.lua`.
- [x] Add `ProductionChains.recordGather(...)` and wire `Hunter.lua`, `OrchardFarmer.lua`, `DairyFarmer.lua`, `Woodcutter.lua`, `Ox.lua`, and `LedgerController:recalculateCapacities()` on storage changes/loads.
- [x] Create `spec/economy_phase1_gating_gatherers_spec.lua` (registered in `spec/objects_spec.lua`) verifying default gating, `WheatFarm` dried-grain immunity, `Brewery`/`Brewer` Spiced Ale round-trip, all 5 gatherer drop-offs into `LedgerController`, and backward compatibility with all existing specs.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 2: Bidirectional Physical ↔ Ledger Sync (`EconomySync`) & Full Economy Localization

**Goal:** Unify physical storage (`Stockpile`/`Granary`) and `LedgerController` through one atomic bridge (`EconomySync.lua`) across Market trades, Fief trades, Royal Levies, and construction spending, and localize all fief, variant, category, biome, levy, and economy UI strings via `LanguageController`.

**Files in Scope:**
- `objects/Economy/EconomySync.lua` (new)
- `objects/Economy/EconomyText.lua` (new)
- `objects/Economy/FiefTradeNetwork.lua`
- `objects/Economy/FeudalLevyController.lua`
- `objects/Controllers/TimeController.lua`
- `objects/Controllers/BuildController.lua`
- `states/ui/market/market_trade.lua`
- `locale/source/strings.yaml`
- `locale/por.yaml`
- `spec/economy_phase2_sync_localization_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Market Fief Trade ActionBar UI and LedgerOverlay tab removal (Phase 3), building panels (Phase 4), Granary tier controls (Phase 5).

**Technical Specifications:**
1. **`objects/Economy/EconomySync.lua`:**
   - Canonical binding tables:
     - `PHYSICAL_TO_CATEGORY`: `{ wood = "timber", stone = "stone", wheat = "grain", flour = "flour", ale = "ale", bread = "bread", meat = "meat", apples = "apples", cheese = "cheese" }`
     - `FOOD_CATEGORIES`: `{ bread = true, meat = true, apples = true, cheese = true }`
   - `EconomySync.hasLivePhysicalStore(targetState, binding)`: returns `true` only when `targetState == _G.state` and `_G[binding.storeKey]` has `#store.list > 0` (unless `opts.syncPhysical == true` is passed).
   - `EconomySync.syncMarketBuy(goodKey, amount, ledger)`: maps `goodKey` → category → default variant (`VariantRegistry.getDefaultVariant(cat)`), deposits `amount` into `ledger` (safe no-op for non-ledger goods like `iron`, `tar`, `hop`, weapons).
   - `EconomySync.syncMarketSell(goodKey, amount, ledger)`: consumes `math.min(amount, ledger:getCategoryTotal(cat))` from `ledger` with `"lowest_value"` strategy so selling in Classic Market keeps Ledger balances aligned without deadlocking legacy saves.
   - `EconomySync.applyFiefBuyPhysical(variantId, qty, targetState, opts)`: when live physical store is active, attempts `store:store(binding.resourceKey)` `qty` times; if physical storage fills early, rolls back the already-stored units via `store:take(binding.resourceKey, stored)` and returns `false, "storage_full"`.
   - `EconomySync.applyFiefSellPhysical(variantId, qty, targetState, opts)` & `EconomySync.applyLevyWithdrawPhysical(variantId, qty, targetState, opts)`: when live physical store is active, removes `math.min(qty, physicalAvail)` units from `foodpile`/`stockpile` so selling to fiefs or paying a Crown levy removes the matching physical stock too.
   - `EconomySync.syncConstructionSpend(resourceKey, amount, ledger)`: consumes `math.min(amount, ledger:getCategoryTotal(cat))` via `"lowest_value"` when `BuildController` deducts `wood`/`stone` for building placement or Keep upgrades.
2. **Wire `EconomySync` into Trade, Levy & Build Callers:**
   - `states/ui/market/market_trade.lua`: call `EconomySync.syncMarketBuy(good, bought, _G.LedgerController)` after successful buy, and `EconomySync.syncMarketSell(good, toSell, _G.LedgerController)` after successful sell.
   - `objects/Economy/FiefTradeNetwork.lua`: inside `executeOrder(...)`, validate & apply physical sync atomically alongside gold/ledger/fief stock (returning `false, "storage_full"` with zero mutation if Granary/Stockpile is full on buy; refreshing ActionBar stockpile counts when live).
   - `objects/Economy/FeudalLevyController.lua`: inside `fulfillLevy(...)`, call `EconomySync.applyLevyWithdrawPhysical(found.variantId, found.amount, targetState)` on variant levy fulfillment.
   - `objects/Controllers/BuildController.lua`: invoke `EconomySync.syncConstructionSpend(resource, cost, _G.LedgerController)` wherever building construction / Keep upgrade deducts `wood` or `stone` from `_G.stockpile`.
3. **Full Economy Localization (`EconomyText.lua`, `locale/source/strings.yaml`, `locale/por.yaml`):**
   - Create `objects/Economy/EconomyText.lua` reading `LanguageController.lines.economy` dynamically with safe English fallbacks: `fiefName(id)`, `variantName(id)`, `categoryName(cat)`, `biomeName(id)`, `format(keyPath, fallback, ...)`, `get(keyPath, fallback)`.
   - Add `economy:` tree in `locale/source/strings.yaml`:
     - `fiefs`: `vale_do_trigo: "Wheatvale"`, `abadia_dourada: "Golden Abbey"`, `porto_cinza: "Greyport"`
     - `variants`: all 18 active variants (`rye`..`spiced_ale`, `pine_timber`..`ashlar_stone`)
     - `categories`: all 9 categories (`grain`, `flour`, `bread`, `meat`, `apples`, `cheese`, `ale`, `timber`, `stone`)
     - `biomes`: `grasslands`, `river_valley`, `highlands`, `marshland`
     - `ledger`, `levies`, `trade`, `farm`, `workshop`, `granary`, `errors` UI strings
   - Add matching Portuguese translations in `locale/por.yaml` (`vale_do_trigo: "Vale do Trigo"`, `abadia_dourada: "Abadia Dourada"`, `porto_cinza: "Porto Cinza"`, plus Portuguese variants/categories/UI labels).
   - Update `FiefTradeNetwork.getFief()` / `getAllFiefs()` to populate `name = EconomyText.fiefName(f.id)` and `TimeController:maybeScheduleLevy()` to format localized Royal Levy labels while keeping `f.id` (`vale_do_trigo`, etc.) unchanged.

**Phase 2 Tasks:**
- [x] Create `objects/Economy/EconomySync.lua` and wire it into `states/ui/market/market_trade.lua`, `objects/Economy/FiefTradeNetwork.lua`, `objects/Economy/FeudalLevyController.lua`, and `objects/Controllers/BuildController.lua`.
- [x] Create `objects/Economy/EconomyText.lua` and add complete `economy.*` localization keys to `locale/source/strings.yaml` and `locale/por.yaml`.
- [x] Update `FiefTradeNetwork.lua` and `TimeController.lua` to resolve localized fief names and Royal Levy labels dynamically via `EconomyText` while preserving canonical IDs.
- [x] Create `spec/economy_phase2_sync_localization_spec.lua` (registered in `spec/objects_spec.lua`) testing: (a) Market buy/sell syncs `LedgerController`, (b) Fief buy/sell syncs physical `Stockpile`/`Granary` and rolls back cleanly when storage is full, (c) Levy fulfillment deducts both physical and ledger goods, (d) construction wood/stone spend syncs ledger, and (e) `ENG` (`Wheatvale`/`Golden Abbey`/`Greyport`) vs. `POR` (`Vale do Trigo`/`Abadia Dourada`/`Porto Cinza`) localization switches cleanly without breaking save IDs.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 3: Unified Market UI (Neighboring Fiefs inside Market) & Ledger/Levies HUD Discoverability

**Goal:** Expose Neighboring Fief trading inside the diegetic Market ActionBar, remove the duplicate Trade tab from `LedgerOverlay`, localize all Ledger/Levies UI text, and make the Economic Ledger & Royal Levies immediately discoverable from the main ActionBar, top-left alert pill, and Keep panel.

**Files in Scope:**
- `states/ui/states.lua`
- `states/ui/ActionBar.lua`
- `states/ui/init.lua`
- `states/game.lua`
- `states/ui/market/market_trade_main.lua`
- `states/ui/market/market_trade.lua`
- `states/ui/market/market_fief_trade.lua` (new)
- `states/ui/ledger/ledger_overlay.lua`
- `states/ui/construction/level_1.lua`
- `states/ui/keep/keep_tax.lua`
- `spec/economy_wiring_trade_spec.lua` (update for unified Market Fief Trade + 2-tab Ledger)
- `spec/economy_phase3_market_ledger_ui_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** `WheatFarm`/`Bakery`/`Brewery` building panels (Phase 4), Granary tier ration steppers (Phase 5).

**Technical Specifications:**
1. **Unified Market Entry & Neighboring Fiefs Mode (`states.lua`, `ActionBar.lua`, `market_trade_main.lua`, `market_trade.lua`, `market_fief_trade.lua`):**
   - Add `STATE_MARKET_FIEFS = 21` to `states/ui/states.lua`, `"market_fiefs"` branch in `ActionBar:switchMode(...)` (reusing `ActionBar.actionBarMarketImage`), register `require("states.ui.market.market_fief_trade")` in `states/ui/init.lua`, and include `STATE_MARKET_FIEFS` in `states/game.lua` `Escape` handling.
   - In `market_trade_main.lua`: rebalance the main Market parchment choices into 4 evenly spaced buttons (`x+220`, `x+400`, `x+580`, `x+760 * scale`): **Food**, **Materials**, **Weapons**, and **Neighboring Fiefs** (using `assets/ui/goods/scalesIcon.png` / parchment highlight, opening `actionBar:switchMode("market_fiefs")`).
   - In `market_trade.lua`: add a compact 4th quick-tab button (`Neighboring Fiefs`, at `x+236*scale, y+60*scale`) beside the existing Food/Materials/Weapons quick tabs so players can toggle between Royal Exchange and Fief Trade in one click.
   - Implement `states/ui/market/market_fief_trade.lua`:
     - Pure headless-testable controller (`buildTradeSnapshot`, `handleAction`, `setSelectedFief`, `setTradeQuantity`, `cycleTradeQuantity`, `refreshUI`) backed by `FiefTradeNetwork` + `EconomySync` + `EconomyText`.
     - Diegetic LoveFrames parchment widgets inside `STATE_MARKET_FIEFS`: 3 Fief selector buttons (localized names + specialty/demand subtitle), paged variant list (up to 4 visible rows per page with `< / >` page buttons so nothing overflows the ActionBar height), quantity stepper (`1 / 5 / 10`), per-row `Buy` & `Sell` buttons showing localized prices & balances, localized status message line, and Back button (`actionBar:switchMode("market")`).
     - Refresh `ActionBar:updateGoldCount()` and `ActionBar:updateStockpileResourcesCount()` after every trade.
2. **Streamlined, Localized 2-Tab `LedgerOverlay` (`states/ui/ledger/ledger_overlay.lua` & `states/game.lua`):**
   - Remove `"trade"` from `TABS` → `TABS = { "ledger", "levies" }`.
   - Update `states/game.lua`: keep `1` → `"ledger"`, `2` → `"levies"`, `Tab` cycles between the 2 tabs (remove `3` → `"trade"`).
   - Expand `DISPLAY_CATEGORIES` to all 9 active categories (`grain`, `flour`, `bread`, `meat`, `apples`, `cheese`, `ale`, `timber`, `stone`), adding missing `ICON_PATHS_BY_CATEGORY` mappings (`meat` → `meatIcon.png`, `apples` → `appleIcon.png`, `cheese` → `cheeseIcon.png`).
   - Replace all hardcoded English UI strings in `LedgerOverlay` (title, tab labels, variant names, agronomy footer, levy labels/cadence/grace warning, error messages, and top-left Royal Levy alert pill) with `EconomyText` lookups.
3. **HUD Discoverability (`level_1.lua`, `ActionBar.lua`, `keep_tax.lua`):**
   - In `states/ui/construction/level_1.lua`: add `ledgerButton` (`ActionBarButton:new(love.graphics.newImage("assets/ui/goods/scalesIcon.png"), states.STATE_INGAME_CONSTRUCTION, 9)`) in main-row slot 9, toggling `LedgerOverlay.toggle()`, with localized tooltip (`Economic Ledger (L)` + active levy status).
   - In `ActionBar:draw()`: when `self.currentGroup == "main"` and `loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION`, if `#FeudalLevyController.getActiveLevies() > 0`, draw a crisp crimson/gold circular badge with the active levy count on slot 9's corner.
   - In `states/ui/keep/keep_tax.lua`: add a compact diegetic **Royal Levies** button inside `STATE_KEEP_TAX` (positioned cleanly below the tax mood readout, non-overlapping with the tax slider/population/gold text) that calls `LedgerOverlay.handleAction({ type = "open_levies" })`.

**Phase 3 Tasks:**
- [x] Add `STATE_MARKET_FIEFS = 21` to `states/ui/states.lua`, wire `"market_fiefs"` in `ActionBar.lua`, `states/ui/init.lua`, and `states/game.lua`.
- [x] Implement `states/ui/market/market_fief_trade.lua` and link it from `market_trade_main.lua` (4th main Market choice) and `market_trade.lua` (4th quick-tab icon).
- [x] Streamline `states/ui/ledger/ledger_overlay.lua` to 2 tabs (`ledger`, `levies`), display all 9 active categories with icons, and localize every string & alert pill via `EconomyText`.
- [x] Add the slot-9 Ledger `ActionBarButton` + live levy badge in `level_1.lua` / `ActionBar.lua` and the Royal Levies shortcut button in `states/ui/keep/keep_tax.lua`.
- [x] Update `spec/economy_wiring_trade_spec.lua` and create `spec/economy_phase3_market_ledger_ui_spec.lua` (registered in `spec/objects_spec.lua`) testing unified Market Fief Trade, 2-tab LedgerOverlay (all 9 categories, localized strings), slot-9 button toggle, and Keep Levies shortcut.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 4: Tactile Building ActionBar Panels (`WheatFarm`, `Bakery`, `Brewery`)

**Goal:** Replace silent/empty building clicks on `WheatFarm`, `Bakery`, and `Brewery` with crisp, diegetic parchment ActionBar panels exposing crop selection, fallow resting, soil fertility, and Fresh vs. Preserved production toggles.

**Files in Scope:**
- `states/ui/states.lua`
- `states/ui/ActionBar.lua`
- `states/ui/init.lua`
- `states/game.lua`
- `states/ui/farms/wheat_farm_ui.lua` (new)
- `states/ui/workshops/preserve_workshop_ui.lua` (new)
- `objects/Structures/WheatFarm.lua`
- `objects/Structures/Bakery.lua`
- `objects/Structures/Brewery.lua`
- `locale/source/strings.yaml` & `locale/por.yaml` (building hoverText keys if not added in Phase 2)
- `spec/economy_wiring_agronomy_spec.lua` (align `onClick` expectation with panel opening while keeping `cycleCropVariant()` tested)
- `spec/economy_phase4_building_panels_spec.lua` (new)
- `spec/objects_spec.lua`

**Explicitly Out of Scope:** Granary social-tier ration controls (Phase 5).

**Technical Specifications:**
1. **ActionBar States & Wiring (`states.lua`, `ActionBar.lua`, `init.lua`, `game.lua`):**
   - Add `STATE_WHEAT_FARM = 22` (mode `"wheat_farm"`, `ActionBar.actionBarStockpileImage`) and `STATE_PRESERVE_WORKSHOP = 23` (mode `"preserve_workshop"`, `ActionBar.actionBarStockpileImage`).
   - Add both states to `states/game.lua` `Escape` return-to-construction handler and require both UI modules in `states/ui/init.lua`.
2. **`WheatFarm` Agronomy Panel (`states/ui/farms/wheat_farm_ui.lua` & `objects/Structures/WheatFarm.lua`):**
   - `WheatFarm.static.HOVERTEXT = SID.objects.hoverText.wheatFarm` (localized `"Click to manage crops & fallow"`).
   - `WheatFarm:onClick()` selects `self` via `ActionBar:setChosenWheatFarm(self)` and calls `ActionBar:switchMode("wheat_farm")` (retaining `WheatFarm:cycleCropVariant()` for programmatic callers).
   - Panel layout (`STATE_WHEAT_FARM`):
     - Left block: Live Agronomy readout — localized Farm title, Soil Fertility (`XX%`), Projected Yield (`x1.XX` via `AgronomySystem.getYieldMultiplier`), Active Biome & Season/Growing indicator.
     - Right block: 3 plantable crop buttons (`Rye`, `Barley`, `Fine Wheat` sourced strictly from `VariantRegistry.getPlantableGrainVariants()`) with variant-tinted icons, active selection highlight, and tooltips summarizing morale/bread/ale role, plus a dedicated **Fallow (Rest Soil)** toggle button.
     - Slot 12: Standard `backButton` returning to construction mode and clearing `actionBar.chosenWheatFarm`.
     - Headless-testable API: `setFarm(farm)`, `selectCrop(variantId)`, `toggleFallow()`, `buildViewModel(farm)`.
3. **`Bakery` & `Brewery` Preservation Panel (`states/ui/workshops/preserve_workshop_ui.lua`, `Bakery.lua`, `Brewery.lua`):**
   - Add localized `HOVERTEXT` on `Bakery` (`"Click to choose bread or hardtack"`) and `Brewery` (`"Click to choose standard or spiced ale"`).
   - `Bakery:onClick()` and `Brewery:onClick()` call `ActionBar:setChosenPreserveWorkshop(self)` and `ActionBar:switchMode("preserve_workshop")`.
   - Panel layout (`STATE_PRESERVE_WORKSHOP`):
     - Left block: Localized building title (`Bakery` or `Brewery`), current mode badge, and relevant ledger stock summary (`Flour / Rye Bread / White Bread / Hardtack` for Bakery; `Barley / Small Ale / Strong Ale / Spiced Ale` for Brewery).
     - Right block: 2 tactile mode buttons with active selection highlight and morale/spoilage comparison tooltips:
       - For `Bakery`: **Fresh Bread** (`"bread"`) vs. **Hardtack** (`"hardtack"`).
       - For `Brewery`: **Standard Ale** (`"ale"`) vs. **Spiced Ale** (`"spiced_ale"`).
     - Slot 12: Standard `backButton` returning to construction mode and clearing `actionBar.chosenPreserveWorkshop`.
     - Headless-testable API: `setWorkshop(workshop)`, `selectMode(mode)`, `buildViewModel(workshop)`.

**Phase 4 Tasks:**
- [x] Add `STATE_WHEAT_FARM = 22` and `STATE_PRESERVE_WORKSHOP = 23` to `states/ui/states.lua`, `ActionBar.lua`, `states/ui/init.lua`, and `states/game.lua`.
- [x] Implement `states/ui/farms/wheat_farm_ui.lua` and wire `WheatFarm:onClick()` + localized `HOVERTEXT` in `objects/Structures/WheatFarm.lua`.
- [x] Implement `states/ui/workshops/preserve_workshop_ui.lua` and wire `Bakery:onClick()`, `Brewery:onClick()`, and localized `HOVERTEXT` in `objects/Structures/Bakery.lua` and `objects/Structures/Brewery.lua`.
- [x] Update `spec/economy_wiring_agronomy_spec.lua` and create `spec/economy_phase4_building_panels_spec.lua` (registered in `spec/objects_spec.lua`) testing `WheatFarm` crop/fallow panel selection, `Bakery` Bread/Hardtack toggle, `Brewery` Ale/Spiced Ale toggle, live view-model readouts, and `Escape` dismissal.
- [x] Run full headless Busted suite and `luacheck` gates; confirm 0 failures and 0 warnings.

---

### Phase 5: Granary Social-Tier Ration Controls & End-to-End Economy Cohesion Verification

**Goal:** Surface `RationController`'s `garrison` and `elite` ration tiers directly in the diegetic Granary parchment panel with live combat/court modifier feedback and full save/load UI sync, then run an end-to-end verification suite across the entire unified economy.

**Files in Scope:**
- `states/ui/granary/food_rations.lua`
- `objects/Controllers/RationController.lua`
- `spec/economy_phase5_granary_tiers_e2e_spec.lua` (new)
- `spec/objects_spec.lua`

**Technical Specifications:**
1. **Granary Social-Tier Ration Steppers (`states/ui/granary/food_rations.lua`):**
   - Preserve existing Commoners controls untouched: `MoodImage`/`moodFoodGui` (`x+245..280`), `pointerHand` (`x+593`), and the 5 arched ration buttons (`x+481..698`), plus `backButton` in slot 12.
   - Add two compact diegetic tier stepper blocks inside the open right-hand parchment area (`x+760..960 * scale`, stacked neatly inside `y+112..182 * scale` without overlapping `doubleRationButton` at `x+698` or `backButton`):
     - **Row 1 — Garrison:** Localized label (`Garrison`), `<` and `>` stepper buttons cycling `NoRations` ↔ `SmallRations` ↔ `NormalRations` ↔ `ExtraRations` ↔ `LargeRations` via `RationController:setTierRationLevel("garrison", level)`, current level short name, and live combat badge (`Combat: 108%` from `RationController:getGarrisonMoraleMultiplier()`).
     - **Row 2 — Elite:** Localized label (`Elite`), `<` and `>` stepper buttons cycling via `RationController:setTierRationLevel("elite", level)`, current level short name, and live political/productivity badge (`Court: +1` from `RationController:getElitePoliticalBonus()`).
     - **Commoners `NoRations` Suspension Indicator:** When Commoners are on `NoRations`, dim the Garrison/Elite bonus readouts and show a localized tooltip/sub-line noting that Garrison and Elite bonuses are suspended while Commoners starve.
   - Export `syncTierUI` (alongside `{ MoodImage, moodFoodGui }` or as named fields on the returned table so existing `local moodImage, moodText = unpack(require("states.ui.granary.food_rations"))` in `RationController.lua` stays 100% backward-compatible!).
2. **`RationController` Live UI Sync (`objects/Controllers/RationController.lua`):**
   - Call `syncTierUI(self)` inside `RationController:updateUI(force)` and `RationController:setTierRationLevel(...)` so Commoners `pointerHand`, Garrison stepper, Elite stepper, and combat/court modifier readouts always stay synced after `initialize()`, `deserialize()`, or programmatic updates.
3. **End-to-End Economy Cohesion Integration Spec (`spec/economy_phase5_granary_tiers_e2e_spec.lua`):**
   - Verify Granary tier steppers step cleanly across all 5 levels, enforce `NoRations` bonus suspension, and sync after `RationController:deserialize()`.
   - Run a full end-to-end unified economy loop test:
     1. Fresh game boot has 0 `ExtendedChains` variants and 0 `dried_grain` in `VariantRegistry`, `LedgerOverlay`, `FiefTradeNetwork`, and `WheatFarm` options.
     2. Base gatherers (`Hunter`, `OrchardFarmer`, `DairyFarmer`, `Woodcutter`, `Ox`) + `WheatFarmer` → `Miller` → `Baker` (Hardtack) + `Brewer` (Spiced Ale) populate physical storage AND `LedgerController` 1:1.
     3. Classic Market buy/sell AND Market Neighboring Fief buy/sell keep gold, physical storage, and `LedgerController` strictly consistent (including rollback when physical storage is full).
     4. Granary tiers affect `PopularityController:getCombatStrengthMultiplier()`, `getProductivityMultiplier()`, and `RationController:getMoodLevel()`.
     5. Royal Levy fulfillment deducts both physical goods and ledger goods atomically.
     6. Full `State` save/load round-trip preserves all economy state cleanly in both `ENG` and `POR` locales.

**Phase 5 Tasks:**
- [x] Add compact Garrison and Elite ration steppers, live combat/court modifier readouts, `NoRations` suspension indicator, and `syncTierUI` export in `states/ui/granary/food_rations.lua` (preserving `unpack` compatibility for `moodImage, moodText`).
- [x] Hook `syncTierUI` into `RationController:updateUI(force)` and `RationController:setTierRationLevel(...)` in `objects/Controllers/RationController.lua`.
- [x] Create `spec/economy_phase5_granary_tiers_e2e_spec.lua` (registered in `spec/objects_spec.lua`) covering Granary tier UI controls, save/load UI sync, and the full end-to-end unified economy cohesion loop.
- [x] Run final repository-wide verification (`love . --test` headless Busted suite + CI `luacheck` + strict `luacheck` on all new/modified `.lua` files).

---

## Current State

- **Archived Roadmap:** Completed 7-phase Military Campaign, Siege HUD & Raider Skirmish plan archived verbatim at `archive/roadmaps/military_campaign_siege_hud_plan.md`.
- **Plan Status:** **Complete (All 5 Phases Completed & Verified)**
- **Phase 5 Completed:** Added compact diegetic Garrison (`Combat: %d%%`) and Elite (`Court: %+d`) ration stepper panels in `states/ui/granary/food_rations.lua` inside the open right-hand tray (`x+758..918 * scale`, `y+109..190 * scale`, clear of `doubleRationButton` and slot-12 `backButton`) using `EconomyText` dynamically, Commoners `NoRations` suspension dimming/notice + tooltip, dynamic Commoners tooltip refresh on locale switch, and exported `syncTierUI`, `stepTier`, `cycleTierForward`, `setTierLevel`, `setRations`, `buildTierViewModel`, `widgets`, and `scale` while preserving `unpack` compatibility (`MoodImage, moodFoodGui`) and cleaning 3 pre-existing unused color locals; hooked `syncTierUI(self)` into `RationController:updateUI(force)` (before the mood-change early return) and `RationController:setTierRationLevel(...)` in `objects/Controllers/RationController.lua` so `pointerHand`, tier steppers, and badges stay synced across `initialize()`, `deserialize()`, and programmatic updates; created `spec/economy_phase5_granary_tiers_e2e_spec.lua` (registered in `spec/objects_spec.lua`) covering tier stepping, `NoRations` suspension, save/load UI sync, ENG/POR localization, non-overlapping layout/Draw safety, and the end-to-end economy cohesion loop. Verified `1,240` Busted specs (`0` failures, `0` errors, `0` pending), CI `luacheck` clean (`0` warnings / `0` errors across `487` files), and strict `luacheck` clean (`0` warnings / `0` errors across all 4 Phase 5 files).
- **Phase 4 Completed:** Added `STATE_WHEAT_FARM = 22` and `STATE_PRESERVE_WORKSHOP = 23` across `states/ui/states.lua`, `ActionBar.lua`, `states/ui/init.lua`, and `states/game.lua` (`Escape` dismissal); implemented `states/ui/farms/wheat_farm_ui.lua` (live agronomy/fertility/yield/biome/season readout, 3 plantable grain selectors strictly from `VariantRegistry.getPlantableGrainVariants()` with variant-tinted icons, `Fallow (Rest Soil)` toggle, slot-12 `backButton`, and `setFarm`/`selectCrop`/`toggleFallow`/`buildViewModel` API) and wired `WheatFarm:onClick()` + `WheatFarm.static.HOVERTEXT` (`WheatFarm:cycleCropVariant()` preserved); implemented `states/ui/workshops/preserve_workshop_ui.lua` (shared Bakery `Fresh Bread` vs. `Hardtack` and Brewery `Standard Ale` vs. `Spiced Ale` preservation panel with live ledger stock summary, morale/spoilage tooltips, slot-12 `backButton`, and `setWorkshop`/`selectMode`/`buildViewModel` API) and wired `Bakery:onClick()`/`Brewery:onClick()` + `HOVERTEXT`; added `economy.farm.fallowTooltip` to `locale/source/strings.yaml` and `locale/por.yaml`; updated `spec/economy_wiring_agronomy_spec.lua` and added `spec/economy_phase4_building_panels_spec.lua`. **Gotchas for Phase 5:** (1) `ActionBar.actionBarGranaryImage` and `ActionBar.actionBarStockpileImage` live on `ActionBar.class` (`ActionBar.static`), not directly on the returned instance; (2) `ActionBar:showGroup` now pauses any active construction roll animation when switching to non-construction states (`loveframes.GetState() ~= STATE_INGAME_CONSTRUCTION`) or `skipAnimation == true`, and guards missing group tables (`"main"` when construction UI isn't loaded yet); (3) `spec/ws3_ui_input_router_spec.lua` calls `base.onResize(1280, 720)` without restoring dimensions, mutating `ActionBar.element.scalex` (`0.216` -> `0.144`) while `action_bar_frames` stays at initial load scale—UI layout assertions should reference each module's own `.scale` (`WheatFarmUI.scale` / `PreserveWorkshopUI.scale`) rather than re-reading `ActionBar.element.scalex`. Verified `1,235` Busted specs (`0` failures, `0` errors) and clean `luacheck` across `486` files.
- **Phase 3 Completed:** Added `STATE_MARKET_FIEFS = 21` across `states/ui/states.lua`, `ActionBar.lua`, `states/ui/init.lua`, and `states/game.lua` (`Escape` return + 2-tab `1`/`2`/`Tab` Ledger routing); built `states/ui/market/market_fief_trade.lua` (3 fief selectors, 2x2 paged variant grid with `<=4` rows/page, `1/5/10` quantity stepper, `EconomySync`/`EconomyText` integration, and quick-tab switches) linked from `market_trade_main.lua` (4 balanced choices at `+220/+400/+580/+760`) and `market_trade.lua` (4th quick-tab at `+236`); streamlined `LedgerOverlay` to 2 localized tabs (`ledger`, `levies`) covering all 9 active categories (`grain`, `flour`, `bread`, `meat`, `apples`, `cheese`, `ale`, `timber`, `stone`), localized alert pill, and delegating trade helpers for backward spec compatibility; added slot-9 Ledger `ActionBarButton` + crimson/gold active-levy badge in `level_1.lua`/`ActionBar.lua` and non-overlapping `Royal Levies` shortcut in `states/ui/keep/keep_tax.lua`; updated `spec/economy_wiring_trade_spec.lua` and `spec/pass2_state_economy_and_performance_spec.lua` (`select_tab` `"trade"` -> `"levies"`/`"ledger"`) and added `spec/economy_phase3_market_ledger_ui_spec.lua`. **Gotchas for subsequent phases:** (1) `StoneKingdoms` LoveFrames skin forces `font_times_new_normal_large` on `"button"` widgets—Phase 4–5 compact ActionBar buttons (`wheat_farm_ui`, `preserve_workshop_ui`, `food_rations`) should attach custom `.Draw` hooks using `loveframes.basicfontsmall` and set `disablehover = true` on `text` and passive `image` frames; (2) `loveframes` `"image"` resets `width`/`height` on `SetImage()` ignoring `SetScaleX`/`SetScaleY`, so always call `SetSize(w, h)` after `SetImage()` for accurate hitboxes; (3) `spec/house_upgrade_spec.lua` leaks a minimal `ActionBar` mock into `package.loaded` during Busted file load until `teardown()` runs, so specs requiring ActionBar UI modules should require them inside `before_each`; (4) `spec/polish_pass_2_spec.lua` passes a minimal `BuildingManager` mock without `getCountOfPositiveBuildings`, so `LedgerOverlay` guards `PopularityController:getProductivityMultiplier()` via `pcall`. Verified `1,229` Busted specs (`0` failures, `0` errors) and clean `luacheck`.
- **Phase 2 Completed:** Implemented `objects/Economy/EconomySync.lua` and wired atomic physical ↔ ledger sync across `states/ui/market/market_trade.lua` (default-variant buy deposit + `"lowest_value"` sell consume, no-op on non-ledger goods), `objects/Economy/FiefTradeNetwork.lua` (pre-checks + physical `Stockpile`/`Granary` store with rollback to `"storage_full"` on buy, `math.min(qty, physicalAvail)` withdrawal on sell, and safe ActionBar refresh), `objects/Economy/FeudalLevyController.lua` (variant levy physical withdrawal), and `objects/Controllers/BuildController.lua` (`purchaseBuilding`, Keep upgrades, and `purchaseHouseUpgrade` wood/stone spend). Implemented `objects/Economy/EconomyText.lua` + full `economy.*` and building hoverText keys in `locale/source/strings.yaml` and `locale/por.yaml`, and updated `FiefTradeNetwork` (`Wheatvale`/`Golden Abbey`/`Greyport` in ENG vs. `Vale do Trigo`/`Abadia Dourada`/`Porto Cinza` in POR with stable save IDs), `TimeController:maybeScheduleLevy()`, and `FeudalLevyController` default levy labels. **Gotchas for subsequent phases:** (1) `EconomyText` reads `package.loaded["objects.Controllers.LanguageController"].lines` dynamically on every call—Phase 3–5 UI panels (`LedgerOverlay`, `market_fief_trade`, `wheat_farm_ui`, `preserve_workshop_ui`, `food_rations`) should call `EconomyText` dynamically rather than caching `SID` at require time; (2) `libraries/yaml/yaml.lua` does not support `\"` escapes inside double-quoted strings and terminates `|` blocks on blank lines—keep new entries single-line double-quoted without inner double quotes. Verified `1,223` Busted specs (`0` failures, `0` errors) and clean `luacheck`.
- **Phase 1 Completed:** Implemented `EconomyConfig` default-off gating (`enableExtendedChains = false`, `enableDriedGrain = false`), `VariantRegistry` `plantable` metadata + `getPlantableGrainVariants()` + reset hooks, `PreservationChains.registerEnabledVariants()` (`hardtack` + `spiced_ale` live, `dried_grain` gated), `ExtendedChains.registerEnabledVariants()`, `WheatFarm` plantable-grain filtering, `Brewery.preserveMode` (`"ale"` / `"spiced_ale"`) + `Brewer` `spiceAle` conversion, `ProductionChains.recordGather(...)` across `Hunter`/`OrchardFarmer`/`DairyFarmer`/`Woodcutter`/`Ox`, and `LedgerController:recalculateCapacities()` syncing across `Stockpile`, `Granary`, and `State:deserialize()`. **Gotchas for subsequent phases:** (1) `State:destroy()` retains `VariantRegistry.reset(true)` plus `PreservationChains.registerEnabledVariants()` / `ExtendedChains.registerEnabledVariants()` (which actively unregister disabled gated variants when flags are false) so non-gated custom variants survive `State:destroy()` (`spec/pass2_state_economy_and_performance_spec.lua`) while default boot/reset always converges to exact 18 active variants (0 `ExtendedChains`, 0 `dried_grain`); (2) `PreservationChains` `convertPreserved()` only registers the specific `targetVariant` when missing so `bakeHardtack`/`spiceAle` never re-leak `dried_grain` or wipe opt-in `dried_grain` in `seasons_spoilage_spec.lua`. Verified `1,216` Busted specs (`0` failures, `0` errors) and clean `luacheck`.
- **Baseline Test Suite (Pre-Phase 1):** `1,207` Busted specs passing (`0` failures, `0` errors), CI `luacheck` clean across `476` files.

---

## Important File Paths

- **Economy Core & Synchronization:**
  - `objects/Economy/EconomyConfig.lua` (Phase 1) — Feature flags (`enableExtendedChains = false`, `enableDriedGrain = false`).
  - `objects/Economy/EconomySync.lua` (Phase 2) — Single-source physical ↔ ledger inventory bridge for Market, Fiefs, Levies, and Construction.
  - `objects/Economy/EconomyText.lua` (Phase 2) — Dynamic `LanguageController` lookup helper for fiefs, variants, categories, biomes, and economy UI.
  - `objects/Economy/VariantRegistry.lua` — Variant definitions, `plantable` grain metadata, and reset hooks.
  - `objects/Economy/ProductionChains.lua` — Harvest/gather/mill/bake/brew/serve orchestration.
  - `objects/Economy/PreservationChains.lua` — Live `hardtack` & `spiced_ale`; feature-gated `dried_grain`.
  - `objects/Economy/ExtendedChains.lua` — Feature-gated Flax/Roots/Sheep/Bees chains (off by default).
  - `objects/Economy/AgronomySystem.lua` — Soil fertility, crop rotation, fallow resting, and biome resilience.
  - `objects/Economy/FiefTradeNetwork.lua` — Off-map Neighboring Fiefs (`vale_do_trigo`, `abadia_dourada`, `porto_cinza`) with localized display names and bidirectional sync.
  - `objects/Economy/FeudalLevyController.lua` — Semi-annual Royal Levies with atomic gold + ledger + physical fulfillment.
  - `objects/Controllers/LedgerController.lua`, `objects/Controllers/RationController.lua`, `objects/Controllers/PopularityController.lua`, `objects/Controllers/TimeController.lua`, `objects/Controllers/BuildController.lua`, `objects/Controllers/LanguageController.lua`.
- **Structures & Units:**
  - `objects/Structures/WheatFarm.lua`, `objects/Structures/Bakery.lua`, `objects/Structures/Brewery.lua`, `objects/Structures/Market.lua`, `objects/Structures/Stockpile.lua`, `objects/Structures/Granary.lua`.
  - `objects/Units/WheatFarmer.lua`, `objects/Units/Baker.lua`, `objects/Units/Brewer.lua`, `objects/Units/Hunter.lua`, `objects/Units/OrchardFarmer.lua`, `objects/Units/DairyFarmer.lua`, `objects/Units/Woodcutter.lua`, `objects/Units/Ox.lua`.
- **UI Panels & HUD:**
  - `states/ui/states.lua`, `states/ui/ActionBar.lua`, `states/ui/init.lua`, `states/game.lua`.
  - `states/ui/construction/level_1.lua` — Main ActionBar slot-9 Ledger button + active levy badge.
  - `states/ui/market/market_trade_main.lua`, `states/ui/market/market_trade.lua`, `states/ui/market/market_fief_trade.lua` (Phase 3).
  - `states/ui/ledger/ledger_overlay.lua` — Streamlined 2-tab (`Ledger`, `Levies`) localized overlay + top-left Levy alert pill.
  - `states/ui/keep/keep_tax.lua` — Keep panel Royal Levies shortcut.
  - `states/ui/farms/wheat_farm_ui.lua` (Phase 4) — Tactile WheatFarm crop/fallow/fertility panel.
  - `states/ui/workshops/preserve_workshop_ui.lua` (Phase 4) — Tactile Bakery & Brewery preservation toggle panel.
  - `states/ui/granary/food_rations.lua` (Phase 5) — Classic Commoners dial + Garrison/Elite tier steppers.
- **Localization:**
  - `locale/source/strings.yaml` (English base), `locale/por.yaml` (Portuguese).
- **Planned Verification Specs (All Registered in `spec/objects_spec.lua`):**
  - Phase 1: `spec/economy_phase1_gating_gatherers_spec.lua`
  - Phase 2: `spec/economy_phase2_sync_localization_spec.lua`
  - Phase 3: `spec/economy_phase3_market_ledger_ui_spec.lua` (plus updated `spec/economy_wiring_trade_spec.lua`)
  - Phase 4: `spec/economy_phase4_building_panels_spec.lua` (plus updated `spec/economy_wiring_agronomy_spec.lua`)
  - Phase 5: `spec/economy_phase5_granary_tiers_e2e_spec.lua`
