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
