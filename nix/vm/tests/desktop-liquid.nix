# The Liquid look's frame on a real compositor: nixpkgs' Hyprland on the
# VM's virtio-gpu, started by greetd the way the hosts start it, with the
# home-manager vogix desktop and `appearance.look = "liquid"`. A second
# node boots the same session with the look `classic`.
#
# The frame is one top-layer surface over the whole output, with input on
# its ring only, and four empty edge surfaces holding the exclusive zones.
# The gate knows them by layer namespace and copies no size from the
# shell: the insets are the compositor's reserved area, and the zones,
# that area and the tiled windows must agree.
#
# Gates, one function each (a failing gate is reported and the run goes
# on, so one boot names every failure):
#   frame-up        the frame covers the output on the top layer; every
#                   edge reserves space, held by a zone of that thickness
#   rail-readings   the right rail's power supply, graphics and memory
#                   readings resolve from the node's fixture sensors
#   glass           over a striped window the cards and the control panel
#                   blur the stripes through their tint, as shipped; with
#                   its blur ruled off the panel shows them sharp
#   windows-inside  three tiled windows fill the reserved area's inside,
#                   their rims touching the frame with no gap; none
#                   leaves it, and neighbours sit the shell's inner gap
#                   apart, rim to rim; the boxes are printed
#   click-through   a click in the middle of the frame's surface, and one
#                   just inside each of its four inner corners, reaches
#                   the window's program; focus follows the click
#   keys-through    typing reaches the focused window while the frame is up
#   fullscreen      a fullscreen window covers the frame, the ring's place
#                   included, and leaving fullscreen brings the frame back
#   pointer-marks   the pointer shot at two known spots, to tell its
#                   picture from the desktop's; the stills park it in the
#                   corner
#   still-stack, still-control, still-quiet
#                   three states of the accepted picture, each taken once
#                   its pop-up is mapped
#   still-history   the fourth: the notifications panel, open
#   app-views       the fixture app placed through `vogix desktop place`:
#                   docked left, docked right and as a window. Its placed
#                   answer never precedes its mapped surface; a dock's
#                   surface is at the placed rect, windows give way and
#                   none sits under it; an unknown id, a view the app does
#                   not offer and the views not built yet are refused with
#                   nothing written or started
#   app-bar         the fixture app docked in the bar, bottom edge: its
#                   surface at the placed rect, inside the bottom band and
#                   drawn over the frame
#   app-popup       the app's pop-up over its bar form, bottom edge: the
#                   chrome's size, centred on the bar form and the chrome's
#                   gap above the bottom band; the bar form stays, and the
#                   pop-up goes when the bar form is placed again; by the
#                   user, a click on the bar form opens it, a second click
#                   closes it, and Escape in it closes it
#   app-restart     a shell restart with an app docked in the bar and its
#                   pop-up open: the pop-up is gone, the bar form is back
#                   at its rect, its slot drawn as before and a click in
#                   it reaches the app
#   app-popup-sides the pop-up beside a bar form on the left and the right
#   app-escape      Escape closes a pop-up opened by a click, pointer on the bar form or off it
#                   rail: the chrome's size and gap, bottoms level
#   media-bar       the media app in the bottom bar with no player: its
#                   placed answer for the serial with its surface at the
#                   rect, and its empty state drawn in the slot
#   lock-above      the lock covers the frame: under it no click reaches
#                   a window or the ring, the password reaches no window,
#                   and unlocking brings the frame and its input back
#   lock-sampling   a locked session samples nothing, with the rails and
#                   the deck as readers; unlocking resumes
#   lock-restart    the lock survives a shell restart under the look
#   switch-gate     release's switch gate holds while locked and passes
#                   once unlocked, under the look
#   restart-liquid, restart-classic
#                   a shell restart leaves the windows open, in either look
#   look-classic    with the look `classic`, no Liquid surface exists and
#                   the old bars are back
#
# Not tested: a second output. The host this look is meant for declares one
# monitor, and the VM has one head, so a frame per output is unproven.
{ pkgs
, home-manager
, self
, ...
}:

let

  display = { xres = 1920; yres = 1080; };

  # A window that logs every press and every key it gets, at any pixel of
  # its surface, to a file named after its title.
  paneQml = pkgs.writeText "vogix-liquid-pane.qml" ''
    import QtQuick

    Window {
        visible: true
        title: Qt.application.arguments[Qt.application.arguments.length - 1]
        color: "#101418"
        // "Stripes" is the backdrop of the glass gate: 120 px bands, yellow
        // then blue, from the window's left edge.
        Row {
            anchors.fill: parent
            visible: title === "Stripes"
            Repeater {
                model: 20
                Rectangle { width: 120; height: parent.height; color: index % 2 ? "#0050ff" : "#ffd400" }
            }
        }
        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (event) => console.log("PANE-KEY", event.text)
            MouseArea {
                anchors.fill: parent
                onPressed: (mouse) => console.log("PANE-CLICK", Math.round(mouse.x), Math.round(mouse.y))
            }
        }
    }
  '';
  # Fixture sensors for a host with none: a power supply at 187 W and 43 °C,
  # graphics at 61 °C and memory at 38 °C. Power is in microwatts and
  # temperature in millidegrees, as the kernel writes them.
  sensorTree = pkgs.runCommand "vogix-gate-sensors" { } ''
    part() {
      dir=$out/$1
      mkdir -p $dir
      echo $2 > $dir/name
      shift 2
      while [ $# -gt 0 ]; do
        echo $2 > $dir/$1
        shift 2
      done
    }
    part hwmon0 examplepsu power1_input 187000000 temp1_input 43000
    part hwmon1 examplegpu temp1_input 61000
    part hwmon2 exampledimm temp1_input 38000
  '';
  sensorsManifest = pkgs.writeText "vogix-gate-sensors.json" (builtins.toJSON {
    schema = 1;
    parts = [
      { kind = "power-supply"; hwmon = "examplepsu"; sensors = [{ quantity = "power"; channel = "power1"; } { quantity = "temperature"; channel = "temp1"; }]; }
      { kind = "graphics"; hwmon = "examplegpu"; sensors = [{ quantity = "temperature"; channel = "temp1"; }]; }
      { kind = "memory"; hwmon = "exampledimm"; sensors = [{ quantity = "temperature"; channel = "temp1"; }]; }
    ];
  });

  pane = pkgs.writeShellScript "vogix-liquid-pane" ''
    export QT_PLUGIN_PATH=${pkgs.qt6.qtbase}/${pkgs.qt6.qtbase.qtPluginPrefix}:${pkgs.qt6.qtwayland}/${pkgs.qt6.qtbase.qtPluginPrefix}
    export QML_IMPORT_PATH=${pkgs.qt6.qtdeclarative}/${pkgs.qt6.qtbase.qtQmlPrefix}
    exec ${pkgs.qt6.qtdeclarative}/bin/qml ${paneQml} -- "$1" 2> "/tmp/vogix-liquid-pane-$1.log"
  '';

  # Thirty seconds of a 1 kHz tone, so the taps have something to sample.
  tone = pkgs.runCommand "vogix-liquid-tone.wav" { nativeBuildInputs = [ pkgs.sox ]; } ''
    sox -n -r 48000 -c 2 -t wav $out synth 30 sine 1000 vol -6dB
  '';

  # release's switch gate for ads-dev1, byte for byte (decisions/0245).
  switchGate = ./switch-gate.sh;

  node = look: { ... }: {
    imports = [
      self.nixosModules.default
      home-manager.nixosModules.home-manager
    ];

    nixpkgs.overlays = [ self.overlays.default ];

    vogix.enable = true;

    users.users.vogix = {
      isNormalUser = true;
      uid = 1000;
      password = "vogix";
    };

    programs.hyprland.enable = true;
    # The fixture sensor tree, over the kernel's own, before the shell starts.
    systemd.services.vogix-gate-sensors = {
      wantedBy = [ "multi-user.target" ];
      before = [ "greetd.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        ${pkgs.util-linux}/bin/mount --bind ${sensorTree} /sys/class/hwmon
      '';
    };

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

    # No sound hardware: a null sink WirePlumber picks as the default, so
    # the meters and the volume pill have a sink to read.
    services.pipewire = {
      enable = true;
      wireplumber.enable = true;
      extraConfig.pipewire."90-vogix-null-sink"."context.objects" = [{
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

    environment.systemPackages = [ pkgs.jq pkgs.wlrctl pkgs.foot pkgs.libnotify ];

    # The graphical session's environment for commands the test runs as
    # the user: the user manager holds what Hyprland exported.
    environment.etc."vogix-session.sh".text = ''
      export XDG_RUNTIME_DIR=/run/user/$(id -u)
      export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
      eval "$(systemctl --user show-environment \
        | grep -E '^(WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|XDG_CURRENT_DESKTOP|XDG_SESSION_TYPE)=' \
        | sed 's/^/export /')"
    '';

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      sharedModules = [ self.homeManagerModules.default ];
      users.vogix = {
        home.stateVersion = "24.11";
        programs.vogix = {
          enable = true;
          appearance = {
            inherit look;
            # The accepted picture's theme. Its wallpaper here is the one
            # vogix generates for sea, not the picture's photograph.
            theme = "sea";
            variant = "night";
            prebuiltThemes = [ "sea" ];
          };
          desktop = {
            enable = true;
            sensors.manifest = sensorsManifest;
            # The fixture apps, in this gate only: one offers every view, one
            # the window alone; and the apps vogix ships.
            apps = [ "demo" "demo-window" "accounts" "media" ];
            # Never dimmed, blanked or locked under a gate.
            idle = {
              dim = null;
              lock = null;
              screenOff = null;
            };
          };
        };
        wayland.windowManager.hyprland = {
          enable = true;
          package = null;
          portalPackage = null;
          configType = "lua";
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
  name = "vogix-desktop-liquid";
  extraPythonPackages = p: [ p.pillow ];

  nodes = {
    liquid = node "liquid";
    classic = node "classic";
  };

  testScript = ''
    import json
    import re
    import shlex
    import time
    from typing import Any, Callable

    import PIL.Image

    # The commit the run tests, so its log proves which one it was.
    print("vogix rev ${self.rev or self.dirtyRev or "unknown"}, desktop-liquid")

    FRAME = "vogix-liquid-frame"
    PASSWORD = "vogix"
    EDGES = ("left", "top", "right", "bottom")
    # Hyprland's layer levels: background 0, bottom 1, top 2, overlay 3.
    TOP_LAYER = 2
    # SEAM, not on master: the verb that opens the notification history
    # pop-up. The panel's name comes with the pop-ups' row.
    HISTORY_OPEN = "vogix desktop panel notifications"
    PANEL, CARDS = "vogix-liquid-popup-panel", "vogix-liquid-popup-notifications"
    BAND = 120
    # A row's step at a band edge, as a part of the swing seen through the
    # surface, measured in this VM (2026-12-01): the compositor's blur, a
    # see-through window it does not blur, and a tint with its blur ruled
    # off. The cut sits midway between the first two.
    BLURRED_STEP: float = 0.51
    WINDOW_STEP: float = 0.80
    CLEAR_STEP: float = 1.0
    GLASS_CUT: float = 0.65

    failures: list[str] = []


    def gate(name: str, fn: Callable[[], None]) -> None:
        print(f"=== GATE {name}")
        try:
            fn()
            print(f"PASS {name}")
        except Exception as e:
            print(f"FAIL {name}: {e}")
            failures.append(f"{name}: {e}")


    class Desktop:
        def __init__(self, m: Any) -> None:
            self.m = m
            self.width = 0
            self.height = 0
            # The layer surfaces of the bare frame, no pop-up open.
            self.bare: set[str] = set()

        def user(self, cmd: str) -> str:
            return "su - vogix -c " + shlex.quote(". /etc/vogix-session.sh; " + cmd)

        def run(self, cmd: str) -> str:
            return self.m.succeed(self.user(cmd))

        def attempt(self, cmd: str) -> str:
            return self.m.execute(self.user(cmd + " 2>&1"))[1]

        def until(self, seen: Callable[[], bool], timeout: float, what: str) -> None:
            deadline = time.monotonic() + timeout
            while not seen():
                if time.monotonic() > deadline:
                    raise Exception(f"{what}: not within {timeout} s; layers {self.layers()}")
                time.sleep(0.2)

        def boot(self) -> None:
            # Only that the compositor has an output. What the shell must
            # show is each gate's own proof, never "the shell answers".
            self.m.start()
            self.m.wait_for_unit("multi-user.target")
            self.m.wait_until_succeeds(self.user("hyprctl -j monitors | jq -e 'length > 0'"), timeout=120)
            mon = json.loads(self.run("hyprctl -j monitors"))[0]
            self.width, self.height = mon["width"], mon["height"]

        def layers(self) -> list[dict[str, Any]]:
            out = []
            for mon in json.loads(self.run("hyprctl -j layers")).values():
                for level, surfaces in mon["levels"].items():
                    for s in surfaces:
                        out.append(dict(s, level=int(level)))
            return out

        def liquid(self) -> dict[str, dict[str, Any]]:
            return {s["namespace"]: s for s in self.layers() if s["namespace"].startswith("vogix-liquid-")}

        def reserved(self) -> dict[str, int]:
            # Hyprland lists it left, top, right, bottom.
            return dict(zip(EDGES, json.loads(self.run("hyprctl -j monitors"))[0]["reserved"]))

        def clients(self) -> list[dict[str, Any]]:
            return [c for c in json.loads(self.run("hyprctl -j clients")) if c["mapped"]]

        def window(self, title: str) -> dict[str, Any]:
            return next(c for c in self.clients() if c["title"] == title)

        def spawn(self, title: str) -> None:
            count = len(self.clients())
            self.run("hyprctl dispatch " + shlex.quote(f'hl.dsp.exec_cmd("${pane} {title}")'))
            self.until(lambda: len(self.clients()) == count + 1, 30, f"the {title} window opens")

        def pointer_to(self, x: int, y: int) -> None:
            for _ in range(6):
                cx, cy = (int(float(v)) for v in self.run("hyprctl cursorpos").split(","))
                if (cx, cy) == (x, y):
                    return
                self.run(f"wlrctl pointer move {x - cx} {y - cy}")
            raise Exception(f"pointer did not reach {x},{y}")

        def click(self, x: int, y: int) -> None:
            self.pointer_to(x, y)
            self.run("wlrctl pointer click left")


    def centre(c: dict[str, Any]) -> tuple[int, int]:
        return c["at"][0] + c["size"][0] // 2, c["at"][1] + c["size"][1] // 2


    def gate_frame_up(d: Desktop) -> None:
        # The run's proof that the Liquid shell is up: a shell that failed,
        # or fell back to the classic bars, maps no surface of this name.
        d.until(lambda: FRAME in d.liquid(), 120, "the Liquid frame is mapped")
        frame = d.liquid()[FRAME]
        box = frame["x"], frame["y"], frame["w"], frame["h"]
        assert box == (0, 0, d.width, d.height), f"the frame is {box}, the output {d.width}x{d.height}"
        assert frame["level"] == TOP_LAYER, f"the frame is on layer level {frame['level']}, not the top layer"
        d.until(lambda: all(v > 0 for v in d.reserved().values()), 30, "every edge reserves space")
        reserved, surfaces = d.reserved(), d.liquid()
        # One frame and four zones for each output (ads-dev1's flake declares one).
        outputs = len(json.loads(d.run("hyprctl -j monitors")))
        names = [s["namespace"] for s in d.layers() if s["namespace"].startswith("vogix-liquid-")]
        assert all(names.count(n) == outputs for n in set(names)) and len(set(names)) == 5, \
            f"{outputs} output(s), Liquid surfaces {sorted(names)}"
        for edge in EDGES:
            zone = surfaces.get(f"vogix-liquid-zone-{edge}")
            assert zone is not None, f"no {edge} zone surface: {sorted(surfaces)}"
            thick = zone["w"] if edge in ("left", "right") else zone["h"]
            assert thick == reserved[edge], f"the {edge} zone is {thick} px thick, the edge reserves {reserved[edge]}"
            hugs = {"left": zone["x"] == 0, "top": zone["y"] == 0,
                    "right": zone["x"] + zone["w"] == d.width, "bottom": zone["y"] + zone["h"] == d.height}[edge]
            assert hugs, f"the {edge} zone does not sit on its edge: {zone}"
        d.bare = {s["address"] for s in d.layers()}


    def gate_windows_inside(d: Desktop) -> None:
        d.spawn("Terminal")
        d.spawn("Files")
        d.spawn("Notes")
        windows = d.clients()
        assert not [c["title"] for c in windows if c["floating"]], "a window floats"
        r = d.reserved()
        inside = {"left": r["left"], "top": r["top"], "right": d.width - r["right"], "bottom": d.height - r["bottom"]}
        # A client's box leaves out its rim, so a window that touches the
        # frame sits exactly its border's width inside the reserved area.
        rim = json.loads(d.run("hyprctl -j getoption general:border_size"))["int"]
        reach = {"left": min(c["at"][0] for c in windows) - rim,
                 "top": min(c["at"][1] for c in windows) - rim,
                 "right": max(c["at"][0] + c["size"][0] for c in windows) + rim,
                 "bottom": max(c["at"][1] + c["size"][1] for c in windows) + rim}
        gaps = json.loads(d.run("jq -c '[.. | .gapInner? | numbers] | unique' ~/.local/state/vogix/desktop.json"))
        print(f"windows-inside: reserved {r}; the frame's inside {inside}; rim {rim}; the shell's inner gap {gaps}")
        for c in windows:
            print(f"windows-inside: {c['title']} at {c['at']} size {c['size']}")

        def rimmed(c: dict[str, Any], axis: int) -> tuple[int, int]:
            return c["at"][axis] - rim, c["at"][axis] + c["size"][axis] + rim

        # No window, rim included, leaves the frame's inside.
        low, high = (inside["left"], inside["top"]), (inside["right"], inside["bottom"])
        out = [c["title"] for c in windows for axis in (0, 1)
               if rimmed(c, axis)[0] < low[axis] or rimmed(c, axis)[1] > high[axis]]
        assert not out, f"windows leave the frame's inside {inside} (rim {rim}): {sorted(set(out))}"
        assert reach == inside, f"the windows (rim {rim}) reach {reach}; the frame's inside is {inside}"
        # Each window's nearest neighbour on either axis sits the shell's inner
        # gap away, rim to rim.
        assert len(gaps) == 1, f"desktop.json holds no single inner gap: {gaps}"
        between = {}
        for a in windows:
            for axis in (0, 1):
                beside = [rimmed(b, axis)[0] - rimmed(a, axis)[1] for b in windows
                          if rimmed(b, axis)[0] >= rimmed(a, axis)[1]
                          and rimmed(a, 1 - axis)[0] < rimmed(b, 1 - axis)[1] and rimmed(b, 1 - axis)[0] < rimmed(a, 1 - axis)[1]]
                if beside:
                    between[f"{a['title']} {'xy'[axis]}"] = min(beside)
        print(f"windows-inside: rim to rim {between}")
        assert between and set(between.values()) == {gaps[0]}, f"rims are {between} px apart; the shell's inner gap is {gaps[0]}"
        for a in windows:
            for b in windows:
                apart = (a["at"][0] + a["size"][0] <= b["at"][0] or b["at"][0] + b["size"][0] <= a["at"][0]
                         or a["at"][1] + a["size"][1] <= b["at"][1] or b["at"][1] + b["size"][1] <= a["at"][1])
                assert a is b or apart, f"{a['title']} and {b['title']} overlap"


    def gate_rail_readings(d: Desktop) -> None:
        # The right rail's power supply, graphics and memory readings resolve
        # on this host, which has no such hardware: the node carries a typed
        # manifest and a fixture sensor tree, so the stills show those cells.
        manifest = d.run("jq -r '.sensors.manifest // empty' ~/.local/state/vogix/desktop.json").strip()
        assert manifest, "desktop.json names no sensors manifest"
        supply = json.loads(d.run(f"vogix sensors power-supply {manifest}"))
        print(f"rail-readings: power supply {supply}")
        assert supply, "the power supply resolves to no input"
        for kind in ("graphics", "memory"):
            part = json.loads(d.run(f"vogix sensors part {kind} {manifest}"))
            print(f"rail-readings: {kind} {part}")
            assert part, f"the {kind} part resolves to no input"


    def behind(d: Desktop, shot: str, what: str, box: dict[str, int], left: int) -> bool:
        # Whether a see-through surface blurs the stripes behind it. The swing
        # is the brightness between a yellow and a blue band's middle, seen
        # through the surface; a row's step is its largest change over 4 px
        # across a band's edge. A clear tint steps by its whole swing; the
        # compositor's blur here steps by half of it. The median over the
        # box's rows leaves out the rows that cross text and rims.
        d.m.screenshot(shot)
        grey = PIL.Image.open(d.m.out_dir / f"{shot}.png").convert("L")
        x0, x1, y0, y1 = box["x"] + 12, box["x"] + box["w"] - 12, box["y"] + 12, box["y"] + box["h"] - 12
        raw, width = grey.tobytes(), grey.width
        edges = [x for x in range(x0 + 4, x1 - 4) if (x - left) % BAND == 0]
        middles: dict[int, list[int]] = {0: [], 1: []}
        for x in range(x0, x1):
            if 50 <= (x - left) % BAND < 70:
                middles[((x - left) // BAND) % 2].append(x)
        assert edges and middles[0] and middles[1], f"{what} at {box['x']},{box['y']} {box['w']}x{box['h']} spans no two bands"

        def middle(y: int, band: int) -> float:
            return sum(raw[y * width + x] for x in middles[band]) / len(middles[band])

        steps = sorted(max(abs(raw[y * width + x + 2] - raw[y * width + x - 2]) for x in edges) for y in range(y0, y1))
        swings = sorted(abs(middle(y, 0) - middle(y, 1)) for y in range(y0, y1))
        step, swing = steps[len(steps) // 2], swings[len(swings) // 2]
        ratio = step / swing if swing >= 8 else CLEAR_STEP
        blurred = ratio <= GLASS_CUT
        print(f"glass: {what}: {'blurred' if blurred else 'not blurred'}; ratio {ratio:.2f} (cut {GLASS_CUT}; blur {BLURRED_STEP}, window {WINDOW_STEP}, clear {CLEAR_STEP}); median row step {step} of swing {swing:.1f}; box {box['x']},{box['y']} {box['w']}x{box['h']} ({shot})")
        return blurred


    def gate_glass(d: Desktop) -> None:
        # The pop-ups are glass as shipped: over a striped window the cards
        # and the control panel show the stripes blurred through their tint.
        # The control: with its blur ruled off the same panel shows them sharp.
        d.spawn("Stripes")
        left = d.window("Stripes")["at"][0]
        rule = 'hl.layer_rule({ name = "glass-gate", match = { namespace = "^(' + PANEL + ')$" }, blur = %s, ignore_alpha = 0.01 })'
        try:
            notify(d, "Calendar", "Standup in 10 minutes", "Join from here or open the room.")
            d.until(lambda: CARDS in d.liquid(), 10, "the notification cards' layer is mapped")
            time.sleep(1)
            cards = behind(d, "glass-cards", "the cards", d.liquid()[CARDS], left)
            d.run("vogix desktop notify dismiss --all; vogix desktop panel control")
            d.until(lambda: PANEL in d.liquid(), 10, "the control panel's layer is mapped")
            time.sleep(1)
            panel = behind(d, "glass-panel", "the control panel", d.liquid()[PANEL], left)
            d.run("vogix desktop panel --close")
            d.until(lambda: PANEL not in d.liquid(), 10, "the control panel closes")
            d.run("hyprctl eval " + shlex.quote(rule % "false"))
            d.run("vogix desktop panel control")
            d.until(lambda: PANEL in d.liquid(), 10, "the control panel's layer is mapped again")
            time.sleep(1)
            clear = behind(d, "glass-panel-clear", "the control panel, blur ruled off", d.liquid()[PANEL], left)
            assert cards, "the cards do not blur what is behind them"
            assert panel, "the control panel does not blur what is behind it"
            assert not clear, "the measure reads a blur with the panel's blur ruled off"
        finally:
            d.attempt("hyprctl eval " + shlex.quote(rule % "true"))
            d.attempt("vogix desktop panel --close; vogix desktop notify dismiss --all; pkill -f 'vogix-liquid-pane.qml -- Stripes'")
            d.until(lambda: not d.clients(), 10, "the striped window closes")


    def pane_log(d: Desktop, title: str) -> str:
        return d.attempt(f"cat /tmp/vogix-liquid-pane-{title}.log")


    def click_reaches(d: Desktop, x: int, y: int, what: str) -> None:
        """A click at x,y is received by the program of the window whose box holds it."""
        owner = next(c["title"] for c in d.clients()
                     if c["at"][0] <= x < c["at"][0] + c["size"][0] and c["at"][1] <= y < c["at"][1] + c["size"][1])
        seen = pane_log(d, owner).count("PANE-CLICK")
        d.click(x, y)
        d.until(lambda: pane_log(d, owner).count("PANE-CLICK") > seen, 5, f"{what}: the click at {x},{y} reaches {owner}")


    def gate_click_through(d: Desktop) -> None:
        # The frame's surface covers these points (frame-up); its input is
        # the ring's only, so each click must arrive at the window beneath.
        click_reaches(d, *centre(d.window("Terminal")), "the middle of a window")
        # Where the frame's inner curve lies over the windows: two pixels
        # inside each corner of the frame's inside, past the window's rim.
        r = d.reserved()
        rim = json.loads(d.run("hyprctl -j getoption general:border_size"))["int"] + 2
        for cx, cy, corner in ((r["left"] + rim, r["top"] + rim, "top left"),
                               (d.width - r["right"] - rim - 1, r["top"] + rim, "top right"),
                               (r["left"] + rim, d.height - r["bottom"] - rim - 1, "bottom left"),
                               (d.width - r["right"] - rim - 1, d.height - r["bottom"] - rim - 1, "bottom right")):
            click_reaches(d, cx, cy, f"the {corner} inner corner")
        files = d.window("Files")
        d.click(*centre(files))
        d.until(lambda: json.loads(d.run("hyprctl -j activewindow"))["address"] == files["address"], 5,
                "a click on Files, under the frame, focuses it")


    def gate_keys_through(d: Desktop) -> None:
        # hyprctl does not show a layer's keyboard mode; typed text arriving
        # in the focused window is the proof the frame takes no keys.
        d.click(*centre(d.window("Terminal")))
        d.m.send_chars("liquid")
        d.until(lambda: "liquid" in "".join(re.findall(r"PANE-KEY (\S)", pane_log(d, "Terminal"))), 10,
                "typed keys reach the focused window")


    def gate_fullscreen(d: Desktop) -> None:
        box = d.window("Terminal")["at"], d.window("Terminal")["size"]
        d.click(*centre(d.window("Terminal")))
        toggle = "hyprctl dispatch " + shlex.quote("hl.dsp.window.fullscreen()")
        d.run(toggle)
        d.until(lambda: (d.window("Terminal")["at"], d.window("Terminal")["size"]) == ([0, 0], [d.width, d.height]), 10,
                "the fullscreen window fills the output")
        # The ring's own place, top edge: the frame took input here before.
        click_reaches(d, d.width // 3, 2, "over the frame's ring, under fullscreen")
        d.run(toggle)
        d.until(lambda: (d.window("Terminal")["at"], d.window("Terminal")["size"]) == box, 10,
                "leaving fullscreen puts the window back")
        assert FRAME in d.liquid() and all(v > 0 for v in d.reserved().values()), "the frame is not back after fullscreen"


    def lock_status(d: Desktop) -> str:
        return d.attempt("vogix desktop lock status").strip()


    APP = "demo"
    # Offers the window view alone, so a side dock is a view it does not offer.
    WINDOW_ONLY = "demo-window"
    PLACE_DIR = "/run/user/1000/vogix"


    def skipped(name: str, reason: str) -> None:
        # Named, not run and not counted: the piece it checks is not built.
        print(f"SKIPPED {name}: {reason}")


    def read_json(d: Desktop, path: str) -> dict[str, Any]:
        # A file not there yet, or caught half-written, reads as no answer.
        try:
            found = json.loads(d.attempt(f"cat {path} 2>/dev/null"))
        except json.JSONDecodeError:
            return {}
        return found if isinstance(found, dict) else {}


    def app_diagnostics(d: Desktop, app: str) -> None:
        # What a reader needs to name the piece at fault.
        for what, cmd in (("place file", f"cat {PLACE_DIR}/place/{app}.json"),
                          ("placed file", f"cat {PLACE_DIR}/placed/{app}.json"),
                          ("place directories", f"ls -la {PLACE_DIR} {PLACE_DIR}/place {PLACE_DIR}/placed"),
                          ("layers", "hyprctl -j layers | jq -c '[.[].levels[][] | {namespace, x, y, w, h}]'"),
                          ("unit", f"systemctl --user status vogix-app@{app}.service --no-pager -n 0"),
                          ("unit journal", f"journalctl --user -u vogix-app@{app}.service --no-pager -o cat -n 40"),
                          ("shell journal", "journalctl --user -u vogix-desktop --no-pager -o cat -n 400 | grep -i -E 'place|app' | tail -15")):
            print(f"app-views: {what} for {app}:\n" + d.attempt(cmd + " 2>&1").strip())


    def place(d: Desktop, app: str, view: str, edge: str, surface: Callable[[dict[str, Any]], bool]) -> dict[str, Any]:
        # Places the app and waits for its placed answer for that serial; the
        # surface is looked at only after the answer is seen.
        reply = d.attempt(f"vogix desktop place {app} {view} {edge}").strip()
        print(f"app-views: place {app} {view} {edge}: {reply}")
        placed_at: dict[str, Any] = {}

        def answered() -> bool:
            asked = read_json(d, f"{PLACE_DIR}/place/{app}.json")
            if asked.get("placement") != view or asked.get("edge", "") != edge:
                return False
            answer = read_json(d, f"{PLACE_DIR}/placed/{app}.json")
            if answer.get("serial") != asked.get("serial"):
                return False
            # Read after the answer: a surface never unmaps on its own, so one
            # missing now was missing when the host answered.
            assert surface(asked), f"{app} answered placed for serial {asked['serial']} before its {view} surface was mapped"
            placed_at.update(asked, pid=answer.get("pid"))
            return True

        try:
            d.until(answered, 30, f"{app} answers placed for its {view} {edge}")
        except Exception:
            app_diagnostics(d, app)
            raise
        print(f"app-views: {app} placed: {placed_at}")
        return placed_at


    def gate_app_views(d: Desktop) -> None:
        bare = d.reserved()
        tiles = len(d.clients())

        def dock_surface(edge: str) -> Callable[[dict[str, Any]], bool]:
            def at_rect(asked: dict[str, Any]) -> bool:
                box, r = d.liquid().get(f"vogix-liquid-dock-{edge}"), asked["rect"]
                return box is not None and (box["x"], box["y"], box["w"], box["h"]) == (r["x"], r["y"], r["w"], r["h"])
            return at_rect

        def window_surface(asked: dict[str, Any]) -> bool:
            return len(d.clients()) == tiles + 1

        try:
            # A side dock: the surface is at the placed rect, the edge's
            # reserved band holds the dock, and no window sits under it.
            for edge in ("left", "right"):
                asked = place(d, APP, "docked-side", edge, dock_surface(edge))
                r = asked["rect"]
                d.until(lambda: d.reserved()[edge] > bare[edge], 10, f"the {edge} edge reserves room for the dock")
                reserved = d.reserved()
                inside = {"left": reserved["left"], "top": reserved["top"], "right": d.width - reserved["right"], "bottom": d.height - reserved["bottom"]}
                print(f"app-views: docked {edge}: rect {r}; reserved {reserved} (bare {bare}); the windows' area {inside}")
                assert inside["left"] >= r["x"] + r["w"] if edge == "left" else inside["right"] <= r["x"], f"the {edge} dock {r} reaches into the windows' area {inside}"
                rim = json.loads(d.run("hyprctl -j getoption general:border_size"))["int"]
                seen: list[Any] = []

                def settled() -> bool:
                    seen.append([(c["title"], c["at"], c["size"]) for c in d.clients()])
                    return len(seen) > 1 and seen[-1] == seen[-2]

                d.until(settled, 10, "the windows stop moving")
                for c in d.clients():
                    x0, y0 = c["at"][0] - rim, c["at"][1] - rim
                    x1, y1 = c["at"][0] + c["size"][0] + rim, c["at"][1] + c["size"][1] + rim
                    print(f"app-views: docked {edge}: {c['title']} at {c['at']} size {c['size']}")
                    assert inside["left"] <= x0 and x1 <= inside["right"] and inside["top"] <= y0 and y1 <= inside["bottom"], f"{c['title']} leaves the area beside the {edge} dock {inside}"
                    assert x1 <= r["x"] or r["x"] + r["w"] <= x0 or y1 <= r["y"] or r["y"] + r["h"] <= y0, f"{c['title']} sits under the {edge} dock"
            # A window: the app's own toplevel, tiled with the rest; the dock
            # is gone and its edge reserves what it did before.
            asked = place(d, APP, "window", "", window_surface)
            d.until(lambda: d.reserved() == bare and not [n for n in d.liquid() if n.startswith("vogix-liquid-dock-")], 10, "the dock is gone and its edge is as before")
            mine = [c for c in d.clients() if c["pid"] == asked["pid"]]
            print(f"app-views: window: {[(c['title'], c['at'], c['size'], c['floating']) for c in mine]}")
            assert len(mine) == 1 and not mine[0]["floating"], f"the app's window is not one tiled toplevel of pid {asked['pid']}: {mine}"
            # A shell restart leaves the app and its answer alive: the app
            # follows the session, not the shell.
            unit = f"vogix-app@{APP}.service"
            pid = d.run(f"systemctl --user show {unit} -p MainPID --value").strip()
            shell = d.run("systemctl --user show vogix-desktop -p MainPID --value").strip()
            d.run("systemctl --user restart vogix-desktop")
            d.until(lambda: d.run("systemctl --user show vogix-desktop -p MainPID --value").strip() not in (shell, "0")
                    and any(s["namespace"] == FRAME and str(s["pid"]) != shell for s in d.layers()), 120, "a new shell has its frame up")
            after = [d.run(f"systemctl --user show {unit} -p MainPID --value").strip(),
                     d.run(f"systemctl --user show {unit} -p ActiveState --value").strip()]
            answer = read_json(d, f"{PLACE_DIR}/placed/{APP}.json")
            print(f"app-views: across a shell restart: {unit} pid {pid} -> {after}; placed {answer}; serial asked {asked['serial']}")
            assert after == [pid, "active"], f"{unit} did not survive the shell's restart: pid {pid}, now {after}"
            assert answer.get("serial") == asked["serial"], f"the placed answer did not survive the shell's restart: {answer}"
            assert len([c for c in d.clients() if c["pid"] == asked["pid"]]) == 1, "the app's window did not survive the shell's restart"
            # An instance with no entry file stays not started, never failed.
            d.attempt("systemctl --user start vogix-app@nosuch.service")
            states = d.attempt("systemctl --user show vogix-app@nosuch.service -p ActiveState -p ConditionResult -p LoadState --value").split()
            print(f"app-views: vogix-app@nosuch after a start: {states}")
            assert "failed" not in states and "active" not in states, f"an app with no entry file is {states}, not left unstarted"
            # Refused, with nothing written and nothing started: an id no app
            # has, and the two views the shell does not place yet.
            serial = asked["serial"]
            print("app-views: the shell answers before the refusals:", d.run("vogix desktop meters").strip())
            for app, view, edge in (("nosuch", "window", ""), (WINDOW_ONLY, "docked-side", "left"),
                                    (APP, "popup", "bottom")):
                reply = d.attempt(f"vogix desktop place {app} {view} {edge}").strip()
                print(f"app-views: refused {app} {view} {edge}: {reply}")
                assert reply, f"the place of {app} {view} got no answer, so nothing shows it was refused"
                time.sleep(1)
                assert read_json(d, f"{PLACE_DIR}/place/{APP}.json").get("serial") == serial, f"a refused place ({app} {view}) wrote a place"
            for app in ("nosuch", WINDOW_ONLY):
                # By exit code, never by output: the helper returns error text too.
                found = d.m.execute(d.user(f"test -e {PLACE_DIR}/place/{app}.json -o -e {PLACE_DIR}/placed/{app}.json"))[0] == 0
                assert not found, f"a refused place left a file for {app}"
                assert d.attempt(f"systemctl --user is-active vogix-app@{app}.service").strip() != "active", f"a refused place started {app}"
            assert not [n for n in d.liquid() if n.startswith("vogix-liquid-dock-")], "a refused place docked something"
        finally:
            d.attempt(f"systemctl --user stop vogix-app@{APP}.service")
            d.until(lambda: len(d.clients()) == tiles, 10, "the app's window closes")


    def gate_accounts(d: Desktop) -> None:
        # ACC1: a status-line reading renamed into an account folder reaches the
        # accounts document by inotify, and the app docks at the left edge.
        # Invented example.com values only.
        folder = "$HOME/.claude/accounts/example.com/alice"
        record = '{"saved_at":1764000000,"rate_limits":{"seven_day":{"used_percentage":12,"resets_at":1764086400}}}'
        d.run(f"mkdir -p {folder} && printf %s '{record}' > {folder}/.usage.tmp && mv {folder}/.usage.tmp {folder}/usage-latest.json")
        seen: dict[str, Any] = {}

        def listed() -> bool:
            seen.update(read_json(d, f"{PLACE_DIR}/accounts.json"))
            return any(a.get("id") == "alice@example.com" and a.get("week", {}).get("used") == 12 for a in seen.get("accounts", []))

        d.until(listed, 30, "accounts.json lists the fixture account at 12 %")
        print(f"accounts: document {seen}")
        mode = d.attempt(f"stat -c %a {PLACE_DIR}/accounts.json").strip()
        assert mode == "600", f"accounts.json is mode {mode}, not 600"

        def docked(asked: dict[str, Any]) -> bool:
            box, r = d.liquid().get("vogix-liquid-dock-left"), asked["rect"]
            return box is not None and (box["x"], box["y"], box["w"], box["h"]) == (r["x"], r["y"], r["w"], r["h"])

        try:
            place(d, "accounts", "docked-side", "left", docked)
        finally:
            d.attempt("systemctl --user stop vogix-app@accounts.service")
            d.attempt(f"rm -f {PLACE_DIR}/place/accounts.json {PLACE_DIR}/placed/accounts.json")
            d.until(lambda: d.liquid().get("vogix-liquid-dock-left") is None, 10, "the accounts dock goes")

    def top_order(d: Desktop) -> list[str]:
        # The top level's surfaces in Hyprland's own order, which is the order
        # it draws them in: a later one is drawn over an earlier one.
        return [s["namespace"] for mon in json.loads(d.run("hyprctl -j layers")).values() for s in mon["levels"]["2"]]


    def gate_app_bar(d: Desktop) -> None:
        # The bar form (FV16): the fixture app docked in the bar on the bottom
        # edge. Its surface, vogix-liquid-bar-bottom, sits at the placed rect,
        # inside the frame's bottom band and drawn over the frame.
        edge, ns = "bottom", "vogix-liquid-bar-bottom"
        band = d.liquid()["vogix-liquid-zone-bottom"]

        def bar_surface(asked: dict[str, Any]) -> bool:
            box, r = d.liquid().get(ns), asked.get("rect", {})
            return box is not None and (box["x"], box["y"], box["w"], box["h"]) == (r.get("x"), r.get("y"), r.get("w"), r.get("h"))

        try:
            reply = d.attempt(f"vogix desktop place {APP} docked-bar {edge}").strip()
            if reply != f"docked-bar {edge}":
                # The shell does not place it. Before failing, the host's own
                # half, with a place written by hand as the shell writes one
                # (a probe's rect, not the shell's): does the host draw the
                # surface, answer, and where does Hyprland stack it?
                print(f"app-bar: the shell's answer to the place: {reply}")
                rect = {"x": band["x"] + (band["w"] - 400) // 2, "y": band["y"] + 8, "w": 400, "h": band["h"] - 16}
                probe = {"schema": 1, "app": APP, "serial": 100, "placement": "docked-bar", "screen": "Virtual-1", "edge": edge, "rect": rect}
                d.run(f"printf %s {shlex.quote(json.dumps(probe, separators=(',', ':')))} > {PLACE_DIR}/place/.{APP}.tmp && mv {PLACE_DIR}/place/.{APP}.tmp {PLACE_DIR}/place/{APP}.json")
                d.attempt(f"systemctl --user start vogix-app@{APP}.service")
                try:
                    d.until(lambda: bar_surface(probe), 20, "the host maps the bar surface for a place written by hand")
                    time.sleep(1)
                    order = top_order(d)
                    print(f"app-bar: probe: the host's surface {d.liquid()[ns]}; the bottom band {band}")
                    print(f"app-bar: probe: placed {read_json(d, f'{PLACE_DIR}/placed/{APP}.json')}")
                    print(f"app-bar: probe: the top level in drawing order {order}")
                    print(f"app-bar: probe: the bar surface is drawn {'over' if order.index(ns) > order.index(FRAME) else 'UNDER'} the frame")
                    d.m.screenshot("app-bar-probe")
                except Exception as e:
                    print(f"app-bar: probe: {e}")
                    app_diagnostics(d, APP)
                raise Exception(f"the shell does not place the bar form: {reply}")
            asked: dict[str, Any] = {}

            def answered() -> bool:
                asked.update(read_json(d, f"{PLACE_DIR}/place/{APP}.json"))
                if asked.get("placement") != "docked-bar" or asked.get("edge") != edge:
                    return False
                answer = read_json(d, f"{PLACE_DIR}/placed/{APP}.json")
                if answer.get("serial") != asked.get("serial"):
                    return False
                assert bar_surface(asked), f"{APP} answered placed for serial {asked['serial']} before its bar surface was mapped"
                return True

            try:
                d.until(answered, 30, f"{APP} answers placed for its bar form")
            except Exception:
                app_diagnostics(d, APP)
                raise
            r, order = asked["rect"], top_order(d)
            print(f"app-bar: rect {r}; the bottom band {band}; the top level in drawing order {order}")
            assert band["x"] <= r["x"] and r["x"] + r["w"] <= band["x"] + band["w"] and band["y"] <= r["y"] and r["y"] + r["h"] <= band["y"] + band["h"], f"the bar form {r} leaves the frame's bottom band {band}"
            assert order.index(ns) > order.index(FRAME), f"the bar form is drawn under the frame: {order}"
            assert d.reserved()[edge] == band["h"], "the bar form changed what the bottom edge reserves"
            d.m.screenshot("app-bar")
        finally:
            d.attempt(f"systemctl --user stop vogix-app@{APP}.service; rm -f {PLACE_DIR}/place/{APP}.json {PLACE_DIR}/placed/{APP}.json")
            d.until(lambda: ns not in d.liquid(), 10, "the bar surface is gone")


    def gate_app_popup(d: Desktop) -> None:
        # The pop-up (FV20): opened by command from an app that holds the
        # bottom bar slot. Every position is read against the bar form's rect
        # as the shell wrote it and the chrome's own figures. That an app
        # holding no bar slot is refused is app-views' last refusal.
        edge, bar_ns, popup_ns = "bottom", "vogix-liquid-bar-bottom", "vogix-liquid-popup-app"

        def at(ns: str, r: dict[str, Any]) -> bool:
            box = d.liquid().get(ns)
            return box is not None and (box["x"], box["y"], box["w"], box["h"]) == (r.get("x"), r.get("y"), r.get("w"), r.get("h"))

        def chrome(key: str) -> int:
            found = json.loads(d.run(f"jq -c '[.. | .{key}? | numbers] | unique' ~/.local/state/vogix/desktop.json"))
            assert len(found) == 1, f"desktop.json holds no single {key}: {found}"
            return int(found[0])

        try:
            bar = place(d, APP, "docked-bar", edge, lambda asked: at(bar_ns, asked.get("rect", {})))["rect"]
            asked = place(d, APP, "popup", edge, lambda asked: at(popup_ns, asked.get("rect", {})))
            r, anchor = asked["rect"], asked.get("anchor")
            width, height, gap = chrome("popupWidth"), chrome("popupHeight"), chrome("popupGap")
            reserved, band = d.reserved(), d.liquid()["vogix-liquid-zone-bottom"]
            print(f"app-popup: rect {r}; anchor {anchor}; the bar form {bar}; chrome {width}x{height} gap {gap}; the bottom band's top {band['y']}")
            deck = chrome("barDeckHeight")
            assert bar["h"] == deck, f"the bar form on the deck is {bar['h']} px high, the chrome says {deck}"
            assert anchor == bar, f"the pop-up's anchor {anchor} is not the bar form's rect {bar}"
            assert (r["w"], r["h"]) == (width, height), f"the pop-up is {r['w']}x{r['h']}, the chrome says {width}x{height}"
            # Centred on the bar form, kept inside the frame's inner area.
            centred = round(bar["x"] + bar["w"] / 2 - width / 2)
            wanted = max(reserved["left"], min(d.width - reserved["right"] - width, centred))
            assert abs(r["x"] - wanted) <= 1, f"the pop-up's left is {r['x']}, centred on the bar form it is {wanted}"
            assert r["y"] + r["h"] == band["y"] - gap, f"the pop-up's bottom is {r['y'] + r['h']}, not {gap} px above the bottom band's top {band['y']}"
            # The bar form stays where it was under its pop-up.
            assert at(bar_ns, bar), f"the bar form left its rect {bar} when its pop-up opened: {d.liquid().get(bar_ns)}"
            d.m.screenshot("app-popup")
            # Back to the bar form alone: the pop-up goes, the bar form stays.
            place(d, APP, "docked-bar", edge, lambda asked: at(bar_ns, asked.get("rect", {})))
            d.until(lambda: popup_ns not in d.liquid(), 10, "the pop-up is gone")
            assert at(bar_ns, bar), f"the bar form is not back at its rect {bar}: {d.liquid().get(bar_ns)}"
            # By the user (FV22): the app asks for the pop-up on a click of
            # its bar form and for the bar form back on a second click or
            # Escape, by the same place command.
            middle = bar["x"] + bar["w"] // 2, bar["y"] + bar["h"] // 2

            def popup_open() -> bool:
                asked = read_json(d, f"{PLACE_DIR}/place/{APP}.json")
                return asked.get("placement") == "popup" and at(popup_ns, asked.get("rect", {})) and at(bar_ns, bar)

            def popup_closed() -> bool:
                return popup_ns not in d.liquid() and at(bar_ns, bar)

            d.click(*middle)
            d.until(popup_open, 10, "a click on the bar form opens the pop-up")
            d.click(*middle)
            d.until(popup_closed, 10, "a second click on the bar form closes the pop-up")
            d.click(*middle)
            d.until(popup_open, 10, "a click on the bar form opens the pop-up again")
            d.m.send_key("esc")
            d.until(popup_closed, 10, "Escape in the pop-up closes it")
        finally:
            d.attempt(f"systemctl --user stop vogix-app@{APP}.service; rm -f {PLACE_DIR}/place/{APP}.json {PLACE_DIR}/placed/{APP}.json")
            d.until(lambda: bar_ns not in d.liquid() and popup_ns not in d.liquid(), 10, "the app's surfaces are gone")


    def layer_at(d: Desktop, ns: str, r: dict[str, Any]) -> bool:
        box = d.liquid().get(ns)
        return box is not None and (box["x"], box["y"], box["w"], box["h"]) == (r.get("x"), r.get("y"), r.get("w"), r.get("h"))


    def chrome_key(d: Desktop, key: str) -> int:
        found = json.loads(d.run(f"jq -c '[.. | .{key}? | numbers] | unique' ~/.local/state/vogix/desktop.json"))
        assert len(found) == 1, f"desktop.json holds no single {key}: {found}"
        return int(found[0])


    def app_cleanup(d: Desktop) -> None:
        d.attempt(f"systemctl --user stop vogix-app@{APP}.service; rm -f {PLACE_DIR}/place/{APP}.json {PLACE_DIR}/placed/{APP}.json")
        d.until(lambda: not [n for n in d.liquid() if n.startswith(("vogix-liquid-bar-", "vogix-liquid-popup-app"))], 10, "the app's surfaces are gone")


    def gate_app_restart(d: Desktop) -> None:
        # A shell restart with an app docked in the bar (FV24): the bar form
        # is back in the new frame's hole, drawn as before and clickable, and
        # no pop-up survives. First, for the record, whether the pop-up has
        # the keyboard as soon as it maps, with no click given to it.
        edge, bar_ns, popup_ns = "bottom", "vogix-liquid-bar-bottom", "vogix-liquid-popup-app"

        def slot(shot: str, r: dict[str, Any]) -> bytes:
            d.m.screenshot(shot)
            return PIL.Image.open(d.m.out_dir / f"{shot}.png").convert("RGB").crop((r["x"], r["y"], r["x"] + r["w"], r["y"] + r["h"])).tobytes()

        def closed() -> bool:
            return popup_ns not in d.liquid() and read_json(d, f"{PLACE_DIR}/place/{APP}.json").get("placement") == "docked-bar"

        try:
            bar = place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))["rect"]
            middle = bar["x"] + bar["w"] // 2, bar["y"] + bar["h"] // 2
            # The pointer rests on a window, away from the app's surfaces.
            d.pointer_to(d.width // 2, d.height // 2)
            time.sleep(1)
            before = slot("app-restart-before", bar)
            # Opened by command, so nothing was clicked: does Escape reach it?
            place(d, APP, "popup", edge, lambda asked: layer_at(d, popup_ns, asked.get("rect", {})))
            time.sleep(1)
            d.m.send_key("esc")
            try:
                d.until(closed, 5, "Escape closes a pop-up nothing clicked")
                print("app-restart: the pop-up has the keyboard on map: Escape closed it with no click given")
                place(d, APP, "popup", edge, lambda asked: layer_at(d, popup_ns, asked.get("rect", {})))
            except Exception:
                print("app-restart: the pop-up does NOT have the keyboard on map: Escape with no click given left it open")
            # The restart, with the pop-up open over its bar form.
            shell = d.run("systemctl --user show vogix-desktop -p MainPID --value").strip()
            d.run("systemctl --user restart vogix-desktop")
            d.until(lambda: d.run("systemctl --user show vogix-desktop -p MainPID --value").strip() not in (shell, "0")
                    and any(s["namespace"] == FRAME and str(s["pid"]) != shell for s in d.layers()), 120, "a new shell has its frame up")
            try:
                d.until(closed, 20, "the pop-up does not survive the shell's restart")
                d.until(lambda: layer_at(d, bar_ns, bar), 10, "the bar form is at its rect after the shell's restart")
            except Exception:
                app_diagnostics(d, APP)
                raise
            print(f"app-restart: after the restart: place {read_json(d, f'{PLACE_DIR}/place/{APP}.json')}; the top level in drawing order {top_order(d)}")
            # Drawn: the slot's pixels are the app's, as before the restart,
            # whichever of the frame and the bar form Hyprland draws last.
            d.pointer_to(d.width // 2, d.height // 2)
            time.sleep(1)
            after = slot("app-restart-after", bar)
            differing = sum(1 for i in range(0, len(before), 3) if before[i:i + 3] != after[i:i + 3])
            print(f"app-restart: the slot's pixels that differ from before the restart: {differing} of {len(before) // 3}")
            assert differing == 0, f"the bar slot is not drawn as before the shell's restart: {differing} pixels differ"
            # Clickable: a click in the slot reaches the app, which asks for its pop-up.
            d.click(*middle)
            try:
                d.until(lambda: read_json(d, f"{PLACE_DIR}/place/{APP}.json").get("placement") == "popup" and popup_ns in d.liquid(), 10,
                        "a click in the bar slot reaches the app after the shell's restart")
            except Exception:
                app_diagnostics(d, APP)
                raise
        finally:
            app_cleanup(d)


    def gate_app_popup_sides(d: Desktop) -> None:
        # The pop-up beside a bar form on a rail (FV24): the chrome's size,
        # the chrome's gap in from the rail's inner edge, its bottom level
        # with the bar form's, inside the frame's inner area.
        width, height, gap = chrome_key(d, "popupWidth"), chrome_key(d, "popupHeight"), chrome_key(d, "popupGap")
        try:
            for edge in ("left", "right"):
                bar_ns, popup_ns = f"vogix-liquid-bar-{edge}", "vogix-liquid-popup-app"
                bar = place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))["rect"]
                asked = place(d, APP, "popup", edge, lambda asked: layer_at(d, popup_ns, asked.get("rect", {})))
                r, reserved = asked["rect"], d.reserved()
                print(f"app-popup-sides: {edge}: rect {r}; the bar form {bar}; reserved {reserved}; chrome {width}x{height} gap {gap}")
                assert asked.get("anchor") == bar, f"the {edge} pop-up's anchor {asked.get('anchor')} is not the bar form's rect {bar}"
                assert (r["w"], r["h"]) == (width, height), f"the {edge} pop-up is {r['w']}x{r['h']}, the chrome says {width}x{height}"
                if edge == "left":
                    assert r["x"] == reserved["left"] + gap, f"the left pop-up starts at {r['x']}, not {gap} px in from the rail's inner edge {reserved['left']}"
                else:
                    assert r["x"] + r["w"] == d.width - reserved["right"] - gap, f"the right pop-up ends at {r['x'] + r['w']}, not {gap} px in from the rail's inner edge {d.width - reserved['right']}"
                top, bottom = reserved["top"], d.height - reserved["bottom"]
                level = max(top, min(bottom - height, bar["y"] + bar["h"] - height))
                assert r["y"] == level, f"the {edge} pop-up's top is {r['y']}; bottom-level with the bar form and inside the frame it is {level}"
                assert layer_at(d, bar_ns, bar), f"the {edge} bar form left its rect {bar} when its pop-up opened"
                place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))
                d.until(lambda: popup_ns not in d.liquid(), 10, f"the {edge} pop-up is gone")
        finally:
            app_cleanup(d)


    def gate_app_escape(d: Desktop) -> None:
        # Escape after a click (ESC2): the user opens the pop-up by a click on
        # the bar form, so the pointer is on it, and Escape must close it
        # every time. Ten times with the pointer left there and ten with it
        # moved off the bar form along the deck (over no window: a pointer
        # that enters a window hands that window the keyboard). Every round
        # runs; the misses are counted and said with who held the keyboard.
        edge, bar_ns, popup_ns = "bottom", "vogix-liquid-bar-bottom", "vogix-liquid-popup-app"
        rounds, missed = 10, []
        try:
            bar = place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))["rect"]
            middle = bar["x"] + bar["w"] // 2, bar["y"] + bar["h"] // 2
            off = bar["x"] - 40, middle[1]
            assert off[0] > d.reserved()["left"], f"no room on the deck left of the bar form {bar}"

            def popup_open() -> bool:
                asked = read_json(d, f"{PLACE_DIR}/place/{APP}.json")
                return asked.get("placement") == "popup" and layer_at(d, popup_ns, asked.get("rect", {}))

            def popup_closed() -> bool:
                return popup_ns not in d.liquid() and layer_at(d, bar_ns, bar)

            def address() -> str:
                return str(d.liquid().get(bar_ns, {}).get("address"))

            # A click as a hand gives it: the pointer moves a pixel and back
            # first. A click on a just-mapped surface under a still pointer
            # is another question, open in four-views-of-an-app.md (Changes,
            # 2026-12-02, the bar form's clicks); these rounds test Escape.
            def hand_click() -> None:
                d.pointer_to(*middle)
                d.run("wlrctl pointer move 1 0")
                d.run("wlrctl pointer move -1 0")
                d.run("wlrctl pointer click left")

            remade: list[str] = []
            for pointer in ("left on the bar form", "moved off the bar form"):
                for n in range(rounds):
                    before = address()
                    hand_click()
                    d.until(popup_open, 10, f"app-escape: {pointer}, round {n}: a click on the bar form opens the pop-up")
                    opened = address()
                    if pointer == "moved off the bar form":
                        d.pointer_to(*off)
                    d.m.send_key("esc")
                    try:
                        d.until(popup_closed, 5, "Escape closes the pop-up")
                    except Exception:
                        held = d.attempt("hyprctl -j activewindow | jq -c '{title, class}'").strip()
                        missed.append(f"{pointer}, round {n}")
                        print(f"app-escape: MISS {pointer}, round {n}: the pop-up is still open 5 s after Escape; the focused window is {held}; the pointer is at {d.attempt('hyprctl cursorpos').strip()}; the top level {top_order(d)}")
                        place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))
                        d.until(popup_closed, 10, "the pop-up closes by command after a miss")
                    # One surface for the bar form: the same layer before the
                    # click, with the pop-up open and after it closed.
                    if len({before, opened, address()}) != 1:
                        remade.append(f"{pointer}, round {n}: {before} -> {opened} -> {address()}")
            # The keyboard given away and taken back (the architect's call):
            # with the pop-up open the pointer goes onto a window, and the
            # pop-up stays mapped; back in the pop-up, a click there and
            # then Escape closes it. Whether re-entering alone gives the
            # keyboard back is printed, not judged.
            def to_window_and_back() -> tuple[int, int]:
                hand_click()
                d.until(popup_open, 10, "app-escape: a click on the bar form opens the pop-up")
                r = read_json(d, f"{PLACE_DIR}/place/{APP}.json")["rect"]
                inside = r["x"] + r["w"] // 2, r["y"] + r["h"] // 2
                outside = [centre(c) for c in d.clients()]
                outside = [c for c in outside if not (r["x"] <= c[0] < r["x"] + r["w"] and r["y"] <= c[1] < r["y"] + r["h"])]
                assert outside, f"no window's middle lies outside the pop-up {r}: {[c['title'] for c in d.clients()]}"
                d.pointer_to(*outside[0])
                time.sleep(1)
                assert popup_open(), f"the pop-up closed when the pointer went onto a window at {outside[0]}: {d.liquid().keys()}"
                d.pointer_to(*inside)
                return inside

            to_window_and_back()
            d.m.send_key("esc")
            try:
                d.until(popup_closed, 3, "Escape closes the pop-up")
                print("app-escape: re-entering the pop-up alone gives the keyboard back: YES (Escape closed it with no click)")
            except Exception:
                print("app-escape: re-entering the pop-up alone gives the keyboard back: NO (Escape left it open with no click)")
                place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))
                d.until(popup_closed, 10, "the pop-up closes by command")
            back = 3
            for n in range(back):
                d.click(*to_window_and_back())
                time.sleep(0.5)
                assert popup_open(), f"a click inside the pop-up closed it (round {n})"
                d.m.send_key("esc")
                try:
                    d.until(popup_closed, 5, "Escape closes the pop-up")
                except Exception:
                    held = d.attempt("hyprctl -j activewindow | jq -c '{title, class}'").strip()
                    missed.append(f"onto a window and back with a click, round {n}")
                    print(f"app-escape: MISS back in the pop-up with a click, round {n}: still open 5 s after Escape; the focused window is {held}; the pointer is at {d.attempt('hyprctl cursorpos').strip()}; the top level {top_order(d)}")
                    place(d, APP, "docked-bar", edge, lambda asked: layer_at(d, bar_ns, asked.get("rect", {})))
                    d.until(popup_closed, 10, "the pop-up closes by command after a miss")
            total = 2 * rounds + back
            print(f"app-escape: Escape closed the pop-up in {total - len(missed)} of {total} rounds; missed: {missed}")
            print(f"app-escape: the bar form kept one layer address through opening and closing in {2 * rounds - len(remade)} of {2 * rounds} rounds; remade: {remade}")
            assert not missed, f"Escape left the pop-up open in {len(missed)} of {total} rounds: {missed}"
            assert not remade, f"the bar form's surface was remade in {len(remade)} of {2 * rounds} rounds: {remade}"
        finally:
            app_cleanup(d)


    def gate_lock_above(d: Desktop) -> None:
        x, y = centre(d.window("Terminal"))
        d.run("vogix desktop lock")
        # secure: the compositor reports every output covered by the lock.
        d.until(lambda: lock_status(d) == "secure", 20, "the session is locked")
        seen = pane_log(d, "Terminal")
        d.click(x, y)
        d.click(d.width // 3, 2)
        d.m.send_chars(PASSWORD + "\n")
        d.until(lambda: lock_status(d) == "unlocked", 30, "the password unlocks over the frame")
        assert pane_log(d, "Terminal") == seen, "a click or a key passed the lock to a window"
        assert FRAME in d.liquid() and all(v > 0 for v in d.reserved().values()), "the frame is not back after the unlock"
        click_reaches(d, x, y, "after the unlock")


    def meters(d: Desktop) -> dict[str, str]:
        return dict(part.split(":", 1) for part in d.attempt("vogix desktop meters").split() if ":" in part)


    def gate_lock_sampling(d: Desktop) -> None:
        # As desktop-hyprland's gate of this name, on this look's readers:
        # the deck's scope and the left rail's OUT and MIC. A tap is off,
        # idle (nothing playing) or sampling, so a tone plays throughout.
        # The right rail's samplers (stats) join both sets when it lands.
        # A tap that is waiting, retrying, parked or stopping is not sampling.
        live = {"scope": "running", "vu-out": "on", "vu-mic": "on"}
        # The right rail's readings from the fixture sensors.
        rail = {"power", "gpuTemperature", "memoryTemperature"}
        all_off = "spectrum:off scope:off vu-out:off vu-mic:off stats:none"
        pid = d.run("systemctl --user show vogix-desktop -p MainPID --value").strip()
        d.run("systemd-run --user --collect --unit=vogix-liquid-tone sh -c "
              + shlex.quote("while :; do pw-play ${tone}; done"))
        try:
            try:
                d.until(lambda: all(meters(d).get(r) == state for r, state in live.items())
                        and rail <= set(meters(d).get("stats", "").split(",")), 30,
                        "the scope, OUT, MIC and the rail's power and temperatures sample before the lock")
            finally:
                print("lock-sampling: meters before the lock:", d.attempt("vogix desktop meters").strip())
            before = meters(d)
            d.run("vogix desktop lock")
            d.until(lambda: lock_status(d) == "secure", 20, "the session is locked")
            try:
                d.until(lambda: d.attempt("vogix desktop meters").strip().endswith(all_off), 5, "a locked session samples nothing")
                print("lock-sampling: meters while locked:", d.attempt("vogix desktop meters").strip())
                # A tap reads off only once quickshell has reaped it.
                left = d.run("echo $(pgrep -u vogix -x cava) $(pgrep -u vogix -x pw-record)").strip()
                assert left == "", f"the meters read off while these taps run: {left}"
            finally:
                d.m.send_chars(PASSWORD + "\n")
                d.until(lambda: lock_status(d) == "unlocked", 30, "the password unlocks")
            d.until(lambda: meters(d) == before, 10, f"the same readers sample after the unlock ({before})")
            print("lock-sampling: meters after the unlock:", d.attempt("vogix desktop meters").strip())
            assert d.run("systemctl --user show vogix-desktop -p MainPID --value").strip() == pid, "the shell restarted across the lock"
        finally:
            d.attempt("systemctl --user stop vogix-liquid-tone")


    def gate_lock_restart(d: Desktop) -> None:
        d.run("vogix desktop lock")
        d.until(lambda: lock_status(d) == "secure", 20, "the session is locked")
        d.run("systemctl --user restart vogix-desktop")
        d.until(lambda: lock_status(d) in ("secure", "locked"), 60, "the lock holds over the shell restart")
        d.m.send_chars(PASSWORD + "\n")
        d.until(lambda: lock_status(d) == "unlocked", 30, "the password unlocks after the shell restart")
        d.until(lambda: FRAME in d.liquid(), 120, "the Liquid frame is back")


    def gate_switch_gate(d: Desktop) -> None:
        # The gate refuses without its proof file, a host path; a
        # placeholder lets it reach the lock read. Run last: it ends with
        # the session locked and the shell stopped.
        d.m.succeed("mkdir -p /home/logger/Code/logger/.build/myoslabs-release"
                    " && echo vm > /home/logger/Code/logger/.build/myoslabs-release/switch-gate.proof"
                    " && chmod -R a+rX /home/logger")

        def switch_gate(what: str) -> tuple[int, str]:
            rc, out = d.m.execute(d.user("bash ${switchGate} 2>&1"))
            print(f"switch-gate [{what}] rc={rc}: {out.strip()}")
            return rc, out

        rc, out = switch_gate("unlocked")
        assert rc == 0 and "GATE: PASS (unlocked)" in out, f"the gate must pass while unlocked: rc={rc} {out!r}"
        d.run("vogix desktop lock")
        d.until(lambda: lock_status(d) == "secure", 20, "the session is locked")
        rc, out = switch_gate("locked")
        assert rc == 1 and "output='secure'" in out and "GATE: FAIL (hold)" in out, f"the gate must hold while locked: rc={rc} {out!r}"
        d.run("systemctl --user stop vogix-desktop")
        rc, out = switch_gate("locked, shell stopped")
        assert rc == 1 and "GATE: FAIL (hold)" in out, f"the gate must hold while locked with the shell stopped: rc={rc} {out!r}"


    def gate_restart(d: Desktop, alive: Callable[[], bool], what: str) -> None:
        if not d.clients():
            d.spawn("Terminal")
        before = sorted(c["address"] for c in d.clients())
        pid = d.run("systemctl --user show vogix-desktop -p MainPID --value").strip()
        d.run("systemctl --user restart vogix-desktop")
        d.until(lambda: d.attempt("systemctl --user show vogix-desktop -p MainPID --value").strip() not in ("", "0", pid),
                30, "the shell restarted")
        d.until(alive, 120, what)
        after = sorted(c["address"] for c in d.clients())
        assert after == before, f"the windows changed over a shell restart: {before} -> {after}"


    def gate_pointer_marks(d: Desktop) -> None:
        # The pointer at two known spots, so a reader of the stills can tell
        # the pointer's picture from the desktop's.
        for name, (x, y) in {"pointer-a": (480, 300), "pointer-b": (1440, 780)}.items():
            d.pointer_to(x, y)
            time.sleep(1)
            d.m.screenshot(name)


    def still(d: Desktop, name: str, what: str, show: Callable[[], Any]) -> None:
        # Back to the bare frame, then the state, taken once its pop-up is mapped.
        d.attempt("vogix desktop panel --close; vogix desktop notify dnd off; vogix desktop notify dismiss --all")
        assert d.bare, "the bare frame was never seen (frame-up), so a still would show a broken shell"
        d.until(lambda: {s["address"] for s in d.layers()} <= d.bare, 10, "no pop-up is left open")
        show()
        d.until(lambda: not {s["address"] for s in d.layers()} <= d.bare, 10, what)
        # The volume pill shows on a change.
        d.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.60 && wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.62")
        # The pointer waits in the corner, so the still shows the desktop only.
        d.pointer_to(d.width - 1, d.height - 1)
        time.sleep(1)
        d.m.screenshot(name)


    def notify(d: Desktop, app: str, title: str, body: str, urgency: str = "normal") -> None:
        d.run(f"notify-send -a {app} -u {urgency} -t 60000 {shlex.quote(title)} {shlex.quote(body)}")


    def show_stack(d: Desktop) -> None:
        notify(d, "vogix", "Theme switched", "Follow the sun: day at 07:12.")
        notify(d, "Calendar", "Standup in 10 minutes", "Join from here or open the room.")
        notify(d, "Battery", "Battery at 5 %", "Plug in now: the session will suspend at 3 %.", "critical")


    def show_quiet(d: Desktop) -> None:
        # Quiet holds an ordinary card back for the history; a critical one still shows.
        d.run("vogix desktop notify dnd on")
        notify(d, "Calendar", "Lunch with Dana", "12:30")
        notify(d, "Battery", "Battery at 5 %", "Plug in now: the session will suspend at 3 %.", "critical")


    def gate_look_classic(d: Desktop) -> None:
        # The classic shell's own sign of life first, so "no Liquid surface"
        # is not passed by a shell that never started.
        d.until(lambda: " top workspaces " in d.attempt("vogix desktop bar geometry"), 180, "the classic bars are placed")
        assert not d.liquid(), f"the look is classic, yet Liquid surfaces exist: {sorted(d.liquid())}"


    desk = Desktop(liquid)
    desk.boot()
    gate("frame-up", lambda: gate_frame_up(desk))
    gate("rail-readings", lambda: gate_rail_readings(desk))
    gate("glass", lambda: gate_glass(desk))
    gate("windows-inside", lambda: gate_windows_inside(desk))
    gate("click-through", lambda: gate_click_through(desk))
    gate("keys-through", lambda: gate_keys_through(desk))
    gate("fullscreen", lambda: gate_fullscreen(desk))
    gate("pointer-marks", lambda: gate_pointer_marks(desk))
    gate("still-stack", lambda: still(desk, "liquid-stack", "the notification cards are mapped", lambda: show_stack(desk)))
    gate("still-control", lambda: still(desk, "liquid-control", "the control panel is mapped",
                                        lambda: desk.run("vogix desktop panel control")))
    gate("still-history", lambda: still(desk, "liquid-history", "the notification history is mapped", lambda: desk.run(HISTORY_OPEN)))
    gate("still-quiet", lambda: still(desk, "liquid-quiet", "the critical card is mapped under Quiet", lambda: show_quiet(desk)))
    gate("app-views", lambda: gate_app_views(desk))
    gate("app-bar", lambda: gate_app_bar(desk))
    gate("app-popup", lambda: gate_app_popup(desk))
    gate("app-restart", lambda: gate_app_restart(desk))
    gate("app-popup-sides", lambda: gate_app_popup_sides(desk))
    gate("app-escape", lambda: gate_app_escape(desk))
    gate("accounts", lambda: gate_accounts(desk))
    def gate_media_bar(d: Desktop) -> None:
        # The media app (MED1), thin: placed in the bottom bar with no player,
        # its surface is at the placed rect and its empty state is drawn there.
        app, edge, ns = "media", "bottom", "vogix-liquid-bar-bottom"
        try:
            r = place(d, app, "docked-bar", edge, lambda asked: layer_at(d, ns, asked.get("rect", {})))["rect"]
            d.m.screenshot("media-bar")
            pixels = PIL.Image.open(d.m.out_dir / "media-bar.png").convert("RGB").crop((r["x"], r["y"], r["x"] + r["w"], r["y"] + r["h"]))
            counts = sorted(pixels.getcolors(r["w"] * r["h"]) or [], reverse=True)
            drawn = sum(n for n, _ in counts[1:])
            print(f"media-bar: rect {r}; background {counts[0][1] if counts else None}; pixels off the background {drawn}")
            assert drawn > 0, f"nothing is drawn in the media app's bar slot {r}: its empty state is not on screen"
        finally:
            d.attempt(f"systemctl --user stop vogix-app@{app}.service; rm -f {PLACE_DIR}/place/{app}.json {PLACE_DIR}/placed/{app}.json")
            d.until(lambda: ns not in d.liquid(), 10, "the media bar surface is gone")


    gate("media-bar", lambda: gate_media_bar(desk))
    gate("lock-above", lambda: gate_lock_above(desk))
    gate("lock-sampling", lambda: gate_lock_sampling(desk))
    gate("lock-restart", lambda: gate_lock_restart(desk))
    gate("restart-liquid", lambda: gate_restart(desk, lambda: FRAME in desk.liquid(), "the Liquid frame is back"))
    gate("switch-gate", lambda: gate_switch_gate(desk))
    liquid.shutdown()

    old = Desktop(classic)
    old.boot()
    gate("look-classic", lambda: gate_look_classic(old))
    gate("restart-classic", lambda: gate_restart(old, lambda: " top workspaces " in old.attempt("vogix desktop bar geometry"),
                                                 "the classic bars are back"))

    if failures:
        raise Exception(f"{len(failures)} gate(s) failed:\n  " + "\n  ".join(failures))
  '';
}
