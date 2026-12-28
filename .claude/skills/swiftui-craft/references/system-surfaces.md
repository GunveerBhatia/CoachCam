# System surfaces: widgets, Live Activities, controls, complications

Sources (paraphrased): HIG `widgets.md`, `live-activities.md`, `complications.md`, `always-on.md`; WWDC25 "What's new in watchOS 26" (334). People often meet your app here more than in the app itself — and Apple's award winners use these surfaces deeply.

## Which surface?

| Surface | Purpose |
|---|---|
| **Control** (Control Center, Lock Screen, Action button, watch Smart Stack) | Perform an action: toggle, start something |
| **Widget** | Glanceable information that changes during the day |
| **Live Activity** | A task or event with a clear start and end, up to ~8 hours, with frequent updates |
| **Complication** (watch face) | Always-visible, timely data on every wrist raise |

## Widgets

- One simple idea tied to the app's main purpose; dynamic content that changes during the day (static widgets get removed). Don't just replicate the app icon.
- Offer multiple sizes only when each adds value — don't stretch the small one. Balance density: glanceable first, details on a longer look.
- Brand through colour, type and stylised glyphs; you rarely need the logo.
- Deep-link each tap target to the exact relevant screen. Simple interactions only; no app-like layouts.
- Standard margins (16 pt for most), concentric content corners (`ContainerRelativeShape`), system font, text ≥ 11 pt, never rasterised text.
- **Rendering modes**: full colour (support light and dark); accented (split content into accent and primary groups; the system tints them); vibrant (Lock Screen and StandBy — use full-opacity content, white or light grey for prominent items, darker greys for secondary). Clear and tinted Home Screen appearances desaturate full-colour images, so don't depend on colour.
- Use system date/time refresh to save update budget; animate data changes (≤ 2 s).
- Realistic gallery preview, recognisable placeholder (static shapes for dynamic content), a description starting with a verb; group sizes under one description.
- watchOS Smart Stack: a background colour that **means** something (e.g. green or red by state); use **relevance** (RelevanceKit: time, location, fitness, sleep…) so the system surfaces it at the right moment; watchOS 26 widgets can be user-configurable and receive push updates.

## Live Activities

Presentations to design: **compact** (leading + trailing around the camera, read as one unit), **minimal** (recognisable, ideally live data rather than a logo), **expanded** (an enlarged compact, wrapped tightly around the camera), **Lock Screen** (unique layout, not a notification copy; 14 pt standard margin), plus StandBy (2× scale) and watch Smart Stack/CarPlay (compact leading and trailing combined — consider a custom watch layout).

Rules:

- Essential info only; no ads; redact sensitive data.
- Match the app's personality in light and dark. Bold colours on the Dynamic Island's black background make it recognisable; tint the key line to match.
- Logo mark without a container, never the whole app icon.
- Heavier, larger text (medium weight or more).
- Limited width (e.g. landscape Dynamic Island): fit compact and minimal views in a 28 pt circle.
- Concentric margins and `ContainerRelativeShape`; separate blocks with an inset shape or a thick line, never content touching the island edge.
- Grow and shrink height with available information; animate layout changes by moving existing elements (≤ 2 s; none on reduced-luminance Always-On).
- At most one simple control (pause/resume a workout); none that matter in CarPlay.
- Start when people expect it; let them turn it off from the related screen; offer an App Shortcut to start it.
- Update only when content changes; alert only for essential updates; end immediately when done, with a short custom dismissal (15–30 min typical).
- Tap opens the exact related screen.

## Controls

Built with WidgetKit; appear in Control Center, the Smart Stack and the Action button (Ultra). iPhone controls appear on the watch too (actions run on the phone). Can be configurable.

## Complications (watchOS)

- Essential, dynamic data that always feels current; support every family you can, and several complications per family (e.g. one per workout type), each **deep-linking to a different place**.
- Privacy on Always On; plan timeline updates carefully (limited budget).
- Pick the gauge style by meaning: closed (percentage of a whole), open (arbitrary range), segmented (fast-changing values).
- Look good in **tinted mode** (no colour-only meaning; provide tinted image variants), lines ≥ 2 pt, static placeholders for every family.
- Rectangular complications can appear in the Smart Stack — optimise with meaningful background colour and relevance.
- Use WidgetKit (ClockKit is legacy).

## Always On (iPhone Lock Screen, Apple Watch)

Hide sensitive data; keep glanceable personal info (pace, heart rate) where useful; dim non-essential content and remove rich images and backgrounds; keep the layout stable (show interactive elements as unavailable rather than removing them); update rarely and subtly; settle motion gracefully on entry.
