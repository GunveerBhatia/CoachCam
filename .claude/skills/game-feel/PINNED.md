# Pinned copy

- Source: https://github.com/rshankras/claude-code-apple-skills, path `skills/design/game-feel` only
- Commit: 4ce46630557040c835baa49b6344de80e343f73f (2026-12-28)
- License: MIT (repository LICENSE copied here)
- Reviewed 2026-12-28 before adding: SKILL.md (allowed-tools: Read, Glob, Grep only),
  feedback-audit.md, haptic-design.md, sound-design.md. Guidance only: no scripts, no hidden
  characters, no network or credential instructions.
- Its links to sibling skills (design/animation-patterns, design/sf-symbols,
  generators/milestone-celebration, ios/accessibility-audit) are dead here on purpose:
  only game-feel was approved.
- It leans toward party games (room-scale audio). For Klarity, SPEC.md wins: sounds are short,
  quiet, respect the silent switch (AVAudioSession .ambient + .mixWithOthers) and can be
  turned off.
