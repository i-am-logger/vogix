{ lib }:

# Shared utility functions for Vogix application modules
# These functions help with common color format conversions
#
# Note: All colors from themes should come with # prefix already.
# These functions handle removal of # when needed for specific formats.

{
  # Convert hex color to RGB format used by ripgrep and other tools
  # Input: "#RRGGBB"
  # Output: "0xRR,0xGG,0xBB"
  #
  # Example:
  #   hexToRgb "#FF5733" => "0xFF,0x57,0x33"
  hexToRgb = hex:
    let
      # Remove # prefix
      clean = lib.removePrefix "#" hex;
      # Extract RGB components
      r = builtins.substring 0 2 clean;
      g = builtins.substring 2 2 clean;
      b = builtins.substring 4 2 clean;
    in
    "0x${r},0x${g},0x${b}";

  # Remove # prefix from hex color (for formats that don't use it)
  # Input: "#RRGGBB"
  # Output: "RRGGBB"
  #
  # Example:
  #   stripHash "#FF5733" => "FF5733"
  stripHash = color: lib.removePrefix "#" color;

  # The first of `candidates` that reads at 4.5:1 (WCAG 1.4.3) on `bg`,
  # else the one that reads best. All colours "#rrggbb".
  #
  # Example:
  #   readableOn colors.active [ colors.background colors.foreground-bright ]
  readableOn = bg: candidates:
    let
      inherit (import ../lib/color.nix { inherit lib; }) contrast;
      readable = builtins.filter (c: contrast c bg >= 4.5) candidates;
      best = builtins.foldl' (a: c: if contrast c bg > contrast a bg then c else a) (builtins.head candidates) candidates;
    in
    if readable != [ ] then builtins.head readable else best;
}
