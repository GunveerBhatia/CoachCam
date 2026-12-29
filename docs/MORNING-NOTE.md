# Morning note (overnight build)

## 1. Install this build

**Build 53**: https://github.com/GunveerBhatia/CoachCam/releases/download/build-53/CoachCam.ipa
(iloader → Import IPA. Settings → Build shows the number.)

## 2. What's in it

**Works in the build (CI green: 168 of 169 tests pass, 1 skipped as "needs a real iPhone" — the Photos framed-save test, unverified, not passed; nothing tried on a phone yet). All four reviewers (Everyday user, Photographer, Designer, Tester) approved.**
- **Find the shot, rebuilt.** A target is now a place in the scene plus a lens (1×/2×/4×/8×),
  not a tracked object. It's held by the gyro plus image matching on a small brightness
  picture. There's no Vision object tracker any more (the build 40 slowdown came from it).
  Hold still and it shows the best frame (exactly a real lens view) plus dots for up to 3
  others. Tap a dot or anything to aim; a centre ring and a dotted line lead you there; it
  zooms once, smoothly, when you're close; then corner marks, a click, a haptic and "Ready".
  Manual never shoots by itself. Every step is timed in the log (Options → Share log).
- **Auto.** One press takes a set of up to 4 different shots: the whole place, the subject, a
  detail and the best light. You only move the phone; it guides, zooms, waits for steady (and
  open eyes), shoots, zooms out, and points to the next. Press again to stop. "Save only the
  best" (Options) keeps just the sharpest, best-framed one.
- **New camera screen.** Near-black and warm white, full-width 3:4 camera, one tip line,
  Auto/Manual, last photo, shutter, options drawer.
- **8 looks** (Clean, Ember, Velvet, Dusk, Linen, Noir, Tide, Bloom). Tap the last photo,
  swipe the photo or tap a look; a strength slider; hold for the original. Best fit first.
  A test checks every two looks differ visibly (ΔE ≥ 3) while skin keeps its hue.
- **Darkroom.** It finds the light, the subject, bright spots and the foreground, then makes
  3–5 soft local edits, each drawn as a scribble over the real area with a label. Tap to skip,
  tap an area to turn its edit off, Refresh for a different edit (earlier ones in the dots).
  Save adds an edited copy; the original stays.
- **Labels and tips** come from Apple's on-device model when your iPhone has Apple
  Intelligence on, and only then; without it, everything else still works.

**Rough:**
- The tip and label model gets a text description of the frames, not the image. iOS 27's
  image input couldn't be built or checked here (logged in docs/DECISIONS.md).
- An edited copy loses the photo's location and camera details.
- The Darkroom's subject finding uses Vision's "attention" map; on busy scenes it may pick
  the wrong thing.

- CI had no free Mac for hours tonight; the build now runs on the macos-15 runner (Xcode 26).
  Nothing in the app changed for that.

**Not done:** Step 4 (Pass the phone): Steps 1–3 need your phone test first.

## 3. Unproven until you try it on the phone

- Frame within 1 s and Ready within 3 s on 8 of 10 tries. The tests only simulate it with
  real handheld video clips and a simulated hand.
- Whether holding still at 4×/8× drifts; heat and dropped frames with matching at 30 fps.
- That the zoom happens once and smoothly; that click and haptic land together; silent switch.
- Auto: that it shoots at the right moment and the set lands in Photos (and, with Save only
  the best, only one).
- How the looks and Darkroom edits look on real skin (light, medium, deep) and HDR skies.
- Memory and speed when saving a full-size edited copy.

## 4. Five-step test

1. Install, open, hold the phone still on a scene with a person or object for 2 s. A frame
   and dots should appear within about 1 s.
2. Switch to **Manual**, tap a dot, follow the line until "Ready", press the shutter.
   Options → Share log: send me the PICK / READY / TRY lines.
3. Switch to **Auto**, press once, follow the words ("First, the whole place"…). It should take
   3–4 different photos and stop by itself. Check Photos.
4. Tap the last photo: swipe through the looks, move the strength, hold to compare, Save.
5. Tap **Darkroom**: watch the scribbles, tap one area to turn it off, Refresh, Done, Save.
   Check that skin looks natural.

## 5. If this build is bad

Last stable build: **build 40** (pick › guide › lock):
https://github.com/GunveerBhatia/CoachCam/releases/download/build-40/CoachCam.ipa
