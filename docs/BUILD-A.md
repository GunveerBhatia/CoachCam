# Build A (build 63)

Download: https://github.com/GunveerBhatia/CoachCam/releases/download/build-63/CoachCam.ipa
(install with iloader → Import IPA, as before).

## What changed
- Picks better shots: the whole shape or a clear close-up; people facing the camera first; never
  a cut face; never cuts a plate or a thing that would fit; the whole view only when it's
  clearly the best photo; a strong close-up always offered as another option; 0.7× added.
- Finds once and freezes: options stay put while your hand shakes; Look again (beside the
  shutter) or pointing somewhere else for over a second finds new ones.
- Auto: tap what it's about, press once, it takes up to 4 (whole scene, the subject, a detail,
  a new angle); slots above the shutter fill as it goes; the shutter becomes Stop.
- Library: tap the last photo to swipe every Klarity photo full screen, pinch to zoom, grid with
  Auto sets grouped, edit / share / delete.

## Before and after
`docs/buildA-picks/`: messy-1/2 (real unposed photos), before-after-1…5 (framed photos),
hurried-1…9 (stress test). Red = build 53, yellow = Build A.

## Not proven (only your iPhone can)
Real Vision boxes (tests use hand-drawn boxes), the camera, haptics and sounds, speed and heat,
the on-device model's timing, 0.7× sharpness, whether 8 s / 4 s feels right in Auto, the Photos
read prompt and library speed, and the Photos framed-save test (UNVERIFIED, skipped on CI).

## Known weak picks
Hurried cat views (cat smaller than build 53), one hurried dog view (bad in both), hurried
breakfast and man views (photographer prefers tighter), cake only just fixed.
