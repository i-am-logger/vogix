# desktop-smoke screenshot goldens

`scale-<scale>/<edge>-<name>.png` for every bar name (desktop-smoke.nix's `shotWidgets` = every plugin layout and
variant name) on each bar edge it may sit on, at each of `shotScales` (QT_SCALE_FACTOR 1 = 1080p, the lowest vogix
supports, and 1.25), on Qt's software renderer. The run's inputs are fixed: the geometry feed's fixtures, a fixed
audio frame, the clock pinned through Vogix.Time (2026-01-01 12:34:56), and memory read from a fixed meminfo file
(SysStat.meminfoPath). desktop-smoke fails when a shot differs from its golden by any pixel (decoded RGBA), or when
the two sets differ. A deliberate visual change copies the run's `$out/shots/` tree here in the same commit.
