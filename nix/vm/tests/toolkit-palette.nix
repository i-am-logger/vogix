# Toolkit palette test: a running Qt5 and Qt6 app get the vogix palette (APR2)
#
# #148's theme-switching checks read files. This one reads the palette back
# from QApplication in a real Qt5 and a real Qt6 process (PyQt, offscreen
# platform), through Home Manager's qtct wiring: QT_QPA_PLATFORMTHEME=qt5ct
# (the qt6ct plugin answers to that key too), qt5ct.conf/qt6ct.conf with
# custom_palette and vogix-colors.conf. Qt reads the palette at start, so
# each probe is a new process. Research: research/APR2.md.
#
# GTK4 (AP2): a plain (non libadwaita) GTK4 window, rendered on the broadway
# backend, shows the theme's background through gtk-4.0/gtk.css, which
# imports gtk.gtk4.theme's stylesheet and then vogix.css. Research:
# research/AP2.md.
#
# GTK3 (AP2b, AP2c): a plain GTK3 window's resolved CSS background is the
# theme's, through gtk-3.0/gtk.css importing gtk.theme's stylesheet and then
# vogix.css. GTK3's built-in Adwaita ignores @window_bg_color.
#
# PyQt and PyGObject live only in this test's VM, so they stay out of every
# other test's closure.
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

  # GTK4: one background pixel of an undecorated window, rendered to a texture
  # by the Cairo renderer. The colour scheme is set here so the matching
  # @media block of vogix.css applies; where a desktop gets it from is not
  # this test's question.
  pythonGtk = pkgs.python3.withPackages (ps: [ ps.pygobject3 ]);
  typelibs = pkgs.lib.makeSearchPath "lib/girepository-1.0" (with pkgs; [
    gtk4
    graphene
    pango.out
    gdk-pixbuf
    harfbuzz
    glib.out
    gobject-introspection
  ]);
  gtkProbe = pkgs.writeText "gtk4-background-probe.py" ''
    import os, sys, gi
    gi.require_version("Gtk", "4.0")
    gi.require_version("Gsk", "4.0")
    from gi.repository import Gtk, Gdk, Gsk, Graphene, GLib
    Gtk.init()
    scheme = Gtk.InterfaceColorScheme.DARK if sys.argv[1] == "dark" else Gtk.InterfaceColorScheme.LIGHT
    Gtk.Settings.get_default().set_property("gtk-interface-color-scheme", scheme)
    size = 120
    window = Gtk.Window(decorated=False)
    window.set_default_size(size, size)
    window.present()
    context = GLib.MainContext.default()
    for _ in range(300):
        context.iteration(False)
    snapshot = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(window).snapshot(snapshot, size, size)
    renderer = Gsk.CairoRenderer()
    renderer.realize_for_display(Gdk.Display.get_default())
    texture = renderer.render_texture(snapshot.to_node(), Graphene.Rect().init(0, 0, size, size))
    renderer.unrealize()
    downloader = Gdk.TextureDownloader.new(texture)
    downloader.set_format(Gdk.MemoryFormat.R8G8B8A8)
    data, stride = downloader.download_bytes()
    pixel = data.get_data()[(size // 2) * stride + (size // 2) * 4:][:3]
    print("#%02x%02x%02x" % tuple(pixel), flush=True)
    os._exit(0)
  '';

  # GTK3: the window's resolved CSS background-color (what GTK3 paints)
  typelibs3 = pkgs.lib.makeSearchPath "lib/girepository-1.0" (with pkgs; [
    gtk3
    atk
    pango.out
    gdk-pixbuf
    harfbuzz
    glib.out
    gobject-introspection
  ]);
  gtk3Probe = pkgs.writeText "gtk3-background-probe.py" ''
    import os, gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk
    window = Gtk.Window()
    window.show()
    while Gtk.events_pending():
        Gtk.main_iteration_do(False)
    c = window.get_style_context().get_background_color(Gtk.StateFlags.NORMAL)
    print("#%02x%02x%02x" % (round(c.red * 255), round(c.green * 255), round(c.blue * 255)), flush=True)
    os._exit(0)
  '';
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

    # GTK4: what gtk-4.0/gtk.css imports (a planted red shows it here)
    print(machine.succeed("su - vogix -c 'cat ~/.config/gtk-4.0/gtk.css'"))
    machine.succeed("su - vogix -c '${pkgs.gtk4}/bin/gtk4-broadwayd :5 >/home/vogix/broadway.log 2>&1 &'")
    machine.wait_until_succeeds("su - vogix -c 'ls ~/.cache/broadway6.socket'")
    for variant, polarity in (("night", "dark"), ("day", "light")):
        machine.succeed(f"su - vogix -c 'vogix theme set -v {variant}'")
        status, out = machine.execute(
            f"su - vogix -c 'GDK_BACKEND=broadway BROADWAY_DISPLAY=:5 GI_TYPELIB_PATH=${typelibs} "
            f"${pythonGtk}/bin/python3 ${gtkProbe} {polarity} 2>/home/vogix/probe.err'"
        )
        if status != 0:
            print(machine.succeed("su - vogix -c 'cat ~/probe.err; tail -3 ~/broadway.log'"))
            raise AssertionError(f"GTK4 probe exited {status}")
        background = out.strip()
        want = yoga_colors[variant]["base00"].lower()
        assert background == want, f"GTK4 {variant}: window background {background}, want {want}"
        print(f"  ✓ GTK4 {variant}: window background {background}")

    # GTK3: what gtk-3.0/gtk.css imports (a red shows it here)
    print(machine.succeed("su - vogix -c 'cat ~/.config/gtk-3.0/gtk.css'"))
    machine.succeed("su - vogix -c '${pkgs.gtk3}/bin/broadwayd :6 >/home/vogix/broadway3.log 2>&1 &'")
    print(machine.wait_until_succeeds("su - vogix -c 'grep \"Listening on\" ~/broadway3.log'"))
    for variant in ("night", "day"):
        machine.succeed(f"su - vogix -c 'vogix theme set -v {variant}'")
        status, out = machine.execute(
            "su - vogix -c 'GDK_BACKEND=broadway BROADWAY_DISPLAY=:6 GI_TYPELIB_PATH=${typelibs3} "
            "${pythonGtk}/bin/python3 ${gtk3Probe} 2>/home/vogix/probe.err'"
        )
        if status != 0:
            print(machine.succeed("su - vogix -c 'cat ~/probe.err; tail -3 ~/broadway3.log'"))
            raise AssertionError(f"GTK3 probe exited {status}")
        background = out.strip()
        want = yoga_colors[variant]["base00"].lower()
        assert background == want, f"GTK3 {variant}: window background {background}, want {want}"
        print(f"  ✓ GTK3 {variant}: window background {background}")
  '';
}
