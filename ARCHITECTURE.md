# Architecture · 技术架构

```text
Main.tscn  →  GameSession  ←  LAN host / lab / simulation
                  ↓
       BoardModel × 2  +  resolver
                  ↓
       ordered waves and stable state
           ↙          ↓             ↘
      native UI    peer view    solo checkpoint
```

| Responsibility | Source | Boundary |
| --- | --- | --- |
| Session | [game_session.gd](scripts/core/game_session.gd) | Owns routes, shops, phase changes and the authoritative pair of boards. |
| Board | [board_model.gd](scripts/core/board_model.gd) | Owns tile identity, overlays, drop weights and its random stream. |
| Settlement | [resolver.gd](scripts/core/resolver.gd), [relics](scripts/core/relic_effects.gd), [items](scripts/core/item_rules.gd), [encounters](scripts/core/encounter_rules.gd) | Produces waves. Forced clears, natural matches and enemy interference keep distinct semantics. |
| Network | [lan_session.gd](scripts/core/lan_session.gd) | ENet host evaluates requests. Observation is optional. Private views omit the other board's tile contents while exposing shared lock information. |
| Presentation | [Main](scenes/Main.tscn), [controller](scripts/ui/main.gd), [art library](assets/art_v1/art_library.tres) | Native controls, replaceable textures, animation and sound. Dual and focused views share the same run. |
| Persistence | [expedition_save.gd](scripts/ui/expedition_save.gd) | Solo expedition only. Saves stable route, battle and shop states, never a partially animated move. |

## Determinism and failure boundaries

The active Resource graph starts at [rc2/lean.tres](data/rc2/lean.tres). Definitions are converted to runtime data. Shop and route streams are independent of each board's generator. Continuing restores their states, stock identifiers and tile counters. Reproducibility depends on matching data and engine versions.

The save holds a versioned payload with a SHA-256 checksum. A temporary file is flushed and renamed for each copy. On load the latest valid sequence wins. Completion writes an end marker. A checksum detects damage, it does not authenticate a file. Two corrupt copies cannot be recovered by this mechanism.

The current expedition permits up to 48 waves per settlement segment and 200 effects per wave. An exchange may span multiple segments. The simulation records limit hits separately from normal bursts. See [safety tests](tests/chain_safety_test.gd) and the [balance report](BALANCE_REPORT.md).

## Reproduction

Use [the verifier](tools/verify.py) for a clean checkout. [Simulation](tests/balance/simulation.gd) drives the same session as the game. [Build cases](BUILD_CASES.md) list replay commands. Use the Inspector on GameSession in Main.tscn to inspect the configuration. The public project keeps two raw reference sheets for pixel tests. The other production textures are already separated and imported directly. No generation service or network connection is needed to play solo.

## RC2 presentation and transactions

The [shop](scenes/ShopScreen.tscn) displays a single active purse. [MarketSlot](scenes/ui/MarketSlot.tscn) emits input events. [MarketTrade](scripts/ui/market_trade.gd) maps click pairs and drag destinations to the same command. A purchase carries the original stock token, item ID, quoted price and destination. The host validates all of them before spending. The inventory owns all purchased relics. Only the five equipped IDs participate in the build. The visible bag is the set difference.

Shop mutations increment a per-player serial in the saved snapshot. Inventory tokens protect sales and item moves. Co-op still uses ENet request IDs, phase checks and the guest's public view. RC1 checkpoints without a rules tag resolve to the RC1 resource. The loader never imports an arbitrary path from disk.

[Modal](scenes/ui/Modal.tscn) sizes its page in the viewport's canvas coordinates on entry, visibility and resize. The guide, presentation options and journal each inherit a separate scene. The header or footer stays outside the scrolling content. Godot handles native confirmation windows and the mouse-transparent tooltip popup.
