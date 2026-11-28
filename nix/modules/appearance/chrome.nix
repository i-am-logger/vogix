# Window chrome tokens (CH1): the only source of Hyprland's window radius, gaps
# and focus border. Each value is typed by its unit. These are logical px:
# Hyprland applies the monitor scale, and they don't follow font.size, so the
# window looks the same at every font size (designer-myoslabs, 2026-11-28).
# appearance's Hyprland projection, its option defaults and desktop.json's
# `chrome` read them. programs.vogix.appearance.* overrides them exactly.
{
  window.radius = { px = 8; };
  gap.inner = { px = 10; };
  gap.outer = { px = 10; };
  # The owner's approved 3 px border; its colour is the theme's (HB1, SEL1).
  border.focus = { px = 3; };
}
