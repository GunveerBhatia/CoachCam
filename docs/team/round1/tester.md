# Tester — round 1

**Top 3 concerns**
1. Runaway shooting. A 4 s duplicate expiry means a phone on a table shoots forever. Change: re-arm on a pose or framing change; on time alone use growing delays (4 s, 15 s, then stop). Never fire in background, Settings, under a permission alert or with storage full.
2. Tests can pass without proving anything. Vision may fail on CI simulators, and CI saves no screenshots. Change: a Vision failure fails the test, never skips; add a screenshot step.
3. Selection and gestures. Change: define what happens when a selected subject leaves, returns or crosses another person; swipe or tap must never delay or trigger the shutter.

**Break list:** dark, backlight, no/many subjects, fast motion, permissions off, full storage, heat, rapid taps, backgrounding mid-shot, lens/flip mid-fill, VoiceOver, largest text, Reduce Motion, silent switch, music playing.

**Required before I approve**
- One failing-then-passing test per diagnosed cause (jitter too).
- SPEC §6 replays, licences recorded: steady clips shoot in about 1 s; moving person, blur, cropped head, empty wall don't; same scene twice obeys the re-arm rule.
- Screenshots: camera (no subject, locked, filling, hint, 2 dots, selected), hands-free on/off, saved, save failed, permissions denied, Settings, Debug, Feel Lab; main ones also at largest text and Reduce Motion.

**Only a real iPhone proves:** camera feed, box jitter, 1 s timing, shutter delay, Vision speed, haptics, sound/silent switch, heat, battery, Photos permission, VoiceOver use, install over the old app.

**Challenges**
- iOS developer: one combined score can average away closed eyes or a half-gone face. Test those as negatives.
- Designer: A's "Auto" pill reads like the removed mode switch, and its thin white frame and fill bar may vanish on bright sky. Use an icon, add a dark edge, show fill around the outline.

**Pick:** A, fewest things to misread, with those fixes.

**Open questions:** hands-free off for new users. Drop the "sharper moment" chip for Release 1.
