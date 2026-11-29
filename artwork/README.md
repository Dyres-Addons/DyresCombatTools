# Dyre's Threat and Combat Tools logo

Original vector artwork: two crossed steel swords with gold hilts over a
gold-edged crimson heater shield, on a rich dark-brown background. It shares
its frame and colors with the other Dyre's logos. The design has no font or
external-image dependencies.

- `dyres-combat-tools-logo.svg`: editable, resolution-independent source.
- `dyres-combat-tools-logo.png`: 1024 x 1024 PNG master.
- `dyres-combat-tools-logo-512.png`: 512 x 512 PNG for square project images.

The PNGs are rendered from the SVG with headless Chrome, for example:

```sh
chrome --headless=new --hide-scrollbars --window-size=1024,1024 --force-device-scale-factor=0.5 --screenshot=dyres-combat-tools-logo-512.png dyres-combat-tools-logo.svg
```

Use these files for project pages and distribution branding. Keep this
directory out of the runtime release ZIP.

## Screenshots

In-game captures by the author on WoW: Forever, in `screenshots/` (listing
titles and captions are in docs/CURSEFORGE_LISTING.md).

- `screenshots/tank-threat.png` (2026-11-27; the main gallery image): a
  Paladin tanking four Riverpaw mobs in a party, a green shield at 100% on
  every nameplate, the swing timer box ("MELEE", main hand) under the
  character. Cropped from the nameplates down; the purple XP text between
  the mobs is another AddOn's and could not be cropped out.
- `screenshots/tank-bar.png` (2026-11-29, DCT-2): the tank bar as a row (Skull,
  Next marker, Skull and ping, ATK, WARN, HELP, OMW, PULL) with the Skull
  tooltip, over a Night Elf in a forest. A Snipping Tool capture, kept as is.
  No marked mobs: retake with marks on mobs if wanted.
- `screenshots/pull-countdown.jpg` (2026-11-29, DCT-3): Dyre's pull
  countdown at 9 (gold), the bar draining, "Pull in 9 - Ayre" under it. A
  JPEG (quality 92), since the PNG was 2.7 MB.
- `screenshots/hunter-swing-timer.jpg` (2026-11-29, DCT-4): a level 24 Hunter
  on a Moonstalker Sire, the pet tanking. The swing box says HOLD STILL, the
  ranged bar in its red hold-still zone, and the DPS-view threat label (green
  swords, 45%) by the target frame and its nameplate. A JPEG (quality 92),
  since the PNG was 3.4 MB.
- `screenshots/tank-bar-column.png` (2026-11-29, DCT-5): the tank bar as a
  column in unlock mode: the grid, the red center line, the "DCT: Tank
  buttons" label, and the Toolkit's flip button (the turn arrow) at the top
  right with its tooltip, "Switch between a row and a column." A Snipping
  Tool capture, kept as is.
- `screenshots/pet-taunt-warning.jpg` (2026-11-29): a Hunter in a group,
  "Pet taunt on / Growl is on autocast in a group. Turn it off." A JPEG
  (quality 92), since the PNG was over CurseForge's 2 MB limit.
- The Righteous Fury warning shot (2026-11-27) is Dyre's Buff Reminders'
  message, not this AddOn's (this AddOn warns about pet taunts only), so it
  lives in DyresBuffReminders/artwork/screenshots.

Retake a screenshot when the feature it shows changes visibly.
