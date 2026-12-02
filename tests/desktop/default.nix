# Unit tests for the desktop shell's pure logic, run by Qt Quick Test on the
# offscreen platform: the parsers and policies in Services/lib/ and the
# quickshell-free QML types (Ballistics, Lease, Placement), both taken from
# the packaged tree. The sysfs probe scripts in data/ run against fixture
# trees. They pin behaviour the cage smoke cannot reach (no GPU, no hwmon,
# no system bus in the build sandbox).
{ pkgs, qml }:

pkgs.runCommand "vogix-desktop-logic"
{
  nativeBuildInputs = [ pkgs.qt6.qtdeclarative pkgs.jq ];
  # The app host's fixture app (FV6), enabled as a test's configuration
  # enables it: the registry offers "demo" with all four views. Installed
  # nowhere by default (programs.vogix.desktop.apps is empty).
  demoApp = builtins.toJSON ((import ../../nix/modules/desktop/apps.nix { }).enabled [ "demo" ]);
  # A fixture that leaves views out (FV8): it offers the window view only.
  demoWindowApp = builtins.toJSON ((import ../../nix/modules/desktop/apps.nix { }).enabled [ "demo-window" ]);
  inherit qml;
  tests = ./.;
} ''
  sh "$tests/probes.sh" "$qml/data"

  # One staged root serves both import styles: the `../../desktop/...`
  # script imports resolve to stage/desktop, and the `qs.` module imports to
  # stage/qs, the way quickshell maps them. Both are the package.
  mkdir -p stage/tests
  ln -s "$qml" stage/desktop
  ln -s "$qml" stage/qs
  cp -r "$tests" stage/tests/desktop
  chmod -R u+w stage/tests/desktop

  # The chrome values the shell reads, from the default desktop.json the
  # flake pins (desktop-json.pin.json): a width test takes the frame's side
  # from its one home, never a copy.
  jq -r '".pragma library\nvar frameSide = \(.chrome.frameSide);\nvar frameSidePadding = \(.chrome.frameSidePadding);"' \
    ${../../nix/modules/desktop/desktop-json.pin.json} > stage/tests/desktop/chrome.js

  export HOME=$TMPDIR
  export LC_ALL=C.UTF-8
  export QT_QPA_PLATFORM=offscreen
  # tst_appkind_place reads the place fixtures from the package.
  export QML_XHR_ALLOW_FILE_READ=1
  # A real font, the one the gate's VM draws with, so a width test measures
  # text (tst_right_rail_fit); with none every width is 0.
  export FONTCONFIG_FILE=${pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; }}
  export QT_PLUGIN_PATH=${pkgs.qt6.qtbase}/${pkgs.qt6.qtbase.qtPluginPrefix}
  qmltestrunner -input stage/tests/desktop \
    -import "$PWD/stage" \
    -import ${pkgs.qt6.qtdeclarative}/${pkgs.qt6.qtbase.qtQmlPrefix}

  # The VU meters and the spectrum take their curve from Ballistics alone:
  # neither may carry its own copy of the constants tst_ballistics pins.
  for f in Services/Peaks.qml Services/Cava.qml; do
    grep -q 'Ballistics\.advance' "$qml/$f" \
      || { echo "$f does not advance through Ballistics"; exit 1; }
    if grep -nE '(^|[^0-9.])(3\.0|0\.53|0\.75)([^0-9]|$)' "$qml/$f"; then
      echo "$f carries its own ballistics constants"; exit 1
    fi
  done

  # The Liquid frame's bands have one home, desktop.json's chrome (LFX16):
  # FrameGeometry reads each from Config, and Metrics types none.
  for key in frameTop frameBottom frameSide frameSidePadding; do
    grep -q "Config\.chrome\.$key" "$qml/Liquid/FrameGeometry.qml" \
      || { echo "FrameGeometry does not read chrome.$key"; exit 1; }
  done
  if grep -nE 'frame(Top|Bottom|Side)[^:]*: *px\(' "$qml/Vogix/Metrics.qml"; then
    echo "Metrics types a frame band: it belongs in desktop.json's chrome"; exit 1
  fi

  # The left rail's dB number sits on its own line beneath the meter
  # (LFX32): the small unit takes the number's baseline, never the number the
  # unit's, which lifts the number's top into the meter.
  grep -q 'anchors.baseline: number.baseline' "$qml/Liquid/left/RoomMeter.qml" \
    || { echo "RoomMeter: the dB number takes the unit's baseline and rises into the meter"; exit 1; }

  # The left rail's OUT and MIC sit at the rail's vertical centre (LRC1),
  # not pinned to its top.
  grep -q 'anchors.verticalCenter: parent.verticalCenter' "$qml/Liquid/LeftRail.qml" \
    || { echo "LeftRail: OUT and MIC are not vertically centred in the rail"; exit 1; }
  if grep -q 'anchors.top: parent.top' "$qml/Liquid/LeftRail.qml"; then
    echo "LeftRail: OUT and MIC are pinned to the rail's top"; exit 1
  fi

  echo "$demoApp" | jq -e '.[0].id == "demo" and .[0].views == ["window", "docked-side", "docked-bar", "popup"]' > /dev/null \
    || { echo "the registry does not offer demo with its four views"; exit 1; }

  echo "$demoWindowApp" | jq -e '.[0].id == "demo-window" and .[0].views == ["window"] and (.[0].views | index("docked-side") == null)' > /dev/null \
    || { echo "the registry does not offer demo-window with the window view alone"; exit 1; }

  # One entry for every app at the QML root (FV10): app.qml loads
  # apps/<id>/App.qml by path, so the app's `qs.` imports resolve against the
  # root as a plugin's do; no app carries an entry of its own.
  grep -q 'apps/' "$qml/app.qml" \
    || { echo "no app entry at the QML root (app.qml)"; exit 1; }
  for app in "$qml"/apps/*/; do
    [ -f "$app/App.qml" ] || { echo "$app has no App.qml"; exit 1; }
    [ ! -e "$app/shell.qml" ] || { echo "$app carries its own entry (shell.qml)"; exit 1; }
  done

  # Every mark is drawn by Glyph (LFX1): a font codepoint from the private-use
  # areas draws as an empty box wherever that font is missing, and a mark name
  # the set lacks draws nothing.
  if grep -rnIP --include='*.qml' --include='*.js' '[\x{E000}-\x{F8FF}\x{F0000}-\x{FFFFD}]' "$qml/Liquid" "$qml/Osd"; then
    echo "a mark drawn as a font codepoint: draw it with Glyph"; exit 1
  fi
  for name in $(grep -rhoE '(mark|name): "[a-z-]+"' "$qml/Liquid" | sed -E 's/.*"([a-z-]+)"/\1/' | sort -u); do
    grep -q "^    \"$name\": " "$qml/Vogix/lib/glyphs.js" \
      || { echo "the shell uses the mark \"$name\" and Vogix/lib/glyphs.js lacks it"; exit 1; }
  done
  # The network backend hands a passphrase straight to the toolkit: no
  # property may hold it and no log line may name it (NET1).
  if grep -nE 'property [A-Za-z]+ [A-Za-z_]*(passphrase|psk)|console\.[a-z]+\(.*(passphrase|psk)' "$qml/Services/NetworkBackend.qml"; then
    echo "the network backend keeps or logs the passphrase"; exit 1
  fi
  # The network panel and the bar's widget reach the network only through
  # NetworkBackend (NET2).
  for f in Panels/NetworkPanel.qml plugins/network/NetworkWidget.qml; do
    [ -f "$qml/$f" ] || { echo "$f is not in the package"; exit 1; }
    if grep -n 'import Quickshell.Networking' "$qml/$f"; then
      echo "$f reaches the toolkit's networking directly: go through NetworkBackend"; exit 1
    fi
  done
  touch $out
''
