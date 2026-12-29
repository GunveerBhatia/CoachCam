# Note: build 56

## 1. Install
**Build 56**: https://github.com/GunveerBhatia/CoachCam/releases/download/build-56/CoachCam.ipa
(iloader → Import IPA.) Build 53, the one you're testing, is unchanged.

## 2. What changed
CI is green on Xcode 27.2 with the iOS 27.2 SDK: 179 of 180 tests pass, and 1 is skipped as
"needs a real iPhone" (the Photos framed-save test: unverified, not passed). Nothing has been
tried on a phone.

- **The on-device model now gets the real image.** When frames are offered, the app takes one
  small colour picture of the camera view (about 768 px). It draws each candidate frame on it as
  a yellow box with a big number, and sends that picture plus the same frames in words. The
  model replies "number | label | tip": a 2–4 word label and a tip of at most 6 words. It never
  gives coordinates. This uses the iOS 27 `Attachment` image input, which I confirmed in the real
  SDK on CI rather than guessing.
  - **Plainly:** the build compiles and sends the image to the model. Whether the model really
    *looks* at it, and how good its picks are, only shows on your phone (iOS 27 with Apple
    Intelligence on). On iOS 26, or if the model refuses the image, it asks in words only, as
    before. The log says which.
- **Rules first, model second.** The rules' best frame shows at once and stays the fallback. The
  model can only move another frame to first place if you haven't moved since it was asked, the
  frames haven't changed, you haven't picked, and it answered within 6 s. Once you move, the
  frame never changes.
- **Comparison log.** Each answer adds a line (Options → Share log):
  `PICK rules #1 subject 2× (0.82) · model #2 "Red bike by wall" tip "Step left a little" · model 2.1 s, view 40 ms (image + words) · USED model's pick`.
  The last part says "agrees", "USED model's pick" or "kept rules (you moved / frames changed /
  you had picked / too late)".
- **Edited copies keep location and camera details** (date, GPS, make, model, lens, exposure),
  marked upright. A unit test checks it.
- **Darkroom follows real outlines.** Finished and committed before your new list said to skip
  it. Lifts and clarity follow Vision's person or subject outline; edge and shadow darkening
  stays off the person. It falls back to ovals when Vision finds nothing (the simulator finds
  nothing, so the screenshots still show ovals).
- **CI** now runs on GitHub's `xcode-27` runner. It has Xcode 27.0, 27.1, 27.2 (used) and a
  27.3 release candidate. Xcode 27.2 is stable, so no beta branch was needed.

## 3. Only your phone can show
- Whether the log says "image + words", how long the model takes, and whether its picks and
  labels beat the rules.
- The Darkroom outlines on real people (Vision masks need the Neural Engine).
- That an edited copy shows its location and camera in Photos.

## 4. Five-step test
1. Hold still on a scene with a person and something else for 3 s.
2. Options → Share log: look for `labels: on-device model (… available, takes images)` and the
   PICK lines.
3. Do it on 5 scenes and note where the model's pick (and label) was better or worse.
4. Edit a photo, Save, then in Photos swipe up on the copy: location and camera should show.
5. Darkroom on a portrait: the scribbles should follow the person's shape.

## 5. If it's bad
Stay on build 53. Build 50 is the earlier fallback.
