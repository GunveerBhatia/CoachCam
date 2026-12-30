# Klarity — Spec v5 plan (2026-12-30): understand the scene

> Owner brief of 2026-12-30. Overrides v4 below where they differ. Build 63 is the last good
> build (finds fast, freezes, Auto finishes): don't break it. Presets and Darkroom are paused
> (keep the code, no new work, nothing published for them).
> **Rule change approved by the owner:** an opt-in call to Google Gemini with the owner's own key
> is allowed (one ~768 px still, no metadata). Everything else stays on-device; Apple's model and
> the rules work with no key and offline.

Flow: **SEE** (camera + Vision) → **UNDERSTAND** (Gemini / Apple / rules) → **CHOOSE**
(ShotFinder places exact frames) → **GUIDE** (dots, aim) → **CAPTURE**. Log lines carry the tag.

## Part 1 — fixes from the build 63 test (own commit)
1. Auto dots: stop drawing pre-set dots while a set runs (they're stale and not tappable);
   the current target keeps its tracked place (camera engineer: FindOverlay draws frozen
   `optionMarks` while `aim == nil` between shots).
2. Distinct set: Sweep remembers each shot's frame; a step whose frame overlaps a taken one
   (IoU ≥ 0.5 and zoom ratio < 1.4) is skipped, never re-shot. The angle step shoots only after a
   real move. A set may end at 3.
3. No corners: "on its middle" means the subject centre sits in the frame's central half; such
   close-ups are barred from the first pick, the options and Auto's detail step. A close-up above
   1× is never first; nor a frame built on a weak "stands out" box (object, confidence < 0.5,
   touching 2+ view edges, or covering the view). The whole view is always one of the options.
   (Real-detection review, build 71: these were the 8 "wouldn't post" first picks.)
4. Hold still: log ready→trigger→exposure-done; clear "Hold still" when the exposure ends
   (didCapturePhoto), not after saving; trigger hold 0.3 → 0.15 s with the same gyro limit;
   pause between set shots 0.9 → 0.5 s; zoom ramp faster.
5. Auto hint: "Press once for a full set."
6. Log tags SEE / UNDERSTAND / CHOOSE / GUIDE / CAPTURE via `ShotLog.add(.stage, …)`.

## Part 2 — understand the scene
- `Shots/Understand/`: `SceneModel` (one list: Gemini 3.5 Flash-Lite `gemini-3.5-flash-lite`
  default, Gemini 3.8 Flash `gemini-3.8-flash` (thinking LOW, its minimum), Gemini Helium
  `gemini-helium`, Apple), `SceneReading` (caption, subject, action, setting, mustKeep, 3–4
  ideas: name, close/medium/wide, camera height, tip) + validator (banned generic words, lengths,
  ≥ 2 distances), `GeminiClient` (generateContent, key in header, JSON schema, thinking MINIMAL,
  media resolution MEDIUM, 2.5 s), `AppleSceneReader` (FoundationModels; image only, no
  PickerText words), `SceneUnderstanding` (Gemini → Apple → rules; first shown result frozen; late
  answers only logged), `KeyStore` (Keychain, this device only), `StillEncoder` (768 px JPEG, no
  metadata).
- `IdeaPlacer` (pure): each idea → a real ShotFinder frame (distance → lens/fill), never cutting a
  must-keep thing that detection can locate, angle (height/move) separate from lens. Ideas that
  can't be placed are dropped.
- UI: caption in the existing pill; selected dot's idea name + tip in the tip line; "Finding
  your shot" after 0.5 s of waiting. Options: "Shot ideas" model list, Compare. Settings: "Gemini
  (optional)" key field with plain errors ("Your Gemini key isn't working — using Apple's model").
  Notice ("sends a small still of the camera view to Google; on the free tier Google may use it")
  with Allow / Keep on this phone: in Settings right after a key is saved, in Shot ideas when a
  Gemini model is chosen with a key, and on the Settings switch. Never over the camera. No key:
  Gemini is skipped, Apple's model used, nothing shown.
- Gemini budget: one call in flight; ≥ 6 s between calls; same scene (fingerprint ≤ 15 of 64
  bits) within 60 s reuses the last reading; ≤ 10 calls/minute, ≤ 300/day (kept per date);
  over a cap Apple's model is used quietly (logged once); reset/look again/camera stop cancels
  the request.
- Compare: same still to every model, side-by-side caption, ideas, time; also logged.

## Testing
- Fake server (URLProtocol stub): slow, failed, offline, bad key, 429, garbled.
- Real detection: the 34 free test photos in colour (640 px, sources in SOURCES.md) run through
  the app's own Vision analysis on the simulator; the boxes are exported, and build 63's picker
  and the new picker are compared on them. A first pick worse than build 63 is a failure.
- Only the phone proves: camera, live Vision, Gemini speed on cellular, haptics, blur.

## Settled disagreements
- Default model: owner said Gemini 3.5 Flash-Lite (everyday user wanted Apple). Owner wins; with
  no key or consent it uses Apple and says so once.
- "Compare" is the model comparison the owner asked for (not a before/after toggle).
- Everyday user's wider cleanup (rename Manual, move Share log, Darkroom words) is logged for
  later, not done now: "don't rewrite working code just to tidy it".
- Photographer's rules (docs/team/discussion.md) drive IdeaPlacer and the corner rule.

# Klarity — Spec v4 (2026-12-29, overnight brief)

> **Source of truth. Overrides v3 below, CLAUDE.md and every earlier "stop and wait" rule.**
> v3 (below) still applies only where v4 says nothing. Decisions made while working alone
> are logged in `docs/DECISIONS.md`. The photo rules are in `docs/photo-playbook.md`.

## How to work (owner asleep, no questions)
- Never ask. Pick the simplest option that fits the goal; log it in docs/DECISIONS.md.
- Work in order. After each step: tests pass, build green, publish a numbered .ipa, continue.
  Never break the last good build.
- Stuck on one thing after 4 real attempts: simpler fallback, log it, move on.
- No Mac runner: re-run with longer waits, keep coding meanwhile.
- Commit and push often to the current branch. Don't merge to main, force push, delete
  releases, add paid services, or put keys or the owner's photos in this public repo.
- Photographer, Everyday User, Designer and Tester review each step; fix what they'd reject.
- Simulated results are not proof. Be honest about what only the iPhone can show.

## Product
Klarity: point the phone, do what it says, get a photo that looks professional. A first-time
user needs no explanation. One main action per screen.

## Look
Near-black, warm white, no accent colour, native iOS feel. Full-width 3:4 camera. Below it: one
tip line, Auto/Manual text switch, then last photo, shutter, options button (a drawer: coaching,
show the edit, grid, sounds, save only the best). Springy motion, light haptics, quiet original
sounds. The owner's clickable prototype: "Klarity sweep prototype" artifact. Third-party app
screenshots are for flow and speed only: never copy their name, icons, colours, wording or
filter names.

## Step 1: Find the shot (most effort)
Build 40 took 30+ s to lock (a new VNTrackObjectRequest on every zoom change). A target is a
PLACE IN THE SCENE plus a LENS, not a tracked object.
- Hold still and it looks by itself. Score many candidate frames, each exactly the size of a real
  lens view (1x, 2x, 4x, 8x) seen from the current view.
- Judge: clear subject, good light, clean background, nothing blocking, balance. Reject blur,
  cut-off heads, clutter, near-duplicates (playbook).
- Show the best frame plus dots for up to 3 other good shots. Tap a dot to switch. Tap anywhere
  to make your own.
- Short label (2–4 words) and one tip (≤ 6 words) from the on-device Foundation Model when
  available; it picks from numbered frames, never gives coordinates. Never wait for it. Never
  change the frame once the user starts moving. Everything works without it.
- Hold the target in place with motion sensors plus image matching. Re-check people a few times
  a second.
- Centre mark and thin dotted line. Zoom ONCE, smoothly, when close. Lined up: corner marks,
  click, haptic, "Ready".
- Manual NEVER shoots by itself. The shutter always works. What fills the screen is the photo.
- The picker is swappable (an online model can be compared later).
- Targets: frame within 1 s, Ready within 3 s, 8 of 10 tries. Log the time of every step;
  Share log button. Test image matching on real, freely licensed video with panning and zooming.

## Step 2: Auto
One press takes 3–4 truly different shots: wide, subject, detail, light. The user only moves
the phone; it guides, zooms, shoots, zooms out and points to the next. Fewer if the scene is
boring. Press again to stop. Kept together as one set. Setting: save all, or only the best.

## Step 3: Darkroom + presets
- Presets: 8 original looks, instant, no scribbles. Best fit first, adapted to the photo.
  Strength slider, hold for original.
- Darkroom (separate screen): finds light direction, subject, background, foreground; edits 3–5
  areas (calm bright spots, lift the subject, glow toward the light, deepen edges). Each edit is
  shown as a hand-drawn scribble with a short label over the REAL area, about 5 s, tap to skip.
  Refresh gives a clearly different edit; earlier ones stay reachable. Tap an area afterwards to
  turn that edit off. Before showing, compare with the original and pull back anything fake
  (skin colour, halos, crushed blacks, oversaturation). Test on several skin tones. Always keep
  the original.

## Step 4: Pass the phone (only if 1–3 are solid)
In the drawer: frame a shot and save it as the target; someone else follows the same guide to
that exact framing; it says Ready; they press.

## Don't build
Inspo/Recreate, themes, collages, voice, pose advice.

## Last hour
Stop adding. Fresh install in the simulator, try every button, review screenshots of every
screen, fix what looks off, remove anything half-finished.

## Morning note
1) the one build to install with a direct .ipa link; 2) what works, what's rough, what isn't
done; 3) what's unproven until tried on the phone; 4) a 5-step test; 5) the last stable build.

---

# Klarity — Spec v3 (2026-12-28)

> Source of truth. Wins over `docs/SPEC-v2.md` (Coach Cam v2) and `docs/SPEC-old.md`
> wherever they conflict. Sections 1–7 are the owner's brief, saved as given.
> "Still in force" at the end lists the v2 rules this brief doesn't replace.

The app is now "Klarity" (display name only; keep the bundle ID so it installs over the old one). It's just for me for now. Keep everything on-device, with no paid APIs, and keep the free Apple ID install.

PROMISE: point, shoot, and it already looks edited. Anyone can use it with no explanation.

## 1. TEAM
Create these roles in .claude/agents/. Use an agent team if it's available here so they can message each other. If not, use subagents that read and reply in docs/team/discussion.md.
- Product lead: owns scope, settles disagreements, cuts extras
- Everyday user: has never seen the app. Flags anything that needs explaining
- Photographer: judges framing, timing and edits
- Designer: keeps it minimal, consistent and satisfying
- iOS developer: simplest reliable code. The only one editing app code
- Image engineer: detection, masks and color. Proposes changes to the developer
- Tester: tries to break every build
- Business: asks why I'd use this over Framed, SCRL or Huedini

Each role gives its top 3 concerns and challenges at least one other role. Then the lead decides. User, Photographer, Designer and Tester must all approve before I get a build. They can reject anything cluttered, confusing or generic. Log decisions briefly.

## 2. DESIGN SKILLS
Review both for anything unsafe and tell me what you found. Then add them to .claude/skills/, pinned to these commits:
- github.com/umitozturk/swiftui-craft at ae4fe71
- github.com/rshankras/claude-code-apple-skills at 4ce4663, ONLY skills/design/game-feel

## 3. DESIGN BAR
As clear as the Chipotle app, as fluid as Instagram and TikTok. Learn from their clarity; don't copy their look.

Simple:
- One main action per screen. Hide any control that isn't needed right now.
- A new user takes a great photo within 5 seconds with no instructions.
- Use a smart default instead of a setting whenever possible.

Feel:
- Every tap responds instantly. Motion, haptic and sound land together.
- Springy, interruptible motion that follows my finger.
- A small matching set of haptics: light tick for swiping looks, soft click for toggles, firmer tap for the shutter, gentle success when the frame locks. Not on everything.
- Sounds are short, quiet and original, respect the silent switch, and can be turned off.
- Respect Reduce Motion, VoiceOver and large text.

Three signature moments. Make these exceptional and keep the rest quiet:
1. The frame gliding onto the subject and locking in
2. The shutter press, with the photo flying into the thumbnail
3. Swiping between vibes and watching the photo change live

Add a hidden "Feel Lab" screen where I can try and adjust each button, toggle, haptic and sound on my phone.

## 4. RELEASE 1: ONE SMART CAMERA (the only release to build now)
Remove the Auto/Guide switch. One camera:
- It quietly finds the best shot and shows ONE clean frame.
- If other good shots exist, show up to 2 small dots. Swipe to see them. No labels or lists.
- With a person plus something interesting (like a stop sign), the options are: both together, person only, object only. The first option always includes the person.
- Tapping anything selects it. Once selected, it stays selected as I move.
- The shutter always works instantly.
- A small hands-free icon makes it shoot by itself. Remember my choice.

Fix auto-capture. It outlines subjects but doesn't shoot. Confirm the causes with logs and tests. Likely ones:
- Composition.score gives 0.3 (needs 0.6) to subjects touching a frame edge, so waist-up portraits and tall buildings never fire. Only penalize bad cuts, like a cropped head.
- The duplicate check never expires, so the same scene never fires again. Expire it after a few seconds or when the pose or framing changes.
- Sharpness must reach 75% of the best of the last 2 seconds, but the measured area moves with the subject. Compare like with like.
- One failed frame resets the hold timer. Allow brief misses.
- Use a combined score instead of requiring every check. Hard stops only for heavy blur or a fast-moving phone.
- Target: a steady, clear subject is captured in about 1 second.
- Show progress by filling the outline. If it waits over 2 seconds, show one short hint, like "Hold still."

## 5. LATER RELEASES (plan for them, don't build yet)
Release 2, AUTO-EDIT. Edit by AREA, not one filter over everything:
- Find the subject, sky, foreground and light direction. Build soft masks.
- Darken and lower highlights away from the light. Raise exposure and add soft glow (negative dehaze) toward it. Deepen heavy foreground. Keep the eye on the subject.
- Adjust exposure, highlights, shadows, dehaze, clarity and warmth per area. No halos. Natural skin in every skin tone.
- Show 3 vibes made for that photo: Natural, Golden, Moody. Swipe to pick, one strength slider, hold to see the original. Always keep the original.
- Removing distractions is a separate tap, never automatic. Research on-device options and licenses first.

Release 3, THEME: take the look from one photo or a reference and match a whole set. Adapt to each photo's light instead of pasting the same values. Save themes.

Release 4, CREATE: seamless carousels, collages and Instagram stories from my edited photos, with original templates and constant autosave.

## 6. TEST BEFORE I DOWNLOAD
- Replay test photos and short clips through the real decision code: waist-up portrait, full body, person with sign, building at the edge, mountain, moving person, low light, same scene twice. Use images with a clear free license.
- Run the app in the iOS Simulator on GitHub Actions. The team reviews screenshots of every screen.
- Fix build errors until it's green.
- Say clearly what only a real iPhone can prove.

## 7. SHOW ME FIRST, THEN STOP
1. The team's biggest disagreements and final decisions
2. What you found in the two skills
3. The confirmed or likely reasons auto-capture isn't firing
4. Three clearly different visual directions, as images or a page I can open on my phone. Each shows the camera screen, vibe picker and a toggle
5. A short Release 1 plan

I'll pick a direction and approve. Then build Release 1 only and give me the build number, a direct .ipa link and a 5-8 step phone test.

---

## Still in force from v2 (not replaced by the brief above)
- iPhone 18 Pro Max, iOS 27; Windows PC, no Mac. Swift, SwiftUI, AVFoundation, Vision, Core Image, Metal if needed.
- No accounts, ads or tracking. Avoid entitlements that need a paid Apple account.
- Bundle ID `com.gunveer.coachcam` stays, so updates install over the old app.
- Builds come from GitHub Actions on a macOS runner; read failed logs and fix until green.
  Never say something works on the phone unless the owner tested it.
- Never lose a photo: save to the app first and confirm, copy to Photos, remove the app copy
  only after Photos confirms; keep it and allow retry on failure.
- The manual shutter is instant; analysis never blocks it. Check every camera feature is
  supported before enabling it (deliversPreviewSizedOutputBuffers crashed build 6).
- Zero shutter lag and responsive capture where supported; ~1 s of recent frames in memory
  only; faster shutter speeds with motion; slow analysis when the phone is hot.
- If unsure of an object's name, say "Object". Don't guess. (Release 1 shows no names at all.)
- Keep camera, detection, shot ranking, editing and layout in separate modules. Unit test
  stability, ranking, duplicate handling, subject lock and (later) crops and autosave.
- Clear errors, never fail silently. Hidden debug screen with launch time, shutter delay,
  dropped frames and a shareable log; each new release gets an off switch there until tested.
- Original names, icons, presets, templates, sounds. Don't copy other apps' branding or assets.
- Superseded from v2: the Auto/Guide switch, Guide's Detect/cues, the Shoot/Color/Layout tabs,
  24 presets in 6 groups, 3 crops after the shot (folded into later releases as the team decides).
