# Gari identity kit (Fable build): each choice and its reason

Checked against `SPEC.md` (the icon rules of 10–11 December) at real sizes. Board: `board/board.png` (page: `board/board.html`).

## How it is built
- **Four pieces of image-model art, nothing drawn by hand.** A blank scroll, the barred feather, a sheet of handwriting, and flat glyph shapes, each generated alone by the image model. Code only cuts them out, places them, masks and moves them. *Why:* one set of art means the icon, the layers, and every animation are the same object; the alternative (a separate render per deliverable) drifts, and the image model cannot hold a feather identical across frames.
- **The icon is frame one of the animations.** The same drawing code produces the icon, its Icon Composer layers and every clip. *Why:* launch can end exactly on the icon you tapped, and a change to the art changes everything at once.

## App icon
- **Composition:** nib at (466, 614) of 1024, scroll and feather centred as one object, everything inside 13–87% of the square. *Why:* his rule 7; the nib sits a little below centre because the feather's long plume has to stay inside the corner mask.
- **Scale:** scroll height is 0.79 of the feather's length (his range 0.5–0.8); the tallest pen stroke, loops included, is 1/50 of the feather; letter bodies are about 1/160.
- **Handwriting cannot be read.** It is asemic writing with Kannada's rhythm (loops, hooks), not letters. *Why:* the first sheet the model made was real Kannada type and looked typeset and readable at 1024; his rule 3 says texture only. Beat: keeping real letters and relying on smallness.
- **Fading:** older lines thin and vanish from their left end first, top lines nearly gone; the newest marks under the nib are faint gold. *Why:* rule 2, and "in the order written" gives the fade a meaning (what you said earlier lets go first) and not only a look.
- **Dark and tinted:** dark keeps the lit paper on a warm near-black; tinted is the grey version iOS asks for, with the scroll dimmed so the feather leads once tinted.
- **Sizes:** scroll and feather both read at 180, 120, 87 and 60; at 40 it is a tan sheet with a feather and the writing is gone, which is the right thing to lose.

## 3D icon
- The still is the image model's own low-camera render (feather standing on its nib). The tilt clip uses the model's dimensional scroll and feather on two planes. *Why not a true turntable:* the image model cannot keep one object identical through a rotation, and a real 3D model would be hand-built geometry. Two planes with shadows is honest about what it is and shows the one thing that matters: the feather stands off the page.

## Keyboard key
- **Feather with a wavy bar over a small scroll with two written dashes**, one colour, traced with Potrace from image-model shapes, with a clear gap where the feather crosses the scroll. *Why:* the wavy bars are what makes it this feather and not any quill; the gap keeps both shapes at 30 points. Beat: a feather-only mark (loses "it writes"), and the fuller scroll with spiral ends (fills in at key size).
- Under 20 points the feather stands alone (`gari-key-glyph-feather-only.svg`).

## Animations (what each means)
| Clip | What moves | Why |
|---|---|---|
| Dictating | Nib runs through a word, rests at gaps, one longer breath mid-line; lines travel up and leave | Speech comes in bursts; steady typewriter motion would say "machine". 12 s loop that joins. |
| Transcribing | Feather lifts and reads back across; fresh gold writing turns to ink where it passes | A wait state with a reason: the palm-leaf idea (faint incisions become letters when lamp-black is rubbed in). No spinner. |
| Launch | Scroll opens, feather arrives plume-last, first marks | 1.5 s of movement, ends on the icon's pose. |
| Done | Every faded line returns in full ink; feather lifts off | The only time nothing fades says "it is all here". No tick or flash. |
| Nothing heard | Feather waits, then moves aside | Silence is not a failure (his rule), so nothing shakes or goes red. |
| Key states | Idle still; listening breathes with an amber point; writing lays amber dashes that cool; done settles once | A key is pressed all day, so idle never moves; amber appears only while something is live. |
| 3D tilt | Table tilts one slow circle | Shows depth; could follow the phone's tilt. |

Easing: arrivals ease out, moves on the page ease in-out, nothing bounces. Every page stills itself for reduced motion.

## Not done / limits
- Not in the app: no asset catalog, Swift or Icon Composer file was changed (as asked). Icon Composer itself is a Mac app; the layers are ready for it but the `.icon` file is not made.
- The clips are rendered from web previews; the app would need them rebuilt natively or exported (the motion values are in `animations/*.html`).
- Jot's shipped look (`docs/design/brand-assets.md`) is untouched; this kit lives only under `docs/design/gari/fable/`.
