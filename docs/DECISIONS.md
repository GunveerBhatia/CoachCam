# Decisions made alone (overnight, v4)

The owner is asleep and asked not to be asked. Each entry: what, why, simplest option.

## Setup
- **SPEC.md v4** = the overnight brief, placed at the top of SPEC.md; v3 stays below it for
  anything v4 doesn't cover. CLAUDE.md now points to it and drops the "stop and wait" rule.
- **Playbook** saved as `docs/photo-playbook.md` (the owner's own rules, no photos in it).
- **Screenshots of the other app** are not committed (owner's photos; and its look must not be
  copied). Used only for flow and speed: the box from the wide view is exactly a lens view.
- **Prototype** (Klarity sweep prototype) used for the dock layout and the aim marks (centre
  ring, dotted line, goal dot, corner marks). Its vibe names are the owner's own prototype names.

## Step 1: Find the shot
- **A target is a place plus a lens.** It is stored as a rectangle in the current view
  (0–1, upright) whose size is exactly what a real lens (1×, 2×, 4×, 8×) would see from the
  current zoom (size = current zoom ÷ lens zoom). No object tracker at all: build 40's
  `VNTrackObjectRequest` (recreated on every zoom change, never `isLastFrame`) is deleted.
- **Holding the place:** the gyro moves the rectangle every frame (existing `GyroShift`
  geometry, self-calibrating), and image matching corrects it: a small brightness template of
  the place (16 × 12 cells, normalised) is searched around the gyro's guess in a 96 × 128
  brightness image with normalised cross-correlation. A match is trusted above 0.6; the gyro
  carries it through blur and blocking. Zoom changes are exact (we know the zoom), so the
  template is always compared at the right size.
- **Start wide.** The camera opens at the widest lens (0.5× where there is one) so the boxes
  for 1×/2×/4× fit on screen, as in the reference flow. After the shot, it zooms back out.
- **Zoom once.** When the target's centre is within 9% of the view centre and all of it is on
  screen, one smooth ramp to the target lens. No zooming out during the aim unless you cancel.
- **Ready** when the target is centred within 4% (after the zoom); leaves Ready at 8%
  (hysteresis). Corner marks, one click, one haptic, "Ready". Manual never shoots by itself.
- **Hold still and it looks:** options are recomputed only while the phone is steady
  (≥ 0.4 s below 0.25 rad/s). While you move, the options shown stay pinned to their places.
  Once you pick (or tap), the frame never changes again until you cancel or shoot.
- **Labels and tips:** iOS 27's image input for the on-device model can't be compiled against
  on this CI's SDK and can't be checked from here. Simplest option that fits: the iOS 26
  on-device model (when available) gets a short text description of the numbered frames (what
  Vision found, where, the scene type) and answers `number | label | tip`. It never sets
  coordinates. If it's unavailable or slow (> 2.5 s) nothing waits for it; without it there is
  no label, and the tip comes from fixed rules.
- **Swappable picker:** `ShotPicker` protocol; `RuleShotPicker` (always), `OnDeviceShotPicker`
  (labels/tips). An online model could be added later behind the same protocol.
- **What fills the screen is the photo:** the shutter saves the full photo at the current
  zoom. No crop, no framed copy.
- **Image matching tested on real video:** two CC0 clips from archive.org (a handheld daylight
  pan; a handheld night street scene with a statue), 31 frames each at 96 × 128, plus one
  288 × 384 still of each for a simulated pan + zoom. Sources and licenses in
  `CoachCamTests/Fixtures/README.md`. The night clip starts 5 frames in (the first frames are
  a cross-fade between shots). Python prototype before the Swift tests: round trip (forward
  then backward through 2 s) came back within 10% of the target size in 8 of 9 places on both
  clips; the pan + zoom simulation stayed within 2% of the target size.

## Step 2: Auto

- **One press, one set.** In Auto, if the camera has found shots, the shutter starts a set:
  the best wide, subject, detail and light shot (in that order), or fewer when there are fewer
  kinds; with fewer than 3 it adds a second subject. Press again to stop. If nothing has been
  found yet, the shutter just takes a photo (it always works).
- **It shoots by itself only in Auto, only when Ready and steady** (below 0.15 rad/s for
  0.3 s). A shot it can't line up in 8 s is skipped. Between shots it zooms back out, waits
  0.9 s, then points to the next.
- **Save only the best** (off by default): the set's photos are kept in the app until the set
  ends, then only the highest-scored one goes to Photos; the others are deleted from the app.
  If a capture fails, the set still finishes; if only one photo arrived, it's kept. Held-back
  photos are not remembered across a restart, so after a crash every kept photo goes to Photos
  (never lose a photo).
- **Auto is the default** (as in the prototype). Manual is one tap away under the tip line.

## Step 3: Looks and Darkroom

- **Eight looks** (the owner's prototype names): Clean, Ember, Velvet, Dusk, Linen, Noir,
  Tide, Bloom. Each starts from the same fix (exposure toward a natural middle, at most
  ±0.5 stops; calm clipped highlights; open crushed shadows), then adds its character.
- **Natural by construction:** contrast is a tone curve with fixed ends (never crushes black
  or clips white); warmth is a small red/blue balance; with skin in the photo the colour moves
  are capped (warmth ≤ 0.03, vibrance ≤ 0.15, no saturation boost). Tests render every look on
  five skin tones and check the skin hue moves less than 9° and blacks aren't crushed.
- **Best fit first** from simple photo stats (dark → Dusk early, colourless → Noir first).
  Strength starts at 80%. Swipe the photo or tap a look; hold the photo for the original.
- **Saving an edit adds a copy** (JPEG, full size) through PhotoStore. The original was
  already saved untouched. The copy has no location or camera metadata (simplest; noted).
- **Darkroom:** finds the light (centroid of the brightest 4%), a bright spot near clipping,
  the subject (Vision attention saliency, else faces), a darker foreground band. Plans 3–5
  soft elliptical edits, each under 0.65 stops. Four styles (natural, glowing, moody, airy)
  so Refresh is clearly different; earlier plans stay in the dots. A check simulates the plan
  on a small copy and pulls back anything that crushes blacks, blows highlights or moves skin
  hue more than 2°.
- **Scribbles** are zig-zag hatching over the core of each edit's real mask (where it's at
  full strength), drawn one by one with the photo changing as each lands (~5 s; tap to skip).
  "Show the edit" off, or Reduce Motion on, skips the show. Tap an area to turn its edit off.

## Reviews (Steps 1–3)

- All four roles first rejected; every blocking item was fixed (see docs/team/discussion.md,
  "Overnight review" and "re-review"). Kept on purpose against review notes: the Darkroom
  labels use the owner's prototype format ("− Highlights", "+ Glow", "+ Light", "− Shadows",
  "+ Clarity", "− Exposure"; body lift "+ Exposure"), and "Share log" stays in the drawer,
  because the owner's brief asks for both.
- **Step 4 (Pass the phone) not built.** The brief says only if Steps 1–3 are solid; they are
  untested on a phone, so the time went into reviews, tests and screenshots instead.
- **CI runner:** on 29 Dec, macos-latest (macos-26) runs were cancelled with no runner five
  times in a row. Per the owner's rule, the build moved to the macos-15 runner (Xcode 26,
  newest stable), with no app code change. Move it back once macos-26 is reliable again.
- **Holding a place (build 49 test failures):** replayed the failing tests here with a Linux
  Swift toolchain. (1) A place is now matched against its *first* look before the refreshed
  one, so small errors stop adding up. (2) When many spots match equally well (a soft or flat
  picture), the matcher takes the middle of them, nearest the prediction. Before, it took
  whichever tie came last. (3) The pan-and-zoom test now uses a spot with detail in both
  directions. The old spot sat on a horizon, which no picture can place left to right; on the
  phone the gyro covers that.
- **Looks too alike (ΔE < 3 on a portrait):** Clean/Tide/Ember/Dusk differed mostly in warmth,
  and warmth is capped on skin. They now also differ in brightness: Ember +0.25 stops (warm
  glow), Tide −0.25 (deep, cool), Dusk −0.45 (evening), Bloom +0.4 (airy). Brightness doesn't
  move skin hue.
- **Photographer re-review 2:** Dusk −0.45 and Bloom +0.4 were too strong on a face. With skin,
  Dusk is now −0.35 and Bloom +0.35. The total exposure change (fix + look) is capped at ±0.5
  stop. Tide stays −0.25 rather than the suggested −0.10: at −0.10, Clean and Tide fall under the
  ΔE 3 test on a portrait (they measured 1.74 apart with no brightness gap). The test now logs
  every pair's ΔE (LOOK-DELTA-E) for later tuning.
- **iOS 27 SDK (29 Dec):** a CI probe found Xcode 27.0, 27.1, 27.2 and a 27.3 release candidate
  on the `xcode-27` runner (macOS 27), each with its iOS SDK. Xcode 26.x is on macos-26/macos-15.
  The build now runs on `xcode-27` with Xcode 27.2 (stable, not a beta), so no separate branch.
  The iOS 27 FoundationModels interface has `Attachment(CGImage)` as part of a prompt, so the
  on-device model now gets the real camera view with the candidate frames drawn and numbered.
  On iOS 26, or if the model refuses the image, it falls back to the words-only prompt.
- **Model pick vs rules:** the rules' best frame shows at once. The model can only move another
  frame to first place within the same still moment it was asked in (never after you move),
  within 6 s, and only before you pick. Each answer logs a PICK line: the rules' pick, the
  model's pick, label, tip, model time, whether it saw the image, and which pick was used.

## Build A (owner's build-53 test)
- Auto's 4 shots are scene, whole subject, detail, new angle (owner's list); the earlier "light"
  shot is dropped from the set (photographer agrees: build 53's light frames were blank walls).
- "Look again" sits right of the shutter; Options moved to a round button top-right of the camera
  view (both thumb-reachable; the X is gone in both modes).
- First pick is never a close-up, even where the everyday user preferred one (breakfast, food):
  the owner's brief says close-ups are options, not the default. Everyday user otherwise wins.
- Library: Klarity keeps its own list (file name → Photos item, Auto set) in
  Documents/Klarity Library.json; it needs read access to Photos to show saved photos (asked the
  first time the library opens). A photo already in Photos is deleted with iOS's own prompt only.
- A press before anything is found waits up to 3 s, then starts the set with the whole view.
- The set runs on its own 0.25 s clock so it never hangs when camera frames slow (heat).
- Owner's sheet notes (Build A): the whole view needs a 0.1 margin over the best framed shot;
  a 0.7× lens (a crop of the ultra-wide) gives framed options for things too big for 1×;
  close-ups may come first only when clearly better (0.12) and the best one is always offered;
  never a cut face; subjects cut by the view's own edge count as cut in that photo. Tested on
  100 hurried views (whole view first 5 of 100) as well as the 25 framed photos.
- After the Everyday user and Photographer rejected the second sheets (wide picks pulling in
  clutter, faces losing to things): portraits are judged by face size, no whole-body reward for
  someone near the camera, someone facing the camera is the view's main subject, close faces
  restrict the first pick to frames of them (two stay together; the wide lens is allowed only
  when they can't fit at 1×), food close-ups need a smaller margin (0.05) than dog/bed ones
  (0.12), a frame about a lesser thing needs +0.08. Added 9 real unposed photos (COCO, CC BY)
  to the fixtures; hurried views now let a person cut by the photo's edge continue into the
  mirror. A cut passer-by is a cost, not a bar to the first pick.

## 2026-12-30 — v5 "understand the scene"
- Owner approved an opt-in network call to Google Gemini with their own Keychain-stored key
  (one ~768 px still, metadata stripped, consent notice first). All else stays on-device.
- Model IDs checked on Google's docs 2026-12-30: gemini-3.5-flash-lite, gemini-3.8-flash
  (minimum thinking LOW), gemini-helium. Kept in one list (SceneModel).
- Default model Gemini 3.5 Flash-Lite (owner) over Apple (everyday user).
- Plan in SPEC.md (v5). Presets/Darkroom paused, code kept.
