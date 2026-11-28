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
in
{
  inherit roleKeys level;

  # The v1 role keys a colour table lacks; [ ] for a complete v1 file
  missingRoles = colors: builtins.filter (k: !(colors ? ${k})) roleKeys;

  # A complete v1 role table → { base00 … base0F }
  # Beside the 16 slots, the one selection colour active[-2] (SEL1): the root
  # mode's focused border and the workspace pill.
  toVogix16 = colors: lib.mapAttrs (_: slotOf colors) table // {
    selection = slotOf colors { scale = "active"; level = -2; };
  };
}
