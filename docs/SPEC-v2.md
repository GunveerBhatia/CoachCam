> **Superseded by [/SPEC.md](../SPEC.md) (v3, Klarity, 2026-12-28).** Kept for reference; v3 wins wherever they conflict.

# Coach Cam — Spec (v2, 2026-12-25)

> Source of truth for what the app does. Supersedes `docs/SPEC-old.md` wherever they conflict.
> Saved verbatim from the product owner's brief.

You are the lead iOS engineer and product designer on this app. Save this whole message as SPEC.md. Create or update CLAUDE.md with the key rules and build steps. Where the old spec conflicts, this one wins.

FIRST, before changing any app code:
1. Read the repo, old spec, recent commits and build workflow.
2. Tell me what works, what's broken, and what you'll keep, rewrite or delete.
3. Give me a milestone plan, then wait for my OK.

## PRODUCT
A native iPhone camera app for personal use. One moment in, a finished post out: catch the shot, get great crops, match the colors, build an Instagram carousel. Speed and simplicity beat feature count.

## SETUP
- iPhone 18 Pro Max, iOS 27. I have a Windows PC and no Mac.
- Swift, SwiftUI, AVFoundation, Vision, Core Image, Metal if needed.
- Everything on-device. No accounts, ads, tracking or paid APIs.
- GitHub Actions on a macOS runner must produce an IPA I can install with SideStore or iloader using a free Apple ID. Avoid entitlements that need a paid account.
- Keep the bundle ID the same so updates install over the old version.
- If you can't compile iOS code in this environment, use GitHub Actions. Read failed logs and fix them until the build is green. Never say something works on my phone unless I tested it.

## KNOWN PROBLEMS
- Detection ran constantly, spammed labels, and flipped whenever I moved.
- Scenes and objects were often misidentified.
- Photos failed to save because Photos permission was missing. Verify the fix.
- deliversPreviewSizedOutputBuffers caused a launch crash. Check that every camera feature is supported before enabling it.
- Too many settings and buttons.

## NAVIGATION
Three areas: Shoot, Color, Layout. Always open to Shoot. After a photo, a thumbnail leads to Crops > Color > Add to Layout. Every step is optional.

## 1. SHOOT
Main screen has only: viewfinder, Auto/Guide switch, shutter, Detect (Guide only), Looks, last-photo thumbnail, camera flip, lens buttons, More.

The manual shutter works instantly in both modes. Analysis must never block it.

AUTO (default; remember my last choice)
- Analyze quietly. Show no labels.
- If one subject clearly dominates, show one subtle frame. Capture when it's steady, sharp and well composed. For people, prefer open eyes.
- A landscape counts as a subject. A mountain should just work.
- If it's unclear, show up to 3 choices and don't auto-capture.
- Wait between captures and skip near-duplicates. Show a clear "Auto on" indicator with one-tap pause.

GUIDE
- Tap Detect. Combine about 1 second of frames, then freeze the results.
- Show 1-4 choices, such as Person, Stop sign, Both, Whole scene. Drop weak, tiny and duplicate results. Rank people above background objects.
- I can tap anything on screen to select it if it was missed.
- If you aren't sure of an object's name, say "Object." Don't guess.
- Once selected, track only that subject. Never switch on its own. If lost, offer Rescan.
- Offer 3 clearly different shots, with more on swipe. Vary distance, height, placement and background, not just zoom.
- Show a target frame and ONE short cue at a time: "Step left," "Go lower." Turn green with a light haptic when aligned.

SPEED
- Use zero shutter lag and responsive capture where supported.
- Keep about 1 second of recent frames in memory only. After a late tap, offer an earlier frame if it's sharper, and tell me if it's lower resolution.
- Favor faster shutter speeds when there's motion.
- Slow down analysis if the phone gets hot.

CROPS
- Capture a little wider than the preview when possible.
- Offer 3 different crops after the shot. Always keep the original.

## 2. COLOR
- Pull a palette from any reference photo, or choose a preset.
- Start with 24 original presets in 6 groups: Warm, Cool, Film, Night, Soft, Bold. Include a warm, faded dusk look.
- Change color only. Never alter faces, objects or details. Protect skin tones across all skin colors.
- Live preview, one strength slider, hold to compare, save my own palettes, apply one look to many photos.
- Edits are non-destructive. Export at full resolution. Photos only, no video yet.

## 3. LAYOUT
- One wide canvas divided into 4:5 slides, 1080x1350 each. Add, remove and reorder slides.
- Photos can cross slide edges for a seamless swipe.
- Drag, pinch, rotate, layer, snap to guides, undo and redo.
- Text, backgrounds, borders, and 12 original templates.
- Autosave after every change and restore after a crash.
- Preview as a swipeable post. Export selected slides or all, in order, to Photos.

## DESIGN
- Full-screen viewfinder. Black and white plus one accent color. Generous space, native iOS feel.
- Main controls within thumb reach. Plain words, no jargon, no tutorial.
- Switch for modes, chips for choices, slider for amounts, toggles only for on/off settings, checkmarks only for multi-select.
- Settings fits on one screen. Every default should already be good.
- Support VoiceOver, large text and reduced motion.
- Original names, icons, presets and templates. Don't copy other apps' branding or assets.

## QUALITY
- Keep camera, detection, shot ranking, color and layout in separate modules.
- Unit test result stability, ranking, duplicate removal, subject lock, crops and autosave.
- Show clear errors. Never fail silently. Never lose a photo.
- Include a hidden debug screen with launch time, shutter delay, dropped frames and a shareable log.

## MILESTONES
M1: cleanup, new main screen, reliable saving, speed
M2: Auto
M3: Guide and shot suggestions
M4: crops
M5: Color
M6: Layout
M7: polish and bug fixes

After each milestone: get the build green, tell me exactly where to download the IPA, give me a phone test of 5-8 steps, list anything unfinished, then STOP and wait for my results.
