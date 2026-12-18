## 0.1.0 (unreleased)

- Added a Linux Hare terminal with native Wayland xdg-shell, PTY command
  execution, UTF-8/VT parsing, 256 colors, truecolor and bounded history.
- Added cached FreeType rendering, Fontconfig fallback, two independently
  damaged shared-memory buffers and integer output scaling.
- Added xkb input, key repeat, selection, clipboard, application mouse
  reports, configurable appearance, CLI overrides and SIGUSR1 reload.
- Fixed broken UTF-8 recovery, zero-length history allocation and history
  loss on vertical shrink. Repaired wide characters after edits and added
  a visual bell. Reduced repeated fills in parser and scrolling.
- Added Hare tests, a private Weston smoke target, benchmark, manual,
  desktop entry and staged installation.
