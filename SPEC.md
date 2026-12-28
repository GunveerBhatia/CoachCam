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
