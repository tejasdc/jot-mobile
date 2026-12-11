# Gari production artwork

The source is the selected curled-sheet study. The colour versions retain the brown and cream feather, pale paper and tiny fading manuscript marks. The keyboard uses the same artwork with tighter framing so the curls and feather bars stay visible at 40 points.

| Files | App placement |
|---|---|
| `app-icon/light.png`, `dark.png`, `tinted.png` | Assign to Any, Dark and Tinted in the main app’s existing AppIcon asset set. All three are opaque 1024 px squares. Only Tinted is grayscale. |
| `composer/01-background-light.png`, `01-background-dark.png`, `02-scroll.png`, `03-ink.png`, `04-feather.png` | For an Icon Composer build, use the matching background and place the scroll, ink and feather above it in that order. The layers share a 1024 px canvas. Preserve their positions and preview the original colours and system tint. |
| `keyboard/gari-key@2x.png`, `gari-key@3x.png` | Put both in one keyboard-target image set and render it as original colour at 40 points. The art has transparent padding and works over either system key colour. |
| `motion/app-listening.png`, `app-processing.png`, `app-loading.png` | Bundle with the main app. Listening lifts the quill, processing moves a soft change in ink density across the page, and loading brings the nib back to the sheet. |
| `motion/key-idle.png`, `key-listening.png`, `key-writing.png`, `key-done.png` | Bundle with the keyboard extension. Idle holds; listening lifts; writing moves the nib along a line; done settles and holds. |
| `motion/frames.json` | The crop and playback information for each sheet. Include it with the sheets or carry those values into the native player. |
| `board.png` | Review image with both 40-point keys at 1× and app-icon samples. |

The sheets are transparent PNGs laid out left to right, then top to bottom. In Core Graphics, crop frame `n` at column `n % columns` and row `n / columns` using the square pixel size in the manifest. Use an original-colour image view and keep its layout fixed. App frames are 256 px and key frames are 120 px. Loop from the current product state, stop when the state changes, and hold the final frame on Done. With Reduce Motion on, show a representative still for the current state. The branded loading loop belongs in the app’s first rendered view after the static system launch screen.

The appearance variants follow [Apple’s app icon asset catalog guidance](https://developer.apple.com/documentation/xcode/configuring-your-app-icon). The transparent PNGs are individual [Icon Composer import layers](https://developer.apple.com/documentation/Xcode/creating-your-app-icon-using-icon-composer).
