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

  # The Liquid frame's bands at the 1080p reference (LFX17; the architect: written
  # for every look, classic never reads them). The shell's FrameGeometry and its
  # zones (Hyprland's reserved area) both read these, through Metrics.px.
  frame = {
    top = { px = 60; }; # concept.html:367 SNUG "wtop = 60"; :198 rails top 60
    bottom = { px = 76; }; # concept.html:367 SNUG "bot = 76"; :198 rails bottom 76
    side = { px = 132; }; # concept.html:43 ".A .rail { … width: 132px"; :367 "lx = 132"
    sidePadding = { px = 16; }; # concept.html:175 ".LQ .rail { … padding: 20px 16px 12px"
    # The side dock (FV4): the sidebar beside the rail, the game designer's
    # figure at the 1080p reference; the zones widen by it on a docked edge.
    dock = { px = 400; };
    # The bar form (FV17): an app docked in the bar, the game designer's figures
    # at 1080p (aca1/desk/accounts.js:197): on the deck 400 wide ending 70 before
    # its right end, 62 high; at a rail's foot 92 wide, 170 high, 6 above its
    # end; each centred in its band (FV21).
    bar = {
      deckWidth = { px = 400; };
      deckEnd = { px = 70; };
      railHeight = { px = 170; };
      railFoot = { px = 6; };
      deckHeight = { px = 62; };
      railWidth = { px = 92; };
    };
    # The app's pop-up over its bar form (FV19), the designer's figures: 420 by
    # 286, 14 from the bar.
    popup = {
      width = { px = 420; };
      height = { px = 286; };
      gap = { px = 14; };
    };
  };

  # Liquid (VDL5) overrides the frame: windows meet the bars and the frame, with
  # the prototype's spacing and radius (.build/game-designer-myoslabs/look/
  # concept.html b4f7b4995f7e, owner-confirmed). The 3 px border stays: a look
  # may change radius and gaps, not the owner's border (designer-myoslabs).
  liquid = {
    window.radius = { px = 16; }; # 50-look-options.md:120 "windows 16"; concept.html:44
    gap.inner = { px = 16; }; # concept.html:369 "const gap = 16"
    gap.outer = { px = 0; }; # concept.html:367 SNUG: "windows meet the frame"
  };
}
