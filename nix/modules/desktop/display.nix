# The display baseline (D1d): the layout a host declares, in
# my.hardware.display's shape (what `vogix display export-nix` prints), and the
# Hyprland monitor rules it becomes. Hyprland's configured rules are the
# display daemon's Nix baseline: it snapshots them after a reload (C2),
# persists runtime changes over them and resets to them.
{ lib }:

let
  inherit (lib) mkOption types;

  degreesPerQuarterTurn = 90;
  # Hyprland's transform numbers 4-7 are 0-3 flipped.
  flippedTransform = 4;

  monitor = types.submodule {
    options = {
      make = mkOption { type = types.str; description = "The monitor's EDID make."; };
      model = mkOption { type = types.str; description = "The monitor's EDID model."; };
      serial = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The monitor's EDID serial; null when it reports none.";
      };
      output = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The connector it is bound to (e.g. HDMI-A-1); null matches it by make, model and serial.";
      };
      mode = mkOption {
        type = types.nullOr (types.submodule {
          options = {
            width = mkOption { type = types.ints.positive; description = "Width in pixels."; };
            height = mkOption { type = types.ints.positive; description = "Height in pixels."; };
            refresh = mkOption { type = types.numbers.positive; description = "Refresh rate in Hz."; };
          };
        });
        default = null;
        description = "The exact mode; null takes the monitor's preferred one.";
      };
    };
  };

  placement = types.submodule {
    options = {
      position = mkOption {
        type = types.either (types.enum [ "auto" ]) (types.submodule {
          options = {
            x = mkOption { type = types.int; description = "Left edge in layout pixels."; };
            y = mkOption { type = types.int; description = "Top edge in layout pixels."; };
          };
        });
        default = "auto";
        description = "Where the monitor sits in the layout, or \"auto\".";
      };
      scale = mkOption {
        type = types.nullOr types.numbers.positive;
        default = null;
        description = "The output scale; null lets Hyprland choose.";
      };
      transform = mkOption {
        type = types.submodule {
          options = {
            rotation = mkOption { type = types.enum [ 0 90 180 270 ]; default = 0; description = "Rotation in degrees."; };
            flipped = mkOption { type = types.bool; default = false; description = "Mirrored before rotating."; };
          };
        };
        default = { };
        description = "The output's rotation and flip.";
      };
      enable = mkOption { type = types.bool; default = true; description = "Whether the output is on."; };
    };
  };
in
{
  option = mkOption {
    description = "The desktop's displays.";
    default = { };
    type = types.submodule {
      options.baseline = mkOption {
        description = ''
          The host's declared display layout, in my.hardware.display's shape
          (what `vogix display export-nix` prints): monitors by name with their
          identity, and the layout of each. It becomes Hyprland's monitor rules,
          which the display daemon takes as its Nix baseline after a reload:
          runtime changes persist over it, and a reset returns to it.
        '';
        default = { };
        type = types.submodule {
          options = {
            monitors = mkOption {
              type = types.attrsOf monitor;
              default = { };
              description = "Each monitor's identity, by name.";
            };
            layout = mkOption {
              type = types.attrsOf placement;
              default = { };
              description = "Each named monitor's place, scale, transform and power.";
            };
          };
        };
      };
    };
  };

  # One `hl.monitor` rule per laid-out monitor, as the daemon writes its own.
  rules = baseline: lib.mapAttrsToList
    (name: place:
      let
        identity = baseline.monitors.${name} or (throw
          "programs.vogix.desktop.display.baseline: layout.${name} has no monitors.${name}");
        output =
          if identity.output != null then identity.output
          else "desc:${identity.make} ${identity.model}${lib.optionalString (identity.serial != null) " ${identity.serial}"}";
        number = builtins.toJSON;
      in
      if !place.enable then { inherit output; disabled = true; }
      else {
        inherit output;
        mode =
          if identity.mode == null then "preferred"
          else "${number identity.mode.width}x${number identity.mode.height}@${number identity.mode.refresh}";
        position =
          if place.position == "auto" then "auto"
          else "${number place.position.x}x${number place.position.y}";
        scale = if place.scale == null then "auto" else number place.scale;
        transform = place.transform.rotation / degreesPerQuarterTurn
          + (if place.transform.flipped then flippedTransform else 0);
      })
    baseline.layout;
}
