# gtk.css has exactly one owner (#148), checked at evaluation: it throws
# while the check is instantiated, so `nix flake check --no-build` runs it.
#
# vogix writes <gtk dir>/vogix.css. GTK reads <gtk dir>/gtk.css, which Home
# Manager writes when its gtk module and that GTK version's sub-module are
# both on (home-manager modules/misc/gtk/gtk3.nix and gtk4.nix,
# `config = mkIf (cfg.enable && cfgN.enable)`); vogix writes it in every other
# case. For every way a profile can set Home Manager's gtk options, and for
# a home.stateVersion on each side of 26.05 (where gtk.theme stops reaching
# gtk.gtk4.theme), each themed GTK directory must have a gtk.css that:
#
# - exists: no owner means vogix.css is never read;
# - imports vogix.css exactly once: two owners merge their lines into one
#   file, so the import shows twice;
# - imports it after any theme stylesheet Home Manager imports, so the
#   theme's colours never override vogix's;
# - imports a theme stylesheet before it, unless Home Manager's GTK3
#   settings.ini already names the theme: a plain GTK3 or GTK4 app keeps
#   GTK's built-in colours under vogix.css alone, and takes vogix's only
#   through adw-gtk3's stylesheet (AP2/AP2b render checks, research/AP2.md in
#   the logger workspace).
{ pkgs
, home-manager
, self
}:

let
  inherit (pkgs) lib;

  gtkDirectories = [ "gtk-3.0" "gtk-4.0" ];

  # The ways a profile can set Home Manager's gtk options.
  homeManagerGtkSettings = {
    gtkModuleOff = { gtk.enable = false; };
    gtkModuleOn = { gtk.enable = true; };
    gtkModuleOnGtk3Off = { gtk.enable = true; gtk.gtk3.enable = false; };
    gtkModuleOnGtk4Off = { gtk.enable = true; gtk.gtk4.enable = false; };
  };

  # Either side of Home Manager's 26.05 change to gtk.gtk4.theme's default.
  stateVersions = {
    beforeGtk4ThemeChange = "25.11";
    fromGtk4ThemeChange = "26.05";
  };

  homeDirectory = "/home/gtk";
  # A theme stylesheet Home Manager imports lives in a theme package.
  themeStylesheetMarker = "/share/themes/";
  vogixImport = directory:
    ''@import url("file://${homeDirectory}/.config/${directory}/vogix.css");'';

  profile = gtkSettings: stateVersion: (home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      self.homeManagerModules.default
      gtkSettings
      {
        home = {
          username = "gtk";
          inherit homeDirectory stateVersion;
        };
        programs.vogix = {
          enable = true;
          appearance = {
            theme = "yoga";
            variant = "night";
            prebuiltThemes = [ "yoga" ];
          };
          enableDaemon = false;
        };
      }
    ];
  }).config;

  occurrences = needle: text: builtins.length (lib.splitString needle text) - 1;

  # The failures for one profile and one GTK directory; empty when it holds.
  failuresOf = caseName: config: directory:
    let
      file = config.xdg.configFile."${directory}/gtk.css" or null;
      present = file != null && file.enable && file.text != null;
      inherit (file) text;
      imports = occurrences (vogixImport directory) text;
      beforeVogix = builtins.head (lib.splitString (vogixImport directory) text);
      themeFirst = !(lib.hasInfix themeStylesheetMarker text)
        || lib.hasInfix themeStylesheetMarker beforeVogix;
      where = "${caseName}: ${directory}/gtk.css";
      # GTK3 under Home Manager's gtk module gets the theme from settings.ini
      # (gtk-theme-name); every other gtk.css must import it itself.
      needsThemeImport = directory == "gtk-4.0" || !(config.gtk.enable && config.gtk.gtk3.enable);
    in
    if !present then [ "${where} has no owner, so vogix.css is never read" ]
    else lib.optional (imports != 1) "${where} imports vogix.css ${toString imports} times, not once:\n${text}"
      ++ lib.optional (imports == 1 && !themeFirst) "${where} imports a theme stylesheet after vogix.css:\n${text}"
      ++ lib.optional (imports == 1 && needsThemeImport && !(lib.hasInfix themeStylesheetMarker beforeVogix))
      "${where} imports no theme stylesheet before vogix.css, so a plain GTK app keeps GTK's own colours:\n${text}";

  cases = lib.concatLists (lib.mapAttrsToList
    (settingsName: gtkSettings: lib.mapAttrsToList
      (versionName: stateVersion: {
        name = "${settingsName}, ${versionName}";
        config = profile gtkSettings stateVersion;
      })
      stateVersions)
    homeManagerGtkSettings);

  failures = lib.concatMap
    (case: lib.concatMap (failuresOf case.name case.config) gtkDirectories)
    cases;

  caseCount = toString (builtins.length cases * builtins.length gtkDirectories);
in
assert failures == [ ]
  || throw "gtk.css one owner: ${toString (builtins.length failures)} of ${caseCount} failed:\n${lib.concatStringsSep "\n" failures}";
pkgs.runCommand "vogix-gtk-css-owner" { } ''
  echo "gtk.css has one owner in all ${caseCount} cases"
  touch $out
''
