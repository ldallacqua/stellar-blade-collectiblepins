# UI review: compass, map legend and map labels

Design review of the mod's in-game UI (HUD compass in `CollectiblePins/scripts/ui.lua`, map additions in
`mappins.lua`, category data in `labels.lua` / `icons.lua`). It was written as proposals, before any
code changed; what has been implemented since is in "Implementation status" below.

Evidence used: the eight 4K captures reviewed for this document (bright-sky gameplay, compass crop,
game HUD crop, map menu, map pins, side panel, menu tabs) plus the public sources at the end.
Colors are given as sRGB hex and as **linear** RGBA floats (UMG `FLinearColor`, which is what
`SetColorAndOpacity` / `SetShadowColorAndOpacity` take). Conversions were computed with the standard
sRGB-to-linear curve. Check them in game: a color that looks too dark means the value was entered as
sRGB by mistake.

Units: sizes marked "u" are the code's "1080 units" (the numbers that get multiplied by `K`).
Because `K = (viewport.Y / viewportScale) / 1080` and the game's UI scale is 1.0 at 2160, `K` is 2 at
both 1080p and 4K, and one u equals exactly 1 physical pixel at 1080p and 2 px at 4K. Map-screen
numbers are in 4K design units (the same units `LEGEND_X`, `LEGEND_Y` already use).


## Implementation status (2026-12-06)

Implemented and checked with screenshots in Terras Áridas (`docs/HANDOFF.md`, "Night session"):

| Proposal | Status |
|---|---|
| P0-1 plate, P0-3 fixed zones, P0-4 pt-BR decimal, P0-5 pin sizes (30 / 22) | Done (`ui.lua`) |
| P0-2 text outline | Not done: a 2u drop shadow in `SHADOW` instead; the plate already gives contrast |
| P1-1 game font | Done: `/Game/Art/Font/Bold` and `Mideum` found by exact path (their Latin glyphs are Rajdhani, pt-BR accents render). The HUD itself uses `AGENCYR` |
| P1-2 chrome (hairline, corner brackets), P1-3 chevrons, P1-6 summary wording | Done |
| P1-5 category palette | Done for can, memory, weapon core, tumbler core (`labels.lua`) |
| P1-7 map legend column | Done (`mappins.lua`) |
| P1-8 map tooltip | Done with a `Border` (it can be constructed and given a `VerticalBox` with `SetContent`). Names drop a leading `<category>: ` and a name equal to its category shows one line |
| P2-1 graduated strip, P2-2 amber distance under 25 m | Done (no amber hairline under 8 m) |
| P1-4 / P2-6 halos, P2-3 quiet mode, P2-4 star separator | Not done |
| Game track compass overlap | Done, unverified: the mod's compass moves down 140 units while `WB_MainHUD_Track_Set` is visible. Tracking the Xion "Caminho" marker did not show the game's compass |

---

## 1. Stellar Blade's UI language

What makes it recognizable (from the captures; the public record is thin, see "Source quality"):

- **Almost no persistent HUD.** In gameplay the only always-on elements in the captures are small,
  flat, off-white icons with a number beside them (bottom left: potion/grenade slots, a grey
  four-pointed star as separator). No panels, no outlines, no backing plates. Legibility comes from
  the scene's dark vignette and from icon weight, not from boxes. The director says he wanted as
  little UI on screen as possible (no minimap; the map is a menu) [1], and reviewers call the HUD
  minimalist and clean [2].
- **Cyan/teal is the accent, white is the active state, warm orange-red is attention.** Menu titles
  ("Wasteland") and sub-titles are cyan (about `#4FC8E6`); hairlines, crosshair marks and corner
  brackets are a desaturated mid blue (about `#3E7DC8` at low alpha); the selected tab is bright
  white with a 3 px white underline, inactive tabs are grey (about `#9A9A9A`); notification dots are
  red-orange (about `#F2552F`); the world-map vignette on the screen edges is rust orange.
- **Thin geometry.** 1-2 px lines, small `+` crosshairs, corner brackets, hexagon pattern at very low
  alpha, barcode-like strips, a wireframe globe. Decoration is always low-contrast; only text and
  icons are high-contrast.
- **Typography.** Menu text is a squared, slightly condensed sans (tab labels, the map tooltip, the
  HUD item counts), noticeably more techno than the mod's text. The big area title is a bold
  condensed display face with a worn/scan texture. The mod renders in UE's default Roboto Bold, which
  is the one visible stylistic mismatch. No source names the font (see sources); do not guess a
  family name in code, reuse the game's font object (P1-1).
- **Tooltips** (map hover, "Xion / Caminho / Iniciar Rastreio de Objetivo"): a near-black translucent
  rounded panel (about 80-85% opaque), name in white at large size, a smaller grey sub-line, a
  dashed hairline separator. Two-level hierarchy, no color other than white/grey.
- **Motion** (not visible in stills; from general play footage): short fades and slides on menu
  elements, soft pulses on markers. Treat as "ease in/out, never snap", but keep the mod static
  because of the Tick-only rule.
- **Settings the game gives the player** (HUD display mode, HUD size, a text drop shadow option,
  visible chromatic aberration on the HUD) [3] confirm that on-screen text legibility is considered a
  player concern, and that the native text is expected to carry a shadow.

### Source quality

No official or press source found documents the UI typeface, palette or line weights. The summary
above is observational (from the captures in this review) plus the interview and review statements
below. Anything labeled "about" is a color sampled by eye from a downscaled capture; eyedrop the 4K
originals before treating it as final.

---

## 2. Critique of the current UI

### 2.1 HUD compass (`ui.lua`)

**Legibility on bright sky (the failing case).**
- White text (`A=0.95`) with a 1.5 px shadow sits directly on sky that is roughly 55-65% relative
  luminance. Estimated contrast is under 2:1 (WCAG wants 4.5:1 for text this small). The crop
  (`02_compass_crop_ta`) confirms it: the name is readable only because it is large and bold, the
  summary line is not (grey text, 13u = 13 px at 1080p, over a rock face).
- The bar background `BG = (0.02, 0.02, 0.05, 0.45)` is too transparent: over the bright sky it turns
  into a flat grey-violet that looks dirty, and over the rock it vanishes. It also only backs the
  strip, not the two text lines, which are the parts that fail.
- The shadow is a hard offset with no outline; on busy backgrounds (the pylon, the cliff edge) it
  reads as a double image rather than as an edge.

**Hierarchy.**
- Three centered lines with almost the same visual weight (18u bold white, 13u dim, strip). The
  actionable data (what, how far, which way) is one string "Caixa de suprimentos  75 m >", so name,
  distance and direction cannot be scanned separately.
- The summary line "Colecionáveis aqui: 127 (+5 indisponíveis)" is the longest string on screen and
  carries the least actionable information. It is also worded differently from the map panel
  ("Faltam aqui: 127 ..."), which is the same number.
- The bar's meaning is not explained anywhere: a tiny 2 px tick marks "straight ahead", and pins are
  placed by bearing within +/-90 degrees, but there are no graduation marks, so it looks like an empty
  bar with two icons stuck at the right edge.

**Spacing and alignment.**
- The label is centered, so when the arrow `>` or `<` appears or the name length changes, the whole
  string re-centers and appears to jitter horizontally. The arrow is also a plain ASCII character
  glued to the distance, easy to mistake for a typo.
- Vertical gaps are uneven: label to bar 8u, bar to summary 2u (the summary touches the strip).
- The strip is 560u wide (about 29% of screen width at 16:9), wider than any text on it, which makes
  the HUD bigger than necessary. At 4K the whole group is about 1120 px wide.

**Consistency with the game HUD.**
- The game's HUD is panel-less and flat; the mod is a translucent grey bar with a default-font text.
  The cyan accent, the hairlines and the squared type that define the menus are absent.
- Icons are good (they are the game's own, flat, same visible size). Their sizes (24/32u) are small
  for 1080p: a 24u icon with a 68% fit is about 16 px of drawing, close to the limit where the red
  can and the blue box become blobs. In the 4K crop they are readable, at 1080p they would not be.

**Color meaning.**
- Category colors are not tied to the game's palette. Specific collisions:
  - Red `can` (0.95, 0.25, 0.25) is the same red-orange the game uses for notification dots, so it
    reads as "alert".
  - Box and chest use the game's own **native blue** map pins (untinted), and `memory` is tinted blue
    `(0.30, 0.50, 1.00)`: three categories read as "blue square thing" at a glance.
  - Pink `outfit`, light-pink `weaponcore` (1.00, 0.70, 0.80) and salmon `tumblercore` (1.00, 0.60,
    0.55) are close; `bodycore` orange, `dronecore` yellow and `gear` amber are also close. Four
    categories (body, beta, weapon, drone, tumbler cores) share one texture (`DroneCore_Tree`), so
    color is the only differentiator, which fails for color-blind players.
- The cyan accent is not used at all, so nothing in the compass says "this is the game's UI".

**Information density / clutter.**
- Up to four pins plus a tick, three text lines and a dark bar for what is mostly "the nearest item".
  The pins 2-4 have no label, so they only say "something of this category is that way".
- "(+5 indisponíveis)" is shown permanently; it is useful occasionally and noise otherwise.
- Distance formatting uses a dot decimal (`1.2 km`); pt-BR uses a comma (`1,2 km`).

### 2.2 Map legend / side panel (`mappins.lua`)

- **No relation to the area title block.** The game's title block ("Wasteland", "Terras Áridas",
  barcode) is a 440-unit wide block centered at x about 530 (design units, left edge about 313, right
  edge about 752). The legend starts at x=110, left-aligned, so it hangs 200 units to the left of the
  title block's edge and looks unattached. It also begins immediately under the barcode with no
  breathing room.
- **Typography.** 24u bold white Roboto for every line: the header and the rows have the same weight
  and color, so there is no hierarchy. The game's own two-level pattern (white name, grey sub-line)
  is not used. Text is not in the game's font.
- **Counts are glued to names** with two spaces, so the numbers do not form a column and cannot be
  scanned. Number columns should be right-aligned.
- **Rows** are 40u apart with 36u icons; with 13 rows the legend is long but fits. The icon's visible
  size varies slightly across rows.
- **Hover label.** A white 26u text with a hard shadow, directly on a detailed map texture and next to
  many other pins. It is legible on the dark map but visually unlike the game's own hover tooltip
  (dark translucent panel, name plus grey sub-line). When four names stack it becomes a text block
  without a backing.
- **Pins.** Same palette problems as above. On the map the native game pins are blue, the mod's
  pink/green/yellow/red pins are fully saturated and read louder than the game's own, which is
  desirable for "missing items" but means the map gets visually noisy at zoom-out (screenshot 05).
- Positive: legend rows use the same icons and tints as the pins, which is a good key.

---

## 3. Proposals

All values are starting points to be tuned in game. Priority: P0 legibility/must-fix, P1 coherence
with the game's look, P2 polish.

### Shared palette (name, hex, linear RGBA)

| Name | Use | Hex | Linear RGBA |
|---|---|---|---|
| `INK` | text on panels, main | `#F2F6FA` | (0.888, 0.921, 0.956, 1.0) |
| `DIM` | secondary text | `#A9BCC9` | (0.397, 0.503, 0.584, 1.0) |
| `CYAN` | accent: distance, hairlines, header | `#4FC8E6` | (0.078, 0.578, 0.791, 1.0) |
| `CYAN_LINE` | decorative hairlines | `#4FC8E6` at 0.55 | (0.078, 0.578, 0.791, 0.55) |
| `PLATE` | backing panel | `#070D18` | (0.002, 0.004, 0.009, 0.78) |
| `STRIP` | compass strip inside plate | `#000000` | (0.0, 0.0, 0.0, 0.40) |
| `AMBER` | "very close" distance, warning | `#FFB020` | (1.0, 0.434, 0.015, 1.0) |
| `ALERT` | reserved (do not use for categories) | `#FF5A3C` | (1.0, 0.102, 0.045, 1.0) |
| `SHADOW` | text shadow | `#000000` | (0.0, 0.0, 0.0, 0.90) |
| `OUTLINE` | text outline | `#03060C` | (0.001, 0.002, 0.004, 0.90) |

Contrast check for `INK` on `PLATE`: over a 60%-luminance sky the plate composites to roughly
18% luminance, giving about 5.8:1 for `INK` and about 3.4:1 for `DIM`. `DIM` is therefore for
non-critical text only, and should be at least 14u.

### P0: legibility and must-fix

**P0-1. Add a backing plate behind all compass text and the strip.**
- One `Image` (no brush, tint only, as `addBox` already does) of `PLATE`, size 460 x 84u, anchored
  top center, top edge at y=36u. It must back the three rows, not only the strip.
- Solid fill, not translucent-to-the-point-of-grey: alpha 0.78 for the base; the bar color should be
  near-black blue, not the current `(0.02, 0.02, 0.05, 0.45)`.
- Drop the old bar `BG` (`BAR_W` 560); the strip becomes a darker inset (below).
- Why not 0.9+: the game's HUD is panel-less; 0.78 keeps the scene visible through it while holding
  more than 5:1 over bright sky.

**P0-2. Make text legible on its own, in case the plate is ever hidden or partly transparent.**
- Main text: `INK`, size 20u (was 18u), `Font.OutlineSettings.OutlineSize = 1` (scaled by `K` by Slate;
  if it looks too heavy at 1080p use 0 and rely on the shadow), `OutlineColor = OUTLINE`.
  Verify in game that 4.26's `FFontOutlineSettings` property names are exposed (`OutlineSize`,
  `OutlineColor`); if not, skip the outline.
- Shadow: offset (0, 2) in u (vertical-only reads like the game's own text shadow; the current
  (1.5, 1.5) diagonal looks like a cheap double), color `SHADOW` (alpha 0.9). Keep the `K` scaling.
- Secondary text (summary): `DIM`, minimum 14u (was 13u), same shadow.

**P0-3. Split the label into three fixed zones so nothing re-centers.**
- Name left-aligned, distance right-aligned, both inside the plate (see mockup). Use slot alignment
  (alignX 0 and alignX 1) with fixed anchor offsets, so the text widths never have to be measured and
  nothing moves when a string changes.
- Remove the `<` / `>` from the label string. Direction is shown by chevron widgets (P1-3).
- Truncate long names in Lua before `SetText`: if the string is longer than 30 characters, cut to 29
  and append "…" (U+2026 exists in Roboto). Names can be long ("Pen drive: <título>").

**P0-4. Fix the number format for pt-BR.** `fmtDist` should output a comma decimal: "1,2 km". Meters
stay integer ("75 m"). Use a no-break space (U+00A0) before the unit.

**P0-5. Make the pin icons survive 1080p.** Nearest pin 30u, others 24u -> 22u with alpha 0.85 (see
P1-4 for the halo that is needed to make them stand out). Do not go below 22u (about 15 px of visible
drawing at 1080p).

### P1: coherence with the game's look

**P1-1. Use the game's font, not Roboto.** (Needs verification in game.)
- Do not look for a font by name. Instead, read the `Font` struct of an existing game `TextBlock`
  that renders the squared sans (for example the tab labels of `WB_GameMenu_Master_C` such as the
  "Mapa" tab, or the item counts in the HUD widget `WB_MainHUD_Master_C`) and copy its `FontObject`
  and `TypefaceFontName` into the mod's text blocks:
  `tb.Font.FontObject = src.Font.FontObject` (do it once, cache, only inside a Tick).
- Where the asset would live (pattern only, unverified): a `Font` or `CompositeFont` asset under
  `/Game/Art/UI/Font/` or `/Game/Art/UI/Fonts/`, possibly named `Font_*` or `F_*`. Do not
  `StaticFindObject` by guessed path (cost: about 0.4 s per miss); take it from the widget.
- Risk: if the font has no glyphs for a pt-BR accent the game would already show tofu, so the pt-BR
  support is expected; still check "ç ã õ é í ú â ê ô" and "…" in game. If a glyph is missing, fall
  back to Roboto.
- If reading the font fails, fallback is to keep Roboto but use `TypefaceFontName = "Regular"` for
  secondary text and "Bold" for the main text (UE default Roboto typefaces), which is lighter than
  today's all-bold look.

**P1-2. Panel chrome in the game's vocabulary (all static widgets, built once).**
- Top hairline: `Image` 96 x 2u, `CYAN`, centered at the plate's top edge. Echoes the white
  underline under the selected menu tab, but in the accent color so it does not compete with the
  game's own "selected" state.
- Four corner brackets: 8 `Image`s (2 x 10u and 10 x 2u at each corner of the plate), `CYAN_LINE`.
  The game uses the same "corner mark" motif on the map frame. Keep them 1-2 px, never glowing.
- Optional (P2 if cost matters): feathered scrim instead of a flat plate. Stack four `Image`s of
  alpha 0.26 each (combined core opacity about 0.70), each 6u wider and taller than the previous on
  every side. This approximates a soft edge without any texture. It can band; if it looks stepped at
  4K, return to the flat plate.

**P1-3. Direction as chevrons, not characters.**
- Two small widgets at the left and right ends of the compass strip. Option A: `TextBlock` "‹" and "›"
  (U+2039 / U+203A) in `CYAN`, 20u, visible only when the nearest item is outside +/-90 degrees on
  that side. Option B (needs verification): an `Image` using one of the game's small blue
  triangle textures seen in the menu (the "▷" and "▽" marks on the left and top of the menu), tinted
  `CYAN`; look for a `/Game/Art/UI/Texture/` entry under a `Menu`/`Common` folder. Do not rely on it.
- When the nearest item is off the bearing range, its pin clamps to the strip edge as today, with the
  chevron beside it.

**P1-4. Pin halos for icon readability.**
- Behind each pin, a second `Image` with the same texture tinted black `(0, 0, 0, 0.7)` and 1.25x
  the size gives a dark rim (a cheap outline). Created at build time, updated only when the category
  changes, like the pin itself. 8 widgets total, no per-frame cost beyond what exists.
- Alternatively add a 6u-radius dark disc behind the nearest pin only.

**P1-5. Color meaning (category palette).** Use hue families and let the icon shape separate members:
- Reserve red-orange for alerts. Change `can` from `(0.95, 0.25, 0.25)` to a warmer coral
  `#FF7A5C` -> `(1.0, 0.195, 0.107)`. Do not use `ALERT` itself for any category.
- Keep `outfit` pink (user chose it).
- `weaponcore` `(1.00, 0.70, 0.80)` and `tumblercore` `(1.00, 0.60, 0.55)` should not be near `outfit`:
  weaponcore -> pale lilac `#D6B8FF` `(0.672, 0.480, 1.0)`; tumblercore -> a lighter coral than `can`
  `#FFA38A` `(1.0, 0.366, 0.254)`. Verify they stay distinguishable from `exospine` (purple) in game.
- `memory` collides with the native-blue box/chest pins. Change to ice cyan-white `#BFEFFF`
  `(0.521, 0.863, 1.0)`, which also reads "data" next to the cyan accent. Verify against `betacore`
  teal `(0.20, 0.75, 0.80)`: if too close, move `betacore` to green-teal `#3CD6A0`
  `(0.045, 0.672, 0.352)`.
- Because five categories share one texture, show the category word in the label for core types
  (already in the name via `labels.name`) and in the map legend; do not rely on color alone.

**P1-6. Make the summary line consistent.** Rename the compass summary to the map legend wording:
"Faltam aqui: 127" and show "(+5 indisponíveis)" only when `blocked > 0` as a second, dimmer span on
the same line (separate `TextBlock` so the number can be `INK` and the rest `DIM`). Move it to the
right side of the strip row (P0-3 layout) to remove one line of height.

**P1-7. Map legend: align it with the area title block.**
- Set the legend column to the title block's span: left edge x=313, right edge x=752 (4K design
  units; re-measure in the 3840 original). Header and rows then read as part of the area title.
- Header: "FALTAM AQUI" (caps, `CYAN`, 22u, letter spacing via `Font.LetterSpacing = 80`), total "127"
  right-aligned at x=752 in `INK` 30u, "(+5 indisponíveis)" on its own line in `DIM` 18u (only if
  blocked > 0). Under the header a 1u `Image` hairline across 440u in `CYAN_LINE` (the game's tooltip
  also separates title from content with a thin dashed line).
- Rows: icon 30u at x=313+16, name `INK` 22u at x=313+44, count right-aligned at x=752, `INK` 22u
  (semibold if the font offers it). Row pitch 36u (was 40u). Counts must be separate right-aligned
  `TextBlock`s; do not format with spaces.
- Skip the backing panel here: the left menu area is already dark, and the game puts titles on the
  bare background.

**P1-8. Hover label that looks like the game's tooltip.**
- Put the label in a `/Script/UMG.Border` (verify it can be constructed and given a child with
  `StaticConstructObject`, as `Overlay` already is) with `BrushColor = (0.01, 0.015, 0.03, 0.85)`
  (the game's tooltip looks like about 82% black-blue), padding 14u horizontal, 10u vertical.
- Inside: name in `INK` 26u (first line, per item), and below it the category word (`labels.word`) in
  `DIM` 20u, the same "Xion / Caminho" structure. Stack up to four items, divided by a 1u
  `CYAN_LINE` hairline. If `Border` is not usable, fall back to an `Image` of the same tint sized by
  a rough text-length estimate (not recommended).
- Keep `HOVER_MAX_NAMES = 4`, add "(+N)" in `DIM`.

### P2: polish

**P2-1. Graduated compass strip.** Seven static ticks at 0, +/-30, +/-60, +/-90 degrees: 1 x 6u,
`CYAN_LINE`; the center tick 2 x 12u `INK`. No cardinal letters (this is a relative bearing, not a
heading). All static.

**P2-2. Proximity cue.** When the nearest item is under 25 m, color the distance `AMBER`; under 8 m
also drop the plate's top hairline to `AMBER`. Both are one-shot color changes on threshold crossings
(cache the bucket; no per-frame work).

**P2-3. Quiet mode.** If the nearest item is over 400 m, set the root opacity to 0.6 (`SetRenderOpacity`
on the root only when the bucket changes) so a far-away compass does not compete with combat. Verify
that `SetRenderOpacity` on the root `CanvasPanel` is respected by children as expected.

**P2-4. Four-pointed star separator.** The game's HUD uses a grey four-pointed star between item
slots. If a matching texture is already loaded (look in `/Game/Art/UI/Texture/HUD/` or similar; unverified),
use it as the separator between the name and the distance in grey `#5A5A5A`. If not found, use a
2 x 2u square rotated 45 degrees, `DIM`.

**P2-5. Entrance.** Do not animate with per-frame tweens. If the game's HUD already fades, the mod's
root inherits it as a child of the HUD. Otherwise accept the pop-in.

**P2-6. Map pins.** Keep icon sizes, but add a very slight dark halo (same trick as P1-4) so the pink
and green pins read over the light-blue explored-area fill. Do not add glow.

---

## 4. Do not do

- Do not make the compass wider than needed. 460u at most; 560u is already too wide for what it says.
- Do not add a pulsing glow, gradient fill, or animated sweep. The game's HUD is flat and static, and
  continuous animation costs per-frame work in a hooked Tick.
- Do not use pure `#FFFFFF` for the main text or pure `#000000` as the plate. Use the off-white and
  blue-black above; pure values look foreign next to the game's tinted greys.
- Do not use red, orange or `ALERT` for the whole compass or for several categories; that is the
  game's "attention" color.
- Do not add a second accent color. The game's accent is cyan; amber only for the proximity cue.
- Do not use more than two text sizes in the compass (20u main, 14u secondary) plus the 20u chevrons.
- Do not rely on color alone to separate the five core types.
- Do not put important text under the plate's 0.78 alpha scrim without contrast tuning (`DIM` below
  14u is for secondary text only).
- Do not add emoji, Unicode symbols outside Latin-1 / General Punctuation (arrows, stars, check
  marks): fonts without the glyph show tofu. "‹ › …" are safe in Roboto; verify in the game font.
- Do not `StaticFindObject` guessed asset paths in a loop; each miss freezes the game about 0.4 s.
  Every asset lookup must be cached (success and failure), as `icons.lua` already does.
- Do not shrink icons below 22u on the compass or 28u in the legend.
- Do not place anything over the game's own HUD zones: bottom left (items), and verify the top-center
  region in a boss fight (the game may show a boss health bar there; if it does, shift the compass or
  hide it while the HUD's boss widget is visible).
- Do not show the summary line when there is nothing useful to say (e.g. "Faltam aqui: 0").
- Do not copy any game image into the repository; the mockups are tint-and-box only.

---

## 5. Mockups

Geometry is in 1080p pixels (= code units). Origin: top center of the screen, y downward.

### 1080p (plate 460 x 84, top edge at y=36; screen width 1920)

```
                         x = -230                          x = +230
y=36   ┌ ──────────── ───[━━━━━━]─── ─────────────┐   <- top hairline 96x2 cyan, corner brackets
       │                                           │
y=58   │ [box] Caixa de suprimentos        75 m    │   name: white 20u, left; distance: cyan 20u, right
       │                                           │   (amber when < 25 m)
y=84   │ ‹  ┃··|····|····|····║····|····|····|··┃ ›│   strip 16u tall, inset (0,0,0,0.40)
       │       [can]  [box]                        │   pins: nearest 30u, others 22u, halo behind
y=106  │ Faltam aqui: 127        (+5 indisponíveis)│   14u, DIM; right span dimmer; only if blocked > 0
y=120  └ ─────────────────────────────────────────┘
```

Notes:
- Plate `PLATE` (0.002, 0.004, 0.009, 0.78); strip inset `STRIP`; ticks `CYAN_LINE`; center tick `INK`.
- Chevrons `‹`/`›` appear only when the nearest item is off the +/-90 degree range on that side.
- Left margin 16u, name starts at x = -230 + 44 (after the 26u category icon).
- Plate is 460 px / 1920 = 24% of the screen width.

### 4K (3840 x 2160)

Same layout, every number doubled by `K = 2` (code already multiplies by `K`): plate 920 x 168 px,
top edge at y=72 px, text 40 px (main) and 28 px (secondary), strip 32 px tall, nearest pin 60 px,
outline 2 px, shadow offset (0, 4) px. The plate is again 24% of the screen width, so the proportion
is identical on both resolutions. At 4K the text is no larger in relation to the screen than at
1080p, which is what the game's own HUD does.

### Map legend (4K design units, left column, x from 313 to 752)

```
 [title block: Wasteland / Terras Áridas / barcode, x 313..752]
 
 FALTAM AQUI                                     127       cyan 22u (spaced), white 30u
 (+5 indisponíveis)                                         DIM 18u, only if blocked > 0
 ───────────────────────────────────────────────────────   1u hairline CYAN_LINE
 [icon] Roupa                                      8        INK 22u, count right-aligned
 [icon] Exospine                                   2
 [icon] Núcleo corporal                            3
 ...                                                        row pitch 36u
```

### Hover tooltip on the map

```
 ┌────────────────────────────────┐   Border, (0.01, 0.015, 0.03, 0.85)
 │ Caixa de suprimentos           │   INK 26u
 │ Caixa de suprimentos (categoria)│  DIM 20u  <- category word
 │ ────────────────────────────── │   CYAN_LINE hairline between items
 │ Lata: Lata NieR                │
 │ Lata                           │
 └────────────────────────────────┘
```

---

## 6. Implementation notes for the engineer

- Everything above is static geometry built once in `build()`; per-frame work stays as today:
  `setText` and `setPos` change a widget only when the value changed. New dynamic pieces (chevrons,
  amber bucket, quiet bucket) must cache their state the same way.
- The plate and chrome can be built in the existing `build(p)` (they are `Image`s created with
  `new("/Script/UMG.Image", ...)`). Use the root's `CanvasPanel` and anchors (0.5, 0) with
  `SetAlignment` for left/center/right placement; never measure text.
- Verify in game, in order: plate contrast on the bright-sky scene (screenshot 01); the game-font
  copy (P1-1) including pt-BR accents; `OutlineSettings` property names; `Border` construction for the
  hover tooltip; boss-fight top-center overlap; HUD size setting (does the game scale the HUD with its
  "HUD size" option, and does the compass scale with it?).
- Re-take the same 4K capture set after the change and compare 01/02 against the old ones.

---

## Sources

1. Game Informer, Stellar Blade interview with the director (minimal UI, no minimap, map as a menu):
   https://gameinformer.com/interview/2024/04/24/stellar-blade-is-based-on-the-bible-but-dont-take-it-too-seriously
2. Gamer Matters review (menu and HUD "clean and clear", minimalist): https://gamermatters.com/stellar-blade-review/
   and Stellar Blade review summaries on Gaming Trend: https://gamingtrend.com/stellar-blade-review-a-beautiful-masterpiece/
3. Stellar Blade settings guide (HUD display modes, HUD size, drop-shadow option, chromatic aberration on
   the HUD): https://malaysia.news.yahoo.com/best-settings-tweak-stellar-blade-204828601.html
4. PlayStation Blog interview (parry/dodge timing indicator, stylish sci-fi direction):
   https://blog.playstation.com/2024/04/08/stellar-blade-interview-creating-stylish-sci-fi-action-in-a-post-apocalyptic-world/
5. ROG article mentioning the game's stylish typography without naming the font:
   https://rog.asus.com/articles/gaming/stellar-blade-is-the-stylish-stimulating-action-romp-pc-gaming-needed-in-2025

The palette, line weights and tooltip structure in section 1 are observations from the 4K captures
supplied with this review, not from published material. No public source found names the UI font.
