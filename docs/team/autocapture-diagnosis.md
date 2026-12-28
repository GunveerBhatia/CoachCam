# Why auto-capture outlines subjects but doesn't shoot (build 25)

Method: read `Shots/AutoCaptureDecider.swift`, `Detection/Composition.swift`,
`Detection/SubjectStabilizer.swift`, `Detection/SubjectPicker.swift`, `Shots/AutoController.swift`,
and replayed the same arithmetic in `docs/team/sim/autocap.py` (Python mirror of the Swift logic).
No phone logs exist yet (build 25 was never installed). Unit tests that reproduce each cause are
the first step of the Release 1 plan; they must fail on the old logic and pass on the new.

| # | Cause | Status | Evidence |
|---|---|---|---|
| 1 | Composition scores 0.3 when a box touches an edge (needs 0.6) | **Confirmed** | Waist-up portrait (box to bottom edge) = 0.30; building touching top = 0.30. Full body inside the frame = 1.0. |
| 2 | Duplicate check never expires | **Confirmed** | `lastFingerprint` is only replaced by the next capture, so after one photo the same scene is blocked forever. |
| 3 | One failed frame resets the hold | **Confirmed** | Any non-passing frame sets `readySince = nil`. |
| 4 | Sharpness compared across different areas | **Confirmed** | History holds values from whatever box was chosen each frame (moves, resizes, switches to whole-frame for scenes), and the cut is 75% of the max. A bigger or different box can set a max the subject never reaches. |
| 5 | Every check must pass at once | **Confirmed** | `check()` is a chain of hard stops; no combined score. |
| 6 | "Subject moving" fires on a still person | **Likely (new)** | Speed uses the *raw* detector box centre at 8 frames/s. Box jitter of ±1% of the frame (normal for Vision) reads as "moving" on ~68% of frames; ±2% on ~99%. Needs phone logs to confirm the real jitter. |
| 7 | Slow even when everything passes | **Confirmed** | 5 stabilizer frames (~0.6 s) + 0.5 s subject-switch delay + 0.35 s hold ≈ 1.5 s minimum, more when the phone is warm (5 frames/s). Target is ~1 s. |
| 8 | Silent waiting | Confirmed (UX) | The reason is logged but nothing on screen shows progress or why it waits. |
