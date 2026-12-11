# Gari identity kit: report (Fable build, 11 December 2026)

**TL;DR:** The whole kit is built and committed on the branch `worktree-gari-buildout-fable`: the app icon (light, dark, tinted, with Icon Composer layers), a 3D render with a tilt clip, a one-colour keyboard key mark, and seven animations as live previews plus MP4 and GIF. All of it is assembled from four pieces of image-model art, so the icon is literally the first frame of the animations. Nothing was merged or shipped to the app.

## What was made and where (all under `docs/design/gari/fable/`)
- **Board:** `board/board.png`, page `board/board.html`.
- **App icon:** `icon/icon-1024.png`, `icon/icon-dark-1024.png`, `icon/icon-tinted-1024.png`; sizes 180/120/87/60/40 in `icon/sizes/`; Icon Composer layers `icon/layers/1-background.png`, `2-scroll.png`, `3-writing.png`, `4-feather.png` (+ `1-background-dark.png`).
- **3D icon:** `3d/icon-3d-1024.png`; tilt clip `clips/tilt-3d.mp4` / `.gif`.
- **Keyboard key:** `glyph/gari-key-glyph.svg`, `glyph/gari-key-glyph-feather-only.svg`; states clip `clips/key-states.mp4` / `.gif`.
- **Animations:** live pages in `animations/` (dictating, transcribing, launch, settle, nothing-heard, key-states, tilt-3d); rendered clips in `clips/`.
- **Art and build:** `layers/` (cut-out image-model art and its measurements), `tools/` (cut-out, layer build, glyph trace, clip capture).
- **Reasons:** `NOTES.md`.

## Checked against SPEC.md
| Rule | Result |
|---|---|
| Small scroll, both ends curled | Yes (top-down scroll, both rolls) |
| Characters tiny, not legible | Asemic handwriting; tallest stroke 12 px against a 610 px feather (50:1), letter bodies about 160:1 |
| Lines fading, newest fading in at the nib | Top lines nearly gone, left ends dissolving, last marks in faint gold |
| Barred feather, nib touching the writing | Yes |
| Off-white ground, centred, outer 10% clear | Ground #F4EEE3; content spans 13–87% |
| No hand, sparkle, large lettering | None |
| Image model only, no hand-coded art | Scroll, feather, handwriting, 3D renders and glyph shapes are all image-model output; the glyph is a Potrace trace of it |

Looked at: the icon at 1024, 180, 120, 87, 60, 40 in light, dark and tinted; the key mark at 42-point key size on light and dark; frames from every clip.

## What I would still improve
1. **40 px icon:** tan on off-white is low contrast; it reads as scroll-and-feather but softly. A slightly deeper ground or a firmer contact shadow for the small sizes would help.
2. **Tinted icon:** the scroll is a large pale block once tinted; a line-weight version of the scroll for tinted mode would be cleaner.
3. **Nib is about 100 px below true centre** so the plume stays inside the corner mask; a shorter or more upright feather would let it sit dead centre.
4. **3D tilt is two flat planes**, not a real turntable; the scroll skews a little at the extremes. A true 3D model would fix that.
5. **Key mark at 24 points and below** gets busy; the feather-only mark covers it, but the two-dash scroll could be simplified to one dash.
6. **Dictating loop** repeats five lines of handwriting; visible only if you look for it.
7. **Not yet native:** the clips come from web previews; the app needs them rebuilt in SwiftUI or exported, and the Icon Composer file still has to be assembled on the Mac.

## How the images were made
Codex's image tool (GPT-6.2 Sol driving OpenAI's image model), run from this worktree. Its normal save folder is not writable on the server and it fell back to retyping each image, which took minutes per picture; `tools/pull_images.py` copies the pictures out of the Codex session record instead.
