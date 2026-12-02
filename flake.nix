{
  description = "Vogix - Runtime theme management for NixOS";

  inputs = {
    # The desktop shell's QML runtime is nixpkgs' quickshell (≥0.3.1, built
    # against the same Qt as the rest of pkgs).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    devenv = {
      url = "github:cachix/devenv";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        rust-overlay.follows = "rust-overlay";
      };
    };
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Base16/Base24 color schemes - forked with directory-based structure
    # Each theme is a directory with variant files (dark.yaml, light.yaml, etc.)
    tinted-schemes = {
      url = "github:i-am-logger/tinted-schemes";
      flake = false;
    };

    # ANSI 16-color terminal schemes - forked with directory-based structure
    # Uses ansi16/ directory with theme directories containing variant files
    iterm2-schemes = {
      url = "github:i-am-logger/iTerm2-Color-Schemes";
      flake = false;
    };

    # vogix-design-system v1 themes (vogix reads its 16-role format, V2A)
    # Directory-based structure: {theme}/{variant}.toml (day/night variants)
    vogix16-themes = {
      url = "github:i-am-logger/vogix-design-system/v1.0.0-unstable.8";
      flake = false;
    };

    # liquidctl fork with Kraken 2024 Elite RGB ring support
    liquidctl-src = {
      url = "github:i-am-logger/liquidctl/feat/kraken-2024-elite-rgb";
      flake = false;
    };
  };

  nixConfig = {
    extra-trusted-public-keys = "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=";
    extra-substituters = "https://devenv.cachix.org";
  };

  outputs =
    { self
    , nixpkgs
    , home-manager
    , ...
    }@inputs:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      # Every vogix-licensed (CC BY-NC-SA 4.0) package a pkgs instantiation
      # may evaluate — ONE list, used by every allowUnfreePredicate here and
      # mirrored by consumers (mynixos my.system.allowedUnfreePackages).
      unfreePackageNames = [ "vogix" "vogix-pinentry" "vogix-accounts" "vogix-desktop-qml" "vogix-auth-qml" "vogix-sddm-theme" "vogix-plymouth" ];
    in
    {
      # NixOS module (console colors, security wrappers, hardware)
      nixosModules.default = import ./nix/modules/nixos.nix {
        liquidctlSrc = inputs.liquidctl-src;
      };

      # Home Manager module
      # Pass scheme sources for theme import
      homeManagerModules.default = import ./nix/modules/home-manager {
        tintedSchemes = inputs.tinted-schemes;
        iterm2Schemes = inputs.iterm2-schemes;
        vogix16Themes = inputs.vogix16-themes;
      };

      # Packages for each system - from devenv outputs
      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
          };
          # Built with nixpkgs' standard buildRustPackage (nix/packages/vogix.nix).
          # cargo's vendoring fetches the whole praxis repo, so its
          # `version.workspace = true` resolves against the workspace root — which
          # is why this replaced the devenv/crate2nix build (crate2nix's per-crate
          # vendor could not find a workspace root for the inherited version).
          vogix-unwrapped = pkgs.callPackage ./nix/packages/vogix.nix { };
          # The pinentry crate, from the same source and vendored dependencies.
          vogix-pinentry = pkgs.callPackage ./nix/packages/vogix-pinentry.nix { inherit vogix-unwrapped; };
          vogix-accounts = pkgs.callPackage ./nix/packages/vogix-accounts.nix { inherit vogix-unwrapped; };
          # Wrap to add shell completions (kept out of the build derivation).
          vogix = pkgs.runCommand "vogix-${vogix-unwrapped.version}"
            {
              nativeBuildInputs = [ pkgs.installShellFiles ];
              inherit (vogix-unwrapped) meta;
            } ''
            cp -r ${vogix-unwrapped} $out
            chmod -R u+w $out
            installShellCompletion --cmd vogix \
              --bash <($out/bin/vogix completions bash) \
              --zsh <($out/bin/vogix completions zsh) \
              --fish <($out/bin/vogix completions fish)
          '';
          # The desktop shell's v1 QML tree (a quickshell config directory).
          vogix-desktop-qml = pkgs.callPackage ./nix/packages/vogix-desktop-qml.nix { };
          vogix-auth-qml = pkgs.callPackage ./nix/packages/vogix-auth-qml.nix { };
          # The session locker, shaped as its own package so it slots into
          # environment.locker / $LOCKER selectors: engage the shell's lock
          # and fail unless the compositor reports it SECURE within 4s.
          vogix-lock = pkgs.writeShellApplication {
            name = "vogix-lock";
            runtimeInputs = [ vogix ];
            text = ''exec vogix desktop lock --wait-secure 4 "$@"'';
          };
          # The launcher, shaped as its own package so it slots into
          # environment.launcher / $LAUNCHER selectors. Speaks the
          # walker-compatible `--dmenu [-p PROMPT]` picker form (items on
          # stdin, choice on stdout, exit 1 on cancel) so `vogix input keys`
          # and scripts keep a picker whichever launcher the host selects.
          vogix-launcher = pkgs.writeShellApplication {
            name = "vogix-launcher";
            runtimeInputs = [ vogix ];
            text = ''
              if [ "''${1:-}" = "--dmenu" ]; then
                shift
                prompt=""
                while [ $# -gt 0 ]; do
                  case "$1" in
                    -p)
                      prompt="''${2:-}"
                      shift
                      if [ $# -gt 0 ]; then shift; fi
                      ;;
                    *) shift ;;
                  esac
                done
                if [ -n "$prompt" ]; then
                  exec vogix desktop select --prompt "$prompt"
                fi
                exec vogix desktop select
              fi
              exec vogix desktop launcher "$@"
            '';
          };
          # The SDDM greeter theme with its neutral fallback palette; the
          # NixOS module rebuilds it with the real palette via callPackage.
          vogix-sddm-theme = pkgs.callPackage ./nix/packages/vogix-sddm-theme.nix { };
        in
        {
          inherit vogix vogix-desktop-qml vogix-auth-qml vogix-lock vogix-launcher vogix-sddm-theme vogix-pinentry vogix-accounts;
          # The OpenRGB server vogix.openrgb runs (nix/packages/openrgb.nix).
          openrgb = self.lib.openrgbPatched pkgs;
          # `vogix display export-nix`'s real output for the two-monitor fixture the
          # report tests use: the flake repo evaluates it against mynixos's
          # my.hardware.display options (D1X), from its pinned vogix input.
          vogix-export-nix-fixture = pkgs.runCommand "vogix-export-nix-fixture.nix" { } ''
            ${vogix}/bin/vogix display export-nix --monitors-file ${./src/display/fixtures/monitors-all.json} > $out
          '';
          default = vogix;
        }
      );

      # OpenRGB built from vogix's OpenRGB source with a host's own package
      # set: the server package vogix.openrgb defaults to, for hosts that
      # set services.hardware.openrgb.package themselves
      # (`services.hardware.openrgb.package = vogix.lib.openrgbPatched pkgs;`).
      lib.openrgbPatched = pkgs: pkgs.callPackage ./nix/packages/openrgb.nix { };

      # The host's own quickshell with activation tokens on notification
      # actions (nix/packages/quickshell.nix), for a host that does not use
      # the overlay.
      lib.quickshellPatched = pkgs: pkgs.callPackage ./nix/packages/quickshell.nix { };

      # Overlay to make vogix and the desktop shell's packages available in
      # pkgs. The shell runs on the host nixpkgs' own quickshell, built from
      # the host's recipe and Qt (upstream warns a mismatch crashes), with
      # vogix's patches.
      overlays.default = _final: prev: {
        inherit (self.packages.${prev.stdenv.hostPlatform.system}) vogix vogix-desktop-qml vogix-auth-qml vogix-lock vogix-launcher vogix-sddm-theme vogix-accounts;
        quickshell = prev.callPackage ./nix/packages/quickshell.nix { inherit (prev) quickshell; };
      };

      # Liquidctl overlay (patched fork with Kraken 2024 Elite RGB ring support)
      overlays.liquidctl = _final: prev: {
        liquidctl = prev.liquidctl.overridePythonAttrs (_old: {
          src = inputs.liquidctl-src;
        });
      };

      # NixOS VM for testing
      nixosConfigurations.vogix-test-vm = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          ./nix/vm/test-vm.nix
          self.nixosModules.default
          home-manager.nixosModules.home-manager
          {
            # Make vogix package available in pkgs via overlay
            nixpkgs.overlays = [ self.overlays.default ];

            # Allow unfree license for testing
            nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;

            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.users.vogix = import ./nix/vm/home.nix;
            home-manager.sharedModules = [ self.homeManagerModules.default ];
          }
        ];
      };

      # Automated integration tests - split by feature area
      # Run individual tests: nix build .#checks.x86_64-linux.smoke
      # Run all tests: nix flake check
      checks = forAllSystems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
          };
          testArgs = {
            inherit pkgs home-manager self;
            vogix16Themes = inputs.vogix16-themes;
          };
          machineContract = import ./nix/checks/machine-contract.nix {
            inherit pkgs nixpkgs home-manager self unfreePackageNames;
            # The theme sources the home-manager module renders into
            # config.toml's [theme_sources].
            schemeSources = {
              vogix16 = inputs.vogix16-themes;
              base16 = "${inputs.tinted-schemes}/base16";
              base24 = "${inputs.tinted-schemes}/base24";
              ansi16 = "${inputs.iterm2-schemes}/ansi16";
            };
          };
        in
        {
          # Pure-Nix unit tests for the config generators (appearance,
          # behavior, the merged Hyprland render incl. the Lua projection).
          # Each suite deepSeq-forces its assertions and THROWS on failure, so
          # a broken generator fails this derivation at INSTANTIATION — it
          # runs under `nix flake check --no-build` and never needs a builder.
          nix-unit =
            let
              inherit (pkgs) lib;
              suites = {
                appearance = (import ./nix/modules/appearance/tests.nix { inherit pkgs lib; }).passed;
                behavior = (import ./nix/modules/behavior/tests.nix { inherit pkgs lib; }).passed;
                hyprland = (import ./nix/modules/hyprland-tests.nix { inherit pkgs lib; }).passed;
                contract = (import ./nix/modules/contract-tests.nix { inherit pkgs lib; }).passed;
                apps = (import ./nix/modules/desktop/apps-tests.nix { inherit pkgs lib; }).passed;
              };
            in
            pkgs.runCommand "vogix-nix-unit"
              (builtins.mapAttrs (_: toString) suites)
              ''
                echo "appearance: $appearance  behavior: $behavior  hyprland: $hyprland  contract: $contract"
                touch $out
              '';

          # The appearance options must actually REACH the rendered Hyprland
          # config through the module system. They used to be declared behind
          # an `options = { … }` wrapper that the merge site never unwrapped,
          # so every `programs.vogix.appearance.{gaps,decoration,blur,…}`
          # setting was silently discarded and the render always used
          # defaults.nix. This evaluates a real home-manager configuration and
          # asserts a non-default gap survives into the config text.
          # Numbers (LFX27): numbersFamily follows the words family; under liquid
          # it is JetBrains Mono by mkDefault (gdl21 mono readouts).
          # Liquid's words font (LFX22): under look liquid the desktop font
          # family defaults to Inter (mkDefault, so a family he sets wins), and
          # classic keeps the shipped family. The greeter gets his family if he
          # set one, else the shipped family, under either look (Inter is a
          # home package; the greeter runs outside his home).
          desktop-font-family =
            let
              shipped = (import ./nix/modules/desktop/defaults.nix { }).font.family;
              fontOf = look: own: (home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
                  {
                    home = {
                      username = "t";
                      homeDirectory = "/home/t";
                      stateVersion = "24.11";
                    };
                    programs.vogix = {
                      enable = true;
                      appearance = {
                        inherit look;
                        theme = "yoga";
                        variant = "night";
                        prebuiltThemes = [ "yoga" ];
                      };
                      enableDaemon = false;
                      desktop.font = pkgs.lib.optionalAttrs (own != null) { family = own; };
                    };
                  }
                ];
              }).config.programs.vogix.desktop.font;
              seen = font: { inherit (font) family; greeterFamily = font.greeterFamily or null; numbersFamily = font.numbersFamily or null; };
              cases = [
                { name = "liquid, unset"; got = seen (fontOf "liquid" null); want = { family = "Inter"; greeterFamily = shipped; numbersFamily = "JetBrains Mono"; }; }
                { name = "classic, unset"; got = seen (fontOf "classic" null); want = { family = shipped; greeterFamily = shipped; numbersFamily = shipped; }; }
                { name = "liquid, his"; got = seen (fontOf "liquid" "Own Sans"); want = { family = "Own Sans"; greeterFamily = "Own Sans"; numbersFamily = "JetBrains Mono"; }; }
                { name = "classic, his"; got = seen (fontOf "classic" "Own Sans"); want = { family = "Own Sans"; greeterFamily = "Own Sans"; numbersFamily = "Own Sans"; }; }
              ];
              wrong = builtins.filter (c: c.got != c.want) cases;
            in
            assert wrong == [ ] || throw "desktop font family: ${builtins.toJSON wrong}";
            pkgs.runCommand "vogix-desktop-font-family" { } ''
              echo "liquid's words font and the greeter's family hold"
              touch $out
            '';

          appearance-options =
            let
              hmConf = home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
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
                        gaps.inner = 33;
                        decoration.rounding = 4;
                      };
                      enableDaemon = false;
                    };
                    wayland.windowManager.hyprland = {
                      enable = true;
                      package = null;
                      portalPackage = null;
                    };
                  }
                ];
              };
              inherit (hmConf.config.xdg.configFile."hypr/hyprland.conf") text;
              ok = pkgs.lib.hasInfix "gaps_in=33" text && pkgs.lib.hasInfix "rounding=4" text;
            in
            assert ok || throw "programs.vogix.appearance.* did not reach the rendered Hyprland config";
            pkgs.runCommand "vogix-appearance-options" { } ''
              echo "appearance options reach the rendered config"
              touch $out
            '';

          # Login shells run nothing from vogix; the theme is restored once
          # per graphical session by a user oneshot. Evaluated for a profile
          # with bash, zsh and fish enabled: no login-time shell text names
          # the vogix binary; vogix-theme-restore is a oneshot without
          # RemainAfterExit, wanted by and ordered after
          # graphical-session.target, running the profile's
          # `vogix theme refresh` at its log level; config.toml carries the
          # apply hooks (the greeter's and colorScheme's dconf write
          # included) as [hooks."<name>"] tables
          # and no [hardware.*] table. Checked at instantiation, so
          # `--no-build` covers it.
          login-profile =
            let
              inherit (pkgs) lib;
              inherit (home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
                  {
                    home = {
                      username = "t";
                      homeDirectory = "/home/t";
                      stateVersion = "24.11";
                    };
                    programs = {
                      bash.enable = true;
                      zsh.enable = true;
                      fish.enable = true;
                      vogix = {
                        enable = true;
                        appearance = {
                          theme = "yoga";
                          variant = "night";
                          prebuiltThemes = [ "yoga" ];
                        };
                        logLevel = "debug";
                        greeter.sync = true;
                        colorScheme.enable = true;
                        themeApply.probe = "printf %s {{base01}}";
                        enableDaemon = false;
                      };
                    };
                  }
                ];
              }) config;
              loginTexts = {
                "programs.bash.profileExtra" = config.programs.bash.profileExtra;
                "programs.zsh.profileExtra" = config.programs.zsh.profileExtra;
                "programs.zsh.loginExtra" = config.programs.zsh.loginExtra;
                "programs.fish.loginShellInit" = config.programs.fish.loginShellInit;
              };
              runningVogix = builtins.attrNames (lib.filterAttrs (_: lib.hasInfix "bin/vogix") loginTexts);
              unit = config.systemd.user.services.vogix-theme-restore or null;
              refresh = "${config.programs.vogix.package}/bin/vogix theme refresh";
              unitOk = unit != null
                && unit.Service.Type == "oneshot"
                && !(unit.Service ? RemainAfterExit)
                && lib.toList unit.Service.ExecStart == [ refresh ]
                && builtins.elem "RUST_LOG=vogix=debug" (lib.toList unit.Service.Environment)
                && builtins.elem "graphical-session.target" unit.Unit.After
                && builtins.elem "graphical-session.target" unit.Install.WantedBy;
              setup = config.home.activation.vogixSetup.data;
              hooksOk = lib.hasInfix ''[hooks."greeter"]'' setup
                && lib.hasInfix ''
                [hooks."probe"]
                command = """printf %s {{base01}}"""''
                setup
                && lib.hasInfix ''[hooks."color-scheme"]'' setup
                && lib.hasInfix ''/bin/dconf write /org/gnome/desktop/interface/color-scheme "'prefer-{{polarity}}'""""''
                setup
                && !(lib.hasInfix "[hardware" setup);
              # baud watches the theme paths its config names, not the
              # current-theme link above them: a switch is heard only
              # through a touch of those named links
              baudOk = lib.hasInfix ''[apps."baud"]'' setup
                && lib.hasInfix ''touch -h "''${XDG_CONFIG_HOME:-$HOME/.config}/baud/themes/vogix-dark" "''${XDG_CONFIG_HOME:-$HOME/.config}/baud/themes/vogix-light"'' setup;
              # Colours set by OSC outlive a theme switch, so the shell
              # palette push skips the terminals whose config vogix writes
              oscSkip = ''case "''${TERM_PROGRAM:-}" in baud|WezTerm) _vogix_palette= ;; esac'';
              oscOk = lib.hasInfix oscSkip config.programs.bash.initExtra
                && lib.hasInfix oscSkip config.programs.zsh.initContent;
            in
            assert runningVogix == [ ] || throw "login shells run vogix from ${lib.concatStringsSep ", " runningVogix}";
            assert unitOk || throw "vogix-theme-restore is not a oneshot without RemainAfterExit, wanted by and after graphical-session.target, running `${refresh}` at RUST_LOG=vogix=debug: ${builtins.toJSON unit}";
            assert hooksOk || throw "config.toml does not carry the apply hooks as [hooks.\"<name>\"] tables, or still has a [hardware] table";
            assert baudOk || throw "baud's reload does not touch -h its named theme links";
            assert oscOk || throw "the shell palette push does not skip baud and WezTerm";
            pkgs.runCommand "vogix-login-profile" { } ''
              echo "login shells run nothing from vogix; vogix-theme-restore restores each graphical session"
              touch $out
            '';

          # desktop.json is the v1→v2 contract, so its DEFAULT rendering is
          # pinned byte-for-byte (key-sorted): schema drift must arrive as a
          # deliberate, reviewed edit of the pin file, never as a side effect
          # of an option refactor.
          # The display baseline option becomes Hyprland's monitor rules (D1d).
          display-baseline = import ./nix/checks/display-baseline.nix {
            inherit pkgs;
            inherit (home-manager.lib) homeManagerConfiguration;
            module = self.homeManagerModules.default;
          };

          # The resolved key catalog has no duplicate chord (decisions/0229).
          input-catalog = import ./nix/checks/input-catalog.nix {
            inherit pkgs;
            vogix = self.packages.${system}.vogix;
          };

          # The patched quickshell's own JsonAdapter test (decisions/0236, patch 0003),
          # run offscreen; nixpkgs builds quickshell without its tests.
          quickshell-tests = (pkgs.callPackage ./nix/packages/quickshell.nix { }).overrideAttrs (old: {
            pname = "vogix-quickshell-tests";
            cmakeFlags = (old.cmakeFlags or [ ]) ++ [ "-DBUILD_TESTING=ON" ];
            doCheck = true;
            checkPhase = ''
              runHook preCheck
              QT_QPA_PLATFORM=offscreen ctest --output-on-failure -R jsonadapter
              runHook postCheck
            '';
          });

          desktop-options =
            let
              hmConf = home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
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
                      desktop.enable = true;
                      enableDaemon = false;
                    };
                    wayland.windowManager.hyprland = {
                      enable = true;
                      package = null;
                      portalPackage = null;
                    };
                  }
                ];
              };
              rendered = hmConf.config.home.file.".local/state/vogix/desktop.json".source;
              # Custom cells: a defined one renders whole into desktop.json;
              # placing an undefined one, or naming one with a `/`, fails.
              customConf = desktop: home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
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
                      desktop = { enable = true; } // desktop;
                      enableDaemon = false;
                    };
                  }
                ];
              };
              customRendered = (customConf {
                custom.updates = { command = "checkupdates | wc -l"; interval = 3600; };
                bars.right.layout.end = [ "custom/updates" ];
              }).config.home.file.".local/state/vogix/desktop.json".source;
              customRejected = desktop: !(builtins.tryEval (customConf desktop).config.home.username).success;
              # `vogix desktop check` runs while desktop.json builds (the
              # default one above included): a document it rejects, here a
              # menu command the CLI cannot parse, fails that build.
              uncheckable = pkgs.testers.testBuildFailure (customConf {
                launcher.menu = [{ id = "probe"; label = "Probe"; action = "vogix desktop remind add 'Reminder' 10m"; }];
              }).config.home.file.".local/state/vogix/desktop.json".source;
              customGuarded =
                customRejected { bars.top.layout.end = [ "custom/nope" ]; }
                && customRejected { custom."a/b".command = "date"; };
              registry = import ./nix/modules/desktop/registry.nix;
              # The layout options' values, forced: a placement their type
              # rejects fails here, as it fails every build that renders
              # desktop.json from them.
              layoutEvaluates = desktop:
                (builtins.tryEval (builtins.deepSeq (customConf desktop).config.programs.vogix.desktop.bars true)).success;
              # A layout name is typed by the shell's widget registry: every
              # name the registry lets a bar orientation place evaluates on
              # both bars of it, and a name outside the registry does not.
              registryTyped =
                layoutEvaluates
                  {
                    bars = {
                      top.layout.center = registry.placeable.horizontal;
                      bottom.layout.center = registry.placeable.horizontal;
                      left.layout.center = registry.placeable.vertical;
                      right.layout.center = registry.placeable.vertical;
                    };
                  }
                && !layoutEvaluates { bars.top.layout.end = [ "clokc" ]; };
              # ... and by the bar's orientation: on every edge, a section's
              # element type takes a registry name exactly when the
              # registry's `orientation` for it is absent or that edge's. A
              # rail meter on a horizontal bar, and a wide cell on a rail,
              # fail the whole configuration.
              orientationTyped =
                let
                  inherit (hmConf.options.programs.vogix.desktop.type.getSubOptions [ ]) bars;
                  takes = edge: bars.${edge}.layout.start.type.nestedTypes.elemType.check;
                  expected = edge: name: builtins.elem (registry.widgets.${name}.orientation or null) [ null (registry.edgeOrientation edge) ];
                in
                builtins.all (edge: builtins.all (name: takes edge name == expected edge name) registry.names)
                  [ "top" "bottom" "left" "right" ]
                && !layoutEvaluates { bars.left.layout.start = [ "window" ]; }
                && !layoutEvaluates { bars.right.layout.center = [ "oscilloscope" ]; }
                && !layoutEvaluates { bars.top.layout.center = [ "vu-rail" ]; };
              # `vogix desktop check` holds a document that never went
              # through these options to the same registry facts: a rail
              # meter on the top bar and the oscilloscope on the right rail
              # fail the check, and with it the build.
              misplaced = pkgs.testers.testBuildFailure (pkgs.runCommand "vogix-desktop-misplaced"
                { nativeBuildInputs = [ pkgs.jq self.packages.${system}.vogix ]; } ''
                jq '.bars.top.layout.center += ["vu-rail"] | .bars.right.layout.center += ["oscilloscope"]' \
                  ${./nix/modules/desktop/desktop-json.pin.json} > desktop.json
                HOME=$TMPDIR vogix desktop check --config desktop.json
                touch $out
              '');
              unit = hmConf.config.systemd.user.services.vogix-desktop;
              # Exit status 75 is the shell's fresh-start request
              # (desktop/Services/NetworkBackend.qml); the unit must answer
              # it with a restart, and not log it as a failure.
              restartsOn75 = unit.Service.RestartForceExitStatus == 75 && unit.Service.SuccessExitStatus == 75;
              # The shell unit waits for a PipeWire that is not up yet
              # instead of losing it for the whole session.
              waitsForPipewire = builtins.elem "QS_PIPEWIRE_IMMEDIATE_RECONNECT=1" unit.Service.Environment
                && builtins.elem "pipewire.service" unit.Unit.After;
              # By default quickshell produces no DEBUG records at all
              # (desktop.detailedLogs = false).
              sparseLogs = builtins.any (pkgs.lib.hasSuffix " --no-detailed-logs") (pkgs.lib.toList unit.Service.ExecStart);
            in
            assert customGuarded || throw "an undefined custom/<name> placement or a bad custom cell name did not trip its assertion";
            assert registryTyped || throw "the bar layout options do not take exactly the shell's widget registry names";
            assert orientationTyped || throw "a bar's layout options take a widget the registry confines to the other bar orientation, or refuse one it permits";
            assert restartsOn75 || throw "vogix-desktop.service does not restart the shell on exit status 75";
            assert waitsForPipewire || throw "vogix-desktop.service lost its PipeWire ordering or QS_PIPEWIRE_IMMEDIATE_RECONNECT";
            assert sparseLogs || throw "vogix-desktop.service runs quickshell with detailed logs by default";
            pkgs.runCommand "vogix-desktop-options" { nativeBuildInputs = [ pkgs.jq ]; } ''
              # A plugin's store path moves with every change to the shell's
              # QML; the pin holds the rest of it (plugin-registry checks the
              # path is a store path naming a real file).
              jq -S '(.plugins[]?.path) |= sub("^/nix/store/[0-9a-z]{32}-"; "/nix/store/<hash>-")' ${rendered} > got.json
              jq -S . ${./nix/modules/desktop/desktop-json.pin.json} > want.json
              if ! diff -u want.json got.json; then
                echo "the default desktop.json drifted from nix/modules/desktop/desktop-json.pin.json;"
                echo "if the schema change is intended, update the pin in the same commit."
                exit 1
              fi
              jq -e '(.custom[] | select(.name == "updates")) == {
                  name: "updates", title: "updates", command: "checkupdates | wc -l", output: "text",
                  interval: 3600, watch: [], stream: false, onClick: null, widest: null
                } and .bars.right.layout.end == ["custom/updates"]' ${customRendered}
              grep -F "launcher.menu.probe.action: \`vogix desktop remind add 'Reminder' 10m\` is not a valid vogix command" \
                ${uncheckable}/testBuildFailure.log
              grep -F "bars.top.layout.center: 'vu-rail' is vertical-only and cannot render on a horizontal bar" \
                ${misplaced}/testBuildFailure.log
              grep -F "bars.right.layout.center: 'oscilloscope' is horizontal-only and cannot render on a vertical bar" \
                ${misplaced}/testBuildFailure.log
              touch $out
            '';

          # The shell's runtime is declared, not assumed. Every program the
          # QML spawns by name (the argv[0] of a Process command or an
          # execDetached call) must resolve through the vogix-desktop
          # unit's own PATH wrapper with nothing else on PATH, unless it is
          # a base-system tool or a client of a host daemon that must match
          # that daemon. And the NixOS module turns on the D-Bus services
          # the shell reads while a user runs it — power-profiles-daemon
          # only where no other power manager owns the role.
          desktop-runtime =
            let
              inherit (pkgs) lib;
              hmUser = desktop: {
                imports = [ self.homeManagerModules.default ];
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
                  desktop.enable = desktop;
                  enableDaemon = false;
                };
              };
              hmConf = home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [ (hmUser true) ];
              };
              execStart = builtins.head (lib.toList hmConf.config.systemd.user.services.vogix-desktop.Service.ExecStart);
              desktopEnv = builtins.head (lib.splitString " " execStart);
              host = { desktop, extra ? { } }:
                (nixpkgs.lib.nixosSystem {
                  modules = [
                    self.nixosModules.default
                    home-manager.nixosModules.home-manager
                    extra
                    {
                      nixpkgs.hostPlatform = system;
                      vogix.enable = true;
                      users.users.t.isNormalUser = true;
                      home-manager.users.t = hmUser desktop;
                      system.stateVersion = "24.11";
                    }
                  ];
                }).config.services;
              withShell = host { desktop = true; };
              withShellAndTlp = host { desktop = true; extra.services.tlp.enable = true; };
              withoutShell = host { desktop = false; };
              servicesOk =
                withShell.upower.enable && withShell.power-profiles-daemon.enable
                && withShellAndTlp.upower.enable && !withShellAndTlp.power-profiles-daemon.enable
                && !withoutShell.upower.enable && !withoutShell.power-profiles-daemon.enable;
            in
            assert servicesOk || throw "the NixOS module does not enable UPower/power-profiles-daemon exactly while a user runs the desktop shell";
            pkgs.runCommand "vogix-desktop-runtime"
              { qml = self.packages.${system}.vogix-desktop-qml; } ''
              # Base-system tools, and clients of host daemons (Hyprland,
              # Tailscale, systemd, the NVIDIA driver) that must match the
              # running daemon or driver.
              hostProvided=" sh bash readlink uname pkill systemctl hyprctl tailscale nvidia-smi "
              # Tools the argv[0] scan below cannot see: run inside `sh -c`
              # lines, or from an argv computed at runtime (wttrbar). Each
              # must still occur in the QML, so this list cannot outlive
              # its use.
              embedded="cava wl-copy hyprsunset wttrbar"
              for name in $embedded; do
                grep -rqw -- "$name" "$qml" || { echo "'$name' no longer occurs in the QML; drop it here"; exit 1; }
              done
              names=$(grep -rhoE '(command *[:=] *|execDetached\()\["[A-Za-z0-9_.+-]+"' "$qml" \
                | sed -E 's/.*\["//; s/"$//' | sort -u)
              test -n "$names"
              for name in $names $embedded; do
                case "$hostProvided" in *" $name "*) continue ;; esac
                if ! PATH=/var/empty ${desktopEnv} ${pkgs.runtimeShell} -c "command -v $name" >/dev/null; then
                  echo "the shell spawns '$name', which the vogix-desktop unit's PATH does not provide"
                  exit 1
                fi
                echo "$name: provided"
              done
              touch $out
            '';

          # The shell sizes in Metrics units, never literal pixels (#153).
          desktop-units = import ./nix/checks/desktop-units.nix { inherit pkgs; };

          # The module's default theme is aware (decision 0279, AWR2).
          default-theme = import ./nix/checks/default-theme.nix {
            inherit pkgs;
            vogix16Themes = inputs.vogix16-themes;
          };

          # Animation durations come from Motion.qml, never literals (decisions/0247 B; MT1b1).
          desktop-motion = import ./nix/checks/desktop-motion.nix { inherit pkgs; };

          # A panel shows state, it never loads it on show (screen-reflects-state; QG3).
          desktop-no-load-on-show = import ./nix/checks/desktop-no-load-on-show.nix { inherit pkgs; };

          # `property var` in desktop QML may only fall (QG2).
          desktop-var-ratchet = import ./nix/checks/desktop-var-ratchet.nix { inherit pkgs; };

          # Every desktop Timer states its kind and why (QG4).
          desktop-timer-reasons = import ./nix/checks/desktop-timer-reasons.nix { inherit pkgs; };

          # desktop.json's keys and Config's typed records stay equal (QG2b).
          desktop-config-keys = import ./nix/checks/desktop-config-keys.nix { inherit pkgs; };

          # Every desktop colour is a theme role, no literal colours (C0; SH1).
          desktop-colours = import ./nix/checks/desktop-colours.nix { inherit pkgs; };

          # The focused-window border is >= 3:1 against the background in every
          # built-in theme, night and day (spec 17, HB1).
          border-contrast = import ./nix/checks/border-contrast.nix {
            inherit pkgs;
            inherit (pkgs) lib;
            themesSrc = inputs.vogix16-themes;
          };

          # vogix's unsafe sites only fall, to forbid(unsafe_code) (decision 0109, VU1).
          unsafe-count = import ./nix/checks/unsafe-count.nix { inherit pkgs; };

          # gtk.css has one owner, Home Manager or vogix, for every way a
          # lazygit's config.yml step: made when missing, never touched (#9b).
          lazygit-config-file = import ./nix/checks/lazygit-config-file.nix { inherit pkgs; };

          # starship.toml has one owner (#15E, nix/checks/starship-config-owner.nix).
          # Every file vogix links has one owner (HX2, nix/checks/config-owners.nix).
          # A changed default reaches only a link still on the old one (AWR7).
          default-theme-follow = import ./nix/checks/default-theme-follow.nix {
            inherit pkgs home-manager self;
          };

          config-owners = import ./nix/checks/config-owners.nix {
            inherit pkgs home-manager self;
          };

          starship-config-owner = import ./nix/checks/starship-config-owner.nix {
            inherit pkgs home-manager self;
          };

          # profile sets Home Manager's gtk options (#148,
          # nix/checks/gtk-css-owner.nix). Checked at instantiation.
          gtk-css-owner = import ./nix/checks/gtk-css-owner.nix {
            inherit pkgs home-manager self;
          };

          # design-system v1 files load as vogix16 slots; old ones unchanged (V2A).
          # One selection colour at active[-2] in every v1 variant (SEL1).
          selection-colour = import ./nix/checks/selection-colour.nix {
            inherit pkgs;
            vogix16Themes = inputs.vogix16-themes;
          };
          design-system-v1 = import ./nix/checks/design-system-v1.nix {
            inherit pkgs;
            vogix16Themes = inputs.vogix16-themes;
          };
          # The Nix `level` matches the design system's conformance vectors (TH3b).
          design-system-vectors = import ./nix/checks/design-system-vectors.nix {
            inherit pkgs;
            vogix16Themes = inputs.vogix16-themes;
          };

          # desktop.json lists the enabled plugins; unknown ids are refused (V2 §2).
          plugin-registry = import ./nix/checks/plugin-registry.nix {
            inherit pkgs home-manager;
            hmModule = self.homeManagerModules.default;
          };

          # Lint the desktop shell's QML against the pinned quickshell's
          # modules. Two categories are disabled because quickshell's
          # published qmltypes cannot express them (PanelWindow is creatable
          # and `margins` is a real grouped property — both verified against
          # the 0.3.1 sources); everything else must be clean. Unused imports,
          # which qmllint only mentions by default, are raised to warnings so
          # they fail here too.
          desktop-qmllint =
            let
              qsPkgs = import nixpkgs {
                inherit system;
                overlays = [ self.overlays.default ];
                config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
              };
            in
            pkgs.runCommand "vogix-desktop-qmllint"
              {
                nativeBuildInputs = [ pkgs.qt6.qtdeclarative pkgs.perl ];
                qml = qsPkgs.vogix-desktop-qml;
                qsQml = "${qsPkgs.quickshell}/lib/qt-6/qml";
                mmQml = "${pkgs.qt6.qtmultimedia}/lib/qt-6/qml";
              } ''
              # quickshell maps the `qs.` module URI onto the config root at
              # runtime; give qmllint the same view with a staged import root
              # where qs/ IS the package.
              mkdir lintroot
              ln -s "$qml" lintroot/qs
              # Qt 6.12's qmltyperegistrar writes an opaque, member-less stub
              # into each module's qmltypes for every type another module
              # defines (`Component { isTypeOpaque: true; name: "QuickshellScreenInfo"; … }`),
              # and qmllint resolves the stub over the real type. Lint against
              # a copy without the stubs, so every type keeps its members.
              cp -r "$qsQml" qsqml
              chmod -R u+w qsqml
              find qsqml -name '*.qmltypes' -print0 \
                | xargs -0 perl -0pi -e 's/\n *Component \{\s*isTypeOpaque: true[^{}]*\}//g'
              # FileView.adapter is published as type "FileViewAdapter" while the
              # component is declared "qs::io::FileViewAdapter" (quickshell 0.3.2
              # quickshell-io.qmltypes), so qmllint cannot type a JsonAdapter
              # assigned to it. Name the property's type as declared.
              find qsqml -name 'quickshell-io.qmltypes' -print0 \
                | xargs -0 perl -pi -e 's/type: "FileViewAdapter"/type: "qs::io::FileViewAdapter"/g'
              qsQml=$PWD/qsqml
              find $qml -name '*.qml' -print0 | xargs -0 qmllint \
                -I "$qsQml" -I "$mmQml" -I "${pkgs.qt6.qtdeclarative}/lib/qt-6/qml" -I "$PWD/lintroot" \
                --unused-imports warning --uncreatable-type disable --unresolved-type disable \
                2>&1 | tee lint.out || true
              if grep -E 'Warning|Error' lint.out | grep -v 'grouped property scope margins'; then
                echo "qmllint found real issues"; exit 1
              fi
              # A radius is a circle (width / 2) or a named Metrics radius
              # (decisions/0252); a number, px or Metrics.u * n at the use
              # site is refused.
              if grep -rnE --include='*.qml' '^\s*radius:' "$qml" | grep -vE 'radius: *((width|height) / 2|Metrics\.radius[A-Z][A-Za-z]*)$'; then
                echo "a radius in the shell QML is width / 2, height / 2 or a named Metrics radius (decisions/0252)"; exit 1
              fi
              # A raw dispatch string speaks one config dialect: hyprlang's
              # `workspace 2` is a Lua syntax error under the Lua engine.
              # Compositor writes go through quickshell's typed methods
              # (HyprlandWorkspace.activate()), which pick the dialect.
              if grep -rn --include='*.qml' 'Hyprland\.dispatch(' $qml; then
                echo "raw Hyprland.dispatch() in the shell: use the typed, dialect-aware method"; exit 1
              fi
              # A bar widget opens its panel beside its own bar through its
              # BarAxis (togglePanel); Panels.toggle alone places the panel
              # as a verb-opened one, away from the widget.
              unrouted=$(grep -rl --include='*.qml' 'Panels\.toggle(' "$qml/Bar" | xargs -r grep -L 'togglePanel' || true)
              if [ -n "$unrouted" ]; then
                echo "bar widgets opening a panel without their BarAxis:"; echo "$unrouted"; exit 1
              fi
              # A platform menu's display(window, x, y) takes raw window
              # coordinates; menus open through QsMenuAnchor, which maps its
              # anchor item into window space and hands the compositor's
              # positioner the edge to open from.
              if grep -rn --include='*.qml' '\.display(' $qml; then
                echo "menu .display() in the shell: open menus through QsMenuAnchor"; exit 1
              fi
              touch $out
            '';

          # The audio taps against a real PipeWire daemon: waiting for it,
          # relaunch after an exit, stop and return across a PipeWire
          # restart (nix/checks/desktop-taps.nix).
          desktop-taps = import ./nix/checks/desktop-taps.nix {
            inherit pkgs;
            qsPkgs = import nixpkgs {
              inherit system;
              overlays = [ self.overlays.default ];
              config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
            };
          };

          # The shell actually RUNS, as its unit starts it, under a
          # headless cage compositor (nix/checks/desktop-smoke.nix).
          desktop-smoke = import ./nix/checks/desktop-smoke.nix {
            inherit pkgs home-manager;
            hmModule = self.homeManagerModules.default;
            qsPkgs = import nixpkgs {
              inherit system;
              overlays = [ self.overlays.default ];
              config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
            };
          };

          # Every desktop theme variant ships its backgrounds: the generated
          # "veil" is always present (rendered from that variant's own
          # palette), curated extras merge in through
          # appearance.extraBackgrounds, and backgrounds.json lists them all —
          # BESIDE theme.json, which must stay byte-identical between render
          # layers and therefore cannot carry store paths.
          desktop-backgrounds =
            let
              hmConf = home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
                  {
                    home = {
                      username = "t";
                      homeDirectory = "/home/t";
                      stateVersion = "24.11";
                    };
                    programs.vogix = {
                      enable = true;
                      desktop.enable = true;
                      appearance = {
                        theme = "yoga";
                        variant = "night";
                        prebuiltThemes = [ "yoga" ];
                        extraBackgrounds.yoga.night = [{
                          kind = "image";
                          name = "extra.png";
                          # A copy of one file, not a path into this flake's
                          # source, whose string would carry the whole tree.
                          path = builtins.path { path = ./README.md; name = "extra.png"; };
                        }];
                      };
                      enableDaemon = false;
                    };
                  }
                ];
              };
            in
            pkgs.runCommand "vogix-desktop-backgrounds"
              {
                themePkg = hmConf.config.xdg.dataFile."vogix/themes/yoga-night".source;
                qmlPkg = self.packages.${system}.vogix-desktop-qml;
                nativeBuildInputs = [ pkgs.jq ];
              } ''
              test -f "$themePkg/vogix-desktop/backgrounds.json"
              test -e "$themePkg/vogix-desktop/backgrounds/veil"
              jq -e '.backgrounds[0].kind == "generated" and (.backgrounds | length) == 3' \
                "$themePkg/vogix-desktop/backgrounds.json"
              jq -e '.backgrounds[1].kind == "shader" and .backgrounds[1].name == "aurora"' \
                "$themePkg/vogix-desktop/backgrounds.json"
              jq -e '.backgrounds[2].name == "extra.png"' "$themePkg/vogix-desktop/backgrounds.json"
              # The shell ships the shader precompiled for the RHI backends.
              test -f "$qmlPkg/data/aurora.frag.qsb"
              echo "backgrounds present, generated first, aurora shader second, extras merged"
              touch $out
            '';

          # The shell's pure logic (Services/lib parsers and policies, the
          # quickshell-free QML types) under Qt Quick Test, and its probe
          # scripts against fixture trees.
          desktop-logic = import ./tests/desktop {
            inherit pkgs;
            qml = self.packages.${system}.vogix-desktop-qml;
          };

          # Quick sanity checks (binary, status, list, systemd)
          smoke = import ./nix/vm/tests/smoke.nix testArgs;

          # Symlinks, runtime dirs, config structure
          architecture = import ./nix/vm/tests/architecture.nix testArgs;

          # Theme/variant switching with config verification
          theme-switching = import ./nix/vm/tests/theme-switching.nix testArgs;
          toolkit-palette = import ./nix/vm/tests/toolkit-palette.nix testArgs;

          # Cross-scheme tests, palette format validation
          scheme-switching = import ./nix/vm/tests/scheme-switching.nix testArgs;

          # Darker/lighter navigation, catppuccin multi-variant
          navigation = import ./nix/vm/tests/navigation.nix testArgs;

          # Combined flags, list options, error handling
          cli = import ./nix/vm/tests/cli.nix testArgs;

          # State persistence, consistency
          state = import ./nix/vm/tests/state.nix testArgs;

          # Session save/restore/undo
          session = import ./nix/vm/tests/session.nix testArgs;

          # Runtime size inspection
          runtime-size = import ./nix/vm/tests/runtime-size.nix testArgs;

          # Rapid switching tests
          stress = import ./nix/vm/tests/stress.nix testArgs;

          # Template architecture tests
          templates = import ./nix/vm/tests/templates.nix testArgs;

          # Input ENGINE end-to-end (vogix is the sole input engine): runs the
          # real `vogix input run` against a virtual keyboard + a mock compositor
          # socket and asserts the full daily-driver UX — re-emit/typing, the
          # Super→Ctrl remap, caps tap-sticky / hold-momentary, sub-mode routing,
          # exitAfter, the Esc safety-net, repeat, the single-instance guard, and
          # input-locks.json following the grabbed keyboard's LEDs.
          input-engine = import ./nix/vm/tests/input-engine.nix testArgs;

          # The desktop shell on a real Hyprland 0.56 session (Lua and
          # hyprlang config providers) with PipeWire, NetworkManager and
          # the input engine: clicks, placement, tray menus, privacy, the
          # LANG cell, taps across a PipeWire restart, lock-time sampling
          # and the late-NetworkManager restart.
          desktop-hyprland = import ./nix/vm/tests/desktop-hyprland.nix testArgs;
          # The Liquid look's frame on the same session: its zones, the windows
          # inside it, clicks through its middle, and the four accepted stills.
          desktop-liquid = import ./nix/vm/tests/desktop-liquid.nix testArgs;
          # F4 (decision 0239): the lock lives in vogix-auth, not the shell.
          # P1: the shell's tree holds no PAM context, session lock or Lock
          # singleton. The polkit agent moves in F4b, which adds it here.
          auth-split-shell = pkgs.runCommand "vogix-auth-split-shell" { } ''
            tree=${self.packages.${pkgs.stdenv.hostPlatform.system}.vogix-desktop-qml}
            if grep -rlE 'PamContext|WlSessionLock' "$tree" || grep -qE '^singleton Lock ' "$tree/Services/qmldir"; then
              echo "P1: the shell's tree still holds the lock (above)"; exit 1
            fi
            touch $out
          '';
          # P2: vogix-auth's tree loads nothing from config: no plugins, no
          # registry, no component created from a path.
          auth-split-auth = pkgs.runCommand "vogix-auth-split-auth" { } ''
            tree=${self.packages.${pkgs.stdenv.hostPlatform.system}.vogix-auth-qml or (throw "P2: no vogix-auth-qml package")}
            if [ -e "$tree/plugins" ] || grep -rlE 'PluginRegistry|createComponent|setSource' "$tree"; then
              echo "P2: vogix-auth's tree can load from config (above)"; exit 1
            fi
            grep -q 'PamContext' "$tree/Services/Lock.qml"
            touch $out
          '';
          # P5 and P6, from vogix's own modules: restore set false explicitly,
          # and a switch keeps the running vogix-auth.
          auth-split-modules =
            let
              home = configType: (home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
                  {
                    home = { username = "t"; homeDirectory = "/home/t"; stateVersion = "24.11"; };
                    wayland.windowManager.hyprland = { enable = true; inherit configType; };
                    programs.vogix = { enable = true; desktop.enable = true; };
                  }
                ];
              }).config;
              hyprlang = (home "hyprlang").wayland.windowManager.hyprland.settings;
              lua = (home "lua").wayland.windowManager.hyprland.settings;
              restore = hyprlang.misc.allow_session_lock_restore or null;
              restoreLua = lua.config.misc.allow_session_lock_restore or null;
              strayLua = lua ? misc;
              switch = (home "hyprlang").systemd.user.services.vogix-auth.Unit.X-SwitchMethod or null;
            in
            assert restore == false || throw "P5: allow_session_lock_restore is ${builtins.toJSON restore}, not set false";
            assert (restoreLua == false && !strayLua) || throw "P5 (Lua): allow_session_lock_restore must sit in settings.config.misc (hl.config), not a top-level misc (hl.misc)";
            assert switch == "keep-old" || throw "P6: vogix-auth's X-SwitchMethod is ${builtins.toJSON switch}";
            pkgs.runCommand "vogix-auth-split-modules" { } "touch $out";

          # openrgb.service as vogix.openrgb runs it, against the real
          # OpenRGB server: Type=notify readiness (listening when a restart
          # returns), the settings merge into OpenRGB.json, and stock
          # nixpkgs OpenRGB failing that unit's start; the module wiring
          # and its readiness assertion are checked at instantiation.
          openrgb-readiness = import ./nix/vm/tests/openrgb-readiness.nix { inherit pkgs self; };

          # The NixOS machine module at evaluation (nix/checks/machine-contract.nix):
          # machine.json for the dram-rgb, keychron-k2-he and kraken-elite
          # modules, the owner units and when each exists, the machine
          # owner's default and the console colours following it, which
          # user's console app reloads the VT palette, and the
          # declarations the module refuses (an OpenRGB server without
          # readiness, a command outside the store, a non-vogix owner, the
          # removed vogix.hardware.themeApply, ill-typed devices).
          machine-contract = machineContract.contract;

          # `vogix machine validate`, the owner units' own loader, accepts
          # that rendered machine.json and a palette the owner's CLI
          # published, and refuses each with a field the schema lacks.
          machine-contract-validate = machineContract.validate;

          # The VT palette the system is built with is the one the runtime
          # applies, for a theme of each scheme: the machine owner's
          # console.colors, their theme package's console/palette and
          # `vogix theme refresh`'s render of templates/<scheme>/console.palette.vogix
          # (nix/checks/machine-contract.nix).
          console-palette = machineContract.console;

          # The machine surfaces as the NixOS module declares them, fed by
          # the declared owner's real CLI: vogix-machine (the kernel VT
          # palette, sysfs checked with no VT switch; a command device re-run
          # on a hidraw hot-add) and vogix-openrgb against the real OpenRGB
          # server with Debug, DDP and Govee devices (colours observed on
          # OpenRGB's own DDP and Govee wire output, confirmed at protocol 6
          # and sent at protocol 5 after a switch); theme changes, a set
          # whose commit fails and an undo or redo whose history write fails,
          # another user's apply, a planted palette, SIGHUP and the resume
          # unit, openrgb restarts and a killed server, and a reboot that
          # applies the palette before systemd-user-sessions. `vogix machine
          # inspect` captures the raw controller payloads into $out/capture
          # and the published palette into $out/published (tests/fixtures).
          machine-release = import ./nix/vm/tests/machine-release.nix testArgs;

          # The input engine as the vogix-input system user, with no capability (F1a).
          input-daemon = import ./nix/vm/tests/input-daemon.nix testArgs;
        }
      );

      # Development shells - using devenv
      # Note: Use 'devenv shell' for development instead of 'nix develop'
      # (devShells kept commented out; the dev environment lives in devenv.nix)
      # devShells = forAllSystems (system:
      #   let
      #     pkgs = import nixpkgs {
      #       inherit system;
      #       config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
      #     };
      #   in
      #   {
      #     default = devenv.lib.mkShell {
      #       inherit inputs pkgs;
      #       modules = [ ./devenv.nix ];
      #     };
      #   }
      # );

      # Apps for easy access
      # On-demand measurements, not checks: `nix flake check` doesn't build them (QG2gt).
      legacyPackages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackageNames;
          };
          testArgs = {
            inherit pkgs home-manager self;
            vogix16Themes = inputs.vogix16-themes;
          };
          guiCpu = measure: import ./nix/vm/tests/desktop-hyprland.nix (testArgs // { inherit measure; });
        in
        {
          measurements = {
            desktop-gui-cpu-1080p = guiCpu { xres = 1920; yres = 1080; };
            desktop-gui-cpu-2160p = guiCpu { xres = 3840; yres = 2160; };
            # One window per boot, five boots: interleave before and after (the architect, QG2g).
            desktop-gui-cpu-2160p-runs = nixpkgs.lib.genAttrs [ "1" "2" "3" "4" "5" ]
              (run: guiCpu { xres = 3840; yres = 2160; windows = 1; inherit run; });
          };
        }
      );

      apps = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          # VM launcher with eval cache disabled to ensure fresh builds during development
          vogix-vm = {
            type = "app";
            program = "${pkgs.writeShellScript "vogix-vm" ''
              echo "Building and launching VM with eval cache disabled..."
              nix build .#nixosConfigurations.vogix-test-vm.config.system.build.vm \
                --option eval-cache false \
                --no-link \
                --print-out-paths | while read vm_path; do
                "$vm_path/bin/run-vogix-test-vm"
              done
            ''}";
          };

          # Development helper that disables eval cache to avoid stale results
          # when modifying application modules during active development
          dev-check = {
            type = "app";
            program = "${pkgs.writeShellScript "dev-check" ''
              echo "Running flake checks with eval cache disabled (for development)..."
              nix flake check --option eval-cache false "$@"
            ''}";
          };
        }
      );
    };
}
