# Home Manager module for Vogix
#
# Provides:
# - Theme packages in ~/.local/share/vogix/themes/
# - App config symlinks pointing to ~/.local/state/vogix/current-theme/
# - Config file at ~/.local/state/vogix/config.toml
#
# Accepts scheme sources for theme import:
# - tintedSchemes: base16/base24 from tinted-theming/schemes
# - iterm2Schemes: ansi16 from iTerm2-Color-Schemes
# - vogix16Themes: vogix16 from vogix16-themes
{ tintedSchemes
, iterm2Schemes
, vogix16Themes
,
}:

{ config
, lib
, pkgs
, ...
}:

let
  inherit (lib)
    mkIf
    mkMerge
    nameValuePair
    listToAttrs
    flatten
    mapAttrsToList
    concatMapStringsSep
    concatStringsSep
    optionalString
    ;

  cfg = config.programs.vogix;
  acfg = cfg.appearance;

  # Import theme utilities
  themeUtils = import ./themes.nix {
    inherit
      lib
      tintedSchemes
      iterm2Schemes
      vogix16Themes
      ;
  };

  # Import vogix16-specific utilities
  vogix16Lib = import ../lib/vogix16.nix { inherit lib; };

  # The console palette mapping (templates/<scheme>/console.palette.vogix)
  consolePaletteLib = import ../lib/console-palette.nix { inherit lib; };

  # Import color utilities
  colorLib = import ../lib/colors.nix { inherit lib; };
  inherit (colorLib) hexToLuminance;

  # Import options module
  optionsModule = import ./options.nix { inherit lib pkgs; };

  # Import generators
  generators = import ./generators.nix { inherit lib pkgs; };
  inherit (generators) appGenerators availableApps isAppEnabled;

  # Import behavior module
  behaviorModule = import ../behavior { inherit lib pkgs; };
  behaviorCfg = cfg.behavior;
  behaviorDefaults = behaviorModule.defaults;


  # Merge all themes with user themes
  allThemes = themeUtils.mergeThemes acfg.themes;

  # Get selected theme colors for the color API
  selectedTheme = allThemes.${acfg.theme};
  selectedVariantName = selectedTheme.defaults.${acfg.variant} or acfg.variant;
  selectedColors = selectedTheme.variants.${selectedVariantName}.colors;

  # Themes staged into the store ahead of time. Every entry costs a derivation
  # per variant plus one per themed app inside it, so this is the difference
  # between a handful of builds and thousands. The selected theme is always
  # included -- the activation symlink points at it, so leaving it out would
  # produce a configuration that cannot start.
  prebuiltThemes =
    if acfg.prebuiltThemes == null then
      allThemes
    else
      lib.getAttrs
        (lib.unique ([ acfg.theme ] ++ (builtins.filter (n: allThemes ? ${n}) acfg.prebuiltThemes)))
        allThemes;

  # Generate theme packages
  themeVariantPackages = generators.mkThemeVariantPackages {
    inherit config cfg;
    allThemes = prebuiltThemes;
    inherit (cfg.appearance) extraBackgrounds;
  };

  # Apps that will be themed
  themedApps = builtins.filter (isAppEnabled config cfg) availableApps;

  # The reload methods config.toml accepts, checked at evaluation (OSC1a)
  reloadMethods = import ../lib/reload-methods.nix { inherit lib; };

  # The theme stylesheet each GTK version's gtk.css imports before vogix.css
  # when vogix writes it (AP2, AP2b)
  gtkThemes = {
    "gtk-3.0" = config.gtk.theme;
    "gtk-4.0" = config.gtk.gtk4.theme;
  };

  # Shell test that empties _vogix_palette (so the OSC push is skipped) in a
  # terminal whose palette a themed app writes: by TERM_PROGRAM, or
  # alacritty's own variable
  configThemedTerminal =
    let
      programs = lib.optional (builtins.elem "baud" themedApps) "baud"
        ++ lib.optional (builtins.elem "wezterm" themedApps) "WezTerm";
    in
    concatStringsSep "\n" (
      lib.optional (programs != [ ])
        ''case "''${TERM_PROGRAM:-}" in ${concatStringsSep "|" programs}) _vogix_palette= ;; esac''
      ++ lib.optional (builtins.elem "alacritty" themedApps)
        ''[ -n "''${ALACRITTY_WINDOW_ID:-}" ] && _vogix_palette=''
    );

  # Default theme-variant for initial current-theme symlink
  defaultThemeVariant = "${acfg.theme}-${themeUtils.getVariantName selectedTheme acfg.variant}";

  # Scheme source paths (pointing to /nix/store)
  schemeSources = {
    vogix16 = vogix16Themes;
    base16 = "${tintedSchemes}/base16";
    base24 = "${tintedSchemes}/base24";
    ansi16 = "${iterm2Schemes}/ansi16";
  };

  # Package templates into /nix/store
  templatesDir = builtins.path {
    path = ../../../templates;
    name = "vogix-templates-src";
  };
  templatesPackage = pkgs.runCommand "vogix-templates" { } ''
    mkdir -p $out
    cp -r ${templatesDir}/* $out/
  '';

  # Compute templates hash for cache invalidation.
  #
  # Derived from templatesDir, which is a `builtins.path`: its store path
  # already carries a NAR hash of the template sources, so this changes exactly
  # when a template changes and is stable otherwise. The runtime treats the
  # value as an opaque cache directory name (~/.cache/vogix/themes/<hash>/...)
  # and never recomputes it, so the digest only has to be stable, not to match
  # any particular formula.
  #
  # Reading it out of a derivation instead would be import-from-derivation,
  # which forces a build during evaluation. That breaks every consumer
  # evaluating on a store that does not already have the result -- notably
  # `nix flake check --no-build` in CI, where it fails with "path
  # '...-vogix-templates-hash.drv' is not valid".
  templatesHash = builtins.hashString "sha256" "${templatesDir}";

  # Generate themes section for config.toml
  themesSection = concatMapStringsSep "\n\n"
    (
      themeName:
      let
        theme = allThemes.${themeName};
        scheme = theme.scheme or "vogix16";
        inherit (theme) variants;
        variantNames = builtins.attrNames variants;

        variantLuminance =
          variantName:
          let
            inherit (variants.${variantName}) colors;
            bg = colors.base00 or colors.background or "#000000";
          in
          hexToLuminance bg;

        sortedVariants = builtins.sort (a: b: variantLuminance a > variantLuminance b) variantNames;
        variantOrder = variantName: lib.lists.findFirstIndex (v: v == variantName) 0 sortedVariants;

        variantDetails = lib.concatMapStringsSep "\n"
          (
            variantName:
            let
              variant = variants.${variantName};
              polarity = variant.polarity or "dark";
              order = variantOrder variantName;
            in
            "${variantName} = { polarity = \"${polarity}\", order = ${toString order} }"
          )
          variantNames;
      in
      ''
        [themes."${themeName}"]
        scheme = "${scheme}"
        variants = [${lib.concatMapStringsSep ", " (v: "\"${v}\"") variantNames}]
        ${variantDetails}''
    )
    (builtins.attrNames allThemes);

  # Generate apps section for config.toml with FULL paths
  appsSection = concatMapStringsSep "\n\n"
    (
      app:
      let
        appModule = appGenerators.${app} or null;
        # A multi-file app's first file stands for it as config_path
        configFileName =
          if appModule == null then "config"
          else if appModule ? files then builtins.head appModule.files
          else appModule.configFile or "config";
        themeFileName = if appModule != null then appModule.themeFile or null else null;
        reloadMethod =
          if appModule == null then null
          else if cfg.machineConsole && appModule.reloadWritesVtPalette or false then { method = "none"; }
          else appModule.reloadMethod or null;
        dataDir = if appModule != null then appModule.dataDir or null else null;
        # The app's directory under ~/.config: its name unless the module
        # names another (Vencord's is capitalised)
        configDirName = if appModule != null then appModule.configDir or app else app;
        # Full path to the config file symlink
        configPath =
          if dataDir != null
          then "${config.xdg.dataHome}/${dataDir}/${configFileName}"
          else "${config.xdg.configHome}/${configDirName}/${configFileName}";
        themeFilePath =
          if themeFileName != null then "${config.xdg.configHome}/${configDirName}/${themeFileName}" else null;
      in
      optionalString (appModule != null && reloadMethod != null) ''
        [apps."${app}"]
        config_path = "${configPath}"
        reload_method = "${reloadMethods.check app reloadMethod.method}"
        ${optionalString (themeFilePath != null) "theme_file_path = \"${themeFilePath}\""}
        ${optionalString (reloadMethod ? signal) "reload_signal = \"${reloadMethod.signal}\""}
        ${optionalString (reloadMethod ? process_name) "process_name = \"${reloadMethod.process_name}\""}
        ${optionalString (reloadMethod ? command) "reload_command = \"\"\"${reloadMethod.command}\"\"\""}''
    )
    themedApps;

  # User apply hooks section: [hooks."<name>"] tables the CLI runs on every
  # theme apply
  hooksSection = concatMapStringsSep "\n\n"
    (name: ''
      [hooks."${name}"]
      command = """${cfg.themeApply.${name}}"""'')
    (builtins.attrNames cfg.themeApply);

  # Shader config section
  shaderSection = optionalString cfg.appearance.shader.enable ''

    # Monochromatic screen shader (auto-generated from theme palette)
    [shader]
    enabled = true
    intensity = ${toString cfg.appearance.shader.intensity}
    brightness = ${toString cfg.appearance.shader.brightness}
    saturation = ${toString cfg.appearance.shader.saturation}
  '';

  # Generate full config.toml content
  configToml = ''
    # Vogix Theme Configuration
    # Auto-generated by home-manager module

    [default]
    theme = "${acfg.theme}"
    variant = "${themeUtils.getVariantName selectedTheme acfg.variant}"

    # Templates for runtime rendering
    [templates]
    path = "${templatesPackage}"
    hash = "${templatesHash}"

    # Theme source directories
    [theme_sources]
    vogix16 = "${schemeSources.vogix16}"
    base16 = "${schemeSources.base16}"
    base24 = "${schemeSources.base24}"
    ansi16 = "${schemeSources.ansi16}"
    ${shaderSection}
    ${themesSection}

    # Application reload methods
    ${appsSection}

    # User apply hooks
    ${hooksSection}
  '';

in
{
  imports = [
    ../hyprland.nix
  ];

  inherit (optionsModule) options;

  config = mkIf cfg.enable (mkMerge [
    # The theme.json contract is generated only for desktop users: with the
    # shell off, terminal-only profiles get no vogix-desktop/ in their theme
    # packages, no [apps."vogix-desktop"] reload entry and no
    # ~/.config/vogix-desktop symlink. Unconditional element (mkDefault, so a
    # user can still force the contract on without the shell).
    {
      programs.vogix."vogix-desktop".enable = lib.mkDefault cfg.desktop.enable;
    }

    # The desktop shell: desktop.json (the per-user layout/token contract),
    # the quickshell config registration, and the vogix-owned unit. The UNIT
    # NAME, the contract file paths and the `vogix desktop` verbs are the
    # v1→v2 seam: the Rust shell swaps ExecStart, nothing else moves.
    (mkIf cfg.desktop.enable (
      let
        desktopDefaults = import ../desktop/defaults.nix { };
        vogixDesktopQml =
          pkgs.vogix-desktop-qml or (pkgs.callPackage ../../packages/vogix-desktop-qml.nix { });
        vogixAuthQml =
          pkgs.vogix-auth-qml or (pkgs.callPackage ../../packages/vogix-auth-qml.nix { });

        # Defaults carry bare-slot shorthand; user tokens arrive complete
        # from the option type. Normalize AFTER the merge so the emitted
        # token shape is always { slot, alpha } — the praxis SlotMapping.
        normalizeToken = t:
          { alpha = 1.0; } // (if builtins.isString t then { slot = t; } else t);
        mergedSurfaces =
          lib.mapAttrs (_: lib.mapAttrs (_: normalizeToken))
            (lib.recursiveUpdate desktopDefaults.surfaces cfg.desktop.surfaces);

        # The plugin registry (V2 §2): every enabled plugin with its store
        # path, kinds, entry points and its user's settings and placement.
        # Trust is stamped here, never read from a manifest: these are all
        # first-party, from vogix's own tree. An override for an id vogix
        # ships no plugin for fails evaluation.
        shippedPlugins = (import ../desktop/plugins.nix).manifests;
        unknownPlugins = builtins.filter (id: !(shippedPlugins ? ${id})) (builtins.attrNames cfg.desktop.plugins);
        pluginOverride = id: cfg.desktop.plugins.${id} or { enable = true; settings = { }; placement = { section = null; group = null; }; };
        # Layout name → plugin id, variant names included (registry.nix).
        layoutPlugin = builtins.mapAttrs (_: w: w.plugin) (import ../desktop/registry.nix).widgets;
        # A bar that places a plugin turned off fails here, at evaluation,
        # naming where (P1C), not only when `vogix desktop check` builds the
        # document.
        placedOff = lib.concatMap
          (edge: lib.concatMap
            (section: map (name: "bars.${edge}.layout.${section}: '${name}' (${layoutPlugin.${name}})")
              (builtins.filter
                (name: layoutPlugin ? ${name} && !(pluginOverride layoutPlugin.${name}).enable)
                cfg.desktop.bars.${edge}.layout.${section}))
            [ "start" "center" "end" ])
          [ "top" "bottom" "left" "right" ];
        pluginEntries =
          if unknownPlugins != [ ] then
            throw "programs.vogix.desktop.plugins: no plugin with id ${lib.concatStringsSep ", " unknownPlugins} (vogix ships: ${lib.concatStringsSep ", " (builtins.attrNames shippedPlugins)})"
          else if placedOff != [ ] then
            throw "programs.vogix.desktop: a bar places a plugin that is off: ${lib.concatStringsSep "; " placedOff}"
          else
            map
              (id:
                let m = shippedPlugins.${id}; o = pluginOverride id; in {
                  inherit id;
                  inherit (m) layout kinds trust;
                  path = "${vogixDesktopQml}/plugins/${m.layout}";
                  entry = m.entryPoints;
                  orientation = m.barWidget.orientation or null;
                  inherit (o) settings placement;
                  # Each variant's layout name and the properties its widget takes
                  # (absent: the plugin has none and places by `layout`).
                } // lib.optionalAttrs (m.barWidget ? variants) {
                  inherit (m.barWidget) variants;
                })
              (builtins.filter (id: (pluginOverride id).enable) (builtins.attrNames shippedPlugins));

        desktopJson = builtins.toJSON {
          schema = 5;
          plugins = pluginEntries;
          # The apps he enabled (FV5), from their manifests; trust is stamped here.
          apps = map (m: m // { trust = "first-party"; }) ((import ../desktop/apps.nix { }).enabled cfg.desktop.apps);
          font = {
            inherit (cfg.desktop.font) family numbersFamily size;
            reference = desktopDefaults.tunedFontSize;
          };
          # A set size is "fixed", px used exactly; unset, the shipped size is
          # "tuned" and follows the type root (0241). Every key is always there.
          bars = lib.genAttrs [ "top" "bottom" "left" "right" ] (edge: {
            inherit (cfg.desktop.bars.${edge}) enable;
            sizing = if cfg.desktop.bars.${edge}.size == null then "tuned" else "fixed";
            size =
              if cfg.desktop.bars.${edge}.size == null then desktopDefaults.bars.${edge}.size
              else cfg.desktop.bars.${edge}.size;
            layout = { inherit (cfg.desktop.bars.${edge}.layout) start center end; };
          });
          # A name-sorted list of records, each with its name (schema 5, decisions/0236).
          custom = lib.mapAttrsToList
            (name: c: { inherit name; inherit (c) title command output interval watch stream onClick widest; })
            cfg.desktop.custom;
          meters = {
            spectrum = { inherit (cfg.desktop.meters.spectrum) enable bars; };
            vu = { inherit (cfg.desktop.meters.vu) floorDb; };
            inherit (cfg.desktop.meters) history sampleMs mounts thresholds;
          };
          notifications = {
            inherit (cfg.desktop.notifications) enable defaultTimeout feedLifetime groupWindow maxVisible appRules;
          };
          osd = { inherit (cfg.desktop.osd) enable timeout; };
          polkit = { inherit (cfg.desktop.polkit) enable; };
          lock = { inherit (cfg.desktop.lock) enable pamService; };
          background = { inherit (cfg.desktop.background) enable animate scanlines; };
          launcher = { inherit (cfg.desktop.launcher) enable modes menu; };
          power = { inherit (cfg.desktop.power) enable; };
          weather = { inherit (cfg.desktop.weather) enable location; };
          nightlight = { inherit (cfg.desktop.nightlight) temperature; };
          # A store path, so the sandboxed `vogix desktop check` reads it (SENS1v).
          sensors.manifest = if cfg.desktop.sensors.manifest == null then null else "${cfg.desktop.sensors.manifest}";
          # The window chrome Hyprland draws (CH1 tokens, the owner's override applied), for the shell (CH1b).
          chrome = (import ../appearance { inherit lib; }).resolveChrome acfg;
          # The desktop's look (VDL5), read by the shell as Config.look.
          inherit (acfg) look;
          idle = { inherit (cfg.desktop.idle) screensaver dim lock screenOff suspend; };
          surfaces = mergedSurfaces;
        };
        # The document as generated, and the copy home-manager links once
        # `vogix desktop check` has passed it, so a desktop.json the check
        # rejects fails the build before any shell loads it. The reload
        # trigger names the generated text, whose store path moves only
        # with its content (the checked copy's also moves with the vogix
        # package). A cross build cannot run the target's vogix and links
        # the document unchecked.
        desktopJsonText = pkgs.writeText "vogix-desktop.json" desktopJson;
        desktopJsonFile =
          if pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform then
            pkgs.runCommand "vogix-desktop.json" { } ''
              HOME=$TMPDIR ${cfg.package}/bin/vogix desktop check --config ${desktopJsonText}
              cp ${desktopJsonText} $out
            ''
          else desktopJsonText;

        # The programs the shell spawns BY NAME, each gated on the surface
        # that uses it. They ride the unit's PATH rather than the user's
        # profile. Clients of the host's own daemons and drivers (hyprctl,
        # pw-record, tailscale, systemctl, nvidia-smi) come with them and
        # must match them, so the host provides those.
        desktopRuntime =
          let
            d = cfg.desktop;
            launcherMode = mode: d.launcher.enable && d.launcher.modes.${mode}.enable;
          in
          [
            cfg.package # vogix: theme steppers, idle and power verbs, pickers
            pkgs.libnotify # notify-send: battery alerts, reminders, reboot notice
            pkgs.brightnessctl # the brightness slider and OSD
            pkgs.hyprsunset # night light
            pkgs.power-profiles-daemon # powerprofilesctl: the power panel's profile row
            pkgs.dbus # dbus-monitor, dbus-send: NetworkBackend waits for NetworkManager
            pkgs.util-linux # setsid: a custom cell's command runs as a process group of its own
          ]
          ++ lib.optional d.meters.spectrum.enable pkgs.cava
          ++ lib.optional d.weather.enable pkgs.wttrbar
          ++ lib.optional d.launcher.enable pkgs.wl-clipboard # wl-copy: every mode's copy action
          ++ lib.optionals (launcherMode "files") [ pkgs.fd pkgs.xdg-utils ]
          ++ lib.optional (launcherMode "calc") pkgs.libqalculate # qalc
          ++ lib.optional (launcherMode "clipboard") pkgs.cliphist;

        # Runs its arguments with the shell's runtime appended to PATH —
        # after the session's own entries, so a host's copy of a tool wins.
        desktopEnv = pkgs.writeShellScript "vogix-desktop-env" ''
          PATH="''${PATH:+$PATH:}${lib.makeBinPath desktopRuntime}"
          export PATH
          exec "$@"
        '';
      in
      {
        # A `custom/<name>` placement must name a defined custom cell, and a
        # cell's name must stay one path segment of that placement. (Which
        # bar a registry widget may sit on is the layout options' own type.)
        assertions =
          let
            barWidgets = edge:
              let l = cfg.desktop.bars.${edge}.layout; in l.start ++ l.center ++ l.end;
            placedCustom = lib.unique (map (lib.removePrefix "custom/")
              (builtins.filter (lib.hasPrefix "custom/")
                (lib.concatMap barWidgets [ "top" "bottom" "left" "right" ])));
            undefinedCustom = builtins.filter (n: !(cfg.desktop.custom ? ${n})) placedCustom;
            badCustomNames = builtins.filter (n: builtins.match "[A-Za-z0-9_-]+" n == null)
              (builtins.attrNames cfg.desktop.custom);
          in
          [
            {
              assertion = undefinedCustom == [ ];
              message = "programs.vogix.desktop.bars: ${lib.concatMapStringsSep ", " (n: "custom/${n}") undefinedCustom} placed, but programs.vogix.desktop.custom defines no such cell.";
            }
            {
              assertion = badCustomNames == [ ];
              message = "programs.vogix.desktop.custom: ${lib.concatStringsSep ", " badCustomNames}: a custom cell name may hold only letters, digits, '-' and '_'.";
            }
          ];

        home.file.".local/state/vogix/desktop.json".source = desktopJsonFile;
        # decorations.focusBrackets is kept so existing configurations still
        # evaluate; the overlay is gone (SH1: focus is Hyprland's border).
        warnings = lib.optional cfg.desktop.decorations.focusBrackets
          "programs.vogix.desktop.decorations.focusBrackets is deprecated and does nothing: the focused window is shown by Hyprland's border, coloured by the theme's roles.";

        # Registers the QML tree as the `vogix` quickshell config
        # (~/.config/quickshell/vogix → the package), so `qs -c vogix`
        # resolves it. HM's own unit machinery stays off — the unit below is
        # the contract, and its name must survive the v2 swap.
        programs.quickshell = {
          enable = true;
          configs.vogix = lib.mkDefault "${vogixDesktopQml}";
          systemd.enable = false;
        };

        # The place seam's directories (FV4): the shell writes place/<app>.json
        # and the app host answers placed/<app>.json, both under the runtime dir.
        systemd.user.tmpfiles.rules = [
          "d %t/vogix/place 0700 - - -"
          "d %t/vogix/placed 0700 - - -"
        ];

        systemd.user.services.vogix-desktop = {
          Unit = {
            Description = "Vogix Desktop Shell (bar, notifications, lock surfaces)";
            # When PipeWire starts in the same transaction, the shell starts
            # after it and its first connection finds the daemon instead of
            # racing it. Ordering only: a PipeWire that comes later is still
            # picked up (QS_PIPEWIRE_IMMEDIATE_RECONNECT below).
            After = [ "graphical-session.target" "pipewire.service" "vogix-auth.service" ];
            # F4y: vogix-auth first, so its state file exists when the shell
            # starts watching it.
            Wants = [ "vogix-auth.service" ];
            PartOf = [ "graphical-session.target" ];
            # Qt exits via _exit() on a lost Wayland connection (GPU reset);
            # cap the restart loop like vogix-input does.
            StartLimitBurst = 3;
            StartLimitIntervalSec = 30;
            # A desktop.json-only change reloads in place (sd-switch): the
            # shell re-reads its contract files, MainPID unchanged. The
            # store-symlink swap is invisible to file watchers, which is
            # also why the watcher is disabled outright below.
            X-Reload-Triggers = [ "${desktopJsonText}" ];
            # A QML change is a new process, not a reload — the engine never
            # re-reads loaded components. Without this, a rebuild that only
            # touches the QML package leaves the OLD shell running.
            X-Restart-Triggers = [ "${vogixDesktopQml}" ];
            # A switch never stops the running shell: the session lock lives in
            # it. The activation step below asks the shell to restart itself,
            # at once when unlocked, else right after the unlock (F4t). A
            # desktop.json-only change still reloads (sd-switch's reload_eq
            # comes before the switch method; research/F4t.md).
            X-SwitchMethod = "keep-old";
          };

          Service = {
            Type = "simple";
            # Without --no-detailed-logs quickshell formats and writes every
            # internal DEBUG record for the whole session (desktop.detailedLogs).
            ExecStart = "${desktopEnv} ${config.programs.quickshell.package}/bin/qs -n -c vogix"
              + lib.optionalString (!cfg.desktop.detailedLogs) " --no-detailed-logs";
            ExecReload = "${cfg.package}/bin/vogix desktop reload";
            Restart = "on-failure";
            RestartSec = 2;
            # Exit status 75 is the shell asking for a fresh process (a
            # backend quickshell binds once per process came up late, see
            # NetworkBackend.qml): a clean exit that is always restarted.
            SuccessExitStatus = 75;
            RestartForceExitStatus = 75;
            Environment = [
              "QS_DISABLE_FILE_WATCHER=1"
              "QS_NO_RELOAD_POPUP=1"
              # A PipeWire that is not up yet when the shell starts is waited
              # for (quickshell watches the runtime dir for its socket)
              # instead of leaving the VU meters, audio panels and taps
              # without PipeWire for the whole session.
              "QS_PIPEWIRE_IMMEDIATE_RECONNECT=1"
              "RUST_LOG=vogix=${cfg.logLevel}"
              # Video backgrounds import QtMultimedia, which quickshell's own
              # Qt env doesn't carry; same-nixpkgs module dir, loaded lazily
              # (the VideoLayer Loader), so a missing backend never crashes
              # the shell.
              "QML_IMPORT_PATH=${pkgs.qt6.qtmultimedia}/${pkgs.qt6.qtbase.qtQmlPrefix}"
            ];
          };

          Install = {
            WantedBy = [ "graphical-session.target" ];
          };
        };

        # The lock hook: systemd-lock-handler (enabled by vogix's NixOS
        # module) translates logind's lock/sleep signals into the user
        # lock.target / sleep.target; this oneshot engages the shell's lock
        # BEFORE either proceeds, and --wait-secure means suspend cannot race
        # ahead of an uncovered output.
        # vogix-auth (decision 0239): the session lock in its own quickshell
        # config, process and unit. The shell asks it to lock through the verb
        # and reads its state file; a shell restart never touches the lock.
        xdg.configFile."vogix-auth/expected".text = "${vogixAuthQml}";
        systemd.user.services.vogix-auth = {
          Unit = {
            Description = "Vogix session lock (vogix-auth)";
            After = [ "graphical-session.target" ];
            PartOf = [ "graphical-session.target" ];
            # P6: a switch keeps the running lock (sd-switch 0.6.4,
            # src/lib.rs:300-302); a new version starts after the next unlock.
            X-SwitchMethod = "keep-old";
          };
          Service = {
            Type = "simple";
            ExecStart = "${desktopEnv} ${config.programs.quickshell.package}/bin/qs -n -p ${vogixAuthQml} --no-detailed-logs";
            Restart = "on-failure";
            RestartSec = 2;
            # P9: the state file is 0600 in a 0700 directory.
            UMask = "0077";
            RuntimeDirectory = "vogix-auth";
            RuntimeDirectoryMode = "0700";
            # F4y (f4x finding 1): the directory outlives a restart, so the
            # shell's watch on the state file is never dropped.
            RuntimeDirectoryPreserve = "yes";
            Environment = [ "QS_DISABLE_FILE_WATCHER=1" "QS_NO_RELOAD_POPUP=1" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        # The unit that runs an enabled app (FV9): defined only when an app is
        # enabled; the place writer starts vogix-app@<id>.service.
        systemd.user.services."vogix-app@" = lib.mkIf (cfg.desktop.apps != [ ]) ((import ../desktop/apps.nix { }).unit {
          inherit desktopEnv;
          qs = "${config.programs.quickshell.package}/bin/qs";
          qml = "${vogixDesktopQml}";
        });

        # The accounts app's one source (ACC1): the only writer of
        # $XDG_RUNTIME_DIR/vogix/accounts.json (0600, by rename), woken by inotify
        # on the account folders. It reads no ledger, pane or credential.
        systemd.user.services.vogix-accounts = lib.mkIf (lib.elem "accounts" cfg.desktop.apps) {
          Unit = {
            Description = "Vogix accounts readings";
            PartOf = [ "graphical-session.target" ];
          };
          Service = {
            Type = "simple";
            ExecStart = "${cfg.accounts.package}/bin/vogix-accountsd";
            Restart = "on-failure";
            RestartSec = 2;
            UMask = "0077";
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        systemd.user.services.vogix-lock = lib.mkIf cfg.desktop.lock.enable {
          Unit = {
            Description = "Vogix session lock (locks before lock.target/sleep.target)";
            PartOf = [ "lock.target" "sleep.target" ];
            Before = [ "lock.target" "sleep.target" ];
          };

          Service = {
            Type = "oneshot";
            ExecStart = "${cfg.package}/bin/vogix desktop lock --wait-secure 4";
          };

          Install = {
            WantedBy = [ "lock.target" "sleep.target" ];
          };
        };
      }
    ))

    # Behavior: generate the hyprland config
    # Note: always active when vogix is enabled (no separate mkIf on behaviorCfg
    # to avoid infinite recursion between config definition and evaluation)
    {
      # Merge defaults into behavior config
      programs.vogix.behavior = {
        keybindings = lib.mkDefault behaviorDefaults.keybindings;
        modes = {
          app = lib.mkDefault behaviorDefaults.modes.app;

          # Mode border colors are NOT baked here any more: modeColors is a
          # slot table (behavior/defaults.nix) and the ENGINE resolves the
          # hex from the CURRENT theme at runtime — a theme switch recolors
          # the mode cue without a rebuild.
        };

        # Generated outputs for downstream consumption
        generatedHyprland = behaviorModule.mkHyprlandConfig behaviorCfg;
      };
    }

    {
      # Install vogix binary
      home.packages = [ cfg.package ];

      # Expose semantic color API for application modules
      programs.vogix.colors = vogix16Lib.semanticColors selectedColors;

      # The selected variant's VT palette, for the NixOS console.colors
      programs.vogix.consolePalette = consolePaletteLib.palette (selectedTheme.scheme or "vogix16") selectedColors;

      # Greeter runtime follow: ride the existing post-switch apply hook
      # (warn-only by design — a broken greeter sync never fails a theme
      # switch). The verb copies theme.json + the current background into
      # /var/lib/vogix/greeter for the SDDM theme's XHR read.
      programs.vogix.themeApply = lib.mkMerge [
        (lib.mkIf cfg.greeter.sync {
          greeter = "${cfg.package}/bin/vogix greeter sync";
        })
        # Desktop light/dark preference: the portal's appearance color-scheme
        # reads this key. vogix-theme-restore's `vogix theme refresh` reruns
        # the hook at every graphical session start, so no activation seed.
        (lib.mkIf cfg.colorScheme.enable {
          color-scheme = "${pkgs.dconf}/bin/dconf write /org/gnome/desktop/interface/color-scheme \"'prefer-{{polarity}}'\"";
        })
      ];

      # Create theme symlinks in ~/.local/share/vogix/themes/
      xdg.dataFile = lib.mkMerge [
        # Theme variant symlinks
        (listToAttrs (
          flatten (
            mapAttrsToList
              (
                themeName: variants:
                  mapAttrsToList
                    (
                      variantName: pkg:
                        nameValuePair "vogix/themes/${themeName}-${variantName}" {
                          source = pkg;
                        }
                    )
                    variants
              )
              themeVariantPackages
          )
        ))

      ];

      # Create state directory, config.toml, current-theme symlink, and app config symlinks via activation
      # We use activation instead of xdg.configFile to avoid conflicts with programs.*.enable
      # keep-old left the old shell running through a unit change: ask it to
      # restart itself. A change confined to desktop.json was a reload (F4t).
      home.activation.vogixDesktopRestart = lib.mkIf cfg.desktop.enable (lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
        # Activation runs on home-manager's fixed PATH, which has neither the
        # shell's qs (its IPC) nor systemctl (F4u, seen in the VM).
        PATH="${lib.makeBinPath [ config.programs.quickshell.package pkgs.systemd ]}:$PATH"
        unit=.config/systemd/user/vogix-desktop.service
        if [ -n "''${oldGenPath:-}" ] && [ -e "$oldGenPath/home-files/$unit" ] \
          && ! cmp -s <(grep -v '^X-Reload-Triggers=' "$oldGenPath/home-files/$unit") \
                      <(grep -v '^X-Reload-Triggers=' "$newGenPath/home-files/$unit") \
          && ${pkgs.systemd}/bin/systemctl --user is-active -q vogix-desktop.service; then
          run ${cfg.package}/bin/vogix desktop restart
        fi
      '');

      home.activation.vogixSetup = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        # Create state directory
        $DRY_RUN_CMD mkdir -p "${config.xdg.stateHome}/vogix"

        # Generate config.toml in state directory
        $DRY_RUN_CMD cat > "${config.xdg.stateHome}/vogix/config.toml" << 'VOGIX_CONFIG_EOF'
        ${configToml}
        VOGIX_CONFIG_EOF
        $VERBOSE_ECHO "Generated config.toml at ${config.xdg.stateHome}/vogix/config.toml"

        # The current-theme link (AWR7, the architect's rule): created on the
        # default when missing; moved to a changed default only while it still
        # points at the default activation applied last (recorded in
        # default-theme); anything else is the user's own pick and stays.
        _currentLink="${config.xdg.stateHome}/vogix/current-theme"
        _defaultTarget="${config.xdg.dataHome}/vogix/themes/${defaultThemeVariant}"
        _defaultRecord="${config.xdg.stateHome}/vogix/default-theme"
        _appliedDefault=""
        if [ -f "$_defaultRecord" ]; then _appliedDefault="$(cat "$_defaultRecord")"; fi

        if [ ! -L "$_currentLink" ]; then
          $DRY_RUN_CMD ln -sfT "$_defaultTarget" "$_currentLink"
          $VERBOSE_ECHO "Created initial current-theme symlink: $_currentLink -> $_defaultTarget"
        elif [ -n "$_appliedDefault" ] && [ "$_appliedDefault" != "$_defaultTarget" ] \
          && [ "$(readlink "$_currentLink")" = "$_appliedDefault" ]; then
          $DRY_RUN_CMD ln -sfT "$_defaultTarget" "$_currentLink"
          $VERBOSE_ECHO "The default moved: $_currentLink -> $_defaultTarget (was $_appliedDefault)"
        fi
        if [ -z "''${DRY_RUN_CMD:-}" ]; then printf '%s\n' "$_defaultTarget" > "$_defaultRecord"; fi

        # Create app config symlinks
        # These point to ~/.local/state/vogix/current-theme/{app}/{config}
        ${concatMapStringsSep "\n" (
          app:
          let
            appModule = appGenerators.${app} or null;
            configFileName = if appModule != null then appModule.configFile or "config" else "config";
            themeFileName = if appModule != null then appModule.themeFile or null else null;
            # Some apps store configs in ~/.local/share instead of ~/.config
            dataDir = if appModule != null then appModule.dataDir or null else null;
            configDir = if dataDir != null
              then "${config.xdg.dataHome}/${dataDir}"
              else "${config.xdg.configHome}/${if appModule != null then appModule.configDir or app else app}";
            stateDir = "${config.xdg.stateHome}/vogix/current-theme/${app}";
            # A multi-file app (baud) names every file it generates
            appFiles = if appModule != null then appModule.files or null else null;
          in
          if appFiles != null then
            concatMapStringsSep "\n"
              (path: ''
                # Setup ${app}: ${path}
                $DRY_RUN_CMD mkdir -p "$(dirname "${configDir}/${path}")"
                _appFile="${configDir}/${path}"
                if [ -L "$_appFile" ] || [ ! -e "$_appFile" ]; then
                  $DRY_RUN_CMD ln -sfT "${stateDir}/${path}" "$_appFile"
                  $VERBOSE_ECHO "Created symlink: $_appFile -> ${stateDir}/${path}"
                fi
              '')
              appFiles
          else
          ''
            # Setup ${app}
            $DRY_RUN_CMD mkdir -p "${configDir}"

            # Config file symlink
            _configFile="${configDir}/${configFileName}"
            # A nested configFile (fish themes/vogix.theme) needs its own parent
            $DRY_RUN_CMD mkdir -p "$(dirname "$_configFile")"
            _configTarget="${stateDir}/${configFileName}"
            if [ -L "$_configFile" ] || [ ! -e "$_configFile" ]; then
              $DRY_RUN_CMD ln -sfT "$_configTarget" "$_configFile"
              $VERBOSE_ECHO "Created symlink: $_configFile -> $_configTarget"
            fi
            ${optionalString (themeFileName != null) ''

              # Theme file symlink (may be in a subdirectory like themes/vogix.tmTheme)
              _themeFile="${configDir}/${themeFileName}"
              _themeTarget="${stateDir}/${themeFileName}"
              _themeDir="$(dirname "$_themeFile")"
              $DRY_RUN_CMD mkdir -p "$_themeDir"
              if [ -L "$_themeFile" ] || [ ! -e "$_themeFile" ]; then
                $DRY_RUN_CMD ln -sfT "$_themeTarget" "$_themeFile"
                $VERBOSE_ECHO "Created symlink: $_themeFile -> $_themeTarget"
              fi
            ''}
          ''
        ) themedApps}
      '';
    }

    # Discord through Vesktop (#48): with the user's programs.vesktop on,
    # turn vogix's theme on. A plain list definition, not mkDefault: it joins
    # the user's own enabledThemes instead of losing to them, and
    # vogix.vesktop.enable = false turns it off.
    (mkIf (lib.elem "vesktop" themedApps && config.programs.vesktop.enable) {
      programs.vesktop.vencord.settings.enabledThemes = [ "vogix.theme.css" ];
    })

    # GTK and Qt system-wide (#148). Home Manager owns gtk.css and
    # qt5ct.conf/qt6ct.conf; vogix owns only the files they import, so each
    # file has one owner. All mkDefault (mkBefore for the css import, so a
    # user's own extraCss still has the last word).
    # Home Manager's gtk module stays the user's choice (it writes dconf,
    # which needs programs.dconf on the host). Home Manager writes a GTK
    # version's gtk.css only with its gtk module and that version's
    # sub-module both on (gtk3.nix/gtk4.nix `mkIf (cfg.enable && cfgN.enable)`);
    # then it owns gtk.css and imports vogix.css. In every other case vogix
    # writes gtk.css as only that import, so the file always has exactly one
    # owner (checks.gtk-css-owner). It imports that version's theme
    # stylesheet first (gtk.theme for GTK3, gtk.gtk4.theme for GTK4), as Home
    # Manager does for GTK4: a plain GTK3 or GTK4 app takes vogix's colours
    # only through adw-gtk3's stylesheet (AP2, AP2b).
    {
      xdg.configFile = lib.mkMerge (lib.mapAttrsToList
        (dir: homeManagerWritesIt: mkIf (lib.elem dir themedApps && !homeManagerWritesIt) {
          "${dir}/gtk.css".text =
            let theme = gtkThemes.${dir}; in
            lib.optionalString (theme != null && theme.package != null)
              (
                ''@import url("file://${theme.package}/share/themes/${theme.name}/${dir}/gtk.css");'' + "\n"
              )
            + ''@import url("file://${config.xdg.configHome}/${dir}/vogix.css");'' + "\n";
        })
        {
          "gtk-3.0" = config.gtk.enable && config.gtk.gtk3.enable;
          "gtk-4.0" = config.gtk.enable && config.gtk.gtk4.enable;
        });
    }
    # bash (#34): LS_COLORS by role through Home Manager's dircolors
    # (lib/dircolors.nix). vogix's palette push themes the ANSI colours these
    # codes name, so no switch rewrites them. Home Manager sets GNU's own codes
    # at mkDefault, so vogix's keys sit one step above it and below a plain
    # definition: the user's own keys still win.
    (mkIf (config.programs.bash.enable or false) (
      let aboveHomeManagerDefaults = 900;
      in {
        programs.dircolors = {
          enable = lib.mkDefault true;
          settings = lib.mapAttrs (_: lib.mkOverride aboveHomeManagerDefaults) (import ../lib/dircolors.nix { inherit lib; });
        };
      }
    ))
    # lazygit (#9): LG_CONFIG_FILE lists vogix.yml before the user's
    # config.yml (lazygit merges them in order, field by field), so the user's
    # keys win. lazygit needs every listed file, so an empty config.yml is made
    # when none exists, never overwritten. A user-set LG_CONFIG_FILE wins, with
    # a warning. Shells already open keep their old environment until login.
    (mkIf (lib.elem "lazygit" themedApps && (config.programs.lazygit.enable or false)) (
      let
        lazygitDirectory = "${config.xdg.configHome}/lazygit";
        lazygitFiles = "${lazygitDirectory}/vogix.yml,${lazygitDirectory}/config.yml";
      in
      {
        home.sessionVariables.LG_CONFIG_FILE = lib.mkDefault lazygitFiles;
        warnings = lib.optional (config.home.sessionVariables.LG_CONFIG_FILE != lazygitFiles)
          "vogix can't theme lazygit: LG_CONFIG_FILE is set";
        home.activation.vogixLazygitConfig = lib.hm.dag.entryAfter [ "linkGeneration" ]
          ((import ../lib/lazygit-config-file.nix).ensure lazygitDirectory);
        home.activation.vogixLazygitConfigRelease = mkIf (config.programs.lazygit.settings != { })
          (lib.hm.dag.entryBefore [ "checkLinkTargets" ] ((import ../lib/lazygit-config-file.nix).release lazygitDirectory));
      }
    ))
    # fzf (#38): fzf reads FZF_DEFAULT_OPTS_FILE before Home Manager's
    # FZF_DEFAULT_OPTS, so the user's own colours still win.
    (mkIf (lib.elem "fzf" themedApps) {
      home.sessionVariables.FZF_DEFAULT_OPTS_FILE = lib.mkDefault "${config.xdg.configHome}/fzf/vogix-colors";
    })
    # Starship (#15): Home Manager's STARSHIP_CONFIG points at vogix's merged
    # file (the user's settings + the palette) and its own file there is off,
    # so the file has one owner. A configPath the user set wins, with a warning.
    (mkIf (lib.elem "starship" themedApps && (config.programs.starship.enable or false)) (
      let vogixStarship = "${config.xdg.configHome}/starship/starship.toml";
      in {
        programs.starship.configPath = lib.mkDefault vogixStarship;
        home.file.${vogixStarship}.enable = lib.mkDefault false;
        warnings = lib.optional (config.programs.starship.configPath != vogixStarship)
          "vogix can't theme starship: programs.starship.configPath is set";
      }
    ))
    # fish (#33): Home Manager owns config.fish; every interactive fish picks
    # the vogix theme first, so the user's own later lines win.
    (mkIf (lib.elem "fish" themedApps && (config.programs.fish.enable or false)) {
      programs.fish.interactiveShellInit = lib.mkBefore "fish_config theme choose vogix";
    })
    # tmux (AP14b): Home Manager owns tmux.conf; it sources vogix.conf after
    # its settings and plugins and before the user's own extraConfig lines.
    (mkIf (lib.elem "tmux" themedApps && config.programs.tmux.enable) {
      programs.tmux.extraConfig = lib.mkBefore ''source-file -q "${config.xdg.configHome}/tmux/vogix.conf"'';
    })
    # No file vogix links at activation may also be a Home Manager target (HX2):
    # one of them would replace the other's link, and the next switch exits 4.
    {
      assertions =
        let
          home = "${config.home.homeDirectory}/";
          linked = lib.concatMap
            (app:
              let
                m = appGenerators.${app} or null;
                dir = if m == null then app else m.configDir or app;
                inConfig = file: lib.removePrefix home "${config.xdg.configHome}/${dir}/${file}";
              in
              if m == null || m ? dataDir then [ ]
              else map inConfig (m.files or ([ (m.configFile or "config") ] ++ lib.optional (m ? themeFile) m.themeFile)))
            themedApps;
          targets = lib.mapAttrsToList (_: f: f.target) (lib.filterAttrs (_: f: f.enable) config.home.file);
          both = builtins.filter (path: lib.elem path targets) linked;
        in
        [{
          assertion = both == [ ];
          message = "vogix links ${lib.concatStringsSep ", " both} at activation, which Home Manager also writes: one owner per file (HX2).";
        }];
    }
    # Helix (HX2): Home Manager owns config.toml; it names the vogix theme.
    (mkIf (lib.elem "helix" themedApps && config.programs.helix.enable) {
      programs.helix.settings.theme = lib.mkDefault "vogix";
    })
    # Liquid's type scale (VDL14): Inter, as a package, under look liquid.
    (mkIf (acfg.look == "liquid") {
      home.packages = (import ../appearance { inherit lib; }).fontPackages pkgs;
      fonts.fontconfig.enable = lib.mkDefault true;
      # Words in Inter (desktop/Vogix/lib/type.js's family), by mkDefault, so a
      # family he sets wins; the greeter keeps its own (desktop.font.greeterFamily).
      programs.vogix.desktop.font.family = lib.mkDefault "Inter";
      # Numbers stay mono (gdl21 readouts, LFX27).
      programs.vogix.desktop.font.numbersFamily = lib.mkDefault "JetBrains Mono";
    })
    # zathura and mpv (AP8): Home Manager owns zathurarc and mpv.conf; each
    # includes vogix's file (zathura before the user's extraConfig; mpv through
    # programs.mpv.includes, which Home Manager writes after the user's config,
    # then the user's own values for vogix's four keys, so the user's keys win).
    (mkIf (lib.elem "zathura" themedApps && config.programs.zathura.enable) {
      programs.zathura.extraConfig = lib.mkBefore "include vogix";
    })
    (mkIf (lib.elem "mpv" themedApps && config.programs.mpv.enable) (
      let
        # The user's own values for vogix.conf's keys, in Home Manager's mpv.conf
        # form (%length%value, a list as repeated keys), read back after vogix's.
        userColors = lib.filterAttrs
          (key: _: lib.elem key [ "osd-color" "osd-outline-color" "osd-back-color" "background-color" ])
          config.programs.mpv.config;
        mpvValue = value:
          let rendered = if builtins.isBool value then (if value then "yes" else "no") else toString value;
          in "%${toString (builtins.stringLength rendered)}%${rendered}";
      in
      {
        programs.mpv.includes = [ "${config.xdg.configHome}/mpv/vogix.conf" ]
          ++ lib.optional (userColors != { }) "${config.xdg.configHome}/mpv/user-colors.conf";
        xdg.configFile."mpv/user-colors.conf" = mkIf (userColors != { }) {
          text = lib.generators.toKeyValue
            {
              mkKeyValue = lib.generators.mkKeyValueDefault { mkValueString = mpvValue; } "=";
              listsAsDuplicateKeys = true;
            }
            userColors;
        };
      }
    ))
    (mkIf (lib.elem "gtk-3.0" themedApps || lib.elem "gtk-4.0" themedApps) {
      gtk = {
        # adw-gtk3's GTK3 stylesheet reads libadwaita's named colours
        theme = lib.mkDefault {
          name = "adw-gtk3";
          package = pkgs.adw-gtk3;
        };
        # GTK4 follows gtk.theme on every home.stateVersion. From 26.05 Home
        # Manager's own default is null, and a plain GTK4 app then keeps
        # GTK's built-in colours (AP2's render check).
        gtk4.theme = lib.mkDefault config.gtk.theme;
        gtk3.extraCss = mkIf (lib.elem "gtk-3.0" themedApps) (lib.mkBefore ''
          @import url("file://${config.xdg.configHome}/gtk-3.0/vogix.css");
        '');
        gtk4.extraCss = mkIf (lib.elem "gtk-4.0" themedApps) (lib.mkBefore ''
          @import url("file://${config.xdg.configHome}/gtk-4.0/vogix.css");
        '');
      };
    })
    (mkIf (lib.elem "qt6ct" themedApps || lib.elem "qt5ct" themedApps) {
      qt = {
        enable = lib.mkDefault true;
        # One QT_QPA_PLATFORMTHEME (qt5ct) for both: the qt6ct plugin also
        # answers to the qt5ct key; Home Manager installs both tools
        platformTheme.name = lib.mkDefault "qtct";
      }
      // lib.genAttrs' (builtins.filter (lib.flip lib.elem themedApps) [ "qt5ct" "qt6ct" ]) (tool:
        lib.nameValuePair "${tool}Settings" {
          Appearance = {
            custom_palette = lib.mkDefault true;
            color_scheme_path = lib.mkDefault "${config.xdg.configHome}/${tool}/vogix-colors.conf";
            style = lib.mkDefault "Fusion";
          };
        });
    })

    # Apply ANSI 16 colors to terminal via OSC 4 sequences on every interactive shell
    # Reads palette from current-theme/console/palette and sets colors 0-15.
    # Not in a terminal whose palette vogix writes into its config: colours
    # set by OSC hold for the life of the shell, so a theme switch would not
    # reach its open windows.
    {
      programs.bash.initExtra = mkIf (config.programs.bash.enable or false) ''
        # Vogix: set terminal ANSI colors from theme palette
        _vogix_palette="''${XDG_STATE_HOME:-$HOME/.local/state}/vogix/current-theme/console/palette"
        ${configThemedTerminal}
        if [ -f "$_vogix_palette" ]; then
          _i=0
          while IFS= read -r _color; do
            _hex="''${_color#\#}"
            printf '\033]4;%d;#%s\033\\' "$_i" "$_hex"
            _i=$((_i + 1))
          done < "$_vogix_palette"
          # Set background (OSC 11) and foreground (OSC 10) from color 0 and 7
          _bg=$(sed -n '1p' "$_vogix_palette"); _bg="''${_bg#\#}"
          _fg=$(sed -n '8p' "$_vogix_palette"); _fg="''${_fg#\#}"
          printf '\033]10;#%s\033\\' "$_fg"
          printf '\033]11;#%s\033\\' "$_bg"
        fi
        unset _vogix_palette _i _color _hex _bg _fg
      '';

      programs.zsh.initContent = mkIf (config.programs.zsh.enable or false) ''
        # Vogix: set terminal ANSI colors from theme palette
        _vogix_palette="''${XDG_STATE_HOME:-$HOME/.local/state}/vogix/current-theme/console/palette"
        ${configThemedTerminal}
        if [ -f "$_vogix_palette" ]; then
          _i=0
          while IFS= read -r _color; do
            _hex="''${_color#\#}"
            printf '\033]4;%d;#%s\033\\' "$_i" "$_hex"
            _i=$((_i + 1))
          done < "$_vogix_palette"
          _bg=$(sed -n '1p' "$_vogix_palette"); _bg="''${_bg#\#}"
          _fg=$(sed -n '8p' "$_vogix_palette"); _fg="''${_fg#\#}"
          printf '\033]10;#%s\033\\' "$_fg"
          printf '\033]11;#%s\033\\' "$_bg"
        fi
        unset _vogix_palette _i _color _hex _bg _fg
      '';
    }

    # The theme restore, once per graphical session. Login shells run
    # nothing from vogix: the theme's files persist across a reboot through
    # the current-theme link, and the machine surfaces (LEDs, cooler, VT
    # palette) are restored at boot by the NixOS module's machine owner
    # units. What a new session starts without is the compositor state (the
    # screen shader, the mode border); `theme refresh` re-applies it and
    # reloads the apps already running, and its re-publish of the machine
    # palette is skipped when the bytes are unchanged. Without
    # RemainAfterExit the unit is inactive again once the refresh exits, so
    # every start of graphical-session.target runs it again. A failed
    # refresh fails the unit; its log is
    # `journalctl --user -u vogix-theme-restore`.
    {
      systemd.user.services.vogix-theme-restore = {
        Unit = {
          Description = "Restore the vogix theme for this graphical session";
          After = [ "graphical-session.target" ];
        };

        Service = {
          Type = "oneshot";
          ExecStart = "${cfg.package}/bin/vogix theme refresh";
          Environment = [ "RUST_LOG=vogix=${cfg.logLevel}" ];
        };

        Install = {
          WantedBy = [ "graphical-session.target" ];
        };
      };
    }

    # Wezterm keybindings (smart Ctrl+C/V for Super→Ctrl remap)
    (mkIf (config.programs.wezterm.enable or false) {
      programs.wezterm.extraConfig = lib.mkAfter (
        let weztermApp = appGenerators.wezterm or null;
        in optionalString (weztermApp != null && weztermApp ? keybindings) weztermApp.keybindings
      );
    })

    # Optional daemon service for auto-regeneration
    (mkIf cfg.enableDaemon {
      systemd.user.services.vogix-daemon = {
        Unit = {
          Description = "Vogix Theme Management Daemon";
          # Member of the graphical session (NOT default.target). The daemon
          # restores the session and monitors Hyprland events — both need
          # WAYLAND_DISPLAY + HYPRLAND_INSTANCE_SIGNATURE, which are only
          # exported into the systemd-user environment by Hyprland's startup
          # (dbus-update-activation-environment + the hyprland-session.target
          # restart). default.target is reached at *login*, BEFORE that import,
          # so a default.target-wanted daemon captured an empty env, mis-detected
          # an "empty desktop", and auto-restored apps that died with no Wayland
          # display. graphical-session.target is (re)started by Hyprland AFTER
          # the import, so members inherit the full env — like the input engine.
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };

        Service = {
          Type = "simple";
          ExecStart = "${cfg.package}/bin/vogix daemon";
          Restart = "on-failure";
          RestartSec = 5;
          # Verbosity flows to journald; see programs.vogix.logLevel.
          # VOGIX_AUTO_RESTORE gates boot-time session re-spawn (auto-save is
          # unaffected); see programs.vogix.autoRestoreSession.
          Environment = [
            "RUST_LOG=vogix=${cfg.logLevel}"
            "VOGIX_AUTO_RESTORE=${if cfg.autoRestoreSession then "1" else "0"}"
          ];
        };

        Install = {
          WantedBy = [ "graphical-session.target" ];
        };
      };
    })

    # ── Input engine: render the schema + run the input daemon ──
    # The state file is the bridge from the authored Nix config to the Rust
    # runtime — `Schema::load()` reads it on startup. Writing it via
    # home.file (instead of an activation script) keeps it under nix's GC
    # roots and gives us atomic replacement on switch.
    {
      home.file.".local/state/vogix/input.json" = {
        text = behaviorModule.mkSchemaJSON (behaviorCfg // { inherit (acfg) look; });
      };

      # The user systemd service that grabs evdev, runs the praxis-validated
      # mode statechart, and dispatches to Hyprland over its control socket.
      # vogix is the sole input engine; the user is in the `input` + `uinput`
      # groups (set by the NixOS module) so the grab + uinput emit don't need root.
      #
      # `After = graphical-session.target` because the Hyprland IPC socket is
      # owned by that session; dispatches before it lands would be dropped.
      systemd.user.services.vogix-input = {
        Unit = {
          Description = "Vogix Input Engine (ontology-driven keybinding + mode engine)";
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
          # Hard cap on the restart loop. The engine grabs evdev as its last
          # startup step; a tight crash-restart loop briefly takes the
          # keyboard away from whoever else has it (login screen, TTY) every
          # cycle. Three failures in 30s → service goes permanently failed
          # and stops restarting, so the user always retains a usable
          # keyboard even if our daemon is fundamentally broken on this host.
          StartLimitBurst = 3;
          StartLimitIntervalSec = 30;
        };

        Service = {
          Type = "simple";
          ExecStart = "${cfg.package}/bin/vogix input run";
          Restart = "on-failure";
          # 2s back-off between attempts within the burst window.
          RestartSec = 2;
          # Verbosity flows to journald; see programs.vogix.logLevel. Raise to
          # `debug` to see every keybinding decision in
          # `journalctl --user -u vogix-input`.
          Environment = [ "RUST_LOG=vogix=${cfg.logLevel}" ];
        };

        Install = {
          WantedBy = [ "graphical-session.target" ];
        };
      };
    }

  ]);
}
