# iOS developer, round 1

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
