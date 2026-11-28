{ lib, appLib, ... }:
# Blender (#90): an interface-theme preset, vogix.xml, in every Blender
# version's ~/.config/blender/<version>/scripts/presets/interface_theme/
# (the versions and the element structure stylix's blender target uses).
# The user loads it once in Preferences > Themes; Blender stores that choice
# in its own userpref.blend. The preset sets the widgets, the editor borders
# and the 3D view background from the roles.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  versions = [ "3.0" "3.1" "3.2" "3.3" "3.4" "3.5" "3.6" "4.0" "4.1" "4.2" "4.3" "4.4" "4.5" ];
  path = version: "${version}/scripts/presets/interface_theme/vogix.xml";
  widget = tag: s: ''
    <${tag}>
      <ThemeWidgetColors outline="${s.foreground_border}" inner="${s.background_surface}" inner_sel="${s.background_selection}" item="${s.active}" text="${s.foreground_text}" text_sel="${s.foreground_bright}"></ThemeWidgetColors>
    </${tag}>
  '';
  preset = s: ''
    <bpy>
      <Theme>
        <user_interface>
          <ThemeUserInterface editor_border="${s.background}" editor_outline="${s.foreground_border}">
    ${widget "wcol_regular" s}${widget "wcol_tool" s}${widget "wcol_toolbar_item" s}      </ThemeUserInterface>
        </user_interface>
        <view_3d>
          <ThemeView3D>
            <space>
              <ThemeSpaceGradient>
                <gradients>
                  <ThemeGradientColors background_type="SINGLE_COLOR" high_gradient="${s.background}" gradient="${s.background}"></ThemeGradientColors>
                </gradients>
              </ThemeSpaceGradient>
            </space>
          </ThemeView3D>
        </view_3d>
      </Theme>
    </bpy>
  '';
in
{
  files = map path versions;
  reloadMethod = { method = "none"; };
  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: { files = lib.genAttrs (map path versions) (_: preset (palette.semanticOf.${name} colors)); });
}
