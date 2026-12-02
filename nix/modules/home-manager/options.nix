# Module options for Vogix Home Manager module
#
# Defines all programs.vogix.* options
{ lib, pkgs }:

let
  inherit (lib)
    mkOption
    mkEnableOption
    types
    literalExpression
    ;

  # Default vogix package — use pkgs.vogix from overlay if available, else build from source
  vogix = pkgs.vogix or (pkgs.callPackage ../../packages/vogix.nix { });
  vogixAccounts = pkgs.vogix-accounts or (pkgs.callPackage ../../packages/vogix-accounts.nix { vogix-unwrapped = pkgs.callPackage ../../packages/vogix.nix { }; });

  # Import shared application discovery
  appDiscovery = import ../lib/applications.nix { inherit lib; };
  inherit (appDiscovery) availableApps;

  # Import behavior options
  behaviorOptions = import ../behavior/options.nix { inherit lib; };
  # Bare option attrset (animations/decoration/blur/gaps/borderSize/group),
  # merged into the `appearance` group below.
  appearanceOptions = import ../appearance/options.nix { inherit lib; };
  # The desktop shell fragment ({ desktop = mkOption …; }), merged at top
  # level like the behavior fragment. The theme.json GENERATOR stays named
  # applications/vogix-desktop.nix — an applications/desktop.nix would be
  # silently clobbered by this merge.
  desktopOptions = import ../desktop/options.nix { inherit lib; };

  # Per-app options (dynamically generated)
  appOptions = lib.listToAttrs (
    map
      (appName: {
        name = appName;
        value = {
          enable = mkOption {
            type = types.bool;
            default = true;
            description = appDiscovery.appGenerators.${appName}.description or "Enable vogix theming for ${appName}";
          };

          theme = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Theme to use for ${appName} (overrides global theme)";
          };

          variant = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Variant to use for ${appName} (overrides global variant)";
          };
        };
      })
      availableApps
  );

in
{
  options.programs.vogix = {
    enable = mkEnableOption "vogix runtime theme management";

    package = mkOption {
      type = types.package;
      default = vogix;
      defaultText = literalExpression "pkgs.vogix";
      description = "The vogix package to use.";
    };

    accounts.package = mkOption {
      type = types.package;
      default = vogixAccounts;
      defaultText = literalExpression "pkgs.vogix-accounts";
      description = "The accounts app's service (vogix-accountsd), run when desktop.apps lists \"accounts\".";
    };

    appearance = {
      scheme = mkOption {
        type = types.str;
        default = "vogix16";
        description = "Color scheme to use (vogix16, base16, base24, ansi16).";
      };

      theme = mkOption {
        type = types.str;
        default = "aware";
        description = "Theme to use.";
      };

      variant = mkOption {
        type = types.str;
        default = "night";
        description = "Variant name (e.g., night, day, dark, light, moon, dawn).";
      };

      themes = mkOption {
        type = types.attrsOf types.path;
        default = { };
        example = literalExpression ''
          {
            yoga = ./themes/yoga.nix;
            synthwave = ./themes/synthwave.nix;
          }
        '';
        description = "Custom theme definitions.";
      };

      prebuiltThemes = mkOption {
        type = types.nullOr (types.listOf types.str);
        default = null;
        example = literalExpression ''[ "yoga" "dracula" ]'';
        description = ''
          Which themes to materialize under ~/.local/share/vogix/themes at build
          time. `null`, the default, builds every discovered theme.

          Every theme-variant is a derivation, and each themed app inside it is
          another one -- with the bundled scheme collections that is hundreds of
          theme-variants and thousands of derivations, rebuilt by anything that
          realizes this profile. Narrowing the list is worth it wherever only a
          few themes are ever selected, a VM test being the clearest case.

          A theme left out cannot be selected: `vogix theme set` resolves
          against this staged tree and reports "theme variant <name> not
          found", even though config.toml still lists it. Narrow this only to
          the themes a profile actually selects.
        '';
      };

      shader = {
        enable = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Enable monochromatic screen shader. Auto-generates a Hyprland
            screen_shader from the theme's base00-07 palette hue.
            Applied automatically on every theme change.
          '';
        };

        intensity = mkOption {
          type = types.float;
          default = 0.5;
          description = "Blend intensity between original and monochrome [0.0..1.0].";
        };

        brightness = mkOption {
          type = types.float;
          default = 1.0;
          description = "Output brightness multiplier [0.1..2.0].";
        };

        saturation = mkOption {
          type = types.float;
          default = 1.0;
          description = "Color saturation adjustment [0.0..2.0].";
        };
      };
    } // appearanceOptions;

    enableDaemon = mkOption {
      type = types.bool;
      default = false;
      description = "Enable the vogix daemon for auto-regeneration.";
    };

    autoRestoreSession = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Whether the daemon re-spawns the saved desktop session on boot/login
        into an empty desktop. Auto-SAVE is unaffected by this — the session is
        always written to 'autosave'; this only controls the boot-time re-spawn.
        Set to false (renders VOGIX_AUTO_RESTORE=0 on the daemon unit) to start
        with a clean desktop each boot; `vogix session restore` stays available
        manually. Re-spawning a whole layout can surprise you with a stale
        snapshot and re-launch many apps at once.
      '';
    };

    logLevel = mkOption {
      type = types.enum [ "error" "warn" "info" "debug" "trace" ];
      default = "info";
      description = ''
        Log verbosity for the vogix systemd user services (the session's
        theme restore, the theme daemon, the input engine and the desktop
        shell). Rendered as `RUST_LOG=vogix=<level>` on each unit so the
        output lands in journald — systemd user services do not inherit a
        shell's `RUST_LOG`, so it must be set on the unit. Raise to `debug` to
        make every keybinding decision (key in → mode → binding match/miss →
        dispatch result/uinput emit), the daemon's startup environment and
        each app the restore finds not running observable via
        `journalctl --user -u vogix-input -u vogix-daemon -u vogix-theme-restore`.
        `trace` additionally logs every key (including passthrough typing).
      '';
    };

    colors = mkOption {
      type = types.attrsOf types.str;
      internal = true;
      description = "Semantic color API for the selected theme and variant. Used by application modules.";
    };

    consolePalette = mkOption {
      type = types.listOf types.str;
      internal = true;
      readOnly = true;
      description = ''
        The selected theme variant's 16 VT colours, ANSI 0-15, as "#rrggbb":
        the console palette its theme package ships. The NixOS module sets the
        machine owner's console.colors from it.
      '';
    };

    machineConsole = mkOption {
      type = types.bool;
      default = false;
      internal = true;
      description = ''
        Whether the host's vogix-machine.service owns the kernel's VT
        palette, following the machine owner's published palette. The vogix
        NixOS module sets it for every user when vogix.machine.owner is set
        and vogix.machine.console.enable is on. The console app is then not
        reloaded, so no user's theme apply writes the VT palette; its
        console/palette is still rendered, and the owner's CLI publishes it.
      '';
    };

    themeApply = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = ''
        User apply hooks, run by the vogix CLI on every theme apply and
        rendered into config.toml as `[hooks."<name>"]`. Keys are hook names;
        values are shell commands in which each `{{slot}}` placeholder (e.g.
        `{{base01}}`, `{{active}}`) is replaced by that slot's colour as
        `rrggbb`, and `{{polarity}}` by the variant's polarity (`dark` or
        `light`). The hooks run in parallel, and one that fails is reported
        without failing the apply. They run as the user, for the user's own
        applies only; machine hardware (LEDs, coolers) is declared through
        the NixOS option `vogix.hardware.devices` and follows the machine
        owner's theme.'';
    };

    greeter = mkOption {
      default = { };
      description = "The greeter's runtime follow-through.";
      type = types.submodule {
        options.sync = mkEnableOption ''
          copying the live theme into /var/lib/vogix/greeter on every theme
          switch (`vogix greeter sync` through the themeApply hook), so the
          SDDM greeter shows the CURRENT palette instead of the build-time
          one. Needs the host's vogix.greeter.enable (the drop zone)'';
      };
    };

    colorScheme = mkOption {
      default = { };
      description = "The desktop-wide light/dark preference.";
      type = types.submodule {
        options.enable = mkEnableOption ''
          writing the theme's polarity to the GNOME color-scheme
          (dconf /org/gnome/desktop/interface/color-scheme, as `prefer-dark`
          or `prefer-light`) on every theme apply, through the themeApply
          hook. The XDG desktop portal reports it as
          org.freedesktop.appearance color-scheme, which Chromium-based
          browsers and libadwaita/GTK apps follow'';
      };
    };

  }
  // appOptions
  // behaviorOptions
  // desktopOptions;

  # Export for use by other modules
  inherit availableApps vogix;
}
