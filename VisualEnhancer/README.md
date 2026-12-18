# Visual Enhancer (modular, full feature set)

## Size (important)

| File | Uncompressed |
|------|----------------|
| Original single script (`v3.3_Final`) | ~267 KB |
| **src/Core.lua** (all original systems + menus) | ~260 KB |
| **Feature packs** (extra) | ~200 KB+ |
| **VisualEnhancer_Combined.lua (everything)** | **~498 KB / 10,000+ lines** |
| GitHub `.zip` | Looks smaller only because zip **compresses** Lua (~80%) |

The zip is not “missing features.” Unzip and open `VisualEnhancer_Combined.lua` — it is almost **2×** the original script size.

## Folder layout

```
VisualEnhancer/
  loader.lua                      multi-file GitHub loadstring entry
  VisualEnhancer_Combined.lua     full script (Core + every pack + Start)
  README.md
  src/
    Core.lua                      complete suite (UI/theme/menus unchanged)
    Start.lua                     opens the window after packs
  features/
    01_WeatherRealism.lua
    02_VisualPlus.lua
    03_CharacterPlus.lua
    04_ToolsPlus.lua
    05_BulkKits.lua
    06_ExpandedLibrary.lua
    07_MusicNote.lua
    08_WorldPlus.lua
    09_HudPlus.lua
    10_StudioBoards.lua
    11_MotionJuice.lua
    12_VolumeBoard.lua
```

## Loadstring — split files (recommended)

1. Upload this **entire folder** to a GitHub repo.
2. Edit `loader.lua` and set your raw root:

```lua
local BASE = "https://raw.githubusercontent.com/emersonbburgess-sketch/Enchantments-Universal/main/VisualEnhancer/"
```

3. Run in your executor:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/loader.lua"))()
```

`loader.lua` downloads every part, **concatenates into one chunk**, and runs it so Core locals still work with the packs.

## Loadstring — one file

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/VisualEnhancer_Combined.lua"))()
```

## Guarantee

- **Core** = full previous Visual Enhancer (avatar, snow, 3D minimap, movement, music, tools, etc.)
- **Packs** = additional features only (menus/theme not redesigned)
- **Combined** = Core + all packs + Start (largest file — use it to verify completeness)
