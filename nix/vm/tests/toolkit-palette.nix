# Toolkit palette test: a running Qt5 and Qt6 app get the vogix palette (APR2)
#
# #148's theme-switching checks read files. This one reads the palette back
# from QApplication in a real Qt5 and a real Qt6 process (PyQt, offscreen
# platform), through Home Manager's qtct wiring: QT_QPA_PLATFORMTHEME=qt5ct
# (the qt6ct plugin answers to that key too), qt5ct.conf/qt6ct.conf with
# custom_palette and vogix-colors.conf. Qt reads the palette at start, so
# each probe is a new process. Research: research/APR2.md.
#
# PyQt lives only in this test's VM, so it stays out of every other test's
# closure.
{ pkgs
, vogix16Themes
, home-manager
, self
,
}:

let
  testLib = import ./lib.nix {
    inherit
      pkgs
      home-manager
      self
      vogix16Themes
      ;
  };
  probe = qt: pkgs.writeText "palette-probe-${qt}.py" ''
    import sys
    from ${qt}.QtGui import QPalette
    from ${qt}.QtWidgets import QApplication
    app = QApplication(sys.argv)
    roles = QPalette.ColorRole if hasattr(QPalette, "ColorRole") else QPalette
    p = app.palette()
    print(p.color(roles.Window).name(), p.color(roles.Highlight).name())
  '';
  python5 = pkgs.python3.withPackages (ps: [ ps.pyqt5 ]);
  python6 = pkgs.python3.withPackages (ps: [ ps.pyqt6 ]);
  # PyQt is not wrapped like a Qt app, so it gets the platform plugin path a
  # wrapper would add; the platform theme (qt5ct/qt6ct) still comes only from
  # Home Manager's QT_PLUGIN_PATH, which is what this test checks.
  platforms5 = "${pkgs.libsForQt5.qtbase.bin}/${pkgs.libsForQt5.qtbase.qtPluginPrefix}/platforms";
  platforms6 = "${pkgs.qt6.qtbase}/${pkgs.qt6.qtbase.qtPluginPrefix}/platforms";
in
pkgs.testers.nixosTest {
  name = "vogix-toolkit-palette";
  nodes.machine = _: {
    imports = [ testLib.machineConfig ];
  };
  testScript = testLib.testPreamble + ''
    def palette(python, script, platforms):
        # a login shell, so Home Manager's session variables are set
        status, out = machine.execute(
            f"su - vogix -c 'QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORM_PLUGIN_PATH={platforms} {python} {script} 2>/home/vogix/probe.err'"
        )
        if status != 0:
            print(machine.succeed("su - vogix -c 'env | grep ^QT_; cat ~/probe.err'"))
            raise AssertionError(f"probe {script} exited {status}")
        out = out.split()
        assert len(out) == 2, f"probe printed {out}"
        return out

    probes = {
        "Qt5": ("${python5}/bin/python3", "${probe "PyQt5"}", "${platforms5}"),
        "Qt6": ("${python6}/bin/python3", "${probe "PyQt6"}", "${platforms6}"),
    }

    # What qt*ct is told (a planted red shows its custom_palette here)
    for tool in ("qt5ct", "qt6ct"):
        print(machine.succeed(f"su - vogix -c 'grep -E \"custom_palette|color_scheme_path\" ~/.config/{tool}/{tool}.conf'"))
    print(machine.succeed("su - vogix -c 'echo QT_QPA_PLATFORMTHEME=$QT_QPA_PLATFORMTHEME'"))

    # vogix16: background is base00, active (the highlight) is base0C
    # exact variant names: a directional -v dark errors at the darkest end
    for variant in ("night", "day"):
        machine.succeed(f"su - vogix -c 'vogix theme set -v {variant}'")
        want = (yoga_colors[variant]["base00"].lower(), yoga_colors[variant]["base0C"].lower())
        for qt, (python, script, platforms) in probes.items():
            window, highlight = palette(python, script, platforms)
            assert (window, highlight) == want, \
                f"{qt} {variant}: Window/Highlight {window}/{highlight}, want {want[0]}/{want[1]}"
            print(f"  ✓ {qt} {variant}: Window {window}, Highlight {highlight}")
  '';
}
