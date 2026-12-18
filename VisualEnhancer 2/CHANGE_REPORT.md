# VisualEnhancer Expansion — Change Report

## Foundation
- **Existing Core preserved** (`src/Core.lua`). No rewrites of working systems, no default/shortcut/theme changes.
- Expansion is **additive**: feature packs + Avatar Studio + optional FeatureRegistry.

## Architecture added
| Path | Role |
|------|------|
| `Core/FeatureRegistry.lua` | Lazy registry (register / enable / disable / cleanup). Does not replace Core `F`/`S`/`Feat`. |
| `Features/AvatarStudio/Main.lua` | New **Avatar Studio** tab (private preview). |
| Existing `features/01–12_*.lua` | Prior additive packs (weather, visuals, tools, etc.). |

## Avatar Studio (new)
- Private **ViewportFrame** preview (not live character by default).
- Load preview from **your character** or **username / userId**.
- Rotate / zoom camera.
- **Body editor** on preview only (scales + color).
- Shirt / pants / accessory by asset ID → preview.
- **Animation** play on preview by asset ID.
- **Outfit save/load** (session-local).
- Explicit **Apply preview to me** (only path that touches live avatar; uses existing Avatar hold if present).

## Existing features
- **Preserved**: all Core systems (lighting, weather, camera, movement, character, emotes, music UI, tools, minimap, checkpoints, snow, etc.).
- **Extended**: none of the original behaviors were replaced; Avatar morph hold from earlier work remains in Core.

## Duplicates skipped
- Did not rebuild a second lighting/weather/camera stack.
- Did not clone Character tab into Avatar Studio; Studio is preview-first.

## Not fully implemented (from 660-item plan)
The attachment is mostly **rules + architecture**. It does not include a machine-readable list of 500 distinct named features. Therefore:
- Full “marketplace catalog search with thumbnails” is **not** claimed complete (needs live Catalog API wiring + UI virtualization).
- Virtualized 660-card UI is **scaffolded via registry**, not a finished storefront for every inventory line.
- Features that require unsupported client APIs show clear notify messages where touched.

## Performance stance
- Registry supports lazy enable/disable.
- Avatar Studio builds preview only on user action.
- Inactive packs do not run heavy loops until their toggles are used.

## Loadstring
`loader.lua` `BASE` is set for:
`https://raw.githubusercontent.com/emersonbburgess-sketch/Enchantments-Universal/main/VisualEnhancer/`

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/emersonbburgess-sketch/Enchantments-Universal/main/VisualEnhancer/loader.lua"))()
```

Or single file after rebuild:
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/emersonbburgess-sketch/Enchantments-Universal/main/VisualEnhancer/VisualEnhancer_Combined.lua"))()
```

## Testing status
- Static structure verified; full in-game pass not run in this environment.
- Do not treat untested catalog/marketplace items as confirmed working.
