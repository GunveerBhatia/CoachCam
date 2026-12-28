# watchOS craft

Sources (paraphrased): HIG `designing-for-watchos.md`, `workouts.md`, `digital-crown.md`, `always-on.md`, `layout.md`, `toolbars.md`, `feedback.md`, `charts.md`, `materials.md`, `color.md`, `app-icons.md`, `playing-haptics.md`; WWDC25 "What's new in watchOS 26" (334). Complications, widgets and Live Activities: `system-surfaces.md`.

## How the watch is used

- The display is small and about a foot away; the other hand does the interacting. The Always On display stays visible when the wrist drops.
- Interactions are short (often under a minute), and people use complications, notifications and Siri more than the app.
- Inputs: Digital Crown, tap/swipe/drag, Action button (Ultra), double tap, shortcuts.

## Principles

- **Glanceable, single-screen interactions**: critical info first, one or two gestures to act.
- **Shallow navigation**; vertical, anchored to the Digital Crown.
- **Anticipate**: use on-device data to show what's relevant now (today's workout preselected).
- **Work independently** of the iPhone.
- Complications and notifications are first-class, not extras.
- Use background colour and materials only to communicate hierarchy or meaning.

## Digital Crown

- Since watchOS 10 it's the **primary navigation input**: vertical tab pages, lists, scroll views. Always back it up with touch.
- Where it isn't navigating, use it to **inspect or adjust data** (World Clock scrubs time).
- **Always give visual feedback** when it turns; otherwise people assume it does nothing.
- Match update speed to rotation speed; don't change values so fast they can't be selected.
- Use the default haptic detents unless they clash with your animation; for lists with very different row heights, linear detents feel more consistent.
- Apps can't respond to Crown *presses* (reserved by the system).

## Layout

- At most **three glyph buttons or two text buttons in a row**; full-width text buttons are usually best.
- Toolbar buttons go in the top corners or along the bottom (they stay visible over scrolling content); a scroll-revealed `primaryAction` suits important but secondary actions.
- Keep the system material backgrounds on full-screen modals.
- No full-screen background colour on long-lived views (workouts, playback).
- Support autorotation for content people show to others (a QR code).
- Icon: circular mask; avoid a black background (it merges with the face); centre the content.

## Workout UI (HIG workouts page)

- During an active session show only what matters (elapsed time, heart rate, current set, relevant controls) — no browsing the rest of the app.
- Make the **active state recognisable at a glance**: a distinct layout plus live-updating values.
- Pause, resume and end easy to find and tap, with clear feedback when a session starts and stops.
- **Summary at the end** (Activity rings are a nice touch if used for their real meaning).
- Discard very short sessions automatically, or ask.
- Legible in motion: large type, high contrast, the most important value most prominent.
- A common, proven layout is a horizontal page set: **controls ← metrics → media**, metrics by default.
- watchOS 26: workout apps using HealthKit can be **suggested in the Smart Stack** based on routine — set the right `HKWorkoutActivityType` and accurate start/end times (and route data where relevant).

## Always On

Read `@Environment(\.isLuminanceReduced)`. Then: hide sensitive data; keep useful personal glanceables (pace, heart rate, rest time); dim non-essential content; keep the layout identical (show controls as unavailable, don't remove them); update rarely; let motion settle gracefully.

## Feedback

- No indeterminate spinners — they make people stare at the wrist. Tell them they'll be notified instead.
- Haptics for every logged action with the right meaning (`.success`, `.start`/`.stop`, `.directionUp` for a PR, `.click` only at meaningful Crown steps).
- Charts: glanceable, no complex interactions; deeper exploration on iPhone.

## Logging patterns (craft)

- **One primary action per screen**, full width.
- **Suggestion chips**: 2–3 large options (last weight, ±increment) with the suggestion emphasised and a one-line reason. Faster than any picker.
- **Crown for fine values**: `.digitalCrownRotation(...)` with detents equal to the increment; visual change on every detent.
- **Confirm with haptics and undo, not dialogs.**
- **Double tap** (`.handGestureShortcut(.primaryAction)`) on the primary action for hands-busy logging.
- **Rest timer**: big monospaced digits, `.contentTransition(.numericText())`, a ring that fills (or SF Symbols Variable Draw), and a haptic at the end.
- Offer a **Smart Stack widget/Live Activity** for the active session and a **control** to start today's workout.

## Review checklist

- [ ] Main task in ≤ 3 taps with the phone out of range
- [ ] Readable in a 2-second glance, at arm's length, while moving
- [ ] Crown navigates or adjusts, with visual feedback on every turn
- [ ] No more than 3 glyph / 2 text buttons in a row
- [ ] Haptics confirm actions with the correct meaning
- [ ] Always On state designed (layout stable, sensitive data hidden)
- [ ] No indeterminate spinners
- [ ] Nothing lost on reconnect; sessions under a few seconds handled
- [ ] Complications, Smart Stack widget and control planned
