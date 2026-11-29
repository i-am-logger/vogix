# design-system v1 theme files → the vogix16 slots base00..base0F (V2A)
#
# The same translation as the Rust loader (src/theme/loader/design_system_v1.rs):
# a v1 file holds 16 role keys (background, danger, … foreground-bright) and a
# polarity; vogix keys every renderer on base00..base0F. Slots are copies, plus
# four levels as the design system's §4 defines them: a point on the straight
# Oklab line between two stored colours, gamut-mapped per CSS Color 4 §14.2.2
# and rounded half up to 8 bits (vogix-design-system scripts/vogix.py `level`,
# `mix`, `gamut_map`). Table: research/V2A.md and research/V2A-designer.md in
# the logger workspace. Nix has no float pow, so roots are Newton's method.
{ lib }:

let
  inherit (import ./color.nix { inherit lib; }) unitRgb;

  scales = [ "background" "danger" "success" "warning" "link" "highlight" "active" "foreground" ];
  roleKeys = lib.concatMap (s: [ s "${s}-bright" ]) scales;

  # Levels in the design system's default ±10 steps
  steps = 10;
  surface = 1;
  selection = -8;
  border = -2;
  heading = 5;

  # vogix16 slot ← design-system v1 (designer-myoslabs's pass)
  table = {
    base00 = { copy = "background"; };
    base01 = { scale = "background"; level = surface; };
    base02 = { scale = "active"; level = selection; };
    base03 = { copy = "background-bright"; };
    base04 = { scale = "foreground"; level = border; };
    base05 = { copy = "foreground"; };
    base06 = { scale = "foreground"; level = heading; };
    base07 = { copy = "foreground-bright"; };
    base08 = { copy = "success"; };
    base09 = { copy = "warning"; };
    # notice: no v1 role; vogix's own documented meaning is warning
    base0A = { copy = "warning"; };
    base0B = { copy = "danger"; };
    base0C = { copy = "active"; };
    base0D = { copy = "link"; };
    base0E = { copy = "highlight"; };
    # special: no v1 role and no room for a third text grey
    base0F = { copy = "foreground"; };
  };

  # ── numbers ──
  abs = x: if x < 0 then -x else x;
  sign = x: if x < 0 then -1.0 else 1.0;
  power = x: k: builtins.foldl' (acc: _: acc * x) 1.0 (lib.range 1 k);
  # a^(1/n) for a >= 0 by Newton's method, from above
  root = n: a:
    if a == 0.0 then 0.0
    else
      let step = y: ((n - 1) * y + a / (power y (n - 1))) / n;
      in builtins.foldl' (y: _: step y) (if a > 1.0 then a else 1.0) (lib.range 1 120);
  signedRoot = n: x: sign x * root n (abs x);

  # ── sRGB transfer ──
  # x^2.4 = (x^12)^(1/5); x^(1/2.4) = (x^5)^(1/12)
  toLinear = v:
    if abs v <= 0.04045 then v / 12.92
    else sign v * root 5 (power ((abs v + 0.055) / 1.055) 12);
  toEncoded = v:
    if abs v <= 0.0031308 then 12.92 * v
    else sign v * (1.055 * root 12 (power (abs v) 5) - 0.055);

  # ── Oklab (Ottosson) ──
  linearToOklab = r: g: b:
    let
      l = signedRoot 3 (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
      m = signedRoot 3 (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
      s = signedRoot 3 (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    in
    [
      (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s)
      (1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s)
      (0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    ];
  oklabToLinear = lab:
    let
      L = builtins.elemAt lab 0;
      a = builtins.elemAt lab 1;
      b = builtins.elemAt lab 2;
      l = power (L + 0.3963377774 * a + 0.2158037573 * b) 3;
      m = power (L - 0.1055613458 * a - 0.0638541728 * b) 3;
      s = power (L - 0.0894841775 * a - 1.2914855480 * b) 3;
    in
    [
      (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)
      (-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)
      (-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    ];
  hexToOklab = hex:
    let c = unitRgb hex;
    in linearToOklab (toLinear c.r) (toLinear c.g) (toLinear c.b);
  encoded = lab: map toEncoded (oklabToLinear lab);
  encodedToOklab = rgb: linearToOklab (toLinear (builtins.elemAt rgb 0)) (toLinear (builtins.elemAt rgb 1)) (toLinear (builtins.elemAt rgb 2));

  # ── gamut mapping (CSS Color 4 §14.2.2) ──
  jnd = 0.02;
  epsilon = 0.0001;
  inGamut = rgb: builtins.all (v: v >= -1.0e-6 && v <= 1.0 + 1.0e-6) rgb;
  clip = map (v: lib.max 0.0 (lib.min 1.0 v));
  deltaEok = x: y: root 2 (lib.foldl' (acc: i: acc + power (builtins.elemAt x i - builtins.elemAt y i) 2) 0.0 [ 0 1 2 ]);
  gamutMap = lab:
    let
      L = builtins.elemAt lab 0;
      a = builtins.elemAt lab 1;
      b = builtins.elemAt lab 2;
      C = root 2 (a * a + b * b);
      # the same hue at chroma c
      atChroma = c: if C == 0.0 then [ L 0.0 0.0 ] else [ L (a * c / C) (b * c / C) ];
      full = encoded lab;
      search = lo: hi: loInGamut: clipped:
        if hi - lo <= epsilon then clipped
        else
          let
            chroma = (lo + hi) / 2;
            current = atChroma chroma;
            rgb = encoded current;
          in
          if loInGamut && inGamut rgb then search chroma hi loInGamut clipped
          else
            let
              c = clip rgb;
              e = deltaEok (encodedToOklab c) current;
            in
            if e < jnd then
              (if jnd - e < epsilon then c else search chroma hi false c)
            else search lo chroma loInGamut c;
    in
    if L >= 1.0 then [ 1.0 1.0 1.0 ]
    else if L <= 0.0 then [ 0.0 0.0 0.0 ]
    else if inGamut full then clip full
    else if deltaEok (encodedToOklab (clip full)) lab < jnd then clip full
    else search 0.0 C true (clip full);

  byte = v: lib.max 0 (lib.min 255 (builtins.floor (v * 255 + 0.5)));
  hex2 = n: let h = lib.toLower (lib.toHexString n); in if builtins.stringLength h < 2 then "0${h}" else h;
  toHex = rgb: "#" + lib.concatMapStrings (v: hex2 (byte v)) rgb;

  # the point t (0..1) on the Oklab line from `from` toward `toward`; t = 0 and
  # t = 1 give the stored colours exactly
  mix = from: toward: t:
    if t == 0 then normalize from
    else if t == 1 then normalize toward
    else toHex (gamutMap (lib.zipListsWith (p: q: p + (q - p) * t) (hexToOklab from) (hexToOklab toward)));

  normalize = hex: "#" + lib.toLower (lib.removePrefix "#" hex);

  nearExtreme = { dark = "#000000"; light = "#ffffff"; };
  sunken = 0.5; # how far background[-n] runs toward the near extreme

  # Level j (-n..+n) of scale `name` (DS §4, scripts/vogix.py `level`): below 0
  # toward background, above 0 toward name-bright; background below 0 sinks
  # toward the polarity's near extreme, half way at -n.
  level = colors: name: j: n: polarity:
    if n < 1 || j < -n || j > n then throw "level ${toString j} of ±${toString n}"
    else if name == "background" && j < 0 then
      if nearExtreme ? ${toString polarity} then mix colors.background nearExtreme.${polarity} (sunken * -j / n)
      else throw "background[${toString j}] needs the palette's polarity, not ${toString polarity}"
    else mix colors.${name} (if j < 0 then colors.background else colors."${name}-bright") (abs j / (n * 1.0));

  slotOf = colors: source:
    if source ? copy then normalize colors.${source.copy}
    else level colors source.scale source.level steps null;

  # ── importing other schemes (DS §8; scripts/vogix.py derive_bright,
  # ends_through, import_base16) ──
  # Hue is kept by scaling a and b, so no trigonometry: (L, C) at the hue of
  # `lab`.
  chromaOf = lab: root 2 (power (builtins.elemAt lab 1) 2 + power (builtins.elemAt lab 2) 2);
  atLightnessChroma = lab: lightness: chroma:
    let c = chromaOf lab; in
    if c == 0.0 then [ lightness 0.0 0.0 ]
    else [ lightness (builtins.elemAt lab 1 * chroma / c) (builtins.elemAt lab 2 * chroma / c) ];
  oklabToHex = lab: toHex (gamutMap lab);
  relativeLuminance = hex:
    let c = unitRgb hex; in 0.2126 * toLinear c.r + 0.7152 * toLinear c.g + 0.0722 * toLinear c.b;
  contrast = x: y:
    let a = relativeLuminance x; b = relativeLuminance y; in
    (lib.max a b + 0.05) / (lib.min a b + 0.05);
  polarityOf = background: foreground:
    if builtins.elemAt (hexToOklab background) 0 < builtins.elemAt (hexToOklab foreground) 0 then "dark" else "light";
  extreme = polarity:
    if polarity == "dark" then 1.0
    else if polarity == "light" then 0.0
    else throw "polarity must be dark or light, not ${toString polarity}";
  brightFraction = 1.0 / 3.0;
  distinct = 2 * jnd;
  aaText = 4.5;
  placementSteps = 10;
  placementSolve = 64;

  # A bright for a colour that has only its normal. Dark: lightness a third
  # of the way to white. Light: for dL = 0.020 .. 0.050, (L - dL, C +
  # sqrt(0.04^2 - dL^2)), the first in gamut, darker in luminance and two JND
  # from the normal; else (L - 0.05, C).
  deriveBright = normal: polarity:
    let
      lab = hexToOklab normal;
      L = builtins.elemAt lab 0;
      C = chromaOf lab;
      y = relativeLuminance normal;
      attempt = i:
        let
          dl = i / 1000.0;
          candidate = atLightnessChroma lab (L - dl) (C + root 2 (lib.max 0.0 (distinct * distinct - dl * dl)));
          bright = oklabToHex candidate;
        in
        if inGamut (encoded candidate) && relativeLuminance bright < y && deltaEok (hexToOklab bright) lab >= distinct
        then bright else null;
      found = lib.findFirst (b: b != null) null (map attempt (lib.range 20 50));
    in
    if polarity == "light" then
      (if found != null then found else oklabToHex (atLightnessChroma lab (L - 50 / 1000.0) C))
    else oklabToHex (atLightnessChroma lab (L + (extreme polarity - L) * brightFraction) C);

  # The (normal, bright) of the scale on which `color` sits at fraction t of
  # the way from normal to bright.
  endsThrough = color: t: polarity:
    let
      lab = hexToOklab color;
      L = builtins.elemAt lab 0;
      C = chromaOf lab;
      target = extreme polarity;
      bisect = lo: hi: _:
        let
          mid = (lo + hi) / 2;
          lb = builtins.elemAt (hexToOklab (deriveBright (oklabToHex (atLightnessChroma lab mid C)) polarity)) 0;
        in
        if mid + t * (lb - mid) < L then [ mid hi ] else [ lo mid ];
      lightLow = builtins.elemAt
        (builtins.foldl' (range: step: bisect (builtins.elemAt range 0) (builtins.elemAt range 1) step)
          [ L (lib.min 1.0 (L + 0.06)) ]
          (lib.range 1 placementSolve)) 0;
      k = t * brightFraction;
      darkNormal = lib.max 0.0 (lib.min 1.0 ((L - target * k) / (1 - k)));
      darkBright = darkNormal + (target - darkNormal) * brightFraction;
      normal =
        if t == 0 then normalize color
        else oklabToHex (atLightnessChroma lab (if polarity == "light" then lightLow else darkNormal) C);
      bright =
        if t == 1 then normalize color
        else if polarity == "light" then deriveBright normal polarity
        else oklabToHex (atLightnessChroma lab darkBright C);
    in
    { inherit normal bright; };

  # base16 → a v1 palette: each role's level j along the base00..base07
  # lightness ruler (rounded half up to tenths), both ends built through it,
  # j lowered while the normal misses 4.5:1 on the background.
  importBase16 = colors:
    let
      c = lib.mapAttrs' (key: value: lib.nameValuePair (lib.toLower key) (normalize value)) colors;
      given = {
        background = c.base00;
        danger = c.base08;
        success = c.base0b;
        warning = c.base0a;
        link = c.base0d;
        highlight = c.base0e;
        active = c.base0c;
        foreground = c.base05;
      };
      polarity = polarityOf given.background given.foreground;
      l0 = builtins.elemAt (hexToOklab c.base00) 0;
      l7 = builtins.elemAt (hexToOklab c.base07) 0;
      place = role:
        let
          lightness = builtins.elemAt (hexToOklab given.${role}) 0;
          t = if l7 == l0 then 0.0 else lib.max 0.0 (lib.min 1.0 ((lightness - l0) / (l7 - l0)));
          guard = j:
            let ends = endsThrough given.${role} (j / (placementSteps * 1.0)) polarity; in
            if j == 0 || contrast ends.normal given.background >= aaText then ends // { level = j; }
            else guard (j - 1);
        in
        guard (builtins.floor (t * placementSteps + 0.5));
      placed = lib.genAttrs roles place;
    in
    {
      palette = {
        inherit (given) background foreground;
        background-bright = c.base03;
        foreground-bright = c.base07;
      }
      // lib.mapAttrs (_: p: p.normal) placed
      // lib.mapAttrs' (role: p: lib.nameValuePair "${role}-bright" p.bright) placed;
      levels = lib.mapAttrs (_: p: p.level) placed;
    };
  roles = [ "danger" "success" "warning" "link" "highlight" "active" ];

  # ── the levels theme.json carries (decisions/0247 A; MT1b3) ──
  # Every scale's levels -steps..+steps, carried beside the slots as
  # level_<scale>_<j + steps> and lifted into theme.json's `levels`.
  levelScales = [ "active" "background" "danger" "foreground" "highlight" "link" "success" "warning" ];
  levelKey = scale: j: "level_${scale}_${toString (j + steps)}";
  levelKeys = colors: polarity: lib.listToAttrs (lib.concatMap
    (scale: map (j: lib.nameValuePair (levelKey scale j) (level colors scale j steps polarity)) (lib.range (-steps) steps))
    levelScales);
  levelsDocument = colors: { inherit steps; }
    // lib.genAttrs levelScales (scale: map (j: colors.${levelKey scale j}) (lib.range (-steps) steps));
  # The v1 palette of each other scheme (DS §8): base24 and ANSI 16 carry their
  # brights; an old-format vogix16 table goes through base16 by its roles.
  fromBase24 = colors:
    let c = lib.mapAttrs' (key: value: lib.nameValuePair (lib.toLower key) (normalize value)) colors; in {
      background = c.base00;
      danger = c.base08;
      success = c.base0b;
      warning = c.base0a;
      link = c.base0d;
      highlight = c.base0e;
      active = c.base0c;
      foreground = c.base05;
      background-bright = c.base03;
      danger-bright = c.base12;
      success-bright = c.base14;
      warning-bright = c.base13;
      link-bright = c.base16;
      highlight-bright = c.base17;
      active-bright = c.base15;
      foreground-bright = c.base07;
    };
  fromAnsi16 = colors: lib.listToAttrs (lib.imap0
    (i: slot: lib.nameValuePair slot (normalize colors."color${lib.fixedWidthNumber 2 i}"))
    (scaleOrder ++ map (s: "${s}-bright") scaleOrder));
  scaleOrder = [ "background" "danger" "success" "warning" "link" "highlight" "active" "foreground" ];
  fromVogix16Roles = s: (importBase16 {
    base00 = s.background;
    base01 = s.background_surface;
    base02 = s.background_selection;
    base03 = s.foreground_comment;
    base04 = s.foreground_border;
    base05 = s.foreground_text;
    base06 = s.foreground_heading;
    base07 = s.foreground_bright;
    base08 = s.danger;
    base09 = s.notice;
    base0A = s.warning;
    base0B = s.success;
    base0C = s.active;
    base0D = s.link;
    base0E = s.highlight;
    base0F = s.special;
  }).palette;

in
{
  inherit roleKeys level deriveBright endsThrough importBase16 polarityOf levelKey levelKeys levelsDocument fromBase24 fromAnsi16 fromVogix16Roles;

  # The v1 role keys a colour table lacks; [ ] for a complete v1 file
  missingRoles = colors: builtins.filter (k: !(colors ? ${k})) roleKeys;

  # A complete v1 role table → { base00 … base0F }
  # Beside the 16 slots, the one selection colour active[-2] (SEL1): the root
  # mode's focused border and the workspace pill.
  toVogix16 = colors: lib.mapAttrs (_: slotOf colors) table // {
    selection = slotOf colors { scale = "active"; level = -2; };
  };
}
