# v5 picks with real detection (CI build 71)

The 34 free test photos (sources: CoachCamTests/Fixtures/photos/SOURCES.md) run through the
app's own Vision code on the Mac runner (the iOS Simulator's Vision returns nothing), then
ShotFinder. `detect-build71.txt` has every detection and the top picks for build 63's picker
(B63) and this build's (NEW).

- First picks changed vs build 63: **0 of 34** (same detections, same first pick).
- Sheets real-1..6: the photo with the top 3 frames (yellow #1, blue #2, pink #3) and each crop.
- Crops are drawn on the photo as if it were the camera view; the phone's view is 3:4 portrait,
  so shapes differ from the phone. No Gemini or Apple reading here (no key on CI, no Apple model).
