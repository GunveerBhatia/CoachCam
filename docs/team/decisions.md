# Klarity Release 1: decisions

Date: 2026-12-28. Numbers are starting points, tuned by replay and phone logs. No "Disagreed" means nobody did.

1. **Hands-free is off for a new user, then remembered.** Why: a surprise shot feels broken.
2. **Control: a small hand icon, top-left.** Outlined is off; filled plus a ring on the shutter is on; "Hands-free on/off" shows briefly on tap; VoiceOver says "Hands-free". Why: "Auto" reads like the old mode switch. Disagreed: Business (B's coral button).
3. **The outline fills clockwise, only with hands-free on, and drains gently on a miss.** After 2 s, one short hint under the frame: "Hold still" ("Step back" if a head is cut). Why: a bottom bar looks like a slider.
4. **The frame marks the shot's subject and is not a crop; the full photo is saved.** One rounded white outline, thicker than A's mock-up, with a soft dark edge; no dimming outside. Why: nothing is thrown away. Disagreed: Business (frame should compose the saved photo).
5. **Shots: both, person, object; the first always includes the person.** One frame, up to 2 dots, none for a single shot. "Interesting" means Vision text, foreground mask or saliency outside the person, 1–40% of the picture, stable 5 of 8 frames. "Both" only if they fit well together. If unsure, no dot. No added model. Why: a wrong one is worse than none.
6. **Gestures.** Horizontal drag of 40 pt or more (or a dot tap) changes shot, ignored during and just after a pinch; order freezes while touching. Tap a thing to select it, tap empty space to release. A held frame looks different. If the subject leaves for over 1 s, release; never jump silently to another person. The first time dots appear, the frame nudges once. Swipes and taps never delay or fire the shutter.
7. **Capture score: adopt the image engineer's.** (0.40 phone + 0.35 sharpness + 0.25 subject stillness) × framing × eyes. Fill in 0.6 s at 0.7 or more, drain below; lock in 3 frames. Hard stops only for heavy blur and a fast-moving phone. Cut head or face halves the score; a joint cut costs a little and never blocks; thirds only rank shots. Why: multipliers cannot be averaged away (Tester's worry). Disagreed: Photographer (tilt penalty, cut for now).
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

**Direction recommendation to the owner:** the team majority (6 of 7) picks **A, Clear Glass**; Business picks B. Changes wanted: hand icon instead of the "Auto" pill; thicker outline with a dark edge; fill on the outline, no bottom bar; quicker glide (about 0.35 s, slight bounce); glass only on floating buttons; larger vibe thumbnails. **You pick.**

**Check with the owner:** decision 4 (full photo saved, no crop); which "Huedini" app you mean.

## Biggest disagreements

- **Crop or marker?** Business wants a composed photo; Photographer rejects a marker that looks like a crop. Marker, full photo saved.
- **Blink and blur.** Photographer wants vetoes; the owner limits hard stops. Blur blocks; blinks delay.
- **Repeat shots.** Four timings proposed. Changes re-arm; a still scene stops after two repeats.
- **A or B.** Business finds A too like the stock Camera. A keeps the photo loudest; you decide.

## Approvals

- Everyday user: plan: pending owner's direction pick; build: not yet
- Photographer: plan: pending owner's direction pick; build: not yet
- Designer: plan: pending owner's direction pick; build: not yet
- Tester: plan: pending owner's direction pick; build: not yet
