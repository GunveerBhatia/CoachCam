# Release 1 — One smart camera: plan (waiting for the owner's direction pick)

Decisions: docs/team/decisions.md. Each step = its own commit; build stays green throughout.

1. **Tests first.** One failing test per diagnosed cause (docs/team/autocapture-diagnosis.md),
   plus negatives: closed eyes, blur, cropped head, empty wall, still-scene repeats.
2. **Capture logic.** Readiness score × framing × eyes; meter that fills/drains; hard stops
   only for heavy blur and fast phone; re-arm rule (change → now; still scene 4 s, 15 s, stop);
   speed from the smoothed box relative to its size; sharpness vs the same subject's own best;
   3-frame first lock. Tests go green.
3. **Shot options.** Picker returns up to 3 shots (both / person / object, person first);
   "interesting" = Vision text + foreground mask + saliency outside the person, stable, sized.
   Selection by tap, release by tap on empty space or after 1 s gone.
4. **Screen** in the chosen direction: remove Auto/Guide switch, pill, dashed choices, Whole
   scene chip, sharper-moment chip and frame memory. Add hand icon (off by default, remembered),
   one outlined frame that glides and locks, outline fill + one hint, dots + swipe, shutter →
   photo flies into thumbnail, 1× lens chip, flip. Display name "Klarity". Minimum iOS 26.
5. **Feel.** Haptic set (tick, click, firm tap, success once per new subject); one original lock
   sound made in code (.ambient, off switch in Settings); Reduce Motion, VoiceOver, largest text.
6. **Hidden screens.** Debug: "Release 1 smart camera" off switch (= plain camera), live score
   terms. Feel Lab: try/adjust every button, toggle, haptic, sound and spring, with reset.
7. **Proof on CI.** Probe Vision on the simulator (fallback: record on the macOS runner and
   replay); licensed replay set with sources/licences; simulator screenshots of every screen
   (also largest text + Reduce Motion) saved as artifacts; the four approvers review them.
8. **Hand-off.** Green build, build number, .ipa link, 5–8 step phone test (incl. 10 steady
   tries, ≥8 fire within 2 s), unfinished list, what only the iPhone proves. Then stop.
