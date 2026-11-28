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
    environment.systemPackages = [ pkgs.evtest pkgs.socat ];
    # An active session on seat0, so the session socket has a user to admit.
    services.getty.autologinUser = "vogix";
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
  '';
}
