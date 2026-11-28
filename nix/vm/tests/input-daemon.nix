# The input engine as its own system user (F1a, research/f1.md §2.1).
#
# vogix.input.systemDaemon runs `vogix input run` as `vogix-input`, the only
# account in the input and uinput groups, with no capability. This test boots
# it, checks who it runs as and what it holds, and types a key on the VM's
# keyboard: the engine grabs it and re-emits it on its own `vogix-input` device.
# It has no compositor socket (no home, no user runtime directory), so it
# re-emits keys and dispatches nothing.
{ pkgs
, vogix16Themes
, home-manager
, self
,
}:

let
  testLib = import ./lib.nix {
    inherit pkgs home-manager self vogix16Themes;
  };
  behavior = import ../../modules/behavior { inherit (pkgs) lib; inherit pkgs; };
  schema = pkgs.writeText "vogix-input-schema.json" (behavior.mkSchemaJSON { });
  # A stand-in for Hyprland's control socket: unlocked, and it records the rest.
  compositor = pkgs.writeText "vogix-mock-compositor.py" ''
    import os, socket, sys
    path = sys.argv[1]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    server = socket.socket(socket.AF_UNIX)
    server.bind(path)
    server.listen(8)
    with open("/tmp/received", "a", buffering=1) as received:
        while True:
            connection, _ = server.accept()
            # A probe connects and closes at once; its reply must not kill the server.
            try:
                request = connection.recv(4096).decode(errors="replace").strip()
                if request == "locked":
                    connection.sendall(b"false")
                elif request:
                    received.write(request + "\n")
                    connection.sendall(b"ok")
            except OSError:
                pass
            connection.close()
  '';
  # A relay's hello, then the connection held open for $1 seconds.
  hello = pkgs.writeShellScript "vogix-relay-hello" ''
    printf '%s\n' '{"hello":{"protocol":1}}'
    sleep "$1"
  '';
in
pkgs.testers.nixosTest {
  name = "vogix-input-daemon";

  nodes.machine = _: {
    imports = [ testLib.machineConfig ];
    vogix = {
      enable = true;
      input.systemDaemon = {
        enable = true;
        config = schema;
      };
    };
    environment.systemPackages = [ pkgs.evtest pkgs.socat pkgs.python3 pkgs.kbd ];
    # An active session on seat0, so the session socket has a user to admit.
    services.getty.autologinUser = "vogix";
    # A second user, logged in on tty2: switching to it hands seat0 to a user
    # the daemon does not serve (F1d).
    users.users.other.isNormalUser = true;
    systemd.services."getty@tty2" = {
      overrideStrategy = "asDropin";
      serviceConfig.ExecStart = [
        ""
        "@${pkgs.util-linux}/sbin/agetty agetty --login-program ${pkgs.shadow}/bin/login --autologin other --noclear --keep-baud %I 115200,38400,9600 \$TERM"
      ];
    };
    systemd.targets.getty.wants = [ "getty@tty2.service" ];
  };

  testScript = ''
    import re

    # Running once it has grabbed a keyboard, after any restart at boot.
    machine.wait_until_succeeds("journalctl -b -u vogix-input -o cat | grep -q 'vogix input running'", timeout=60)
    pid = machine.succeed("systemctl show -p MainPID --value vogix-input").strip()

    with subtest("the engine runs as vogix-input with no capability"):
        user = machine.succeed("systemctl show -p User --value vogix-input").strip()
        assert user == "vogix-input", f"the engine runs as {user!r}"
        status = machine.succeed(f"cat /proc/{pid}/status")
        found = re.search(r"^CapEff:\s*(\S+)", status, re.M)
        assert found is not None, "no CapEff line in /proc status"
        effective = found.group(1)
        assert int(effective, 16) == 0, f"the engine holds capabilities {effective}"
        groups = machine.succeed(f"ps -o supgrp= -p {pid}").strip().split(",")
        assert "input" in groups and "uinput" in groups, f"the engine's groups: {groups}"

    with subtest("a typed key is grabbed and re-emitted on the engine's device"):
        # The daemon follows logind: it grabs once the served user's session is
        # active, which logind may mark after the engine starts (F1d3).
        machine.wait_until_succeeds("journalctl -b -u vogix-input -o cat | grep -q 'serving UserId'", timeout=60)
        machine.wait_until_succeeds("grep -q 'Name=\"vogix-input\"' /proc/bus/input/devices", timeout=30)
        node = machine.succeed(
            "awk '/Name=\"vogix-input\"/ { found = 1 } found && /Handlers=/ "
            "{ for (i = 1; i <= NF; i++) if ($i ~ /^event/) { print $i; exit } }' /proc/bus/input/devices"
        ).strip()
        machine.succeed(f"(timeout 30 evtest /dev/input/{node} > /tmp/emitted 2>&1 &)")
        machine.wait_until_succeeds("grep -q 'Testing ...' /tmp/emitted", timeout=10)
        machine.send_key("a")
        machine.wait_until_succeeds("grep -q 'KEY_A), value 1' /tmp/emitted", timeout=10)

    with subtest("only the seat's active user is admitted, and only once"):
        machine.wait_until_succeeds("grep -q '^ACTIVE_UID=' /run/systemd/seats/seat0", timeout=60)
        active = machine.succeed("sed -n 's/^ACTIVE_UID=//p' /run/systemd/seats/seat0").strip()
        uid = machine.succeed("id -u vogix").strip()
        assert active == uid, f"seat0's active user is {active}, not vogix ({uid})"
        connect = "socat -t 2 - UNIX-CONNECT:/run/vogix-input/session.sock"
        refused = machine.succeed(f"${hello} 0 | {connect}")
        assert "not-the-active-user" in refused, f"root was answered {refused!r}"
        machine.succeed(f"su -s /bin/sh vogix -c '${hello} 30 | {connect} > /tmp/first' >&2 &")
        machine.wait_until_succeeds("grep -q welcome /tmp/first", timeout=10)
        second = machine.succeed(f"su -s /bin/sh vogix -c '${hello} 0 | {connect}'")
        assert "relay-already-connected" in second, f"a second relay was answered {second!r}"


    with subtest("the session user can open neither the keyboards nor uinput"):
        groups = machine.succeed("id -nG vogix").split()
        assert "input" not in groups and "uinput" not in groups, f"vogix is in the groups {groups}"
        keyboard = machine.succeed(
            "grep -l 'AT Translated' /sys/class/input/event*/device/name | head -1 | cut -d/ -f5"
        ).strip()
        machine.fail(f"su -s /bin/sh vogix -c 'head -c0 < /dev/input/{keyboard}'")
        machine.fail("su -s /bin/sh vogix -c 'head -c0 < /dev/uinput'")

    with subtest("a chord reaches Hyprland through the user's relay"):
        machine.succeed("pkill -f vogix-relay-hell[o] || true")
        machine.wait_until_succeeds("! pgrep -f 'socat -t [2]'", timeout=10)
        runtime = f"/run/user/{uid}"
        machine.succeed(f"su -s /bin/sh vogix -c 'python3 ${compositor} {runtime}/hypr/test/.socket.sock' >&2 &")
        machine.wait_until_succeeds(f"test -S {runtime}/hypr/test/.socket.sock", timeout=10)
        relay = f"XDG_RUNTIME_DIR={runtime} HYPRLAND_INSTANCE_SIGNATURE=test RUST_LOG=vogix=info vogix input run --config ${schema}"
        machine.succeed(f"su -s /bin/sh vogix -c '{relay} > /tmp/relay.log 2>&1' >&2 &")
        try:
            machine.wait_until_succeeds("grep -q 'relaying for the input daemon' /tmp/relay.log", timeout=20)
            machine.send_key("meta_l-h")
            machine.wait_until_succeeds("grep -q movefocus /tmp/received", timeout=10)
        finally:
            print(machine.execute("echo RELAY-LOG; cat /tmp/relay.log; echo RECEIVED; cat /tmp/received; echo DAEMON; journalctl -b -u vogix-input -o cat | tail -8")[1])

    with subtest("another user's session keeps the keyboard, and nothing passes through vogix"):
        other = machine.succeed("id -u other").strip()
        machine.succeed("chvt 2")
        machine.wait_until_succeeds(f"grep -qx 'ACTIVE_UID={other}' /run/systemd/seats/seat0", timeout=30)
        machine.wait_until_succeeds("journalctl -b -u vogix-input -o cat | grep -q 'released every keyboard'", timeout=10)
        machine.wait_until_succeeds("grep -q 'closed the session' /tmp/relay.log", timeout=10)
        machine.succeed(f"(timeout 30 evtest /dev/input/{node} > /tmp/passed 2>&1 &)")
        machine.wait_until_succeeds("grep -q 'Testing ...' /tmp/passed", timeout=10)
        machine.send_chars("touch /tmp/typed-by-other\n")
        machine.wait_until_succeeds("test -e /tmp/typed-by-other", timeout=20)
        passed = machine.succeed("cat /tmp/passed")
        assert "Event: time" not in passed, "another user's keys passed through vogix-input"

    with subtest("back on the served user's session the engine grabs again"):
        machine.succeed("chvt 1")
        machine.wait_until_succeeds(f"grep -qx 'ACTIVE_UID={uid}' /run/systemd/seats/seat0", timeout=30)
        machine.wait_until_succeeds("test $(journalctl -b -u vogix-input -o cat | grep -c 'serving UserId') -ge 2", timeout=10)
  '';
}
