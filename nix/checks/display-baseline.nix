# The display baseline (D1d): programs.vogix.desktop.display.baseline, a
# host's layout in my.hardware.display's shape, becomes Hyprland's monitor
# rules, which the display daemon takes as its Nix baseline after a reload.
{ pkgs
, homeManagerConfiguration
, module
}:
let
  inherit (pkgs) lib;
  hmConf = homeManagerConfiguration {
    inherit pkgs;
    modules = [
      module
      {
        home = {
          username = "t";
          homeDirectory = "/home/t";
          stateVersion = "24.11";
        };
        programs.vogix = {
          enable = true;
          appearance = {
            theme = "yoga";
            variant = "night";
            prebuiltThemes = [ "yoga" ];
          };
          desktop = {
            enable = true;
            display.baseline = {
              monitors = {
                dp-1 = {
                  make = "Dell Inc.";
                  model = "DELL U2720Q";
                  serial = "ABC123";
                  mode = { width = 3840; height = 2160; refresh = 59.997; };
                };
                hdmi-a-1 = { make = "Acme"; model = "Pro 27"; output = "HDMI-A-1"; };
              };
              layout = {
                dp-1 = {
                  position = { x = 0; y = 0; };
                  scale = 1.5;
                  transform.rotation = 90;
                };
                hdmi-a-1.enable = false;
              };
            };
          };
          enableDaemon = false;
        };
        wayland.windowManager.hyprland = {
          enable = true;
          package = null;
          portalPackage = null;
          configType = "lua";
        };
      }
    ];
  };
  want = [
    { output = "desc:Dell Inc. DELL U2720Q ABC123"; mode = "3840x2160@59.997"; position = "0x0"; scale = "1.5"; transform = 1; }
    { output = "HDMI-A-1"; disabled = true; }
  ];
  got = hmConf.config.wayland.windowManager.hyprland.settings.monitor or "missing";
  lua = hmConf.config.xdg.configFile."hypr/hyprland.lua".text or "";
in
assert lib.assertMsg (got == want)
  "display-baseline: Hyprland's monitor rules are ${builtins.toJSON got}, want ${builtins.toJSON want}";
assert lib.assertMsg (lib.hasInfix "hl.monitor({" lua)
  "display-baseline: hyprland.lua carries no hl.monitor call";
pkgs.runCommand "vogix-display-baseline" { } "touch $out"
