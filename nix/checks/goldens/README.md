# desktop-smoke screenshot goldens

`scale-<scale>/<edge>-<widget>.png` for each widget in desktop-smoke.nix's `shotWidgets` on each bar edge it sits on,
at each of `shotScales` (QT_SCALE_FACTOR 1 = 1080p, the lowest supported, and 1.25), on Qt's software renderer,
with the clock pinned to 2026-01-01 12:34:56. desktop-smoke fails when a shot differs from its golden by any pixel (decoded
RGBA), or when the two sets differ. A deliberate visual change copies the run's `$out/shots/` tree here in
the same commit.
