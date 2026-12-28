# Slice 4 Spec — Unified Window Manager (`SBFlexibleWindowing*` + `SBWindowing*`)

**Source:** iPadOS 27.3.1 (`24C101`, `iPad14,3`) `SpringBoard.framework` — 100% pure Objective-C (zero Swift, zero Liquid Glass shaders).

## Core Classes Ported (Faithful Geometry & Layout Engine)

| 27.3.1 Class | Role |
|---|---|
| `SBFlexibleWindowingAutoLayoutItem` | Window item model: `frame`, `unoccluded`, `ownedEdges`, `groupIdentifier`, `isSlideOver`, `minimumSize`, `preferredSize`, `zOrder`. |
| `SBFlexibleWindowingAutoLayoutGroup` | Paired / tiled group of items (supports halves, thirds, quarters, side-by-side adjacency). |
| `SBFlexibleWindowingAutoLayoutSpace` | Full display stage space: items, groups, `boundingBox`, `stageArea`, `occupiedArea`, `stripVisible`, `dockVisible`, `exposedFrames`. |
| `SBSwitcherWindowingConfiguration` | Numeric layout constants from 27.3.1: `minimumWindowWidth/Height`, `minimumOnscreenWindowMargin`, `screenEdgePadding`, `dockTopMargin`, `floatingDockHeightWithTopAndBottomPadding`, `statusBarHeight`, `stripWidth`, `stageInterItemSpacing`, `stageOccludedAppScale`, snap padding thresholds. |
| `SBFlexibleWindowingAutoLayoutController` (17 methods) | Exact snapping (position + size + adjacency + pairing), grouping, occlusion detection, occupied area, compacted frames, owned rect edges, strip/dock auto-hide visibility, stage area, and Exposé clustering. |
| `SBWindowingLayoutFormatAdapter` / `Parser` | Serialization between layout spaces and persistent display layout state. |
| `SBWindowingStrip` | Stage Manager recent-apps strip model and visibility rules. |

## Testability (No External Display Required!)
- The entire `SBFlexibleWindowing*` engine is pure Foundation + CoreGraphics — we can compile and run **host unit tests on macOS** (`clang`) verifying snapping, adjacency pairing, occlusion, strip/dock visibility, and Exposé clustering mathematically against 27.3.1's exact rules.
- Runs directly on the **iPad's built-in screen** as well as extended displays.
