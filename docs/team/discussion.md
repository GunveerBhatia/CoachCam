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
- Hands-free: off for a new user, then remembered. A surprise shot confuses.
- "Interesting": signs/text first; if unsure, show no dot.
- Keep flip; lens chips only if tiny.

---

## Product lead — decisions

Full list: [decisions.md](decisions.md) (2026-12-28).
Biggest calls: the frame marks the subject and the full photo is saved; blur blocks a hands-free shot, closed eyes only hold it for 2 s.
Re-arm: any real change, else two repeats and stop. Cut the "sharper moment" chip and custom shutter sound.
Team recommends A with changes; the owner picks. No build is approved.
