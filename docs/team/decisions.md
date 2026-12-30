# Klarity Release 1: decisions

Date: 2026-12-28 (owner approval and changes applied the same day — see "Owner's decisions" at the end). Numbers are starting points, tuned by replay and phone logs. No "Disagreed" means nobody did.

1. **Hands-free is off for a new user, then remembered.** Why: a surprise shot feels broken.
2. **Control: a small hand icon to the right of the shutter (owner).** Outlined is off; filled in the accent is on; "Hands-free on/off" shows briefly on tap; VoiceOver says "Hands-free". Why: "Auto" reads like the old mode switch. Disagreed: Business (B's coral button).
3. **The outline fills clockwise, only with hands-free on, and drains gently on a miss.** After 2 s, one short hint under the frame: "Hold still" ("Step back" if a head is cut). Why: a bottom bar looks like a slider.
4. **The frame IS the photo you get (owner overruled the team).** Each shot option is a real composition with breathing room in a standard shape (4:5, or 3:4 when that fits better), not a tight box. Light dimming outside the frame shows what gets saved. One item goes to Photos: the framed version, with the full original recoverable through Photos' Revert. If that isn't reliable with our add-only Photos permission, save the full original to Photos and keep the framed version one tap away in Klarity. Never lose the original. Don't crop so far that quality suffers: prefer a lens change, else show "Move closer". No frame on screen → the shutter saves the normal full photo. Tests: three options give three different framed photos; each original is recoverable. Why: otherwise swiping between shots saves the same picture.
5. **Shots: both, person, object; the first always includes the person.** One frame, up to 2 dots (big enough to tap, 44 pt targets, plus a wide swipe area), none for a single shot. "Interesting" means Vision text, foreground mask or saliency outside the person, 1–40% of the picture, stable 5 of 8 frames. "Both" only if they fit well together. If unsure, no dot. No added model. Why: a wrong one is worse than none.
6. **Gestures.** Horizontal drag of 40 pt or more (or a dot tap) changes shot, ignored during and just after a pinch; order freezes while touching. Tap a thing to select it, tap empty space to release. A held frame looks different. If the subject leaves for over 1 s, release; never jump silently to another person. The first time dots appear, the frame nudges once. Swipes and taps never delay or fire the shutter.
7. **Capture score: adopt the image engineer's.** (0.35 phone + 0.30 sharpness + 0.35 subject stillness) × framing × eyes *(changed during build from 0.40/0.35/0.25: with those weights a person walking at a normal pace still scored 0.75 and was shot; subject speed is now measured over 0.5 s of raw positions, which reads jitter as still and walking as moving — see docs/team/sim)*. Fill in 0.6 s at 0.7 or more, drain below; lock in 3 frames. Hard stops only for heavy blur and a fast-moving phone. Cut head or face halves the score; a joint cut costs a little and never blocks; thirds only rank shots. Why: multipliers cannot be averaged away (Tester's worry). Disagreed: Photographer (tilt penalty, cut for now).
8. **Closed eyes halve the score only when clearly seen** (also below 60% of that face's own best), ignored after 2 s of waiting. Motion blur blocks the firing frame. Why: the owner allows only two hard stops. Disagreed: Photographer (wants a full veto).
9. **Re-arm: a real pose or framing change re-arms at once; an unchanged scene repeats after 4 s, once more 15 s later, then stops.** "Change" is a new subject, centre moved 0.08, size by 20%, or a different fingerprint (over 10 bits). Never fires in background, Settings, under an alert or with storage full. Why: never fills Photos. Disagreed: Image engineer (4/8/16), iOS developer (4/30), Photographer (one retry at 15 s).
10. **Cut the "sharper moment earlier" chip and its frame memory.** Why: one less decision.
11. **Keep flip. Lenses become one "1×" chip that expands on tap, hidden while filling.** Why: hide what isn't needed. Disagreed: Everyday user (no lens chips).
12. **One original sound, for a new lock; the shutter keeps iOS's own.** Quiet, made in code, respects the silent switch, mixes with music, can be turned off. Success haptic once per new subject; tick on swipe, click on toggle, firm tap on shutter. Why: a custom shutter sound would double Apple's. Disagreed: Designer (wanted a shutter sound).
13. **Feel Lab: try and adjust every button, toggle, haptic, sound and spring, with reset.** Built after capture works. Disagreed: iOS developer (haptics, sounds, springs only).
14. **Debug off switch gives the plain camera, all analysis off.** Why: simpler than keeping the build 25 screen.
15. **Minimum iOS 26.** Why: the phone runs 27, so no fallback design.
16. **Testing gates.**
    - Probe Vision on the CI simulator first; fallback is results recorded on the macOS runner and replayed. A Vision failure fails, never skips.
    - One failing-then-passing test per diagnosed cause.
    - Replays, licences recorded: waist-up (three skin tones), full body, person with sign, edge building, mountain, moving person, low light, same scene twice; plus blur, cropped head, closed eyes, empty wall, box jitter.
    - Screenshots: camera (no subject, locked, filling, hint, dots, selected), hands-free on/off, saved, save failed, permissions denied, Settings, Debug, Feel Lab; main ones also with largest text and Reduce Motion.
    - Phone: at least 8 of 10 steady tries fire within 2 s (target about 1 s).
17. **Cut or deferred.** Releases 2–4; poses, composition guides, presets; third-party models; tilt check. Why: not Release 1.


## Biggest disagreements

- **Crop or marker?** Business wanted a composed photo; the team chose a marker. **Owner: the frame is the photo** (decision 4).
- **Blink and blur.** Photographer wants vetoes; the owner limits hard stops. Blur blocks; blinks delay.
- **Repeat shots.** Four timings proposed. Changes re-arm; a still scene stops after two repeats.
- **A or B.** Business found A too like the stock Camera. **Owner picked A** with B's hand-icon position and C's print-style vibe picker.

## Owner's decisions (2026-12-28)

- **Direction A, Clear Glass**, plus: hands-free hand icon right of the shutter (from B); C's
  photo-print vibe picker restyled to match A, kept for Release 2; ONE accent colour used only
  for lock, fill and hands-free on — 3 options to try in the Feel Lab; bigger dots or an easier
  swipe area.
- Decision 4 changed: the frame is the photo (above).
- Agreed as proposed: hands-free off at first then remembered; outline fill; closed eyes slow
  the shot instead of blocking it; repeat-shot rule; iOS 26 minimum; "sharper moment" chip cut.
- Huedini = ElevenLabs' web colour tool, not an iPhone app: only the inspiration for Release 3
  (one saved look across many photos).
- **Order:** prove auto-capture first. After the capture logic and basic screen: an early test
  build that logs why each shot did or didn't fire, with a Share button for that log. Stop for
  the owner's results. Then feel, sound and Feel Lab.

## Approvals

- Plan: approved by the owner (Direction A + changes above).
- **Early test build (build 30): approved by all four** — Everyday user, Photographer, Designer,
  Tester (reviews in discussion.md). Blocking fixes done before sending: Tester B1 (PHOTO line per
  photo in the shot log) and B2 (log header from the real formula); Designer: held frame in the
  accent. Also done: clear-log confirm, real pause causes, pause when inactive, repeat rule not
  keyed on track ids, lighter dimming.
- Owner (2026-12-28): the Photos framed-save integration test is **UNVERIFIED — needs a real
  iPhone** (skipped on CI, not passed). Until the owner confirms Edit → Revert on the phone, the
  full original of every framed photo is also kept in the app (Settings → Safety copies). Remove
  that once Revert is confirmed.
- Full Release 1 build: not yet approved. Saved for the next build:
  - Photographer: sideways crop aspect (4:3 photo / 5:4 frame when held sideways); blink timer
    from when eyes closed + wait ≤0.3 s for open eyes; "Move closer" without hands-free after 1 s;
    framed render as HEIC keeping the HDR gain map.
  - Tester: head cut judged from the face box for close shots; licensed real-photo replays through
    Vision (decision 16).
  - Everyday user: "Point at a person or thing" / "Move to shoot again" hints; clearer "Hold the
    phone still" vs "Wait for a still moment"; single "1×" lens chip.
  - Designer: polish pass (glide, lock haptic, fly-to-thumbnail, glass capsules, haptic map,
    Feel Lab, accent options), after the owner's results.
- **Pick › guide › lock (build 32+): approved by all four** — Everyday user and Designer on first
  review; Tester (5 blockers) and Photographer (2 blockers) after re-review of the fixes (reviews in
  discussion.md). Honest gaps for the owner: no "level" cue; leading lines and colour contrast not
  measured (brightness contrast only); tracking proven in simulation only. With a look-alike next
  to it, a subject that moves while hidden stays lost until you tap again (safe by design).
- **Build 40 sent to the owner** (pick › guide › lock): green, 146 of 147 tests passed, 1 skipped
  as UNVERIFIED (Photos framed save, needs a real iPhone). Tracking proven in simulation only.
- **Steps 1–3 overnight review:** Everyday user APPROVE · Tester APPROVE · Designer REJECT (Darkroom VoiceOver actions on a `.contain` container, DarkroomView.swift:62) · Photographer REJECT (no ΔE look-difference test).
- **Steps 1–3 re-review (builds 50–52): approved by all four.** Designer: APPROVE (VoiceOver
  `.combine`, labels never overlap). Photographer: APPROVE after Dusk/Bloom were softened on faces
  and exposure capped at ±0.5. Everyday user and Tester approved earlier. Tide stays −0.25
  (lead's call, backed by Designer: anything less fails the look-difference test).
- **Build A — Tester: REJECT:** doesn't compile (PhotoStore.swift:82/95 duplicate `library`;
  FindCamera.swift:542 `s.rects`), Manual can go dead or shoot by itself after an early Auto press
  (FindCamera.swift:49-56, :314, :679), and an Auto set can hang (angle step, heat, frame-driven
  timeouts). 18 items in discussion.md "Build A — Tester".
- Build A — Photographer: REJECT (relayed): kitchen headroom, blown light sources as subject/bonus, person + thing, stray leg.
- Build A — Everyday user: APPROVE (relayed).
- Build A — Designer: REJECT (relayed): shutter off-centre, zoomed pan flips page, tip truncates, library haptic.
- Build A — lead: all blockers above fixed in the next push; re-review requested before the owner gets it.
- Build A picker: Everyday user APPROVE (round 5). Photographer's remaining rows (hurried
  breakfast-br/tl, man-br) overruled per the brief (Everyday user wins disagreements); kept as
  known limits in the release note.
- Build 63 green (204 tests, 0 failures, 1 skipped = Photos framed-save test, UNVERIFIED, needs
  a real iPhone). Build A approvals (Everyday user, Designer, Tester; Photographer overruled on
  3 hurried rows) count from this build. Published as build-63.
- v5 Part 1 (lead): a detail is held back from first pick only by an UNCUT whole-subject frame
  scoring >= 0.45 (spec draft said 0.3). Replay: at 0.3 "breakfast" fell to a 0.47 whole view
  "cut by the view", worse than build 63's plate close-up (owner: worse than build 63 = failure).
  SPEC v5 updated. Tester's challenge noted.
- v5 Part 2: Tester APPROVE (round 2), Privacy APPROVE. Lead: same-scene reuse at <= 10 bits
  (was 15) so a turn to the next thing gets a fresh reading; key footer made honest. Kept the
  ban on "view/shot/area" in captions for now (loses "Sea view at dusk"; tester agrees).
  Open: Compare isn't counted in the call budget (one call per Gemini model per tap).
- v5 real detection (build 71, Mac Vision): first picks = build 63 on 34/34. Reviewers: Everyday
  user 26 yes / 8 no, Photographer 24 / 10. Lead applied photographer rules 1, 2, 4, 5 (no tight
  close-up or light first; whole view always offered and kept as a last way out; weak saliency
  boxes never anchor a pick; small figures in a landscape → the place). Rule 3 (rank wide by raw
  score) and the "splits the group" rule were tried and dropped: they changed elderly, market and
  messy_office for the worse. Local replay on the build-71 detections: 6 first picks change
  (beach, bed, breakfast, desk, livingroom, messyroom), all from "no" to the reviewers' choice.
  Still "no" in both builds: bench, family, man, messy_cake_cut (CI to confirm).
- Real-detection round 2 (build 73): Photographer 32/34 APPROVE (open: family, man); Everyday user
  33/34 APPROVE first picks (open: market; junk #2/#3 options). Round 3 (lead): the photographer's
  narrow rule 3 (a group crop that cuts someone short loses to a higher-scoring whole view) fixes
  family and nothing else; other options drop bright patches, specks blown up past 2×, close-ups
  that cut their subject, frames that drop a face, and a second close-up of the same thing.
  Not done: a waist-up option for "man" (needs a new frame type); market (both builds the same,
  photographer yes, everyday user no). Hand-drawn photo tests: first picks unchanged; hurried
  views: whole view first 20 of 136 (limit 20).
- Tester round 1 on the real-detection picker: REJECT (the "faces fit closer" whole view leaked
  into Auto's steps and the scene ideas; a strong close-up could be dropped for a frame ruled out
  later, leaving no pick). Fixed: the way-out whole view only in the picker's own pass
  (`candidates(wayOut:)`); the close-up rule checks the frames that can really be first; the
  always-offered whole view skips max 1 and near-duplicates. Tests added for each.
- Tester round 2: REJECT — the live picker (FindCamera.find) didn't use the way-out pass that
  options() and the replay tests use. Fixed: find() and the Mac detection tool now take the same
  path as options().
