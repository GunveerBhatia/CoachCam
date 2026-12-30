# Team discussion — Release 1 planning

Round 1 (2026-12-28): each role read docs/team/brief.md and replied. Subagents, no live messaging.

---

## Everyday user — round 1

**Top 3 concerns**
1. **Words and icons I can't read.** "Auto" (auto what? editing? shooting?) and B's bare square icon. I'd not know it means "takes the photo for me". Change: a hand or timer-style icon, and say "Hands-free on" briefly when tapped.
2. **The frame and bar puzzle me.** Do I fit things inside it? Is only that part saved? The line at the bottom looks like a loading error. Change: fill the whole outline, only when hands-free is on, then flash and fly the photo to the thumbnail so I see "it took it".
3. **Three tiny dots.** I wouldn't know they're other shots. Swiping may feel like changing camera modes. Change: on swipe the frame visibly glides to the new thing; give the first time one small nudge. Also no lens chips unless needed, no "sharper moment" chip (I'd stop to wonder what it wants).

**Challenge**
- **iOS developer:** hands-free must be **off** for a new user. A camera shooting by itself feels broken or spying.
- **iOS developer:** "tap to keep selected" has no way out shown. Tapping empty space must release it, and the frame must change when held.
- **Designer:** C's slide switch is a big permanent setting on my camera. A looks calm, but its "Auto" pill is the loudest thing up top.

**Pick: A** — looks like a normal camera, so I'd just press the big button; vibes are pictures with names.

**Open questions**
- Hands-free: off; remember my choice.
- Vibe screen: "70%" and "Strength" are fine; "hold to see original" needs a hint.
- Keep flip. Hide lens chips and the sharper-moment chip.

---

## Photographer, round 1

## Top 3 concerns
1. **The mockup frames a poor picture.** It cuts the person at the ankles and jams the sign into a corner. Change: if the frame is the saved crop, require headroom, lead room and no cuts at neck, knees or ankles. If it only marks the subject, don't draw it like a crop.
2. **A leaky meter can fire through a blink or mid-step.** Change: closed eyes (when clearly seen) and motion blur veto the firing frame. Fire on the sharpest open-eyed frame of the last 0.5 s. Mountains and buildings must not need a subject.
3. **A 4 s expiry fills the roll with copies** from a propped phone. Change: re-arm on a real pose or framing change; time alone allows one retry after 15 s.

## Challenges
- **iOS developer:** penalizing only cropped heads drops real faults. Keep a soft penalty for joint cuts and tilted horizons or buildings. Never a block.
- **Designer:** a fixed "Golden" on a grey day looks like a filter. Release 2 vibes must follow the actual light and protect skin.

## Direction
**A**, with B's thicker corners: quietest around the photo, but A's thin box vanishes against bright sky.

## Open questions
- Hands-free: off for a new user; a surprise shot confuses.
- Interesting thing: saliency plus text detection; offer "both" only when the two compose well.
- Cut the "sharper moment" chip and pick the sharpest frame automatically in hands-free. Keep lens chips and flip.

---

## Designer, round 1

## Top 3 concerns
1. **Hands-free looks like a mode, or a second shutter.** A's "Auto" pill brings back Auto/Guide; B's coral button fights the shutter. Change: a small hand icon top-left, no word. Off: outlined. On: filled, with a small ring on the shutter. VoiceOver: "Hands-free".
2. **Progress and lock are weak.** The mocks' bottom bar reads as a slider. Change: the outline itself fills clockwise (SPEC §4), draining gently on a miss. On lock it settles once. Give the white line a soft dark edge so it survives bright sky.
3. **Feedback will get noisy.** A flickering subject could buzz repeatedly. Change: success haptic only for a newly locked subject, never the same one again. Tick on shot swipe. Sounds for lock and shutter only.

## Challenge
**iOS developer:** cut the "sharper moment earlier" chip. It is a second decision right after the shutter and interrupts the photo flying into the thumbnail. Also hide lens chips behind one "1×" chip that expands on tap.

## Pick
**A, Clear Glass:** the photo stays the loudest thing, and vibe thumbnails show the result without reading. B looks like a story app; C's serif and props feel like a filter app.

## Changes to A
- Replace the "Auto" pill as above.
- Quicker motion than "soft, slow": frame glide about 0.35 s, bounce 0.15, retargets mid-flight; other controls bounce 0. Reduce Motion: fade.
- Glass only on floating buttons.
- Dots: 44 pt touch area; hidden when there is one shot.
- Vibes (Release 2): larger thumbnails cropped to the subject, so three looks are tellable apart.

## Open questions
- Hands-free: **off** for a new user. A camera that fires by itself is a surprise. Remember the choice.
- Flip stays. Hint: one line, "Hold still", just under the frame.

---

## iOS developer, round 1

## Top 3 concerns
1. **CI may not be able to test detection.** Vision's models can fail on the simulator, and I haven't tried ours there. Change: try that first. If it fails, run Vision on the runner's macOS, save the results as fixtures and replay them through the decision code. CI then still proves nothing about iPhone detection or speed.
2. **Swipe, pinch and tap share the viewfinder.** Lifting one finger after a pinch can read as a swipe, and shots can reorder mid-swipe. Change: horizontal drag of 40 pt or more, ignored during and just after a pinch; shot order frozen while touching; dots tappable.
3. **Too much for one release.** "Off = build 25" means keeping two screens. Change: the off switch gives the plain camera (all analysis off, already built). Drop the "sharper earlier" chip and its frame memory. Feel Lab adjusts only haptics, sounds and springs.

## Challenges
- **Draft plan (my own):** a flat 4 s duplicate expiry lets hands-free, propped on a table, fill Photos. Change: an unchanged scene repeats after 4 s, then 30 s, then stops until the framing or pose changes.
- **Designer:** iOS already plays a shutter sound, so a custom "tk" doubles it. Suppressing Apple's isn't available everywhere. Change: no custom shutter sound. A's thin white frame may also vanish against bright sky; add a dark shadow.

## Pick
**A**: system font and materials, so the least custom code. B and C mean bundling fonts.

## Open questions
- Hands-free: off for a new user.
- "Interesting" object: saliency plus Vision rectangle/text detection for signs. No third-party model in Release 1.
- Keep flip and lens chips; hide chips while hands-free is counting down.
- Sounds: short tones generated in code, preloaded in AVAudioPlayer, `.ambient`.
- iOS: raise the minimum from 18 to 26 (your phone runs 27), so glass needs no fallback.
- Free Apple ID: nothing planned needs a paid entitlement; the 7-day re-sign stays.

---

## Image engineer — round 1

Numbers below are starting points, untested. Log every term per frame and tune by replay.

## Top 3 concerns
**1. Auto-capture score.** `R = (0.40 phone + 0.35 sharp + 0.25 still) × framing × eyes`, each 0–1.
- phone: 1 at ≤0.05 rad/s, 0 at ≥0.25.
- sharp: this track's value ÷ its own 2 s best (box area within ±25%); 0 at 0.4, 1 at 0.8.
- still: smoothed-box movement over 0.4 s ÷ subject size (min 0.2); 1 at ≤0.15/s, 0 at ≥0.6/s. Use it for shutter speed too.
- framing: 0.5 if a face (or faceless person's top) touches an edge. Other edges and thirds: no penalty.
- eyes: 0.5 if closed.
- Meter: R≥0.7 fills in 0.6 s; 0.5–0.7 drains in 1.2 s; below 0.5 in 0.6 s. Fire when full.
- Hard stops (empty it): >0.5 rad/s, or sharp ratio <0.35 on two frames.
- First lock: 3 frames, no switch delay. About 1 s total.

**2. Duplicates.** A flat 4 s expiry shoots a still scene forever. Block while same track, fingerprint ≤10 bits, centre moved <0.08 and size within ±20%. Expire at 4 s, then 8, 16. Any real change resets.

**3. Eyes and testing.** The fixed 0.2 eye ratio may permanently block some eye shapes. Call closed only if also below 60% of that face's own best; ignore after 2 s waiting. Vision's ML requests may fail in the CI Simulator: probe first. Fallback: record results on the macOS runner and replay them.

## Something interesting
No added model. Vision text detection (signs), `VNGenerateForegroundInstanceMaskRequest`, existing saliency. Accept outside the person box, 1–40% of frame, stable 5 of 8 frames; otherwise no dot. Don't use Ultralytics YOLO (AGPL-3.0).

## Test images (check each file page; record author and licence)
- Verified on Commons: [Adams Tetons](https://commons.wikimedia.org/wiki/File:Adams_The_Tetons_and_the_Snake_River.jpg) (PD), [Me-too sign](https://commons.wikimedia.org/wiki/File:Me-too_sign.jpg) (CC0), [Muybridge walk](https://commons.wikimedia.org/wiki/File:Muybridge_human_male_walking_animated.gif) (PD).
- Still to choose: waist-up (NASA portraits, three skin tones), full body, edge building, low light (CC0/CC BY). Make shake, blur and repeat clips by transforming stills.

## Challenges
- **Photographer:** thirds should rank shots, never block capture.
- **Designer:** fill the outline itself. A bottom bar reads as a scrubber and vanishes on edge-touching frames.

## Pick
**A**: neutral chrome doesn't bias colour judgement; give the white frame a dark edge for bright skies.

## Open questions
Hands-free off for new users. Drop the "sharper moment" chip in Release 1.

---

## Tester — round 1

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

---

## Business — round 1

**Why open Klarity?** In Release 1, only one reason: it frames the shot and can take it for you. "Already looks edited" arrives in Release 2.
**Do this better than anyone:** a good, well-framed shot of a steady subject in about 1 second, without thinking. If it hesitates, the built-in Camera wins.

Web check (listings and press, not tried): [Framed](https://appshunter.io/ios/app/framed-take-aesthetic-photos/id6761207600) (likely the right one) suggests compositions, with 200+ poses and film looks. [SCRL](https://apps.apple.com/us/app/scrl/id1289057196) makes carousels and collages. I found no Huedini photo app, only a [web color tool](https://huedini.app/); please ask the owner which they mean. iOS 27 has [Styles](https://9to5mac.com/2026/09/15/ios-27-gives-camera-app-on-iphone-three-powerful-new-features/) and [Photos AI edits](https://engadget.com/2189828/ios-27-gets-new-ai-photo-editing-tools); I saw no auto-capture.

## Concerns
1. **The frame may not change the photo.** The plan never says what gets saved; the mockups just box the subject. Change: the frame shows a real composition; lead decides whether it also saves that crop (original kept).
2. **"It shoots" is unmeasured.** Change: phone test of 10 tries, at least 8 fire within 2 s of holding steady.
3. **Copy creep.** Cut any poses, composition guides, film looks or preset lists. Keep Release 4 to one line; SCRL already does that job. Drop the "sharper moment" chip.

## Challenges
- **Designer** (if choosing A): frosted glass is generic and close to the stock Camera.
- **iOS developer:** don't let Feel Lab and sounds come before capture working on the phone.

## Direction
**B**: clearest frame and progress, and no "Auto" label; shrink the coral button so it doesn't compete with the shutter.

## Open questions
- Hands-free: off for a new user. A surprise shot confuses.
- "Interesting": signs/text first; if unsure, show no dot.
- Keep flip; lens chips only if tiny.

---

## Product lead — decisions

Full list: [decisions.md](decisions.md) (2026-12-28).
Biggest calls: the frame marks the subject and the full photo is saved; blur blocks a hands-free shot, closed eyes only hold it for 2 s.
Re-arm: any real change, else two repeats and stop. Cut the "sharper moment" chip and custom shutter sound.
Team recommends A with changes; the owner picks. No build is approved.

---

## Early build review — Designer

**APPROVE for the early build**, with one small fix first. Layout matches A plus the owner's changes: black chrome, glass only on the floating buttons, hand icon right of the shutter (outlined off, amber fill on), one accent (`Theme.accent`), 44 pt dots hidden for a single shot, swipe across the whole viewfinder, dimming only outside a cropped frame, hints short ("Hold still", "Step back", "Move closer"). Nothing cluttered or generic.
- **Fix before sending (iOS developer):** a held subject (`isPinned`) changes the white stroke only from 3 to 4 pt (ShotViews.swift:24). You can't see that on a phone, so the tap-to-select test can't be judged. The owner gave the accent to "lock": draw the held frame in `Theme.accent`. One line.
- Dimming 0.28 is not "very light". Use about 0.18.
- Polish pass: frame glide with 0.15 bounce that can change course mid-move; lock settles once with the success haptic (new subjects only); photo flies into the thumbnail instead of the black 0.6 flash; fill drains on a miss instead of cutting out.
- Polish pass: lens chips (black 0.45) and the toast/hint capsules (black 0.6–0.7) should match the glass buttons. Fold the lens chips into one "1×" chip. Don't show a toast and a hint at once.
- Polish pass: haptics are off-spec (soft for an auto shot, selection tick for the hands-free toggle). Map them to the four in SPEC §3 in the Feel Lab. Make the post-capture accent outline a white pulse so amber stays for lock, fill and hands-free only.
- **Tester:** add "subject held" and "hands-free on, filling" to the phone test and screenshots. The accent is the only sign of either state, so check it against bright sky.

---

## Early build review — Tester

**APPROVE for the early build once B1–B2 land** (log-only, about 15 lines, no logic change; I check the diff, no new review). No path found that loses a photo: capture → verified write to Unsaved Photos (frame file first) → Photos → delete only after Photos confirms; write failure holds the data in memory and shows a Retry banner. Manual shutter calls `capturePhoto` before any smart-camera or log work. Planner switch delay, stabilizer hysteresis and the meter keep things from flip-flopping. Steady, moving, shaky and blur cases are covered by tests.
- **B1 (iOS developer):** the shared shot log stops at "HANDS-FREE SHOT". It never says whether a photo arrived. "Camera not ready", "Capture failed" and "kept/saved" only go to the main log. If the owner says "it fired but I got no photo", we can't tell why. Add one shot-log line per tap time: arrived/kept (framed or full), capture failed + reason, camera not ready.
- **B2 (iOS developer):** the header in `ShotLog.text` gives the old formula (0.40/0.35/0.25). The code uses 0.35/0.30/0.35. A wrong formula in the one file we diagnose from is worse than none. Build the header from `CaptureDecider.Config`.
- Note: opening Settings (for example, to share the log) logs "Hands-free OFF". When the phone is hot, the log says "blocked: hands-free off". Log the real cause: Settings/viewer open, or phone hot.
- Note: the repeat rule keys on the shot id (track ids). If a still person is lost for more than 0.8 s, they get a new id, so the scene counts as "new" and it can shoot again every ~1.6 s. Put the shot id and "repeat n / new scene" in each HANDS-FREE SHOT line now. Before full R1, make `isSame` depend on focus and fingerprint only.
- Note: hands-free keeps running in `.inactive` (Control Center, call banner). Pause it there too.
- Note: `headCut` only uses the box edge. If a close waist-up or selfie box touches the top, the score is capped at 0.5 and the shot never fires. The log shows "head cut by the frame", so watch for it in the owner's log.
- Challenge, **Image engineer / Product lead:** ReplayTests are hand-written detections, not licensed photos run through Vision (decision 16). That's fine for this build but not for R1 approval.
- Agree with **Designer**: draw a held frame in the accent colour. A 3→4 pt stroke can't be checked on a phone.
- Only a real iPhone can prove: hands-free actually fires (target: 8 of 10 steady tries within 2 s), real Vision jitter, gyro readings, front camera, heat pause, and whether Photos accepts the framed item with Revert (the fallback is in the log).

---

## Early build review — Everyday user

**APPROVE for the early test build.** Point at someone, a white frame appears, press the big button: a framed photo in under 5 s, no explanation needed. The hand icon plus the "Hands-free on" message is clear enough, and "Share shot log" under "Hands-free test" in Settings is easy to find. Notes (none block this build):
1. **Hands-free goes quiet without saying why**: nothing found (no frame), or the still-scene repeats have stopped. The owner may think it broke and report a false failure. Change: after 2 s with no frame, one hint "Point at a person or thing"; once when repeats stop, "Move to shoot again".
2. **Designer:** you call "Hold still" short and fine, but it doesn't say who: me holding the phone, or the person posing? Change: "Hold the phone still" for shake or blur, "Wait for a still moment" when the subject moves.
3. **iOS developer:** decision 11 says one "1×" chip that expands on tap and hides while filling. This build shows every lens chip all the time, on top of the photo. Switch to the single chip.
4. **"Clear shot log" deletes with one tap, right under Share.** A tester could wipe the results before sending them. Add a confirm, or move it to the debug screen.
5. I back the Designer's held-frame fix: in round 1 I asked that a held frame look different, and 3 pt vs 4 pt doesn't. A raised hand can also read as "stop"; see on the phone whether the owner gets it first try.

---

## Early build review — Photographer

**APPROVE for the early test build** (its job is to prove hands-free fires and log why). Not yet approved for the full Release 1 build. What's right: 4:5 at ~70% height, 12% headroom, 55% floor with "Move closer", and the full photo when the subject is big. A cut head can never fire (its score tops out at 0.5, under the 0.7 needed). Closed eyes only slow the shot. Together/person/object, with the person first and identical frames merged. Repeats at 4 s, then 15 s, then stop, as decided. Fix before the full build:
1. **Sideways photos get the wrong crop.** Detection boxes and the saved photo both follow the phone's tilt (horizon-level angle), but `FrameComposer` always assumes a 3:4 portrait photo. Held sideways, the "4:5" crop comes out about 7:5 and the fill maths is off. Change: when the capture angle is 0 or 180, use a 4:3 photo and a 5:4 frame. Tester: add one sideways shot to the phone test.
2. **The blink timer starts at the wrong moment.** `ignoreEyesAfter` counts from when it started trying, so after 2 s of shake a blink is ignored at once and can become the photo. Change: count the 2 s from when the eyes first closed. If the eyes are closed on the firing frame, wait up to 0.3 s for an open-eyed frame. That's a delay, not a block.
3. **"Move closer" only shows with hands-free on, after 2 s.** Someone shooting by hand never learns the frame is too small. **iOS developer:** show it whenever a too-small frame has held for 1 s, hands-free or not.
4. **Framed photos may look flatter than the originals.** `FrameRenderer` writes a JPEG and likely drops the HDR gain map. Change: write HEIC and carry over the gain map, cropped to the frame. Tester: compare the framed photo with its Revert on an HDR screen.
Notes: I agree with the Tester on `headCut` for close waist-up shots. If the owner's log shows it, judge a cut head from the face box, not the body box. Full-body frames leave 18% below the feet, which is fine. "Both" isn't checked for fitting together well (decision 5), but it falls back to the full photo, which is acceptable for now. A pose change may not re-arm hands-free, because the fingerprint covers the whole frame; watch the log for this.

## Pick › guide › lock build (build 32) — what changed, for review

Owner approved the mockup with six changes (early shot, less on screen, cleaner previews, prove
tracking first, smooth, one lock haptic + sound). Code: `Shots/SmartCamera.swift`,
`Shots/GuidePlanner.swift`, `Detection/TargetLock.swift`, `Detection/SubjectTracker.swift`,
`Detection/GyroShift.swift`, `Shots/ShotPlanner.swift`, `Crops/FrameComposer.swift`,
`UI/ShotViews.swift` (GuideOverlay, DashedGuide, ShotPreviews), `UI/ShootScreen.swift`,
`UI/LockFeedback.swift`, `UI/SettingsView.swift`. Tests: `CoachCamTests/GuideTrackingTests.swift`,
`ShotPlannerTests.swift`.
Honest gaps: no "level" cue yet; leading lines and colour contrast aren't measured (brightness
contrast only); all tracking numbers come from simulation, not a phone.

## Build 32 review — Everyday user

**APPROVE for the owner's test.** Tap a little picture or tap the person, follow the arrow, the frame turns amber with a click, press the button. I'd get that with no explanation. The line stops short of the subject, words sit on the side away from them, and the X sits where flip was. Nothing important is covered.
Nothing blocks. Nice-to-haves:
1. **"Move left" sounds like walking.** You only need to turn the phone. Change it to "Turn left" / "Turn right", and keep "Step closer" / "Step back" for walking. **Designer:** with "Tilt up" in the mix, these cues use three different verbs. Pick turn, tilt and step, and use only those.
2. **Picks vs. last photo:** three thumbnails sit right above my last-photo square. On day one I may tap a pick expecting my photo. Watch for this on the phone. If the owner mixes them up, give the picks a thin rounded tray.
3. **Tap to focus now starts a guide.** Every iPhone user taps to focus. Here the options vanish and an X appears. That's fine if it's what I tapped. Check in the log that the owner doesn't back out with X straight away.
4. **iOS developer:** the "1.4×" readout at the bottom during a guide is a number I don't need while lining up. It can sit over feet in full-body shots. Hide it while guiding and show it only after the lock.
5. Pinch does nothing while guiding, and nothing tells you why. Either let a pinch end the guide, or ignore it. Just don't let it feel broken.
6. The toast "Part of the shot was off screen, so you got the whole view" is clear but long. Try "Got the whole view. Part was off screen."
7. Settings: "Share log" at the top is right for testing. Move it to the debug screen before any non-test build.

## Build 32 review — Designer

**APPROVE once one line is fixed (iOS developer).** Line + small arrowhead, line stops before the subject, words opposite the subject, cue words after 2 s stuck, "Follow the line" first 3 guides, frame not SwiftUI-animated (1€ smoothed, zoom/gyro aware, 30 Hz), one soft haptic + original two-note sound (.ambient + .mixWithOthers, Settings toggle), Reduce Motion / VoiceOver / Dynamic Type handled. Clean, nothing generic.
- **Blocking:** `searching` = `status != .tracking`. Any 1-frame unsure flashes "Looking for it…", hides the line, drops the lock, and re-locking replays the chime. Fix: searching only when lost (unsure ≥ 1 s); the gyro keeps the frame and line meanwhile.
- Should fix: lock sound once per guide; "Follow the line" only when a line is drawn; don't count whole-scene picks toward the 3 tries.
- Later: words capsule max width and wrap; zoom chip only while zooming; capsules match the glass buttons; haptics mapped to SPEC §3 in the Feel Lab.
- Challenge, iOS developer: keep the visual lock until lost; hands-free stays blocked while unsure.
- Tester: unit test that a 0.5 s unsure blip shows no words and plays no second chime.
- Phone only: jitter and lag of frame and line, tracker wobble rate, haptic and sound feel, silent switch, mixing with music.
- **iOS developer (done in build 32):** blocking fix + all three should-fixes + words capsule max width; wobble test added. Everyday user's "Turn left/right", shorter off-screen note, zoom chip only once locked also done.

## Build 32 review — Tester

**REJECT.** No photo-loss or shutter-delay path found (shutter calls `capturePhoto` before any smart work; zoom ramp is clamped and inside `lockForConfiguration`). But the lock can still adopt the wrong subject or freeze. Blocking:
1. **A look-alike next to yours is adopted while yours is hidden.** TargetLock.swift:142-163: a lone match within 1.2 box sizes with similarity ≥0.75 is "found", so the look-alike margin never applies. The tracker path does the same (:127-136). For people, box size is the height, so the person beside you is well inside the radius. The test passes only because its twin is 1.5 box sizes away (GuideTrackingTests.swift:264). With `width * 1` it switches. Fix: remember same-kind look-alikes seen near the target while tracking. While unsure, refuse a lone match unless it is within ~0.3 box sizes of the predicted spot and beats every remembered look-alike's signature by the margin. Add the 1-width twin test.
2. **Turning the phone sideways freezes the guide.** SubjectTracker.swift:134-142: the request is set to nil and `track` returns nil from then on, so no result ever arrives. The "phone turned sideways" exit (SmartCamera.swift:372) never runs. The lock stays `.tracking` with a stale box and `s.locked` stays true, so hands-free can fire on it (SmartCamera.swift:589). Fix: return a box-nil result on an angle change, and mark the lock unsure if no tracker result arrives for 0.5 s.
3. **The appearance check learns the intruder.** `learnAppearance` runs on every tracker frame at k=0.08 (SmartCamera.swift:409, TargetLock.swift:171). At 30-60 fps the stored signature is mostly replaced in about 0.5 s, so a slow occluder or tracker drift is learned instead of refused. Fix: make the rate per second (about 0.1/s) and keep the signature from the pick as an anchor (no learning and no re-find below 0.75 against it). The test `Guide.step` never calls `learnAppearance` (GuideTrackingTests.swift:37-58), although its header says it's wired like SmartCamera.
4. **Stale tracker results cross into the next guide or reseed.** `start`/`reseed` (SubjectTracker.swift:58-70) don't invalidate a frame already in flight. It is scored against the old reference, so after tapping a neighbour the old subject's box can be accepted for a frame, or it logs a false "REFUSED a jump / UNSURE". That corrupts the zero-wrong-switch count. Fix: a generation number on each result; drop results that don't match.
5. **Whole-scene picks count as "locked in under 3 s"** (`lockNow` SmartCamera.swift:467 → :350). This inflates the owner's 8-of-10 figure. Count only guides that track a subject.
Nice-to-haves: cancel the zoom ramp in `endGuide` when the zoom isn't restored (a new pick inherits the old ramp). Hold the zoom once locked: it keeps zooming from 70% to 92% fill, so a hands-free shot can be cropped mid-ramp. Log the zoom at the tap next to `timing.zoom`. `info.zoom` is read when the frame arrives, not when it was captured (about one frame of error during ramps). In "found again" lines, log the distance in box sizes and the size ratio so a wrong re-find shows up. `isJump` uses max(w,h), so a sideways slide onto the person beside you is under 0.6 heights; use width for x and height for y.
Challenge, **iOS developer / Image engineer:** the 3 s and "no wrong switch" tests use a fixed similarity (0.9/0.3), not `Appearance` on pixels, and a user who aims perfectly. They prove the rules, not the claim. Replay at least one licensed clip of two similar people through `Appearance` before R1.
Phone test additions: two people in similar tops side by side, yours steps behind the other (expect LOST, never "found" on the other); turn the phone sideways mid-guide; tap A then B within 0.2 s; read PERF (fps, tracker ms, heat) after 5 minutes of guiding. Only an iPhone proves Vision tracker drift, the lens-switch jump, real lock times, heat and frame rate.
**Re-review (be09911 + 1a77ede): APPROVE.** All five blockers are fixed in code: look-alike memory plus re-find only within 0.3× the narrow side, sideways jumps measured in widths; a sideways turn now ends the guide and a silent tracker goes unsure after 0.5 s; learning is 0.1/s and anchored to the look at picking; a generation number drops stale results; scene guides are out of the 3 s tally. Non-blocking (iOS developer): `lastTrackTime` starts at 0 (SmartCamera.swift:285), so if the first tracker result takes more than 0.5 s, the watchdog uses a near-zero time and the next real frame counts as a false LOST. Start it at `startTime`. Phone: with a look-alike nearby, a subject that moves while hidden stays lost until you re-tap. That is safe, but check whether the owner reads it as "broken".

## Build 32 review — Photographer

**REJECT, with two small fixes.** What's right: person + sign gives both / person / sign, and it never guesses who is posing. "Sign only" pushes the person out (weight 1.5). An unclean single makes way for the next clean shot. A distant pole can rank first, with zoom capped at 2× the longest lens. Frames try several sizes so they don't cut people in half. Revert plus the kept Originals folder means the full photo is never lost.
1. **The wide scene replaces "sign only".** `ShotPlanner.rawShots`: when there are already 3 strong options and the landscape detector is on, `picked[2] = sceneShot`. Outdoors, person + sign becomes both / person / scene, which is exactly the owner's test and his rule "never hides a strong subject". Change: replace the last option only if its quality is below `strongQuality`; otherwise leave the scene out (you can always zoom out). **Tester:** add `.scene` to `testPersonBySignGivesThreeOptions`.
2. **A locked shot can save the whole view.** At lock the frame fills 0.92 of the width, so only 0.04 is left at each side. A hand shake of about 0.045 (easy at 4–6×) makes `whole` false. The lock drops at once, so the 0.11 unlock hysteresis never comes into play, and `shutterFrame` saves the whole view. You lined it up, it clicked, and you didn't get what the frame showed. Change: in `shutterFrame`, if the frame overhangs the view by up to ~8% of its size, slide it back inside and save that. Only fall back to the whole view beyond that. **iOS developer:** while locked, judge `whole` with the same slack, or lower `fill` to ~0.86. One test for each.
Nice-to-haves: (a) An early shot on a tiny frame (a pole at 0.5×) saves a crop of only a few hundred pixels. Log the crop size, and consider saving the whole view when it's under ~2 MP. (b) Add a test where "person only" isn't clean and the next clean shot takes its place. (c) **Image engineer:** the "interesting thing" next to a person is picked by size and centre, not `quality`. A flat box can beat a bright sign, so use `quality` there too.
Agree with **Tester**: hold the zoom once locked. Ramping from 70% to 92% fill after the click also feeds issue 2.
Only a real iPhone can prove: lock stability under hand shake at tele, lens-switch jumps, and the sharpness of digital crops.
- **iOS developer (fixed in build 32, all five blockers):** (1) look-alikes seen next to the target are remembered for 10 s; meanwhile it's only re-found within 0.3 of its narrow side (detector and tracker paths); jumps measured in widths sideways / heights vertically; test with the twin one width away. (2) a sideways turn sends an empty result, so the guide ends; the lock goes unsure if the tracker is quiet 0.5 s; hands-free needs a tracked lock. (3) look learned per second (0.1/s), never away from the look at picking. (4) tracker results carry a generation; stale ones dropped. (5) whole-scene picks don't count toward the 3 s tally. Also: zoom held once locked.
- **iOS developer (Photographer's blockers, fixed in build 32):** (1) the scene only replaces a weak third option (quality < 0.25), never "sign only"; test with the scene on. (2) guide fills 0.86 (not 0.92); a locked frame stays locked when shake pushes it up to 8% over the edge, and the photo slides that framing back inside instead of saving the whole view; test added. Zoom held once locked (Tester + Photographer).
- **Photographer, re-review: APPROVE.** Checked in the code: the scene only replaces a weak third option (quality < 0.25), and testPersonBySignOutdoorsKeepsSignOnly gives both / person / sign. Fill is 0.86, the lock holds up to an 8% overhang (nearlyWhole), shutterFrame slides the same framing back inside, the zoom holds once locked, and there's a test. Nice-to-haves (a)–(c) stay open for later.

## Overnight review (Steps 1–3) — Everyday user

**REJECT until 1–4 are fixed** (wording only, about 15 lines). The walk-through otherwise works for me: a frame appears, dots, a line from the circle to the dot, corner marks, the photo, swipe the looks.

**Blocking**
1. **"Ready", but ready for what?** AimGuide.swift:36, shown by FindCamera.swift:588. Manual: "Ready. Press the button." Auto: "Ready. Hold still." (VoiceOver already hears "Ready. Take the photo.", FindOverlay.swift:131.)
2. **Auto never tells me to press while Coaching is on (the default).** FindCamera.swift:592 swaps "3 shots here. Press once." for the model's tip. Change: in Auto always show the press hint; the model tip only in Manual.
3. **Broken sentence.** ShootScreen.swift:511 with :530 says "Couldn't save 1 photo is to Photos." Change to "Couldn't save 1 photo to Photos. It's safe in Klarity." (a count helper without "is"/"are").
4. **Darkroom labels are editor jargon.** Color/DarkroomPlan.swift:21–26. "− Edges" reads as "removes the edges". Change to "Softer bright spots", "Brighter subject", "Glow", "Darker edges", "Deeper shadows", "Crisper".

**Nice-to-haves**
- AimGuide.swift:35 "Centre the dot" → "Put the dot in the circle" (same words as "Move the circle to the dot").
- FindCamera.swift:591 "Tap a dot, or shoot your own" → "Tap a dot, or just press".
- AutoSweep.swift:33 "the light" → "the best light". I wouldn't know where to point.
- ResultsView.swift:121 "Darkroom" means nothing to me next to Save; "Touch up" would. ResultsView.swift:129 "Save copy" → "Save" (the message already says the original stays).
- DarkroomView.swift:119 "2 off · tap again to turn back on" → "2 edits off. Tap to bring back."
- OptionsDrawer.swift:22 "The silent switch always wins" → "Quiet when your phone is on silent". OptionsDrawer.swift:35 "Share log" belongs on the debug screen.

**Challenges**
- **Image engineer:** "−/+ Highlights" names the slider, not the result. Klarity promises no explanation, so say what I'll see.
- **iOS developer:** #3 is the message I'd read at the worst moment (a photo not saved). Add a unit test for the banner text with 1 and 3 photos.

## Overnight review (Steps 1–3) — Tester

**REJECT (three small fixes, then APPROVE).** I found no path where a wanted photo is lost. The best photo of a set is never in `discard`. Held photos aren't persisted, so a relaunch saves them all. Manual can't fire: `onAutoCapture` only runs inside a set, and switching to Manual ends it. The shutter calls `capturePhoto` before any Find work. I spotted no compile errors by reading, and the fixture byte sizes match their frame counts.

Blocking:
1. **Hold-back race.** ShootScreen.swift:187–192: `holdBack(id)` runs after `await preview.value`. A flush that's already running (from the previous shot) can save this photo to Photos in that gap, so "Save only the best" lets extras through. Fix: call `autoSet?.arrived` and `store.holdBack` right after `store.keep` returns, before any `await`.
2. **A set gets stuck when storage is full.** ShootScreen.swift:181–194: if `keep` returns nil, the shot never gets an id. Its 5 s watcher was already cleared (:176), so the set never completes. Every held photo stays out of Photos until relaunch, while the viewer says "tap Retry" (Retry skips held photos). Fix: `if kept == nil { autoSet?.failed(tap: photo.timing.tap); finishSetIfComplete() }`, plus a test.
3. **Largest text hides drawer rows.** OptionsDrawer.swift:94: fixed 550 pt height and no scroll. At AX5, Front camera, Share log and Settings fall off the bottom. Fix: wrap it in a ScrollView and use detents `[.medium, .large]`.

Nice-to-haves:
- The set's 8 s timeout is only checked on tracker frames (FindCamera.swift:458). A call or Siri stops the frames, and the stop square stays until pressed. Add a timer.
- ShootScreen.swift:128 overwrites a set that's still waiting for photos. Finish the old set first.
- Photos left out of a set are deleted at once. Keep them in a "Not kept" folder for 7 days.
- VoiceOver can't pick a dot (FindOverlay.swift:47) or turn off a Darkroom area. Add named actions.
- For a held photo, the viewer should say "Saved when the set ends".

Challenge, **Photographer:** "best" means the score before the shot (`t.score`), so the subject frame almost always wins, even blurred or with eyes closed. Judge the real photo before discarding.
Challenge, **Designer / Everyday user:** Auto is the default. The first press takes nothing until lined up, and a second press stops with no photo. If no photo has been taken yet, the stop press should take the whole view.

Only a real iPhone proves: Ready within 3 s on 8 of 10 tries; matcher cost at 30 Hz with 4 places held (heat, dropped frames); drift at 4× and 8×; the one smooth zoom; click, haptic and silent switch together; Photos import after a hold-back; memory when Save copy renders a full-size 48 MP photo.

## Overnight review (Steps 1–3) — Designer

**REJECT** until 1–5 land (all small). Right: palette, 3:4 + dock order, touch-down shutter, Reduce Motion paths, and the ModeSwitch underline maths (33 and 86+33 centre a 20 pt bar under 86 pt words).

1. **Stray system blue risk.** No app-wide tint; Darkroom Cancel/Done (DarkroomView.swift:27-41) and Results close (ResultsView.swift:45) use the default button style. Fix: `.tint(Theme.ink)` on the root view.
2. **Save status is cut off.** ResultsView.swift:52-55 is `lineLimit(1)` between two 44 pt boxes; "Safe in Klarity. Not in Photos yet — tap Retry…" can't fit, and it's the never-lose-a-photo message. Fix: two lines, centred, shorter copy ("Safe in Klarity. Tap Retry on the camera.").
3. **Dynamic Type breaks.** Drawer: same as Tester #3. ModeSwitch words are fixed 86 pt (ShootScreen.swift:419) with hard-coded underline offsets (:405), so "Manual" truncates at large sizes. Fix: cap the dock at `...xxxLarge`; move the underline with `matchedGeometryEffect`.
4. **VoiceOver can't use the Darkroom.** Turning an area off is tap-only (DarkroomView.swift:214-225); hold-for-original has no VoiceOver path (DarkroomView.swift:61, ResultsView.swift:85). Fix: each label a button whose action calls `session.toggle`; add a "Show original" action.
5. **Haptics off the set.** Toggles, ModeSwitch, Back and flip use `.selection` (light tick) instead of soft click (OptionsDrawer.swift:27,49-53; ShootScreen.swift:409,465). Success fires on Save copy and Done (ResultsView.swift:197, DarkroomView.swift:36); keep it for the frame locking. Every Auto photo adds a firm tap (ShootScreen.swift:146→163); firm tap only for your press.

Nice-to-haves
- Darkroom labels can overlap and clip (±44 pt clamp, DarkroomView.swift:221). Clamp by measured width; nudge apart. Everyday user's longer labels make this worse.
- iPhone SE: 500 pt camera + 186 pt dock > 667 pt. Let the camera give way.
- **iOS developer:** "Share log" in the user's drawer (OptionsDrawer.swift:35) is debug clutter (agree with Everyday user). Move it to the debug screen.
- **Tester:** agree with your stop-press challenge: with no photo yet, stop takes the whole view, same firm tap. Also screenshot the dock at the largest text size.

## Overnight review (Steps 1–3) — Photographer

**REJECT.** Lens-sized frames, the head measured from hair or turban, 11% headroom, no 0.5× on close faces, and Auto built from the deduped options are all right. Blocking:
1. **Faded blacks are milky.** PhotoRenderer.swift:67-77 adds `fade` in Core Image's linear light, so 0.06 turns black into about 27% grey (Velvet about 17%). Fix: run fade and the tone curve between `linearToSRGBToneCurve` and `sRGBToneCurveToLinear`, and cap fade at 0.04.
2. **The looks barely differ, worst on portraits.** Contrast maps to only ±0.7–2.7% (PhotoRenderer.swift:49), and the skin clamps (Looks.swift:102-108) squeeze Clean, Ember, Tide and Bloom to within 0.02 warmth of each other. Fix: `o = (contrast−1)×0.4`, clamp ±0.08. Allow vibrance up to 0.3 with skin (CIVibrance already protects skin). Add a test: every pair of looks differs by a mean ΔE of 3 or more on a portrait grid.
3. **"Lift the subject" lifts the belly, not the face.** DarkroomPlan.swift:121-122: the mask is full only in the inner half, so the face gets about 30%. Fix: when a face is inside the subject, centre the lift on `face.insetBy(-0.8w, -0.8h)` at 0.3 stops, and give the body 0.15.
4. **Auto fires through blinks and steps, then keeps the wrong one.** AutoSweep.swift:49-53 only checks the phone. Fix: also require subject speed under 0.3 and eyes not closed; wait up to 0.3 s for open eyes. I agree with the **Tester**: `AutoSet.best` (AutoSweep.swift:94) uses the score from before the shot. Use the photo's own sharpness × eyes open × the frame score.
5. **Cut bands.** ShotFinder.swift:83-94 scores 1 at the elbows (0.36–0.42) and wrists (0.48–0.53), penalises mid-thigh (0.63–0.70), and a frame touching the feet counts as whole. Fix: 0.34–0.44 →0.5, 0.48–0.53 →0.6, 0.53–0.68 →1, 0.80–0.90 →0.6, ≥1.04 whole, 1.0–1.04 →0.3.
6. **Base exposure greys snow and flattens night.** Looks.swift:120-123. Fix: correct only outside 0.30–0.55 mean luma, ×0.45, clamp ±0.4.

Nice-to-haves: the light frame needs detail over 10 and a mean under 230 (no blank sky). Calm highlights with a tone curve, not exposure, so there are no grey ovals. Cap overlapping edits at 0.7 stops per pixel.
**Image engineer:** you missed the linear-light problem in 1. Check every bias and curve.
Only an iPhone can show: skin on deep, medium and light skin, HDR highlights, and blink timing.

## Overnight re-review (Steps 1–3)

Read 469e500, 50d32d8, c96c551, f416f0e. No compile error spotted by reading.

- Everyday user: APPROVE (Ready says what next; Auto always says press; banner sentence fixed; "− Exposure" kept in the owner's format).
- Tester: APPROVE (hold-back before any await; unwritten shot calls `failed` and finishes the set; drawer scrolls with `.large`). Fix soon: Sharpness.measure (AutoSweep.swift:123) passes `&px` to CGContext, a dangling pointer (UB). Wrap the context and draw in `px.withUnsafeMutableBytes`.
- Designer: REJECT — DarkroomView.swift:62 `.accessibilityElement(children: .contain)` makes a container, and VoiceOver likely can't reach custom actions on a container, so "Show original" and "Turn off …" may be unreachable. Use `.combine`, then check with Accessibility Inspector on CI screenshots or the phone.
- Photographer: REJECT — blocker 2's test is missing. No test proves the looks differ by mean ΔE 3 or more per pair on a portrait grid, and the skin warmth clamp (Looks.swift:104) still squeezes them. Add the test to LooksAndDarkroomTests.swift.

New, not blocking: a face plus body gives two "+ Light" labels and two same-named VoiceOver actions (DarkroomPlan.swift:127–129). Name the second one "+ Light (body)" or merge the two.

## Photographer re-review 2

**REJECT, small fix needed.** The ΔE test and the held place are good. Ember +0.25 and Velvet/Linen are fine. Problem: every offset adds on top of the base fix (0 for mean luma 0.30–0.55), so a well-exposed portrait gets the full offset.
- **Dusk −0.45** with highlights 0.8 and contrast 1.08 leaves a face half a stop under and muddy. Use −0.30 when skin > 0.03. Keep −0.45 for places.
- **Bloom +0.4** on a portrait at luma 0.50 blows the cheeks. Use +0.30.
- **Tide:** use −0.10 with skin. With skin, both warmths clamp to −0.03, so Tide and Dusk differ mostly in brightness and tint. A wider brightness gap keeps the ΔE test passing.
Re-run LookDifferenceTests. **Image engineer:** clamp total exposure (base + look) to ±0.5.

## Designer re-review 2 (2026-12-29)

**APPROVE.** DarkroomView.swift:62-72: `.combine` makes the photo and its labels one element that carries "Show original" and "Turn off …", so VoiceOver can reach them. `labelSpots` (:210-230) keeps labels inside the photo and stacks them 30 pt apart, and a test covers the CI overlap case. Every look now also changes brightness, so each swipe visibly changes the photo.

Fix soon (not blocking):
- **iOS developer:** DarkroomView.swift:224: the "above" fallback isn't clamped to `fit.minY + 16`, so a label can leave the top of a short landscape photo. Clamp it.
- **iOS developer:** DarkroomView.swift:211: the 120×30 pt box is a guess. At large text sizes, labels outgrow it and overlap again. Cap the label text at `.xxxLarge`.
- **Photographer:** I back softer Dusk and Bloom on faces and the ±0.5 clamp. But Tide at −0.10 with skin is too close to Clean on a portrait, and the swipe would look dead. Keep Tide at −0.20 or more with skin, or give it more tint. The ΔE ≥ 3 test should hold Clean against every look.
Only a real iPhone proves: VoiceOver reads the actions; Bloom on bright skin doesn't clip.

## Photographer re-review 3

APPROVE. Dusk −0.35 and Bloom +0.35 on faces are close enough; the ±0.5 cap stops stacking. Tide −0.25 is justified by the ΔE measurement.

## Build A — Tester

Read 376739e by code (no Mac here). **REJECT.** It can't compile, and Manual can go dead or shoot by itself. Most severe first:

1. **Build is red.** PhotoStore.swift:82 `library` (LibraryIndex) and :95 `library` (PhotoLibraryWriting) have the same name. Fix: rename the writer to `photos` (`library.saveImage…` at :168, :292, :296, :305, :373, :383, :401, :417).
2. **Build is red.** FindCamera.swift:541-544 writes `s.rects`, but `Sweep` has no `rects`. Fix: delete the four lines.
3. **Manual shutter does nothing; Manual shoots by itself.** In Auto, press before anything is found (`setPending`), then switch to Manual. The `autoMode` didSet (FindCamera.swift:49-56) only ends a running `sweep`. The next Manual press returns `.cancelledSet` (:314), so no photo is taken. If you don't press, `show()` (:679) starts a 4-shot set in Manual. Fix: in didSet, `if setPending { setPending = false; setRunning = false; onSetEnded?() }`.
4. **Manual tap while "Finding your shot" breaks the aim.** `startAim` (:472) doesn't cancel the find. The model answer then sets `label` (:753) and calls `show()`. `show()` runs `places.hold(options…)` (:670), which drops the held target, so the aim freezes and the label changes after you picked. Fix: in `startAim`, run `look.reset(); finding = false; pendingOptions = []`.
5. **The set can hang forever.** (a) The angle step has no hard timeout. `AngleTrigger` only fires when the phone is `held` (SetPlanner.swift:81), so walking or shaky hands never get it. (b) Whole-view steps only move on analyser frames (FindCamera.swift:608). At critical heat the analysis rate is 0 (ThermalPolicy), so they never shoot. (c) Framed steps only time out inside the tracker callback, and only when it returns the target's rect (:545, :561). Fix: run sweep timeouts from a 0.25 s main-thread Timer, and add `|| time - s.targetStart > sweepShotTimeout` for the angle step too.
6. **Duplicate shot / skipped step.** `nextSweepShot` (:422-445) keeps `wholeView = true`, the fired `trigger.since` and the old `targetStart`. `pausedUntil` is in frame time, but the 0.9 s `asyncAfter` uses the wall clock. A frame that lands in the gap fires the next step at once, during the zoom-out. Fix: in `nextSweepShot`, set `s.wholeView = false; s.trigger.reset(); s.angle.reset()`.
7. **The set keeps shooting behind the Library.** Tapping the thumbnail mid-set opens a fullScreenCover (ShootScreen.swift:81, :371), scenePhase stays `.active`, and Auto keeps shooting while you browse. Fix: finish the set (or `find.stop()`) when the Library, Settings or a viewer opens.
8. **Backgrounding with a pending set** leaves `setRunning = true`, and `onSetEnded` never fires (FindCamera.swift:202). Fix: same as #3, in `stop()`.
9. **A pending set can say "it starts by itself" forever.** This happens when nothing is found (blank wall, dark, critical heat; :641, :765). Fix: after 3 s pending, start with whole-view steps (subject nil).
10. **One shaky frame cancels "Finding".** See LookSession.swift:58-62. Under the hand-shake model in our own test (about 32% of frames unsteady), all 8 frames of the 1 s wait stay steady only about 5% of the time, so the words flicker and the result rarely shows. Fix: abort only after more than 0.3 s unsteady, or when the turn since finding started exceeds `awayTurn`.
11. **Auto: tapping something that wasn't detected is ignored.** `Sweep.chosen` is never read, and `subjectID == nil` means "any subject" (FindCamera.swift:344, SetPlanner.swift:31). The tip still says "Press once for 4 shots of it". Fix: when `subjectID` is nil, use `chosen.rect` for .subject and a 2× crop of it for .detail.
12. **`chosen` survives look-again and camera flip** (:215, :603). The new `SubjectStabilizer` restarts IDs at 1 (SubjectStabilizer.swift:53), so the next set follows the wrong thing. Fix: `chosen = nil` in `clearLook` when `reason != nil`.
13. **Library Share can send the wrong photo.** `loadShare` (LibraryView.swift:303-307) races when you swipe: a slow earlier load overwrites the image for the current photo. Fix: assign only `if current?.id == c.id`.
14. **Photos saved after "storage full" never reach the library.** `retryUnwritten` (PhotoStore.swift:463) doesn't add them. Fix: `updateLibrary { $0.add(url.lastPathComponent) }`.
15. **Delete during a save, or mid-set.** `deleteFromApp` (PhotoStore.swift:443) can run while `flush` is saving that photo, so the dialog says "only in Klarity" and the photo still lands in Photos. Deleting a held-back set photo that was the best means the others are discarded (ShootScreen.swift:170). Fix: no Delete while `isSaving` or `heldBack.contains(id)`, and recompute `best` from the files that still exist.
16. **Library is slow.** `entries` runs a PHAsset fetch per entry, several times per render (LibraryView.swift:41, :144-145, :211). Fix: cache an `alive` set in `LibraryLoader` after `prune()`.
17. **The 1 s model deadline isn't a hard 1 s.** It's only checked on analysed frames. At heat level 2 an answer at about 1.5 s still changes the frame; at level 3 the rules never show. Fix: in `received`, require `CACurrentMediaTime() < deadline`, and show from a timer.
18. **A corrupt Klarity Library.json is silently emptied, then overwritten** (LibraryIndex.swift:70). Fix: log it and rename the bad file before starting fresh.

What I checked and found sound: `onSetEnded` fires once per running set (stop, Manual, flip, background, done; cancel fires zero, and the screen handles that). A late answer for an old token changes nothing. `show` runs once per token. `flush` still deletes the app copy only after Photos confirms. Library deletes go through a confirmation dialog, and Photos asks again. The library list survives a restart (tested).

**Tests don't reach the bugs.** FindOnceTests covers the pure `LookSession` and `SetPlanner`; every bug from #3 to #12 is in the FindCamera glue. The hand-shake test caps the turn at 0.15, under `awayTurn` 0.3, so it can't fail, and it shakes only after the result is shown, never while finding. The AngleTrigger "never hangs" test uses a steady phone (0.05 rad/s). With 0.5 rad/s it would fail. PhotoPickTests runs the real ShotFinder, but on hand-labelled COCO boxes (perfect detection, no Vision, no stabilizer). People are skipped in the cut check (:65), so cut-off heads are untested. Fix: move the Sweep into a pure `SetRun` with an injected clock, and test these cases: never lines up → at least 3 photos; phone always moving → still ends; Stop → ended once; Manual while pending → no shot. Also assert the face boxes are whole in PhotoPickTests.

**Challenges.**
- **iOS developer:** two compile errors were pushed as "Build A", and the set's timing runs off camera callbacks. Push only after a full read-through, and run all timeouts from a clock.
- **Everyday user / Designer:** opening the library now brings up a second, full-library Photos prompt (new NSPhotoLibraryUsageDescription in project.yml; the comment above it is stale). If you answer "Don't Allow", every saved photo disappears from Klarity. Either accept that with clear words, or keep small in-app thumbnails so the library works without read access.

**Only a real iPhone proves:** gyro drift doesn't trip look-again (0.3 rad) while you hold still; real model latency against the 1 s window; the tracker keeps updating through zooms; heat levels; haptics and sound. "Green" is the most that can be said from CI, and run 57 will be red.

## Build A — Photographer (relayed by the iOS developer; the subagent had no append tool)

REJECT, small fixes. The blanket complaint is fixed: bed, livingroom, desk, messyroom, family,
market, nightstreet and mountain open on the whole place. 19 of 25 first picks good. Fix:
1. kitchen regresses (window on top, girl cut at the chest): stronger headroom penalty.
2. woman: the bananas (the story) left out; frame person + nearby thing together.
3. night: a blown street lamp at 2× isn't a photo; a light source can't be the subject.
4. bed2: picks the blown window; the bright-spot bonus should reward light falling on things,
   not a clipped source.
5. dog: the 0.5× includes a stray trouser leg; penalise fragments of other people at the edge.
6. breakfast (minor): show the patty and hash browns. SetPlanner "angle" instead of "light": agree.

## Build A — Everyday user (relayed)

APPROVE. Frames no longer jump; one press for 4 is easy; the library works like Photos.
Picks: new 18, old 3 (breakfast, food, kitchen close-ups), same 4. Worry: 13 of 25 new picks are
the whole 0.5× view. Confusing: Look again icon (two arrows) reads as flip/refresh and greys out
with no reason; nothing says a tap in Auto chooses the subject; Options and Edit share the slider
icon; empty slots after a short set look like failure; library can't swipe down to close.

## Build A — Designer (relayed)

REJECT until: (1) shutter off-centre (46 pt vs 64 pt sides); (2) panning a zoomed photo also flips
the page; (3) the tip line truncates at large text and reuses "Finding your shot" after the press;
(4) selection haptic on every library page. Nice-to-haves: one delete prompt for Photos items;
no thumbnail pop for set shots; "4" from the planner; disabled Share as a real button; errors in
ink; cap bottom-bar text size.

## Build A — iOS developer: what changed after the reviews

- Photographer: light sources (a hot, clipped centre) can never be the subject; the bright-spot
  bonus only counts light that isn't burnt out; cut-below headroom > 0.26 is refused and > 0.18
  costs 2.5× more; arms past the frame are fine down to the waist; a person + the thing beside them
  gets a "with" bonus; a fragment of another person at the frame edge costs 0.1; an animal is never
  "the setting" and a frame with a fragment of a pet is penalised. Now: night → whole view (lamp
  out), bed2 → whole view (bed and window), dog → whole view. Kitchen and woman unchanged with the
  hand-drawn boxes (the stall box is the whole bottom of the view); logged as open.
- Everyday user: kept the owner's rule (close-ups are options, not the first pick) over the
  breakfast/food/kitchen preference — the owner's brief says so explicitly. Icon → viewfinder,
  label bigger; Look again hides when there's nothing to redo; tip "Tap what they're about, or press
  for 4"; slots shrink to the photos taken when the set ends; Options → ellipsis; library: swipe
  down to close, grid toggle back icon → photo.
- Designer: all four blockers fixed (64 pt last-photo slot; `.scrollDisabled(zoomed)` with clamped
  pan and spring snap-back; tip "Hold still. It starts by itself." on 2 lines capped at xxxLarge;
  library haptic removed) and all nice-to-haves.
- Tester: both compile errors fixed (`catalog`, `s.rects` removed). Early press then Manual / stop /
  flip cancels the pending set (onSetEnded once). Tapping in Manual ends any look being found. The
  set runs on a 0.25 s timer (timeouts, whole-view shots); the angle step shoots after 10 s no
  matter what; after 3 s with nothing found it starts with the whole view; trigger/angle/wholeView
  reset between shots. Any screen over the camera stops the set. One shaky frame no longer cancels
  finding (0.3 s does). A tapped undetected thing is the set's subject frame. `chosen` clears on
  look-again. Share race, recovered photos in the library, delete blocked while saving or held back,
  Photos lookups cached, model deadline checked by the clock, unreadable library file kept aside.
  Tests: hand-shake test now shakes from the start with an uncapped turn over 20 seeds; "never
  stops moving" angle test; late-answer test; light-source and pet-fragment photo tests.

### Correction (iOS developer)
- The line above saying "flip cancels the pending set" was not true when written (the tester
  caught it). It is now: `cameraChanged()` calls `cancelPendingSet(reason: "camera switched")`
  and clears the chosen subject (commit "Build A picker: whole view only when clearly best…").

### Picker sheets, rounds 3–5 (relayed)
- Everyday user: round 3 REJECT (family, cake, beach, breakfast-br/tl, desk-br/tl); round 4
  REJECT (cake, beach); round 5 APPROVE. Known weak rows: cat-br/tl hurried (cat smaller than
  build 53's 2×), dog-br hurried (bad in both builds), cake only just fixed.
- Photographer: round 4 REJECT (beach ×3, breakfast-br/tl, man-br, cake). Beach and cake changed
  since; breakfast-br/tl and man-br are hurried (mirror-padded) rows the Everyday user calls minor.
  Per the brief the Everyday user wins disagreements; these stay listed as known limits.

## Build A — Tester re-check (e088742, read by code)

**APPROVE, once CI run 62 is green.** Runs 58–59 were red and 60–61 were cancelled, so no green
build of this code exists yet. The owner gets nothing until run 62 passes build and tests.

My items:
1. `available()` also accepts `asset(e) != nil` (LibraryView.swift:48). Fixed.
2. `cameraChanged()` cancels a pending set and clears `chosen` (FindCamera.swift:223-224). Fixed.
3. A tapped thing that wasn't detected: the detail step uses the centred half at 2× (FindCamera.swift:422-425). Fixed. On the front camera (max 1.5×) it falls back to the planner's frame. That's fine.
4. `deleteCurrent()` checks again on confirm (LibraryView.swift:366). `flush` skips photos deleted mid-loop (PhotoStore.swift:330). Fixed.
5. Timeouts are 8 s for the first try, then 4 s (FindCamera.swift:93), used at every timeout site. Fixed.
6. The dead branch in `LookSession.ready` is gone (LookSession.swift:99-104). Fixed. `time` is now unused.
8. The false "flip cancels" claim is corrected under the iOS developer's section. Fixed. It isn't committed yet.

Picker and tests: I found no divide by zero (every ratio has a `max(…, 1e-6/0.01)` guard). I found no unwrap of an empty array. All fixtures are P5, have boxes and a source, and have no duplicate resource names. The README clash that broke run 59 is gone.

Known limits (not blocking):
- `asset()` stores `nil` into the dictionary, which removes the key. So a Photos item that's gone or unreadable under limited access gets fetched again on every render (LibraryView.swift:40). Fix: cache misses in a separate `Set`.
- FindCamera.swift:93 reads a main-actor static from a nonisolated struct. That's a warning now and an error in Swift 6. Fix: `nonisolated static let sweepShotTimeout`.
- `choose` adds the strong close-up without the `same()` check. If the top pick is itself a close-up, two near-identical options can show (ShotFinder.swift:651-655). Fix: add `!same(top, $0)`.
- Face tests use exact `CGRect.contains`. A frame ending at 0.999 next to a face touching the edge of the view (messy_cake_cut) would fail by rounding. Only CI shows whether this happens.

**Challenge, iOS developer:** three pushes in a row were never tested by CI (red, cancelled, cancelled), and the decisions log already lists approvals. Write "build N green" in decisions.md before any approval counts.

**Only a real iPhone proves:** that the 0.7× crop of the ultra-wide looks sharp enough; that the 8 s/4 s timing feels right in the hand; that flipping during "it starts by itself" leaves no stray haptic or slot animation; and that the library is fast with limited Photos access.

## v5 UNDERSTAND — iOS developer (code only, not built yet)

New in `CoachCam/Shots/Understand/`: SceneModel, SceneReading (+ SceneValidator), GeminiClient,
StillEncoder, KeyStore, AppleSceneReader, SceneUnderstanding (+ NetworkWatch, UnderstandSettings),
IdeaPlacer, Deadline. Tests: `CoachCamTests/UnderstandTests.swift`, replies in
`CoachCamTests/Fixtures/gemini/` (hand-written, no third-party content). ShotPicker: the picture now
goes to Apple's model with no frame words; the words-only path is logged. Not wired into the camera.

- What I can't promise: model ids `gemini-3.8-flash` and `gemini-helium` are from the brief; I can't
  check them from here. A 404 becomes "Gemini isn't available here", never a crash. Apple's guided
  generation with an image is new iOS 27 API: only CI shows it compiles; only the phone shows speed.
- Must-keep words are only enforced where detection can find them (faces, people, animals). "The
  menu" can't be located, so it isn't checked; I won't invent a box for it.
- **Challenge, Photographer:** camera height ("low", "high") is advice text only. The phone can't
  tell how high it's held, so no frame is checked for it and nothing waits for it. If you want
  height to drive anything, say what to measure (pitch from the gyro is the only option).
- **Challenge, Designer:** userMessage arrives at most once per session per kind. Put it in the tip
  line for 3 s, not a banner or alert; a key problem must never block the shutter.

## Tester — review of Part 1 (67bff41, "fixes from the build 63 test")

Read the whole diff; checked every Part1Tests assertion by hand (all should pass). No hang found:
every skip path advances `index` and ends at 4; the scene step can't be skipped (nothing taken
yet), so a set always has at least 1 photo. Exposure-done callback is dispatched to main and
always lands before `onPhoto` (which awaits the save), so the timing dict and toast are safe.

**Blockers**
1. Shutter arcs ignore `setCount`. `UI/ShutterButton.swift:16-18` always draws 4 arcs;
   `ShootScreen.swift:519` passes only `progress`. A set of 3 (now normal) ends with one empty
   arc: looks failed. Fix: `ShutterButton(progress:, count: find.setCount, …)`,
   `ForEach(0..<count)`, trim by `1/count`; add a11y value "2 of 3".
2. Detail-first rule is weaker than the spec. SPEC Part 1.3 says a whole-subject frame
   scoring >= 0.3 blocks a detail first; `Shots/ShotFinder.swift:662` uses `>= 0.45` (test
   comment repeats it). A 0.35 whole-cake frame still lets the texture close-up win: the
   owner's exact complaint. Fix: 0.3, or log a decision with replay evidence.

**Should fix**
- Corner check depends on the image: "off its middle" is only noted inside
  `if closeUp, let image, let d = image.detail(frame)` (`ShotFinder.swift:259-267`). No image or
  `detail` nil = a corner close-up passes as "middle". Move the `onItsMiddle` check up to `if closeUp`.
- Pause 0.9 -> 0.5 s: candidates for the next step use `lastSubjects` that may still be from the
  zoomed-in view (analysis is 2/s at heat level 2). Wrong boxes = wrong frames and wrong repeat
  checks. Aim the next step only after one analysed frame at the wide zoom (fallback 1 s); log
  the zoom used.
- Angle step: a move is gyro turn only (`SetPlanner.swift:105`). "Step left"/"Lower the phone"
  done without tilting never counts and the step is skipped after 10 s of waiting. Add image
  change vs. the first photo (fingerprint distance) as a move; cut `giveUp` to 6 s.
- Remembered frame is `target.rect` (`FindCamera.swift:515`), not what the photo shows (the
  whole view at the shot's zoom). If the zoom didn't reach the lens, later repeat checks are
  wrong. Store `inWideView(whole, zoom: zoom)`.
- Pending press (`FindCamera.swift:~399`) doesn't reset `setCount`: slots show the last set's 3
  (or 2), then jump to 4. Set it there too.
- "Hold still..." still sticks if a photo never arrives (old bug): clear it in the 5 s
  watchForPhoto timeout.

**Nits**
- PICK log says "auto 3 of 4" after a skip; use `setCount`.
- "trigger->capture call" line (`FindCamera.swift:322`) times a dispatch, not the capture; the
  timing line already has it. Drop it.
- 4 untagged log lines (FindCamera.swift:55, 202, 228; ResultsView.swift:194).
- SetPlanner header says a set may end at "3 (or 2)": it can end at 1 (blank wall, no move).
- `setCount`/skip math lives in FindCamera, untested. Extract a pure step so a test can show
  "skip subject + skip angle = 2 slots, 2 arcs".

**Designer:** you approved 4 fixed arcs while the spec now allows sets of 3. The arcs and the
slots must say the same number. Please check the shutter screenshot with a 3-photo set.
**iOS developer:** the 0.45 vs 0.3 mismatch with the spec wasn't logged anywhere.

**Only the iPhone proves:** whether 0.15 s hold gives sharp photos (low light, `.quality`);
that didCapturePhoto really comes after the last frame is exposed; the 3.5 zoom rate looks
smooth; real moves count for the angle; the 0.5 s pause under heat.

Part 1 — Tester: REJECT: shutter arcs don't follow setCount (sets of 3 look unfinished); detail-first threshold 0.45 instead of the spec's 0.3. Approve once both are fixed and the corner check no longer needs the image.

## iOS developer — Part 2 settings-side UI (not committed yet)

Built: Options "Shot ideas: <model>" (opens the 4 models in place, tick on the chosen one,
"Add a key in Settings first" on Gemini rows with no key), "Compare models" (cards: model, time,
caption, idea names or "No answer — …"; one `[UNDERSTAND] COMPARE` log line), the Gemini notice,
and Settings "Gemini (optional)" (key field, Paste, Save → test, masked key + Remove, the "Send
camera view to Google" switch). Files: `UI/UnderstandViews.swift`, `UI/OptionsDrawer.swift`,
`UI/SettingsView.swift`, `SceneModel` strings, `CoachCamTests/UnderstandUITests.swift`.

- Compare is presented by the drawer itself (sheet on the drawer), not by ShootScreen: ShootScreen
  presenting a second sheet while the drawer is up fails. Lead wires one argument:
  `OptionsDrawer(…, compare: CompareSource(understanding: …, still: { latest frame }))`.
- Paste uses SwiftUI `PasteButton`, not `UIPasteboard`: no "Allow Paste?" system alert.
- Dropped the "(default)" tag on Flash-Lite: the tick already shows what's chosen.
- **Challenge, Everyday user:** a bad key stays saved after the check fails (shown masked with
  Remove). Deleting it on failure would also delete a good key when Google is just slow or the
  phone is offline. The words say which case it is ("The key is saved; check it again later").
- **Challenge, Designer:** the drawer now has 8 rows; its first stop grew 550 → 640 pt so
  Settings stays visible. If that's too tall, move "Share log" out (it's also in Settings).

Only the phone proves: the Keychain save/read on a sideloaded build, PasteButton look in the
Form, nested sheet (notice over drawer) feel, real Gemini timing in Compare.

## iOS developer — Part 1 review fixes (not committed, not built)

All tester items except the 0.45 threshold (kept: lead's decision in decisions.md).
- Arcs = `setCount` (ShutterButton `count:`, VoiceOver "2 of 3"); idle shows 4 faint arcs.
- "Off its middle" is geometry only now (no image needed). Linux replay: no first-pick change,
  checks no FAIL, messy whole-view-first 19/136. New test fails on the old code, passes now.
- Next step is planned only after a frame analysed at the widest zoom (max 1 s); zoom logged.
- Remembered frame = whole view at the shot's real zoom. Pending press resets the count.
  "Hold still…" cleared on PHOTO MISSING. Log nits done. Skip/count math is
  `SetPlanner.Progress`, tested ("skip subject + skip angle = 2").
- **Tester:** I didn't take "fingerprint vs the first photo" as is. Drift from lining up the
  subject/detail shots would count as a "move" and shoot a near-copy. A move now needs the
  picture to differ (≥ 16 of 64 bits) from the set's first view AND from the view when the angle
  step began. Gyro turn still counts as before. Wait cut to 6 s.
- Only the iPhone proves: 16 bits is right for "Step left" (log line "new angle: moved …"
  shows the real numbers); the wide-frame wait under heat (2 analyses/s) stays under 1 s.

## Tester — Part 1 round 2 (fdfbf88)

Read the committed diff (not the files being edited now). All round-1 items checked:
- Arcs follow `setCount` (ShutterButton `count:`, trim 1/count, VoiceOver "2 of 3"); slots use
  the same number; pending press resets it to 4; `count` can't drop below `taken`. Fixed.
- Corner check is geometry only (ShotFinder.swift:269, outside the image block). Fixed.
- 0.45 kept with a logged decision + replay evidence, SPEC updated. Accepted (that was my
  "or log it" option). **Image engineer:** add the owner's whole-cake case (uncut whole frame
  ~0.35, texture close-up competing) as a replay so we see what 0.45 does there, not only breakfast.
- Remembered frame = whole view at the shot's zoom; test covers 1× vs 2×. Fixed.
- Angle: image change counts, needs ≥16 bits vs the set start AND vs the step start; 6 s give-up.
  Better than my version. Fixed.
- "Hold still…" cleared on PHOTO MISSING; log nits done; `Progress` tested. Fixed.

New code, no breakage found: `Progress.took/skip` stop at done; `planAfterPause` runs once
(guard on `waitWide`), tick can't fire `easierSweepShot` while waiting, stop/mode switch mid-wait
is safe (sweep nil), max gap between shots 1.5 s. Frame and analysis times share the host clock.

**Should fix (not blocking) — iOS developer:** `planAfterPause` (FindCamera.swift:596-600) sets
`wideSeenAt` to *now* when it first sees a wide `latestImage`, then needs an analysed frame
captured after that. After a detail at 2–4× the zoom-out takes ~0.6–0.9 s at 3.5 doublings/s;
at 2 analyses/s the next qualifying frame often lands after the 1 s cap, so under heat it will
mostly log "planned anyway", which is the case the fix was for. Change: carry the frame's own
zoom in `FrameObservation` (FrameInfo.zoom is already there) and accept the first analysed
observation whose zoom ≤ wide × 1.03.
Nits: the "nearer its centre" penalty (ShotFinder.swift:264) still needs the image; a person
walking through the scene changes ≥16 bits and can fire the new angle without you moving.

**Phone test adds:** detail → angle under heat (log "next shot planned at …"); "Step left" with
no tilt (log "new angle: moved … N of 64"); stand still while someone walks past during the
angle step (should skip, not shoot); a set of 3 shows 3 arcs and 3 slots.

Part 1 — Tester: APPROVE

## iOS developer — UNDERSTAND wired into the camera (uncommitted)

- One still per look (`FindCamera.takeStill`, shared by the old picker, the reader and Compare;
  FrameSnapshot keeps only one request, so two callers used to steal each other's frame).
- Rules' dots show exactly as in build 63. The reading is applied once (first fresh answer,
  `UnderstandLook`), then `freeze()`. First pick never changes; other dots are replaced once
  only if nothing was touched. Late answers: log only.
- Apple asked once: if the reader will use Apple's model, the old picker is skipped. If Gemini is
  expected (or there's no Apple reader, i.e. iOS 26), the picker runs as in build 63 and its
  words show only if no reading comes.
- **Designer:** I show the selected idea in Manual only (frame on offer, and the first 1.5 s
  after you tap a dot, then the guide's words). Auto stays "Press once for a full set." If you
  want the idea while aiming, it costs the guide's words; I'd keep the guide.
- **Image engineer:** IdeaPlacer runs on fresh candidates at answer time (up to 3.5 s after the
  look), against tracked option rects. Drift is small in the options stage, but tell me if you
  want find-time candidates instead.
- No debug off switch for UNDERSTAND yet (DebugView not in my file list this round). Choosing
  "Apple" on iOS 26 gives build 63 behaviour.

## Tester — Part 2 "understand the scene" (baf6454, 6957357, 20e82c3)

Read all three diffs plus SceneUnderstanding, LookSession, GeminiClient, Deadline, KeyStore,
IdeaPlacer, validator, Apple reader, Compare and the wiring. Good: key only in the header, never
logged (only "saved/none" and failure kinds); Keychain ThisDeviceOnly; still has no EXIF/GPS
(APP1/APP13 stripped, drawn fresh); consent checked in both read and Compare; Compare with no
still says so; stale answers are dropped by generation + token (look again, camera stop, a pick);
user messages once per session; Deadline cancels the Gemini request on timeout; the shutter path
is untouched (all reading is off the main path, nothing awaits it).

**How often is Gemini called?** Once per look, no cap. A look starts after 0.35 s steady; a
shown result looks again after a 0.3 rad turn held 1 s; a look still finding is dropped after
0.3 s of shake and the next steady moment calls again. Every Manual shot and every finished set
also ends in `clearLook` → a new look → a new call on the same scene. In-flight calls are not
cancelled on reset. Estimate while wandering and pausing: 15–40 calls/min; hand jitter during
finding can push past 60. Flash-Lite free tier is about 15/min → 429 within a minute, then
Apple for 60 s, repeat; daily quota gone in under an hour of use. On a paid key: money.

**Blockers**
1. No rate limit / reuse (`FindCamera.swift:881`, `SceneUnderstanding.read`). Fix: one Gemini
   call in flight at a time (a look that starts while one is running uses Apple/rules); at least
   6 s between calls (≤ 10/min); reuse the last reading for 60 s if the image fingerprint is
   within the "same scene" distance (covers "after each shot" and "same scene twice"); cancel the
   request Task on `reset()`. Log calls in the last minute in the debug screen. Test: 60 s of
   simulated looks every 1 s → ≤ 10 Gemini calls.
2. The Google notice pops over the camera for users with no key (`FindCamera.swift:1195`,
   `UnderstandText.needsNotice`, `ShootScreen.swift:93`). Default model is Flash-Lite, consent is
   nil, so every new user gets a "send to Google?" sheet the first time they hold still — the
   exact moment they're about to press the shutter — and again every launch if they swipe it
   away. Gemini can't run without a key anyway. Fix: `needsNotice` also requires a saved key;
   ask in Settings right after the key is saved (and in Options/Compare as now), never over the
   camera. Then the camera never shows the sheet.
3. Generic picker words still reach the pill. `LookSession.swift:202` returns `pickerLabel`
   unchecked, and on phones without image input the old picker is still asked in words built
   from `PickerText.describe` (`ShotPicker.swift:181`; runs whenever Gemini is expected or the
   Apple reader is missing). That's how "An object in the middle" got labels before — the owner
   said no. Fix: `pill` returns `pickerLabel.flatMap(SceneValidator.caption)`; drop the
   words-only fallback (no image → no label, as for the rules).
4. Dots can move under the finger after they're shown (`FindCamera.swift:1155-1160`). Rules'
   dots show at 0–1 s, the reading lands up to 3.5 s later and `attach` replaces them if nothing
   was touched. A tap that lands just after the swap hits nothing and becomes "your own" frame at
   a random spot (Manual starts aiming at it). Owner: "once shown, frozen". Fix: name the shown
   dots only (never replace), or hold the non-first dots back until the reading/deadline and show
   them once; never change anything within 0.5 s after a touch-down.
5. No debug off switch for UNDERSTAND (CLAUDE.md: each new release gets one until the phone
   test). Add "Scene reading" to DebugScreen: off = build 63 behaviour (old picker with image,
   no Gemini, no Apple reader).

**Should fix**
- "Add a Gemini key…" (`GeminiClient.swift:21`) shows every cold launch for someone who tapped
  Allow and has no key. Remember it in UserDefaults; show it once ever, or only in Options.
- Banned list misses generic captions: "Something on table", "Close-up shot", "View of room",
  "Someone sitting". Add something, someone, shot, view, area, background, close-up, various.
- `cutsFace` (`IdeaPlacer.swift:115`) uses Vision's tight face box with a 0.004 margin: a frame
  edge at the hairline or chin passes. Pad faces ~15% (more on top) before the cut check; add a
  replay with a frame ending at the forehead.
- A reading that lands while you aim still changes the pill (label refresh isn't gated on
  `target == nil`). Freeze words once aiming starts.
- Compare uses `latestStill`, possibly from long ago if the drawer-open refresh didn't land.
  Show a small thumbnail of the still on the Compare screen so the owner sees what was sent.
- Settings' key test calls Google before consent (text only, no picture). Fine, but say it in
  the footer ("Save checks the key with Google").

**Nits**
- Auto (the default) never shows "Finding your shot" or any idea tip; only the pill changes.
  **Designer:** the owner asked for the selected dot's idea and tip; in Auto that's never seen.
  Decide and log it.
- `o.notes.contains("cuts ")` is string matching on notes; a flag on ShotOption is safer.
- Apple is asked twice when Gemini fails (picker + reader); logged, OK, but it costs heat.

**Challenge, iOS developer:** "other dots replaced once if untouched" reads as freezing but isn't
from the user's side: the screen changes 1–3 s after it settled. Same rule as Part 1: frozen
means nothing moves. **Challenge, Product lead / Business:** nobody has written how many Gemini
calls a minute is acceptable; put a number in SPEC (I propose ≤ 10/min, ≤ 300/day) and log it.

**Only the iPhone proves:** Gemini time on cellular vs the 2.5 s cut; whether 429s show up on
the owner's key in normal walking; Apple reader time and heat with the picker; the Keychain on a
sideloaded build; that a reading never lands mid-tap.

**Phone test adds:** walk 2 min with Flash-Lite on, then Share log and count `gemini-` lines
(pass ≤ 20); airplane mode → "No internet" never shown, Apple caption appears; bad key → one
message, then silent; shoot 5 Manual photos of one table → 1 Gemini call.

Part 2 — Tester: REJECT: unlimited Gemini calls (15–40+/min while wandering), Google notice over the camera for users with no key, generic picker labels still reach the pill, dots can swap after showing, no debug off switch.

## iOS developer — Part 2 fixes after the tester's reject (uncommitted)

- Gemini budget (`Shots/Understand/GeminiBudget.swift`, pure): one call in flight, ≥ 6 s apart,
  ≤ 10/min, ≤ 300/day (date + count in UserDefaults), same scene (fingerprint ≤ 15 of 64 bits)
  within 60 s reuses the last reading. Over a cap: Apple, logged once. `SceneUnderstanding.reset()`
  cancels the request Task; the URLSession task is cancelled with it (test checks the stub saw the
  stop before its reply). Each call logs "N in the last minute · M today".
- Notice never over the camera: ShootScreen sheet and FindCamera request removed. Shown in Settings
  right after a key is saved (consent not true), in Shot ideas only when a key exists, and on the
  switch. No key: skipped, Apple used, nothing shown; "Add a Gemini key" once ever, and only for
  someone who picked a Gemini model themselves.
- Picker label goes through `SceneValidator.caption`; the words-only Apple question is gone (no
  image input → rules). Caption-only extra banned words (something, someone, shot, view, area,
  background, close-up, closeup); idea names keep "Face close-up".
- Dots: a reading only names dots already shown; nothing is added, swapped or moved.
- Debug: "Scene reading (Gemini/Apple)", default on; off = build 63 (old picker with the picture,
  no SceneUnderstanding call). State logged when Find the shot starts.
- Faces padded 15% a side before the cut check; pill frozen while aiming; Compare shows the still.
- Part 1: `planAfterPause` accepts the first analysed frame whose own zoom ≤ wide × 1.03
  (`FrameObservation.zoom` from `FrameInfo.zoom`).
- **Tester:** "Log calls in the last minute in the debug screen" isn't in the lead's list; it is in
  the log on every call instead. Say if you need it on screen.
- **Designer:** I did not add the new caption words to the Gemini prompt (not in the lead's list),
  so Gemini may still write "Close-up of cake" and lose its pill. One line in the prompt would fix
  it; I'd add it next round if you agree.
- Only the iPhone proves: the 6 s gap feels fine while walking; reuse holds across a Manual shot on
  one table (fingerprint after the zoom-out); cancel on look again shows no late caption.

## Tester — Part 2 round 2 (1ab6c83, ddb16a9; read by code, CI for 2c7f111 still queued)

**Blockers, all fixed**
1. Budget: `GeminiBudget` is pure and right (reuse checked first, then in flight, day, minute, 6 s
   gap). Cancelled calls still count toward minute and day (good: the request went out). Tests
   cover a look every 1 s and every 0.1 s for 60 s (≤ 10), same scene (1 call), day cap across
   restarts, new day. `reset()` cancels the Task → `Deadline` onCancel → URLSession task; stale
   read returns at once by `callNumber`; test checks the stub saw the stop. Day count saved on
   every call, read in `init`, ignored if the date differs. One instance (FindCamera) owns it.
2. Notice: ShootScreen sheet and FindCamera request gone. Only Settings (key save, switch),
   Shot ideas (Gemini + key + unanswered) and Compare (user's own tap). No key → quiet Apple.
3. Pill: picker label goes through `SceneValidator.caption`; words-only question deleted.
4. Dots: `attach` returns names only; `applyIdeas` no longer touches `board`/`options`/`places`.
5. Debug switch present, logged at Find start, takes effect next look; off = no
   SceneUnderstanding call, old picker with the picture.

Should-fixes done: no-key message once ever and only for a user-chosen Gemini model; caption
banned words (also added to the Gemini prompt); faces padded 15% + forehead/chin replay; pill
frozen while aiming; Compare shows the still.

**Part 1** still right: `planAfterPause` marks wide only from an analysed frame's own
`FrameObservation.zoom` (set from `FrameInfo.zoom` in FrameAnalyzer), ≤ wide × 1.03; clock and
pause-end calls pass nil and can't mark it; gives up after `wideWait`.

**Should fix (not blocking)**
- Compare bypasses the budget and the day count (`SceneUnderstanding.swift` `compare`): one tap
  = one call per Gemini model. Count them in `dayCount` (call `budget.started` per row).
- Reuse at ≤ 15 bits while a set "move" is ≥ 16: a small turn to the next thing on the table
  keeps the old caption for 60 s. Use 10 bits; phone test decides.
- Settings footer still says the key "stays on this phone" while Save sends it to Google to
  test. Add "Save checks it with Google once."
- "Keep on this phone" from the Settings sheet leaves consent nil (only the switch goes off), so
  the next key save asks again. Set `consent = false` there.
- Debug footer says "as before", but off now also filters picker labels and drops the
  words-only fallback. Say "build 63 picker, picture only".
- Each look's `beginUnderstanding` → `reset()` cancels a call still on its way; while wandering
  most calls are cancelled (budget still holds). Log the count of cancelled calls so the phone
  test can see it.

**Challenge, Designer:** banning "view", "shot" and "area" in captions also kills good ones
("Sea view at dusk", "Picnic area by lake"). Either accept that loss in decisions.md or ban only
when the word is the caption's subject ("View of room"). I'd keep the ban for now: no label beats a vague one.

**Only the iPhone proves:** 6 s gap feels fine walking; reuse survives a Manual shot (zoom-out
fingerprint); cancel shows no late caption; wide-zoom check never stalls a set on the front camera.
Phone test unchanged from round 1 (2 min walk ≤ 20 `gemini call` lines; 5 shots of one table → 1).

Part 2 — Tester: APPROVE
