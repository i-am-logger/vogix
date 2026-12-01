# The desktop shell on a real compositor: nixpkgs' Hyprland on the VM's
# virtio-gpu (DRM backend, software-rendered), started by greetd the way
# the hosts start it, with the home-manager vogix desktop, the input
# engine, PipeWire + WirePlumber and the session bus. The nodes boot in
# turn: `lua` runs Hyprland's Lua config provider and every gate below
# but the last, `hyprlang` (only before Hyprland 0.57, which removed it)
# the legacy provider and the gates whose command path differs between
# the two, and `luks` a root filesystem on LUKS for the last.
#
# Input goes through the compositor as a user's would: pointer moves and
# clicks over the virtual-pointer protocol (wlrctl), keys through QEMU's
# keyboard, which the input engine grabs and re-emits. Observations are
# hyprctl -j, the `vogix desktop` status verbs (`bar geometry` places the
# click targets), the shell's journal, unit state and, for what only the
# screen shows (the focused workspace box, no focus brackets), the pixels
# of the output as QEMU scans it out.
#
# Gates, one function each (a failing gate is reported and the run goes
# on, so one boot names every failure):
#   session-restore     the session's start runs vogix-theme-restore once,
#                       after graphical-session.target, and it succeeds
#   mode-border         the input engine paints the mode's border colour
#                       when it starts against a running compositor, read
#                       back from the compositor
#   mode-border-stall   an engine started while the compositor has not
#                       answered yet still paints it, once it answers
#   mode-border-reload  a config reload resets the border; the engine
#                       paints the mode's colour again
#   network-backend     NetworkManager starting after the shell restarts
#                       the shell exactly once, cleanly, and it attaches
#   keyboard-active     the LANG cell lights the keyboard's active layout by
#                       index, following switches
#   keyboard-reload     the LANG cell follows a layout list changed at runtime
#   workspace-click     clicking a workspace box focuses that workspace
#   no-focus-brackets   no accent bracket at the focused window's corners (retired, SH1)
#   panel-placement     a bar widget's panel opens beside its bar, centred
#   control-panel       the control centre opens, 3 toggles Quiet, Escape closes
#                       on the widget; a verb-opened one under the top bar
#   notification-place  notification cards clear the top bar and right rail
#   notification-default-action  a click on a card body invokes the
#                       sender's default action and the card closes
#   notification-activation-token  invoking it sends ActivationToken for
#                       that notification before ActionInvoked
#   tray-menu           a tray item's menu opens against its icon
#   screencast          a screen capture session lights PRIVACY while it runs
#   vu-out              a −6 dBFS tone reads −6 dB on the output VU, at full
#                       and at half sink volume, on a sink whose monitor
#                       carries its volume and on one whose monitor does not
#   vu-mic              the same tone through a virtual microphone reads
#                       −6 dB on the MIC VU
#   taps-pipewire       spectrum and scope taps return after PipeWire restarts
#   lock-sampling       a locked session samples nothing; unlocking resumes
#   network-lock        a NetworkManager restart due while locked waits for
#                       the unlock
#   root-gauge-device   the root gauge names the dm-N device a LUKS root
#                       is counted under in /proc/diskstats
{ pkgs
, home-manager
, self
  # A desktop.json font.size other than the shipped one (null: shipped), so
  # the run checks the surfaces follow the type root.
, fontSize ? null
  # QG2gt: { xres, yres } runs the GUI-CPU measurement instead of the gates.
, measure ? null
, ...
}:

let
  inherit (pkgs) lib;

  # The type root the run's surfaces are sized from, and the one their sizes
  # were tuned at (desktop.json's font.reference, defaults.nix's tunedFontSize).
  shippedFont = (import ../../modules/desktop/defaults.nix { }).font.size;
  tunedFont = (import ../../modules/desktop/defaults.nix { }).tunedFontSize;
  runFont = if fontSize == null then shippedFont else fontSize;

  # release's switch gate for ads-dev1, byte for byte (decisions/0245, FX1v).
  switchGate = ./switch-gate.sh;

  # Hyprland 0.57 removed the hyprlang config provider and its IPC; the
  # `hyprlang` node runs only against an older Hyprland
  hyprlangSupported = lib.versionOlder pkgs.hyprland.version "0.57";

  # A StatusNotifierItem with a one-entry menu, as Qt exports any tray
  # application's: the item and its menu over com.canonical.dbusmenu. The
  # entry logs when it is triggered.
  trayIcon = pkgs.runCommand "vogix-test-tray.png" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
    magick -size 32x32 xc:'#ff00ff' png:$out
  '';
  trayQml = pkgs.writeText "vogix-test-tray.qml" ''
    import QtQuick
    import Qt.labs.platform

    SystemTrayIcon {
        visible: true
        icon.source: "file://${trayIcon}"
        tooltip: "vogix test tray"
        menu: Menu {
            MenuItem {
                text: "vogix-test-item"
                onTriggered: console.log("TRAY-ACTIVATED vogix-test-item")
            }
        }
    }
  '';
  trayClient = pkgs.writeShellScriptBin "vogix-test-tray" ''
    export QT_PLUGIN_PATH=${pkgs.qt6.qtbase}/${pkgs.qt6.qtbase.qtPluginPrefix}:${pkgs.qt6.qtwayland}/${pkgs.qt6.qtbase.qtPluginPrefix}
    export QML_IMPORT_PATH=${pkgs.qt6.qtdeclarative}/${pkgs.qt6.qtbase.qtQmlPrefix}
    exec ${pkgs.qt6.qtdeclarative}/bin/qml --apptype widget ${trayQml}
  '';

  # The VU reference: a 30 s, 1 kHz stereo sine peaking at −6.00 dBFS. 32-bit
  # float, so no dither moves the peak, and 48 samples a period at 48 kHz,
  # so every period has a sample on the crest. The build fails unless sox
  # measures that peak.
  tone = pkgs.runCommand "vogix-test-tone-6dbfs.wav" { nativeBuildInputs = [ pkgs.sox pkgs.gawk ]; } ''
    sox -n -r 48000 -c 2 -e floating-point -b 32 -t wav $out synth 30 sine 1000 vol -6dB
    peak=$(sox $out -n stat 2>&1 | awk '/^Maximum amplitude/ { print $3 }')
    awk -v p="$peak" 'BEGIN {
      db = 20 * log(p) / log(10)
      if (db < -6.005 || db > -5.995) { printf "tone peak %s is %.4f dBFS\n", p, db; exit 1 }
    }'
  '';

  # The root filesystem on LUKS, as an encrypted install has it. The node's
  # root disk starts empty: on first boot the initrd LUKS-formats it and
  # puts ext4 inside, then systemd-cryptsetup opens it with a key file as
  # /dev/mapper/cryptroot. The filesystem is made before that open because
  # systemd holds back an encrypted device with no filesystem on it
  # (99-systemd.rules: it may still be being formatted), so a mount that
  # formats on demand would wait for it forever.
  luksKey = pkgs.writeText "vogix-test-luks.key" "vogix test root key\n";
  luksRoot = { pkgs, ... }:
    let
      disk = "/dev/disk/by-id/virtio-root";
      diskUnit = "dev-disk-by\\x2did-virtio\\x2droot.device";
      key = "/etc/vogix-test-luks.key";
    in
    {
      virtualisation.useDefaultFilesystems = false;
      virtualisation.fileSystems."/" = {
        device = "/dev/mapper/cryptroot";
        fsType = "ext4";
      };
      boot.initrd.luks.devices.cryptroot = {
        device = disk;
        keyFile = key;
      };
      boot.initrd.systemd.contents.${key}.source = luksKey;
      boot.initrd.systemd.extraBin.cryptsetup = "${pkgs.cryptsetup}/bin/cryptsetup";
      boot.initrd.systemd.services.vogix-test-luks-format = {
        description = "LUKS-format the empty root disk, with ext4 inside";
        requiredBy = [ "systemd-cryptsetup@cryptroot.service" ];
        before = [ "systemd-cryptsetup@cryptroot.service" ];
        requires = [ diskUnit ];
        after = [ diskUnit ];
        unitConfig.DefaultDependencies = false;
        serviceConfig.Type = "oneshot";
        script = ''
          if ! cryptsetup isLuks ${disk}; then
            cryptsetup luksFormat -q --iter-time=1 --key-file=${key} ${disk}
            cryptsetup open --key-file=${key} ${disk} vogix-test-mkfs
            mkfs.ext4 -q /dev/mapper/vogix-test-mkfs
            cryptsetup close vogix-test-mkfs
          fi
        '';
      };
    };

  display = if measure == null then { xres = 1920; yres = 1080; } else measure;
  # QG2gt (the architect's method, on QG2g's row): the shell main thread's CPU
  # (utime + stime) over fixed windows while the spectrum and the peaks run on a
  # fixed tone. Two windows in one boot give the A/A spread.
  measureScript = ''
    WINDOW_S = 60
    WINDOWS = ${toString (display.windows or 2)}
    d = Desktop(lua, "lua")
    d.boot()
    d.run("systemd-run --user --collect --unit=vogix-measure-tone sh -c " + shlex.quote(f"while :; do pw-play {TONE}; done"))
    d.poll("pgrep -u vogix -x cava", lambda o: o.strip() != "", 30, "the spectrum tap (cava) runs")
    pid = d.run("systemctl --user show -p MainPID --value vogix-desktop.service").strip()
    comm = d.run(f"cat /proc/{pid}/comm").strip()
    ticks = int(d.run("getconf CLK_TCK").strip())

    def gui_ticks() -> int:
        fields = d.run(f"cat /proc/{pid}/task/{pid}/stat").rsplit(")", 1)[1].split()
        return int(fields[11]) + int(fields[12])

    time.sleep(10)
    for window in range(1, WINDOWS + 1):
        start = gui_ticks()
        time.sleep(WINDOW_S)
        used = gui_ticks() - start
        print(f"GUI-CPU ${toString display.xres}x${toString display.yres} {comm} window={window} ms={used * 1000 // ticks} over {WINDOW_S} s")
  '';

  node = { dialect, networkManager, luks ? false }: { ... }: {
    imports = [
      self.nixosModules.default
      home-manager.nixosModules.home-manager
    ] ++ lib.optional luks luksRoot;

    nixpkgs.overlays = [ self.overlays.default ];

    vogix.enable = true;

    users.users.vogix = {
      isNormalUser = true;
      uid = 1000;
      password = "vogix";
    };

    # F8: starting a system unit asks the shell's polkit agent, as vogix.
    security.polkit = {
      enable = true;
      adminIdentities = [ "unix-user:vogix" ];
    };

    # greetd starts the session as it does on the hosts; the initial
    # session logs the user straight in.
    programs.hyprland.enable = true;
    services.greetd = {
      enable = true;
      settings = {
        default_session.command = "${pkgs.greetd}/bin/agreety --cmd start-hyprland";
        initial_session = {
          command = "start-hyprland";
          user = "vogix";
        };
      };
    };

    # No sound hardware: a null sink WirePlumber picks as the default.
    services.pipewire = {
      enable = true;
      wireplumber.enable = true;
      extraConfig.pipewire."90-vogix-null-sink" = {
        "context.objects" = [{
          factory = "adapter";
          args = {
            "factory.name" = "support.null-audio-sink";
            "node.name" = "vogix-null-sink";
            "node.description" = "VM null sink";
            "media.class" = "Audio/Sink";
            "audio.position" = [ "FL" "FR" ];
            "monitor.channel-volumes" = true;
          };
        }];
      };
    };

    # Installed but not started at boot: the shell comes up without it,
    # and the test starts it.
    networking.networkmanager = lib.mkIf networkManager {
      enable = true;
      unmanaged = [ "*" ];
    };
    systemd.services = lib.mkMerge [
      (lib.mkIf networkManager {
        NetworkManager.wantedBy = lib.mkForce [ ];
        NetworkManager-wait-online.wantedBy = lib.mkForce [ ];
      })
      # F8: a unit only an admin may start; the gate checks it ran.
      {
        vogix-f8-marker = {
          serviceConfig.Type = "oneshot";
          script = "touch /run/vogix-f8-ran";
        };
      }
    ];

    environment.systemPackages = [
      pkgs.dbus
      pkgs.jq
      pkgs.wlrctl
      pkgs.wl-mirror
      pkgs.foot
      pkgs.libnotify
      trayClient
    ];

    # The graphical session's environment for commands the test runs as
    # the user: the user manager holds what Hyprland exported.

    environment.etc."vogix-session.sh".text = ''
      export XDG_RUNTIME_DIR=/run/user/$(id -u)
      export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
      eval "$(systemctl --user show-environment \
        | grep -E '^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|XDG_CURRENT_DESKTOP|XDG_SESSION_TYPE)=' \
        | sed 's/^/export /')"
    '';

    # F4t: the deploy the switch-while-locked gate makes. It changes the
    # shell's unit (ExecStart), not desktop.json.
    specialisation.switched.configuration.home-manager.users.vogix.programs.vogix.desktop.detailedLogs =
      lib.mkForce true;

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      sharedModules = [ self.homeManagerModules.default ];
      users.vogix = {
        home.stateVersion = "24.11";
        programs.vogix = {
          enable = true;
          appearance.prebuiltThemes = [ "aware" ];
          # A layout whose first entry is not English, so the active entry
          # is told apart by index.
          behavior.input.kbLayout = "de,us";
          desktop = {
            enable = true;
            # The default layout and bars; only the idle stages are off, so
            # a slow run is never dimmed, blanked or locked under a gate.
            idle = {
              dim = null;
              lock = null;
              screenOff = null;
            };
          } // lib.optionalAttrs (fontSize != null) { font.size = fontSize; };
        };
        wayland.windowManager.hyprland = {
          enable = true;
          package = null;
          portalPackage = null;
          configType = dialect;
          # LD2y, LD3u: Super+Return runs `exec, $TERMINAL`. The terminal is
          # named in Hyprland's env only, as a user's config names it; vogix
          # must carry it into the user manager for the exec's unit.
          settings.env =
            if dialect == "lua"
            then [{ _args = [ "TERMINAL" "foot" ]; }]
            else [ "TERMINAL,foot" ];
        };
      };
    };

    virtualisation = {
      memorySize = 4096;
      cores = 4;
      qemu.options = [ "-vga none" "-device virtio-gpu-pci,xres=${toString display.xres},yres=${toString display.yres}" ];
    };
    system.stateVersion = "24.11";
  };
in
pkgs.testers.nixosTest {
  name = "vogix-desktop-hyprland" + lib.optionalString (fontSize != null) "-font-${toString fontSize}"
    + lib.optionalString (measure != null) "-gui-cpu-${toString display.yres}p"
    + lib.optionalString (measure != null && measure ? run) "-run-${toString measure.run}";

  nodes = if measure != null then { lua = node { dialect = "lua"; networkManager = true; }; } else {
    lua = node { dialect = "lua"; networkManager = true; };
    luks = node { dialect = "lua"; networkManager = false; luks = true; };
  } // lib.optionalAttrs hyprlangSupported {
    hyprlang = node { dialect = "hyprlang"; networkManager = false; };
  };

  testScript = ''
    import json
    import os
    import re
    import shlex
    import time
    from typing import Any, Callable

    # A surface tuned at N px is N at the shipped type root and scales with
    # the run's (Metrics.px); a layer's width is whole pixels.
    RUN_FONT, TUNED_AT = ${toString runFont}, ${toString tunedFont}

    # The commit the run tests, so its log proves which one it was.
    print("vogix rev ${self.rev or self.dirtyRev or "unknown"}, font.size ${toString runFont}")

    def tuned(px: float) -> Callable[[dict], bool]:
        want = px * RUN_FONT / TUNED_AT
        return lambda s: abs(s["w"] - want) <= 1

    Rect = tuple[int, int, int, int]
    failures: list[str] = []

    PASSWORD = "vogix"
    NM_LINE = "NetworkBackend: NetworkManager appeared after the shell started; restarting to attach"


    def gate(name: str, fn: Callable[[], None]) -> None:
        print(f"=== GATE {name}")
        try:
            fn()
            print(f"PASS {name}")
        except Exception as e:
            print(f"FAIL {name}: {e}")
            failures.append(f"{name}: {e}")


    class Desktop:
        def __init__(self, m: Any, dialect: str) -> None:
            self.m = m
            self.dialect = dialect
            self.width = 0
            self.height = 0

        def user(self, cmd: str) -> str:
            return "su - vogix -c " + shlex.quote(". /etc/vogix-session.sh; " + cmd)

        def run(self, cmd: str) -> str:
            return self.m.succeed(self.user(cmd))

        def attempt(self, cmd: str) -> str:
            return self.m.execute(self.user(cmd + " 2>&1"))[1]

        def poll(self, cmd: str, ok: Callable[[str], bool], timeout: float, what: str) -> str:
            deadline = time.monotonic() + timeout
            last = ""
            while True:
                last = self.attempt(cmd).strip()
                if ok(last):
                    return last
                if time.monotonic() > deadline:
                    raise Exception(f"{what}: not within {timeout} s (last `{cmd}`: {last!r})")
                time.sleep(0.2)

        def boot(self) -> None:
            self.m.start()
            self.m.wait_for_unit("multi-user.target")
            self.m.wait_until_succeeds(self.user("hyprctl -j monitors | jq -e 'length > 0'"), timeout=120)
            mon = json.loads(self.run("hyprctl -j monitors"))[0]
            self.width, self.height = mon["width"], mon["height"]
            status = json.loads(self.run("hyprctl -j status"))
            assert status["configProvider"] == self.dialect, f"config provider: {status}"
            self.wait_shell()

        def wait_shell(self) -> None:
            self.poll("vogix desktop status", lambda o: "shell: running" in o, 120, "shell answers")
            self.poll("vogix desktop bar geometry", lambda o: " top workspaces " in o, 60, "bars placed")

        def dispatch(self, lua: str, hyprlang: str) -> None:
            self.run("hyprctl dispatch " + shlex.quote(lua if self.dialect == "lua" else hyprlang))

        def focus_workspace(self, n: int) -> None:
            self.dispatch(f'hl.dsp.focus({{ workspace = "{n}" }})', f"workspace {n}")
            self.poll("hyprctl -j activeworkspace", lambda o: json.loads(o)["id"] == n, 10,
                      f"workspace {n} focused")

        def widget(self, edge: str, name: str) -> Rect:
            for line in self.run("vogix desktop bar geometry").splitlines():
                f = line.split()
                if len(f) == 7 and f[1] == edge and f[2] == name:
                    return int(f[3]), int(f[4]), int(f[5]), int(f[6])
            raise Exception(f"no {edge} {name} in bar geometry")

        def layers(self) -> list[dict[str, Any]]:
            out = []
            for mon in json.loads(self.run("hyprctl -j layers")).values():
                for level, surfaces in mon["levels"].items():
                    for s in surfaces:
                        out.append(dict(s, level=int(level)))
            return out

        def await_layer(self, ok: Callable[[dict[str, Any]], bool], timeout: float, what: str) -> dict[str, Any]:
            deadline = time.monotonic() + timeout
            while True:
                found = [s for s in self.layers() if ok(s)]
                if found:
                    return found[0]
                if time.monotonic() > deadline:
                    raise Exception(f"{what}: no such layer within {timeout} s: {self.layers()}")
                time.sleep(0.2)

        def await_no_layer(self, ok: Callable[[dict[str, Any]], bool], timeout: float, what: str) -> None:
            deadline = time.monotonic() + timeout
            while [s for s in self.layers() if ok(s)]:
                if time.monotonic() > deadline:
                    raise Exception(f"{what}: layer still mapped after {timeout} s")
                time.sleep(0.2)

        def pointer_to(self, x: int, y: int) -> None:
            for _ in range(6):
                cx, cy = (int(float(v)) for v in self.run("hyprctl cursorpos").split(","))
                if (cx, cy) == (x, y):
                    return
                self.run(f"wlrctl pointer move {x - cx} {y - cy}")
            raise Exception(f"pointer did not reach {x},{y}")

        def click(self, x: int, y: int, button: str = "left") -> None:
            self.pointer_to(x, y)
            self.run(f"wlrctl pointer click {button}")

        def journal(self, unit: str) -> str:
            return self.m.succeed(f"journalctl --no-pager -o cat _SYSTEMD_USER_UNIT={unit}")

        def prop(self, unit: str, name: str) -> str:
            return self.run(f"systemctl --user show {unit} -p {name} --value").strip()

        def lock(self) -> None:
            self.run("vogix desktop lock")
            self.poll("vogix desktop lock status", lambda o: o == "secure", 10, "session locked")

        def unlock(self) -> None:
            self.m.send_chars(PASSWORD + "\n")
            self.poll("vogix desktop lock status", lambda o: o == "unlocked", 15, "session unlocked")

        def desktop_json(self) -> dict[str, Any]:
            return json.loads(self.run("cat ~/.local/state/vogix/desktop.json"))

        def bar_sizes(self) -> dict[str, int]:
            # As the shell takes it (Scale.barThickness): a set size, else the
            # tuned thickness following the type root, rounded half up like Math.round.
            document = self.desktop_json()
            reference = document["font"]["reference"]

            def thickness(b: dict) -> int:
                return b["size"] if b["sizing"] == "fixed" else int(b["size"] * RUN_FONT / reference + 0.5)
            return {e: (thickness(b) if b["enable"] else 0) for e, b in document["bars"].items()}

        def accent(self) -> tuple[int, int, int]:
            return self.bar_colour("accent")

        def bar_colour(self, token: str) -> tuple[int, int, int]:
            """The theme colour a bar surface token resolves to."""
            slot = self.desktop_json()["surfaces"]["bar"][token]["slot"]
            theme = json.loads(self.run("cat ~/.config/vogix-desktop/theme.json"))
            hexa = theme["semantic"][slot].lstrip("#")
            return int(hexa[0:2], 16), int(hexa[2:4], 16), int(hexa[4:6], 16)

        def find_color(self, area: Rect, color: tuple[int, int, int]) -> Rect | None:
            """The bounding box of `color` inside `area`, read from the output."""
            path = os.path.join(os.environ.get("TMPDIR", "/tmp"), "vogix-screen.ppm")
            self.m.send_monitor_command(f"screendump {path}")
            with open(path, "rb") as f:
                data = f.read()
            magic, dims, _depth, pixels = data.split(b"\n", 3)
            assert magic == b"P6", "screendump is not a binary PPM"
            w = int(dims.split()[0])
            ax, ay, aw, ah = area
            xs: list[int] = []
            ys: list[int] = []
            for y in range(ay, ay + ah):
                row = (y * w) * 3
                for x in range(ax, ax + aw):
                    i = row + x * 3
                    px = pixels[i], pixels[i + 1], pixels[i + 2]
                    if all(abs(px[k] - color[k]) <= 6 for k in range(3)):
                        xs.append(x)
                        ys.append(y)
            if not xs:
                return None
            return min(xs), min(ys), max(xs) - min(xs) + 1, max(ys) - min(ys) + 1


    def gate_network_backend(d: Desktop) -> None:
        # The shell started while NetworkManager was down.
        assert "Network will not work" in d.journal("vogix-desktop.service"), \
            "the shell did not start without a network backend"
        pid, restarts = d.prop("vogix-desktop", "MainPID"), int(d.prop("vogix-desktop", "NRestarts"))
        d.m.succeed("systemctl start NetworkManager")
        d.poll("systemctl --user show vogix-desktop -p MainPID --value",
               lambda o: o not in ("", "0", pid), 10, "shell restarted after NetworkManager appeared")
        after = int(d.prop("vogix-desktop", "NRestarts"))
        assert after == restarts + 1, f"NRestarts {restarts} -> {after}, expected one restart"
        assert d.prop("vogix-desktop", "Result") == "success", "the restart was not a clean exit"
        count = d.journal("vogix-desktop.service").count(NM_LINE)
        assert count == 1, f"the attach restart was logged {count} times"
        d.wait_shell()


    GET_BORDER = "hyprctl -j getoption general:col.active_border"


    def border_colour(reply: str) -> str:
        """The first colour of a getoption reply for the active border, AARRGGBB."""
        try:
            doc = json.loads(reply)
        except ValueError:
            return ""
        # A gradient reads as "<colour>... <angle>deg"; the Lua provider
        # reports it as `gradient`, hyprlang as a `custom` type.
        return (str(doc.get("gradient") or doc.get("custom") or "").split() or [""])[0].lower()


    def mode_border(d: Desktop) -> str:
        """The border the engine owes the current mode: its slot in input.json's
        modeColors, resolved through the current theme's semantic palette."""
        state = "~/.local/state/vogix"
        mode = d.run(f"cat {state}/current-mode").strip()
        slot = json.loads(d.run(f"cat {state}/input.json"))["modeColors"][mode]["slot"]
        theme = json.loads(d.run(f"cat {state}/current-theme/vogix-desktop/theme.json"))
        return "ff" + theme["semantic"][slot].lstrip("#").lower()


    def set_active_border(d: Desktop, rgb: str) -> None:
        if d.dialect == "lua":
            d.run("hyprctl eval " + shlex.quote(f'hl.config({{ ["general.col.active_border"] = "rgb({rgb})" }})'))
        else:
            d.run("hyprctl keyword general:col.active_border " + shlex.quote(f"rgb({rgb})"))


    def gate_mode_border(d: Desktop) -> None:
        # Every theme apply also paints the mode's border, the session
        # start's vogix-theme-restore included, so the colour at session
        # start does not tell whether the engine painted it. Over a
        # sentinel border, the engine alone restarts against the running
        # compositor: only its startup paint can bring the mode's colour
        # back.
        want, sentinel = mode_border(d), "123456"
        set_active_border(d, sentinel)
        d.poll(GET_BORDER, lambda o: border_colour(o) == "ff" + sentinel, 5, "the sentinel border is set")
        d.run("systemctl --user restart vogix-input")
        d.poll(GET_BORDER, lambda o: border_colour(o) == want, 10,
               f"the restarted engine paints the mode's colour {want}")


    def gate_mode_border_stall(d: Desktop) -> None:
        # The engine starts while the compositor accepts connections but has
        # not answered them yet, as at session start. It must not write in a
        # guessed dialect, and the border must be painted once it answers.
        want, sentinel = mode_border(d), "123456"
        set_active_border(d, sentinel)
        d.poll(GET_BORDER, lambda o: border_colour(o) == "ff" + sentinel, 5, "the sentinel border is set")
        pid = json.loads(d.run("hyprctl instances -j"))[0]["pid"]
        running = "journalctl --user -u vogix-input -o cat | grep -c 'vogix input running'"
        started = int(d.attempt(running).strip() or "0")
        d.run("systemctl --user stop vogix-input")
        d.m.succeed(f"kill -STOP {pid}")
        try:
            d.run("systemctl --user start vogix-input")
            d.poll(running, lambda o: o.isdigit() and int(o) > started, 15,
                   "the engine started while the compositor was stopped")
        finally:
            d.m.succeed(f"kill -CONT {pid}")
        d.poll(GET_BORDER, lambda o: border_colour(o) == want, 10,
               f"the mode's colour {want} is painted once the compositor answers")


    TONE = "${tone}"
    TONE_DB = -6.0


    def vu_tolerance(d: Desktop) -> float:
        """How far a VU reading of a steady tone may be from the tone's level.

        The meters publish their level quantized to 1/steps of the
        [floorDb, 0] window (Ballistics.steps), rounded to nearest, so a
        reading is at most half a step from the level it shows. The attack
        is instant and the release and the peak cap act only when the input
        falls, so a steady tone's level sits on its peak every tick, and the
        rounding is the whole error."""
        qml = d.run("cat ~/.config/quickshell/vogix/Components/Ballistics.qml")
        found = re.search(r"readonly property int steps: (\d+)", qml)
        assert found, "Ballistics.qml has no steps property"
        steps = int(found.group(1))
        floor = ((d.desktop_json().get("meters") or {}).get("vu") or {}).get("floorDb", -40)
        step = abs(floor) / steps
        reported = json.loads(d.run("vogix desktop vu"))["stepDb"]
        assert abs(reported - step) < 1e-9, f"vu reports a {reported} dB step, the meter's is {step}"
        return step / 2


    def vu_holds(d: Desktop, key: str, want: float, tol: float, what: str) -> None:
        """`key` of `vogix desktop vu` reads want ± tol, and keeps reading it
        for longer than the peak cap holds."""
        def ok(reply: str) -> bool:
            try:
                value = json.loads(reply)[key]
            except (ValueError, KeyError):
                return False
            values = value if isinstance(value, list) else [value]
            return None not in values and all(abs(v - want) <= tol for v in values)

        d.poll("vogix desktop vu", ok, 15, f"{what} reads {want} dB ± {tol}")
        end = time.monotonic() + 1.5
        while time.monotonic() < end:
            reply = d.attempt("vogix desktop vu").strip()
            assert ok(reply), f"{what} left {want} dB ± {tol} while the tone played: {reply}"
            time.sleep(0.2)
        print(f"VU {what}: {reply}")


    def node_id(d: Desktop, name: str) -> int:
        query = ("pw-dump | jq -r '.[] | select(.type == \"PipeWire:Interface:Node\""
                 + f" and .info.props[\"node.name\"] == \"{name}\") | .id'")
        return int(d.poll(query, lambda o: o.isdigit(), 10, f"PipeWire node {name}"))


    def node_prop(d: Desktop, name: str, key: str) -> str:
        """A PipeWire node's property, or "unset"."""
        query = ("pw-dump | jq -r '.[] | select(.type == \"PipeWire:Interface:Node\""
                 + f" and .info.props[\"node.name\"] == \"{name}\") | .info.props[\"{key}\"] // \"unset\"'")
        return d.run(query).strip()


    def vu_out_on(d: Desktop, sink: str, tol: float) -> None:
        """The tone on `sink`, made the default, reads the tone's level on the
        output VU at full and at half sink volume: the meter reads the level
        applications send, before the sink's volume."""
        sid = node_id(d, sink)
        d.run(f"wpctl set-default {sid} && wpctl set-volume {sid} 1.0")
        d.poll("wpctl inspect @DEFAULT_AUDIO_SINK@", lambda o: f'node.name = "{sink}"' in o, 10,
               f"{sink} is the default sink")
        d.run(f"systemd-run --user --collect --unit=vogix-test-tone pw-play {TONE}")
        try:
            vu_holds(d, "out", TONE_DB, tol, f"the output VU on {sink} at full volume")
            d.run(f"wpctl set-volume {sid} 0.5")
            vu_holds(d, "out", TONE_DB, tol, f"the output VU on {sink} at half volume")
        finally:
            d.attempt("systemctl --user stop vogix-test-tone")


    def gate_vu_out(d: Desktop) -> None:
        # Both kinds of virtual sink: the VM's, whose monitor carries its
        # volume (monitor.channel-volumes), and one made here with PipeWire's
        # default, whose monitor carries the signal before the volume.
        # quickshell divides the peak by the sink's volume on both.
        tol = vu_tolerance(d)
        home, plain = "vogix-null-sink", "vogix-test-plain-sink"
        before = d.run("wpctl get-volume @DEFAULT_AUDIO_SINK@").split()[1]
        got = node_prop(d, home, "monitor.channel-volumes")
        assert got == "true", f"{home} has monitor.channel-volumes {got!r}"
        d.run("pw-cli create-node adapter '{ factory.name = support.null-audio-sink"
              f" node.name = {plain} media.class = Audio/Sink"
              " audio.position = [ FL FR ] object.linger = true }'")
        plain_id = node_id(d, plain)
        try:
            got = node_prop(d, plain, "monitor.channel-volumes")
            assert got == "unset", f"{plain} has monitor.channel-volumes {got!r}"
            vu_out_on(d, home, tol)
            vu_out_on(d, plain, tol)
        finally:
            home_id = node_id(d, home)
            d.run(f"wpctl set-default {home_id} && wpctl set-volume {home_id} {before}")
            d.attempt(f"pw-cli destroy {plain_id}")


    def gate_vu_mic(d: Desktop) -> None:
        # A virtual microphone: pw-loopback's sink side takes the tone and its
        # source side, made the default input, carries it to the MIC meter.
        tol = vu_tolerance(d)
        d.run("systemd-run --user --collect --unit=vogix-test-mic pw-loopback -m '[ FL FR ]'"
              " --capture-props='media.class=Audio/Sink node.name=vogix-test-mic-in'"
              " --playback-props='media.class=Audio/Source node.name=vogix-test-mic'")
        try:
            sink, source = node_id(d, "vogix-test-mic-in"), node_id(d, "vogix-test-mic")
            d.run(f"wpctl set-volume {sink} 1.0 && wpctl set-volume {source} 1.0 && wpctl set-default {source}")
            d.run(f"systemd-run --user --collect --unit=vogix-test-mic-tone pw-play --target vogix-test-mic-in {TONE}")
            vu_holds(d, "mic", TONE_DB, tol, "the MIC VU")
        finally:
            d.attempt("systemctl --user stop vogix-test-mic-tone vogix-test-mic")


    def gate_root_gauge_device(d: Desktop) -> None:
        # The kernel device behind "/", found apart from the shell's own
        # probe: the root's major:minor under /sys/dev/block.
        majmin = d.m.succeed("findmnt -no MAJ:MIN /").strip()
        dev = d.m.succeed(f"basename \"$(readlink -f /sys/dev/block/{majmin})\"").strip()
        uuid = d.m.succeed(f"cat /sys/block/{dev}/dm/uuid").strip()
        assert uuid.startswith("CRYPT-LUKS"), f"the root {dev} is not a LUKS mapping ({uuid!r})"
        assert f" {dev} " in d.m.succeed("cat /proc/diskstats"), f"/proc/diskstats has no {dev} row"
        stats = d.poll("vogix desktop stats", lambda o: '"/"' in o and "gaugeDevice" in o, 30,
                       "the shell's block-device probe answered")
        got = json.loads(stats)["gaugeDevice"].get("/")
        assert got is not None and re.fullmatch(r"dm-[0-9]+", got), \
            f"the root gauge's device is {got!r}, not the dm-N /proc/diskstats counts"
        assert got == dev, f"the root gauge reads {got}, the root is on {dev}"


    def gate_mode_border_reload(d: Desktop) -> None:
        # A config reload, as Hyprland's autoreload runs after a switch,
        # resets every value set at runtime; the engine paints the mode's
        # border again.
        want = mode_border(d)
        d.poll(GET_BORDER, lambda o: border_colour(o) == want, 5, "the mode's colour before the reload")
        d.run("hyprctl reload")
        d.poll(GET_BORDER, lambda o: border_colour(o) == want, 5,
               f"the mode's colour {want} is painted again after a config reload")

    def gate_session_restore(d: Desktop) -> None:
        # The session's start ran the theme restore once, after
        # graphical-session.target was up, and the oneshot is inactive again.
        d.m.wait_until_succeeds(
            "journalctl -o cat _SYSTEMD_USER_UNIT=vogix-theme-restore.service | grep -qF 'Applied: aware-night'",
            timeout=60,
        )
        log = d.journal("vogix-theme-restore.service")
        assert log.count("Applied: aware-night") == 1, f"restore log: {log!r}"
        assert d.prop("vogix-theme-restore", "Result") == "success", "the restore failed"
        assert d.prop("vogix-theme-restore", "ActiveState") == "inactive", "the restore stayed active"
        ran = int(d.prop("vogix-theme-restore", "ExecMainStartTimestampMonotonic"))
        session = int(d.prop("graphical-session.target", "ActiveEnterTimestampMonotonic"))
        assert 0 < session <= ran, f"restore ran at {ran}, graphical-session.target active at {session}"


    def set_layouts(d: Desktop, layouts: str) -> None:
        if d.dialect == "lua":
            d.run("hyprctl eval " + shlex.quote(f'hl.config({{ input = {{ kb_layout = "{layouts}" }} }})'))
        else:
            d.run(f"hyprctl keyword input:kb_layout {layouts}")


    def gate_keyboard_active(d: Desktop) -> None:
        kb = "vogix desktop keyboard"
        d.poll(kb, lambda o: o.startswith("device:vogix-input layouts:de,us active:de "), 10,
               "LANG follows vogix-input with de active")
        d.run("hyprctl switchxkblayout vogix-input next")
        d.poll(kb, lambda o: " active:us " in o, 2, "LANG follows the switch to us")
        d.run("hyprctl switchxkblayout vogix-input next")
        d.poll(kb, lambda o: " active:de " in o, 2, "LANG follows the switch back to de")


    def gate_keyboard_reload(d: Desktop) -> None:
        kb = "vogix desktop keyboard"
        d.poll(kb, lambda o: " layouts:de,us " in o, 10, "LANG starts on de,us")
        set_layouts(d, "fr,de")
        try:
            d.poll(kb, lambda o: " layouts:fr,de " in o, 2, "LANG follows a runtime layout change")
        finally:
            set_layouts(d, "de,us")


    def gate_workspace_click(d: Desktop) -> None:
        # A window on each workspace keeps both boxes on the bar.
        d.focus_workspace(1)
        d.run("systemd-run --user --collect --unit=vogix-test-term1 foot")
        d.poll("hyprctl -j clients", lambda o: len(json.loads(o)) >= 1, 30, "window on workspace 1")
        d.focus_workspace(2)
        d.run("systemd-run --user --collect --unit=vogix-test-term2 foot")
        d.poll("hyprctl -j clients", lambda o: any(c["workspace"]["id"] == 2 for c in json.loads(o)), 30,
               "window on workspace 2")
        # The focused box is filled with the bar selection colour (SEL1): with workspace 2
        # focused, that box is workspace 2's.
        cell, accent = d.widget("top", "workspaces"), d.bar_colour("selection")
        box: Rect | None = None
        deadline = time.monotonic() + 5
        while box is None or box[2] < 8:
            box = d.find_color(cell, accent)
            if time.monotonic() > deadline:
                raise Exception(f"no focused box drawn in the WS cell {cell}")
            time.sleep(0.2)
        d.focus_workspace(1)
        d.m.screenshot(f"{d.dialect}-workspaces")
        before = d.journal("vogix-desktop.service").count("Dispatch request")
        bx, by, bw, bh = box
        d.click(bx + bw // 2, by + bh // 2)
        d.poll("hyprctl -j activeworkspace", lambda o: json.loads(o)["id"] == 2, 2,
               "the click on workspace 2's box focused it")
        failed = d.journal("vogix-desktop.service").count("Dispatch request") - before
        assert failed == 0, "quickshell logged a failed dispatch"
        d.focus_workspace(1)


    # The Liquid look (VDL2): the shell restarted on a desktop.json saying look
    # liquid draws one frame surface and four zone surfaces per screen, and two
    # tiled windows sit inside the ring; the still is the row's first look. The
    # home-manager link comes back after, and with it the classic look.
    desktop_json = "$HOME/.local/state/vogix/desktop.json"

    def restart_shell(d: Desktop) -> None:
        # reset-failed first: the gates before restart the shell too, and systemd's
        # start limit would refuse this one.
        d.run("systemctl --user reset-failed vogix-desktop.service && systemctl --user restart vogix-desktop.service")

    def gate_liquid_frame(d: Desktop) -> None:
        linked = d.run(f"readlink -f {desktop_json}").strip()
        d.run(f"sed -E 's/\"look\": *\"classic\"/\"look\": \"liquid\"/' {linked} > {desktop_json}.liquid && ln -sfn {desktop_json}.liquid {desktop_json}")
        restart_shell(d)
        for ns in ["vogix-liquid-frame", "vogix-liquid-zone-top", "vogix-liquid-zone-bottom",
                   "vogix-liquid-zone-left", "vogix-liquid-zone-right"]:
            d.await_layer(lambda s, ns=ns: s["namespace"] == ns, 30, f"the {ns} surface")
        d.focus_workspace(1)
        d.run("systemd-run --user --collect --unit=vogix-test-liquid-term foot")
        d.poll("hyprctl -j clients", lambda o: sum(c["workspace"]["id"] == 1 for c in json.loads(o)) >= 2, 30,
               "two windows on workspace 1")
        time.sleep(2)
        d.m.screenshot("liquid-frame")
        d.run("systemctl --user stop vogix-test-liquid-term.service")
        d.run(f"ln -sfn {linked} {desktop_json} && rm -f {desktop_json}.liquid")
        restart_shell(d)
        d.poll("hyprctl -j layers", lambda o: "vogix-liquid-frame" not in o, 30, "the classic look back")

    def gate_no_focus_brackets(d: Desktop) -> None:
        # The focus-bracket overlay is retired (SH1): focus is Hyprland's
        # border. Nothing in the accent may appear where the brackets were
        # drawn, just outside two opposite corners of the focused window.
        if json.loads(d.run("hyprctl -j clients")) == []:
            d.run("systemd-run --user --collect --unit=vogix-test-term0 foot")
        win = d.poll("hyprctl -j activewindow", lambda o: o.startswith("{") and "at" in json.loads(o), 30,
                     "a focused window")
        doc = json.loads(win)
        x, y, w, h = doc["at"][0], doc["at"][1], doc["size"][0], doc["size"][1]
        accent, arm, pad = d.accent(), 14, 3
        # The focused border is the selection colour too (HB1, spec 40 C1a):
        # paint it in the accent's complement while the corners are measured.
        mode_border_rgb = border_colour(d.run(GET_BORDER))[2:]
        complement = (255 - accent[0], 255 - accent[1], 255 - accent[2])
        set_active_border(d, "".join(f"{c:02x}" for c in complement))
        try:
            # Measure only once the repainted border is on screen: the middle
            # of the window's top edge shows the complement, so the accent
            # border no longer reaches the corners measured below.
            deadline = time.monotonic() + 10
            while d.find_color((x + w // 2 - 8, y - 8, 16, 16), complement) is None:
                if time.monotonic() > deadline:
                    raise Exception("the focused border did not repaint in the accent's complement")
                time.sleep(0.2)
            deadline = time.monotonic() + 2
            while time.monotonic() < deadline:
                for corner, (bx, by) in {"top-left": (x - pad, y - pad),
                                         "bottom-right": (x + w + pad - arm, y + h + pad - arm)}.items():
                    got = d.find_color((bx - 4, by - 4, arm + 8, arm + 8), accent)
                    if got is not None:
                        raise Exception(f"{corner}: an accent bracket is drawn at {got}; the overlay is retired")
                time.sleep(0.2)
            d.m.screenshot(f"{d.dialect}-no-brackets")
        finally:
            set_active_border(d, mode_border_rgb)


    def gate_panel_placement(d: Desktop) -> None:
        w, h, bars = d.width, d.height, d.bar_sizes()
        top, bottom, left, right = bars["top"], bars["bottom"], bars["left"], bars["right"]
        x, y, cw, ch = d.widget("left", "audio-out-picker")
        # The cell's body opens the device list (its glyph toggles mute).
        d.click(x + cw // 2, y + ch * 5 // 6)
        panel = d.await_layer(tuned(380), 5, "audio-out panel")
        d.m.screenshot("panel-from-rail")
        assert panel["x"] == left + 8, f"panel x {panel['x']}: not beside the left rail ({left + 8})"
        low, high = top + 8, h - bottom - 8 - panel["h"]
        want = min(max(round(y + ch / 2 - panel["h"] / 2), low), high)
        assert abs(panel["y"] - want) <= 1, f"panel y {panel['y']}: not centred on the cell ({want})"
        d.run("vogix desktop panel --close")
        d.await_no_layer(tuned(380), 5, "panel closed")
        d.run("vogix desktop panel audio-out")
        panel = d.await_layer(tuned(380), 5, "verb-opened panel")
        assert abs(panel["x"] + panel["w"] - (w - right - 8)) <= 1 and panel["y"] == top + 8, \
            f"verb-opened panel at {panel['x']},{panel['y']}"
        d.run("vogix desktop panel --close")
        d.await_no_layer(tuned(380), 5, "panel closed")


    def gate_control_panel(d: Desktop) -> None:
        # The control centre (06-control.md) opens on its verb. This VM has no
        # Wi-Fi and no Bluetooth adapter, so those tiles are absent and keep
        # keys 1 and 2; 3 toggles Quiet, and Escape closes the panel.
        d.run("vogix desktop notify dnd off")
        before = {(s["x"], s["y"], s["w"], s["h"]) for s in d.layers()}
        is_new = lambda s: (s["x"], s["y"], s["w"], s["h"]) not in before
        d.run("vogix desktop panel control")
        panel = d.await_layer(is_new, 5, "control panel")
        d.m.screenshot("control-panel")
        # Keyboard focus comes on demand: a click on the header, off the tiles.
        d.click(panel["x"] + panel["w"] // 2, panel["y"] + 16)
        try:
            d.m.send_key("1")
            time.sleep(0.5)
            assert d.run("vogix desktop notify dnd status").strip().endswith("off"), \
                "key 1 (no Wi-Fi here) changed do-not-disturb"
            d.m.send_key("3")
            d.poll("vogix desktop notify dnd status", lambda s: s.endswith("on"), 5, "key 3 turns Quiet on")
            d.m.send_key("3")
            d.poll("vogix desktop notify dnd status", lambda s: s.endswith("off"), 5, "key 3 turns Quiet off")
            d.m.send_key("esc")
            d.await_no_layer(is_new, 5, "Escape closes the control panel")
        finally:
            d.attempt("vogix desktop panel --close")
            d.attempt("vogix desktop notify dnd off")


    def gate_notification_placement(d: Desktop) -> None:
        w, bars = d.width, d.bar_sizes()
        d.run("notify-send -a vogix-test -t 60000 Placement 'a card on the desktop'")
        card = d.await_layer(tuned(440), 10, "notification column")
        d.m.screenshot("notification")
        try:
            assert card["y"] >= bars["top"] + 8, f"card top {card['y']} overlaps the top bar"
            assert card["x"] + card["w"] <= w - bars["right"] - 8 + 1, f"card right {card['x'] + card['w']} overlaps the right rail"
        finally:
            d.run("vogix desktop notify dismiss --all")


    def gate_notification_default_action(d: Desktop) -> None:
        # notify-send --wait prints the key of the action invoked; a click
        # on the card body must invoke the sender's default action (not
        # dismiss the card), and the card then closes.
        d.run("systemd-run --user --collect --unit=vogix-test-notify-action sh -c "
              "'notify-send -a vogix-test -t 60000 -A default=Open --wait Acting \"click the card\" "
              "> /tmp/vogix-notify-action.out'")
        card = d.await_layer(tuned(440), 10, "the acting card")
        d.click(card["x"] + card["w"] // 2, card["y"] + card["h"] // 2)
        d.poll("cat /tmp/vogix-notify-action.out", lambda o: o.strip() == "default", 5,
               "a click on the card body invokes its default action")
        d.await_no_layer(tuned(440), 5, "the card closes after its action")


    def gate_notification_activation_token(d: Desktop) -> None:
        # Invoking an action from a click sends ActivationToken(id, token)
        # before ActionInvoked(id, key), so the sender can bring its window
        # forward (vogix's patched quickshell). Watched on the session bus.
        mon = "vogix-test-notify-monitor"
        d.run(f"systemd-run --user --collect --unit={mon} dbus-monitor --session "
              "\"type='signal',interface='org.freedesktop.Notifications'\"")
        # The bus takes the monitor's name back (NameLost) as it makes it a
        # monitor: every signal after that line reaches it.
        d.poll(f"journalctl --user -u {mon} -o cat", lambda o: " member=NameLost" in o, 5,
               "the bus monitor subscribed")
        d.run("systemd-run --user --collect --unit=vogix-test-notify-token sh -c "
              "'notify-send -a vogix-test -t 60000 -A default=Open --wait Token \"click the card\" "
              "> /tmp/vogix-notify-token.out'")
        card = d.await_layer(tuned(440), 10, "the acting card")
        d.click(card["x"] + card["w"] // 2, card["y"] + card["h"] // 2)
        d.poll("cat /tmp/vogix-notify-token.out", lambda o: o.strip() == "default", 5,
               "the click invoked the default action")
        lines = d.run(f"journalctl --user -u {mon} -o cat").splitlines()
        d.run(f"systemctl --user stop {mon}")

        def signal_id(member: str) -> tuple[int, str]:
            for i, line in enumerate(lines):
                if line.startswith("signal ") and f" member={member}" in line:
                    return i, lines[i + 1].strip() if i + 1 < len(lines) else ""
            raise Exception(f"no {member} signal on the bus: {lines[-20:]}")

        token_at, token_id = signal_id("ActivationToken")
        invoked_at, invoked_id = signal_id("ActionInvoked")
        assert token_at < invoked_at, "ActivationToken came after ActionInvoked"
        assert token_id == invoked_id, f"ActivationToken for {token_id}, ActionInvoked for {invoked_id}"
        d.await_no_layer(tuned(440), 5, "the card closes after its action")


    def gate_tray_menu(d: Desktop) -> None:
        d.run("systemd-run --user --collect --unit=vogix-test-tray vogix-test-tray")
        deadline = time.monotonic() + 30
        while True:
            tx, ty, tw, th = d.widget("bottom", "tray")
            if tw > 0:
                break
            if time.monotonic() > deadline:
                raise Exception("the test item never reached the tray")
            time.sleep(0.5)
        d.click(tx + tw // 2, ty + th // 2, "right")
        time.sleep(1.5)
        d.m.screenshot("tray-menu")
        # The menu opens against the icon, growing away from the bottom
        # edge: its entry lies just above the icon.
        d.click(tx + tw // 2, ty - 10)
        d.poll("journalctl --user -u vogix-test-tray -o cat", lambda o: "TRAY-ACTIVATED vogix-test-item" in o,
               5, "the menu entry above the icon was triggered")


    def gate_screencast(d: Desktop) -> None:
        p = "vogix desktop privacy"
        d.poll(p, lambda o: "screencast:off" in o, 5, "no capture before the test")
        d.run("systemd-run --user --collect --unit=vogix-test-cast wl-mirror --backend screencopy-shm Virtual-1")
        d.poll(p, lambda o: "screencast:on" in o, 10, "PRIVACY lights while the screen is captured")
        d.run("systemctl --user stop vogix-test-cast")
        d.poll(p, lambda o: "screencast:off" in o, 2, "PRIVACY clears when the capture ends")


    def taps() -> str:
        return "echo $(pgrep -u vogix -x cava) $(pgrep -u vogix -x pw-record)"


    def gate_taps_pipewire(d: Desktop) -> None:
        # A player that keeps a playback stream open, reconnecting when
        # PipeWire goes away and comes back.
        d.run("systemd-run --user --collect --unit=vogix-test-play sh -c "
              + shlex.quote("while :; do pw-play --raw --format=s16 --rate=48000 --channels=2 /dev/zero; sleep 0.5; done"))
        running = "spectrum:running scope:running"
        d.poll("vogix desktop meters", lambda o: running in o, 30, "taps run while something plays")
        old = d.run(taps()).split()
        assert len(old) == 2, f"expected a cava and a pw-record process, got {old}"
        d.run("systemctl --user restart pipewire")
        d.poll("vogix desktop meters", lambda o: running in o and not set(d.run(taps()).split()) & set(old), 15,
               "taps back after the PipeWire restart")


    def gate_lock_sampling(d: Desktop) -> None:
        pid = d.prop("vogix-desktop", "MainPID")
        d.lock()
        try:
            d.poll("vogix desktop meters",
                   lambda o: o.endswith("spectrum:off scope:off vu-out:off vu-mic:off stats:none"), 5,
                   "a locked session samples nothing")
            # A tap reads off only once quickshell has reaped it.
            left = d.run(taps()).strip()
            assert left == "", f"the meters read off while these taps run: {left}"
            d.m.screenshot("locked")
        finally:
            d.unlock()
        d.poll("vogix desktop meters", lambda o: "spectrum:running" in o and not o.endswith("stats:none"), 10,
               "sampling resumes after the unlock")
        assert d.prop("vogix-desktop", "MainPID") == pid, "the shell restarted across the lock"


    def gate_lock_state_follows_auth_restart(d: Desktop) -> None:
        # F4y (security f4x finding 1): the shell still follows the lock after
        # vogix-auth restarts, so a locked session samples nothing.
        d.run("systemctl --user restart vogix-auth")
        d.poll("vogix desktop lock status", lambda o: o == "unlocked", 30, "vogix-auth answers after its restart")
        d.lock()
        try:
            d.poll("vogix desktop meters",
                   lambda o: o.endswith("spectrum:off scope:off vu-out:off vu-mic:off stats:none"), 10,
                   "the shell sees the lock after vogix-auth restarted")
        finally:
            d.unlock()


    def assert_runs_in_app_slice(d: Desktop, pid: str) -> None:
        # LD2y, LD2z: the app runs as a unit of its own in app.slice, not in
        # Hyprland's cgroup, with the session's display and PATH.
        cgroup = d.run(f"cat /proc/{pid}/cgroup").strip()
        compositor = json.loads(d.run("hyprctl instances -j"))[0]["pid"]
        compositor_cgroup = d.run(f"cat /proc/{compositor}/cgroup").strip()
        print(f"LD2y: Hyprland {compositor} runs in {compositor_cgroup}; the app {pid} in {cgroup}")
        assert "/app.slice/run-" in cgroup and cgroup.endswith(".service") and cgroup != compositor_cgroup, \
            f"LD2Y-NOT-IN-APP-SLICE: the app {pid} runs in {cgroup}, Hyprland in {compositor_cgroup}"
        # The app keeps the session's environment: the display, and the PATH an
        # app Hyprland's own exec starts gets.
        environ = dict(line.split("=", 1) for line in
                       d.run(f"tr '\\0' '\\n' < /proc/{pid}/environ").splitlines() if "=" in line)
        assert environ.get("WAYLAND_DISPLAY"), f"LD2Y-NO-DISPLAY: the app {pid} has no WAYLAND_DISPLAY"
        d.attempt("rm -f /tmp/vogix-exec-path")
        d.dispatch('hl.dsp.exec_cmd("printenv PATH > /tmp/vogix-exec-path")', "exec printenv PATH > /tmp/vogix-exec-path")
        compositor_path = d.poll("cat /tmp/vogix-exec-path 2>/dev/null || true", lambda o: o.strip() != "", 10,
                                 "Hyprland's exec reports its PATH").strip()
        assert environ.get("PATH") == compositor_path, \
            f"LD2Y-PATH-DIFFERS: the app has PATH={environ.get('PATH')}, Hyprland's exec gives {compositor_path}"


    def gate_hyprland_env_in_systemd(d: Desktop) -> None:
        # LD3u: a name Hyprland sets with env reaches the user manager, so a
        # transient unit (an exec binding's systemd-run) sees it.
        env = d.run("systemctl --user show-environment").splitlines()
        out = d.attempt("systemd-run --user --wait --pipe --quiet -- sh -c 'command -v \"$TERMINAL\"'")
        problems = []
        if "TERMINAL=foot" not in env:
            problems.append("LD3U-TERMINAL-NOT-IN-SYSTEMD")
        if "bin/foot" not in out:
            problems.append(f"LD3U-TRANSIENT-NO-TERMINAL {out.strip()!r}")
        assert not problems, "; ".join(problems)

    def gate_exec_app_slice(d: Desktop) -> None:
        # LD2y: an app a binding launches runs in a scope or unit of its own in
        # app.slice, so it never inherits the session's CPU weight (LD2e).
        d.attempt("pkill -x foot")
        d.m.send_key("meta_l-ret")
        pid = d.poll("pgrep -nx foot || true", lambda o: o.strip().isdigit(), 15,
                     "Super+Return starts the terminal").strip()
        assert_runs_in_app_slice(d, pid)
        d.attempt(f"kill {pid}")


    def gate_launcher_app_slice(d: Desktop) -> None:
        # LD2z: an app the launcher starts runs in app.slice too.
        d.attempt("pkill -x foot")
        # As wayland's KF1/KF2 probe drives it: wait for the launcher's new
        # layer, let it settle, type into it, then Return.
        before = {(s["x"], s["y"], s["w"], s["h"]) for s in d.layers()}
        d.run("vogix desktop launcher --mode apps --query foot")
        d.await_layer(lambda s: (s["x"], s["y"], s["w"], s["h"]) not in before, 15, "launcher")
        time.sleep(1)
        d.m.send_chars("x")
        time.sleep(1)
        d.m.send_key("backspace")
        time.sleep(1)
        d.m.send_key("ret")
        pid = d.poll("pgrep -nx foot || true", lambda o: o.strip().isdigit(), 15,
                     "the launcher starts the terminal").strip()
        assert_runs_in_app_slice(d, pid)
        d.attempt(f"kill {pid}")


    def gate_locked_dispatch(d: Desktop) -> None:
        # F3a: Hyprland runs a dispatch sent over its IPC even at the session
        # lock (only its own binds are filtered), so vogix-input asks `locked`
        # before each one. Control first: unlocked, Super+2 switches workspace.
        active = "hyprctl -j activeworkspace | jq .id"
        dropped = "journalctl --user -u vogix-input -o cat | grep -cE 'dispatch .* dropped: locked' || true"
        d.m.send_key("meta_l-2")
        d.poll(active, lambda o: o == "2", 10, "Super+2 switches to workspace 2 while unlocked")
        d.m.send_key("meta_l-1")
        d.poll(active, lambda o: o == "1", 10, "Super+1 returns to workspace 1")
        before = int(d.run(dropped).strip())
        d.lock()
        try:
            d.m.send_key("meta_l-2")
            # Either the engine drops the dispatch, or the workspace moves behind the lock.
            seen = d.poll(f"echo $({dropped}) $({active})",
                          lambda o: int(o.split()[0]) > before or o.split()[1] != "1", 10,
                          "Super+2 at the lock dropped or dispatched")
            assert seen.split()[1] == "1", f"a dispatch ran at the lock: workspace {seen.split()[1]}"
        finally:
            d.unlock()
        assert d.run(active).strip() == "1", "the workspace moved across the lock"


    def gate_polkit_over_fullscreen(d: Desktop) -> None:
        # F8: Hyprland shows only the Overlay layer above a fullscreen window,
        # and the dialog's exclusive focus takes the keys either way, so on a
        # lower layer the password goes into a field the user can't see.
        # The unit start runs through Hyprland's exec, inside the session the agent
        # registered for (`su -` would open another, with no agent).
        marker = "/run/vogix-f8-ran"
        dialog = lambda s: s["namespace"] == "vogix-polkit"
        d.m.succeed(f"rm -f {marker}")
        d.dispatch('hl.dsp.exec_cmd("foot")', "exec foot")
        d.poll("hyprctl -j activewindow | jq -r .class", lambda o: o.strip() == "foot", 15, "foot focused")
        pid = d.run("hyprctl -j activewindow | jq .pid").strip()
        try:
            d.dispatch('hl.dsp.window.fullscreen({ mode = "fullscreen" })', "fullscreen 0")
            d.poll("hyprctl -j activewindow | jq .fullscreen", lambda o: o.strip() not in ("0", "false"), 10,
                   "foot fullscreen")
            cmd = "systemctl start vogix-f8-marker.service > /tmp/vogix-f8-systemctl.log 2>&1"
            d.dispatch(f"hl.dsp.exec_cmd('{cmd}')", f"exec {cmd}")
            try:
                shown = d.await_layer(dialog, 20, "the polkit dialog maps")
            except Exception as e:
                why = d.m.execute("cat /tmp/vogix-f8-systemctl.log; journalctl --no-pager -o cat -u polkit.service | tail -n 15; "
                                  "journalctl --no-pager -o cat _UID=1000 | grep -i polkit | tail -n 15")[1]
                raise Exception(f"{e}\n--- systemctl, polkitd and the agent:\n{why}")
            assert shown["level"] == 3, (
                f"the polkit dialog is on layer level {shown['level']}, not Overlay (3): "
                "a fullscreen window hides it while it takes the keys")
            d.m.send_chars(PASSWORD + "\n")
            d.m.wait_until_succeeds(f"test -e {marker}", timeout=20)
        finally:
            d.m.execute("pkill -x systemctl; rm -f /run/vogix-f8-ran")
            d.m.execute(f"kill {pid}")
            d.await_no_layer(dialog, 20, "the polkit dialog closes")


    def gate_lock_rechecks_pam(d: Desktop) -> None:
        # F10: the lock reads its PAM file when it locks, not once at start;
        # with the file gone since, PAM falls back to `other` (deny), so a lock
        # that engaged could never be unlocked. Control after: it locks again.
        pam = "/etc/pam.d/vogix-lock"
        target = d.m.succeed(f"readlink {pam}").strip()
        d.m.succeed(f"rm {pam}")
        try:
            reply = d.attempt("vogix desktop lock")
            time.sleep(2)
            status = d.run("vogix desktop lock status").strip()
            assert status == "unlocked", (
                f"the lock engaged with {pam} removed ({status}): {reply.strip()}")
        finally:
            d.m.succeed(f"ln -sfn {target} {pam}")
            if d.run("vogix desktop lock status").strip() != "unlocked":
                d.unlock()
        d.lock()
        d.unlock()

    def gate_switch_while_locked(d: Desktop) -> None:
        # F4t: a deploy while locked leaves the shell, and the lock it holds,
        # running; the shell restarts itself right after the unlock.
        def switch(system: str) -> None:
            # The log names the command and its exit code (F4w).
            command = f"{system}/bin/switch-to-configuration test"
            status, out = d.m.execute(command)
            print(f"switch: `{command}` exit {status}")
            assert status == 0, f"`{command}` exited {status}: {out[-400:]}"

        def hyprland_unlocked(what: str) -> None:
            # The compositor's own answer, not the shell's claim (F4r, F4w).
            d.poll("hyprctl locked", lambda o: o == "false", 10, what)

        before = d.prop("vogix-desktop.service", "MainPID")
        d.lock()
        switch("/run/current-system/specialisation/switched")
        time.sleep(5)
        assert d.prop("vogix-desktop.service", "MainPID") == before, "a switch while locked restarted the shell"
        assert d.run("vogix desktop lock status").strip() in ("locked", "secure"), "the session lost its lock"
        d.unlock()
        d.poll("systemctl --user show vogix-desktop.service -p MainPID --value",
               lambda o: o not in ("", "0", before), 20, "the shell restarts after the unlock")
        hyprland_unlocked("Hyprland reports the session unlocked after the restart")
        # 0240 call 3: a shell that runs but doesn't answer its IPC is left
        # running through a switch, so a lock it holds is never dropped.
        d.poll("vogix desktop lock status", lambda o: o == "unlocked", 20, "the restarted shell answers")
        before = d.prop("vogix-desktop.service", "MainPID")
        d.lock()
        d.run("find $XDG_RUNTIME_DIR/quickshell -type s -exec chmod u-w {} +")
        switch("/run/booted-system")
        time.sleep(5)
        assert d.prop("vogix-desktop.service", "MainPID") == before, "a switch with the shell's IPC blocked restarted the shell"
        d.run("find $XDG_RUNTIME_DIR/quickshell -type s -exec chmod u+w {} +")
        assert d.run("vogix desktop lock status").strip() in ("locked", "secure"), "the session lost its lock"
        d.unlock()
        hyprland_unlocked("Hyprland reports the session unlocked after the IPC-blocked switch")

    def gate_switch_gate(d: Desktop) -> None:
        # FX1v (decisions/0245): release's switch gate, unchanged, holds while
        # the session is locked, passes once it is unlocked, and holds while
        # locked with the shell stopped. The gate refuses without its proof
        # file, a host path; a placeholder here lets it reach the lock read.
        d.m.succeed("mkdir -p /home/logger/Code/logger/.build/myoslabs-release"
                    " && echo vm > /home/logger/Code/logger/.build/myoslabs-release/switch-gate.proof"
                    " && chmod -R a+rX /home/logger")

        def switch_gate(what: str) -> tuple[int, str]:
            rc, out = d.m.execute(d.user("bash ${switchGate} 2>&1"))
            print(f"switch-gate [{what}] rc={rc}: {out.strip()}")
            return rc, out

        d.lock()
        rc, out = switch_gate("locked")
        assert rc == 1 and "output='secure'" in out and "GATE: FAIL (hold)" in out, \
            f"the gate must hold while locked: rc={rc} {out!r}"
        d.unlock()
        rc, out = switch_gate("unlocked")
        assert rc == 0 and "GATE: PASS (unlocked)" in out, \
            f"the gate must pass once unlocked: rc={rc} {out!r}"
        d.lock()
        d.run("systemctl --user stop vogix-desktop")
        rc, out = switch_gate("locked, shell stopped")
        # With F4a the lock lives in vogix-auth, so a stopped shell still answers
        # secure or locked through it; either way the gate must hold.
        assert rc == 1 and ("output='secure'" in out or "output='locked'" in out) and "GATE: FAIL (hold)" in out, \
            f"the gate must hold while locked with the shell stopped: rc={rc} {out!r}"


    def gate_display_runtime(d: Desktop) -> None:
        # D1 acceptance, through the daemon and CLI: `set` applies, an
        # unconfirmed change reverts within the 15 s window, a confirmed one
        # stays, and `reset` returns to the Nix value. Read from monitors -j.
        d.run("setsid -f vogix display serve > ~/display-serve.log 2>&1 < /dev/null")
        d.m.wait_until_succeeds(d.user("test -S $XDG_RUNTIME_DIR/vogix/display.sock"), timeout=20)
        mon = json.loads(d.run("hyprctl -j monitors"))[0]
        name, nix_scale = mon["name"], mon["scale"]
        target = 1.0 if abs(nix_scale - 2.0) < 0.01 else 2.0

        def scale_is(scale: float) -> Callable[[str], bool]:
            return lambda o: abs(json.loads(o)[0]["scale"] - scale) < 0.01

        d.poll("vogix display list", lambda o: name in o, 10, f"display list names {name}")
        # D1b: the lock surface tells the daemon once per change, and a daemon
        # restarted while locked reads the lock itself, so a set waits for unlock.
        d.lock()
        d.poll("grep -c 'session locked' ~/display-serve.log", lambda o: o == "1", 10,
               "the lock surface sends locked once")
        d.run("pkill -f 'vogix display [s]erve'; while pgrep -f 'vogix display [s]erve' > /dev/null; do sleep 0.1; done")
        d.run("setsid -f vogix display serve > ~/display-serve.log 2>&1 < /dev/null")
        d.poll("vogix display list", lambda o: name in o, 20, "the restarted daemon answers")
        status, out = d.m.execute(d.user(f"vogix display set {name} --scale {target:g} 2>&1"))
        assert status != 0 and "locked" in out, f"a daemon restarted while locked applied a set: {status} {out}"
        d.unlock()
        d.poll("grep -c 'session unlocked' ~/display-serve.log", lambda o: o == "1", 10,
               "the lock surface sends unlocked once")
        d.run(f"vogix display set {name} --scale {target:g}")
        d.poll("hyprctl -j monitors", scale_is(target), 5, f"display set gives {name} scale {target:g}")
        d.poll("hyprctl -j monitors", scale_is(nix_scale), 20, "an unconfirmed change reverts within the window")
        d.run(f"vogix display set {name} --scale {target:g}")
        d.poll("hyprctl -j monitors", scale_is(target), 5, f"display set gives {name} scale {target:g} again")
        d.run("vogix display confirm")
        time.sleep(16)
        assert scale_is(target)(d.run("hyprctl -j monitors")), "a confirmed change outlives the window"
        d.run(f"vogix display reset {name}")
        d.poll("hyprctl -j monitors", scale_is(nix_scale), 5, f"display reset returns {name} to the Nix scale")
        nix = d.run("vogix display export-nix")
        assert "my.hardware.display.layout" in nix and f"{name.lower()} = " in nix, f"export-nix names {name}: {nix}"
        d.run("pkill -f 'vogix display serve'")


    def gate_display_monitor_eval(d: Desktop) -> None:
        # The display runtime's premise (D1): one hl.monitor{...} eval re-applies
        # an existing output live on the Lua provider, as `vogix display set`
        # will. The scale moves and comes back, read from monitors -j.
        mon = json.loads(d.run("hyprctl -j monitors"))[0]
        name, before = mon["name"], mon["scale"]
        target = 1.0 if abs(before - 2.0) < 0.01 else 2.0

        def apply(scale: float) -> None:
            lua = f'hl.monitor({{ output = "{name}", mode = "preferred", position = "auto", scale = "{scale:g}" }})'
            d.run(f"hyprctl eval '{lua}'")

        def scale_is(scale: float) -> Callable[[str], bool]:
            return lambda o: abs(json.loads(o)[0]["scale"] - scale) < 0.01

        apply(target)
        d.poll("hyprctl -j monitors", scale_is(target), 10, f"{name} takes scale {target:g} from an hl.monitor eval")
        apply(before)
        d.poll("hyprctl -j monitors", scale_is(before), 10, f"{name} returns to scale {before:g}")


    def gate_border_follows_theme(d: Desktop) -> None:
        # HB1 (spec 17): every theme apply recolours the borders from the new
        # theme's roles in one write: the focused window's in the mode's role
        # (`active` for the root mode), every other window's in
        # `foreground_border`. Day, then night: the borders follow each.
        get_inactive = "hyprctl -j getoption general:col.inactive_border"
        state = "~/.local/state/vogix"
        for variant in ("light", "dark"):
            d.run(f"vogix theme set -v {variant}")
            theme = json.loads(d.run(f"cat {state}/current-theme/vogix-desktop/theme.json"))
            want_active = mode_border(d)
            want_inactive = "ff" + theme["semantic"]["foreground_border"].lstrip("#").lower()
            d.poll(GET_BORDER, lambda o: border_colour(o) == want_active, 5,
                   f"the focused border takes {variant}'s {want_active}")
            d.poll(get_inactive, lambda o: border_colour(o) == want_inactive, 5,
                   f"the other windows' border takes {variant}'s foreground_border {want_inactive}")


    def gate_network_lock(d: Desktop) -> None:
        d.m.succeed("systemctl stop NetworkManager")
        d.run("systemctl --user restart vogix-desktop")
        d.wait_shell()
        pid = d.prop("vogix-desktop", "MainPID")
        d.lock()
        try:
            d.m.succeed("systemctl start NetworkManager")
            time.sleep(5)
            assert d.prop("vogix-desktop", "MainPID") == pid, "the shell restarted under the lock"
        finally:
            d.unlock()
        d.poll("systemctl --user show vogix-desktop -p MainPID --value",
               lambda o: o not in ("", "0", pid), 10, "shell restarted once unlocked")
        count = d.journal("vogix-desktop.service").count(NM_LINE)
        assert count == 2, f"the attach restart was logged {count} times over both starts"
        d.wait_shell()


    def gate_lock_survives_shell_restart(d: Desktop) -> None:
        # F4 P7 (decision 0239): the lock lives in vogix-auth, so restarting the
        # shell under the lock leaves it usable, and the password still unlocks.
        # Red on master 0d95235: security's F4r run, the password no longer unlocks.
        d.lock()
        d.poll("hyprctl locked", lambda o: o == "true", 20, "locked")
        d.run("systemctl --user restart vogix-desktop")
        d.poll("vogix desktop lock status", lambda o: o in ("secure", "locked"), 60,
               "vogix-auth still holds the lock after the shell restart")
        d.m.send_chars(PASSWORD + "\n")
        d.poll("hyprctl locked", lambda o: o == "false", 30, "the password unlocks after the shell restart")


  '' + (if measure != null then measureScript else ''
    lua_desktop = Desktop(lua, "lua")
    lua_desktop.boot()
    gate("lua session-restore", lambda: gate_session_restore(lua_desktop))
    gate("lua mode-border", lambda: gate_mode_border(lua_desktop))
    gate("lua hyprland-env-in-systemd", lambda: gate_hyprland_env_in_systemd(lua_desktop))
    gate("lua exec-app-slice", lambda: gate_exec_app_slice(lua_desktop))
    gate("lua launcher-app-slice", lambda: gate_launcher_app_slice(lua_desktop))
    gate("lua network-backend", lambda: gate_network_backend(lua_desktop))
    gate("lua keyboard-active", lambda: gate_keyboard_active(lua_desktop))
    gate("lua keyboard-reload", lambda: gate_keyboard_reload(lua_desktop))
    gate("lua workspace-click", lambda: gate_workspace_click(lua_desktop))
    gate("lua liquid-frame", lambda: gate_liquid_frame(lua_desktop))
    gate("lua no-focus-brackets", lambda: gate_no_focus_brackets(lua_desktop))
    gate("lua panel-placement", lambda: gate_panel_placement(lua_desktop))
    gate("lua control-panel", lambda: gate_control_panel(lua_desktop))
    gate("lua notification-place", lambda: gate_notification_placement(lua_desktop))
    gate("lua notification-default-action", lambda: gate_notification_default_action(lua_desktop))
    gate("lua notification-activation-token", lambda: gate_notification_activation_token(lua_desktop))
    gate("lua tray-menu", lambda: gate_tray_menu(lua_desktop))
    gate("lua screencast", lambda: gate_screencast(lua_desktop))
    gate("lua vu-out", lambda: gate_vu_out(lua_desktop))
    gate("lua vu-mic", lambda: gate_vu_mic(lua_desktop))
    gate("lua taps-pipewire", lambda: gate_taps_pipewire(lua_desktop))
    gate("lua lock-sampling", lambda: gate_lock_sampling(lua_desktop))
    gate("lua lock-state-follows-auth-restart", lambda: gate_lock_state_follows_auth_restart(lua_desktop))
    gate("lua locked-dispatch", lambda: gate_locked_dispatch(lua_desktop))
    gate("lua network-lock", lambda: gate_network_lock(lua_desktop))
    gate("lua lock-survives-shell-restart", lambda: gate_lock_survives_shell_restart(lua_desktop))
    gate("lua mode-border-stall", lambda: gate_mode_border_stall(lua_desktop))
    gate("lua mode-border-reload", lambda: gate_mode_border_reload(lua_desktop))
    gate("lua display-monitor-eval", lambda: gate_display_monitor_eval(lua_desktop))
    gate("lua display-runtime", lambda: gate_display_runtime(lua_desktop))
    gate("lua border-follows-theme", lambda: gate_border_follows_theme(lua_desktop))
    gate("lua polkit-over-fullscreen", lambda: gate_polkit_over_fullscreen(lua_desktop))
    gate("lua lock-rechecks-pam", lambda: gate_lock_rechecks_pam(lua_desktop))
    # The last lua gate: it leaves the node on the switched specialisation.
    gate("lua switch-while-locked", lambda: gate_switch_while_locked(lua_desktop))
    lua.shutdown()

  '' + lib.optionalString hyprlangSupported ''
    hyprlang_desktop = Desktop(hyprlang, "hyprlang")
    hyprlang_desktop.boot()
    gate("hyprlang mode-border", lambda: gate_mode_border(hyprlang_desktop))
    gate("hyprlang keyboard-active", lambda: gate_keyboard_active(hyprlang_desktop))
    gate("hyprlang keyboard-reload", lambda: gate_keyboard_reload(hyprlang_desktop))
    gate("hyprlang workspace-click", lambda: gate_workspace_click(hyprlang_desktop))
    gate("hyprlang mode-border-stall", lambda: gate_mode_border_stall(hyprlang_desktop))
    gate("hyprlang mode-border-reload", lambda: gate_mode_border_reload(hyprlang_desktop))
    hyprlang.shutdown()
  '' + ''

    luks_desktop = Desktop(luks, "lua")
    luks_desktop.boot()
    gate("luks root-gauge-device", lambda: gate_root_gauge_device(luks_desktop))
    # Last on this node: it leaves the session locked with the shell stopped.
    gate("luks switch-gate", lambda: gate_switch_gate(luks_desktop))
    luks.shutdown()

    if failures:
        raise Exception("desktop gates failed:\n  " + "\n  ".join(failures))
  '');
}
