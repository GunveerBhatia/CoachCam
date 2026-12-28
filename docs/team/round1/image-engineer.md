# Image engineer — round 1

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
