# Theme switching tests - Theme and variant switching with config verification
#
# Tests: Switch variants, switch themes, verify symlink changes, verify config updates
#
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
in
testLib.mkTest "theme-switching" ''
  # Get manifest for app discovery (user config at ~/.local/state/vogix/)
  manifest_content = machine.succeed(f"su - vogix -c 'cat {vogix_config}/config.toml'")
  app_sections = re.findall(r'\[apps\.([^\]]+)\]', manifest_content)
  app_sections = [app.strip('"') for app in app_sections]

  # A config holds a day colour as #rrggbb, or as bare rrggbb (fish's .theme)
  def has_light_color(config, palette):
      text = config.lower()
      return any(c in text or c.lstrip("#") in text for c in palette)

  assert has_light_color("fish_color_normal a89c90", ["#a89c90"]), "TS1 fixture: bare hex not matched"
  assert has_light_color("bg=#A89C90", ["#a89c90"]), "TS1 fixture: #hex not matched"
  assert not has_light_color("fish_color_normal 101010", ["#a89c90"]), "TS1 fixture: a config with no light colour passed"

  # GTK and Qt system-wide (#148): named, so a module that drops out of
  # discovery fails here instead of silently leaving the loop below
  for toolkit_app in ["gtk-3.0", "gtk-4.0", "qt6ct", "qt5ct"]:
      assert toolkit_app in app_sections, f"{toolkit_app} is not a themed app: {app_sections}"
  # Helix (#25): named, like the toolkits
  assert "helix" in app_sections, f"helix is not a themed app: {app_sections}"
  assert "yazi" in app_sections, f"yazi is not a themed app: {app_sections}"
  assert "tmux" in app_sections, f"tmux is not a themed app: {app_sections}"
  # Discord (#48): Vencord and Vesktop, named; the loop below checks each
  # theme css changes and holds a day colour after the switch
  for discord_app in ["vencord", "vesktop"]:
      assert discord_app in app_sections, f"{discord_app} is not a themed app: {app_sections}"
  # configDir: vencord's theme lands in Vencord's capitalised directory
  for discord_dir in ["Vencord", "vesktop"]:
      discord_link = machine.succeed(f"su - vogix -c 'readlink ~/.config/{discord_dir}/themes/vogix.theme.css || echo MISSING'")
      assert "current-theme" in discord_link, f"~/.config/{discord_dir}/themes/vogix.theme.css is not the current theme's: {discord_link}"
  # One owner per file: Home Manager's gtk.css imports vogix.css, and
  # vogix.css is the current theme's
  for gtk_dir in ["gtk-3.0", "gtk-4.0"]:
      gtk_css = machine.succeed(f"su - vogix -c 'cat ~/.config/{gtk_dir}/gtk.css'")
      assert f"/.config/{gtk_dir}/vogix.css" in gtk_css, f"{gtk_dir}/gtk.css does not import vogix.css: {gtk_css}"
      vogix_css = machine.succeed(f"su - vogix -c 'readlink ~/.config/{gtk_dir}/vogix.css'")
      assert "current-theme" in vogix_css, f"{gtk_dir}/vogix.css is not the current theme's: {vogix_css}"
  for qt_tool in ["qt5ct", "qt6ct"]:
      qt_conf = machine.succeed(f"su - vogix -c 'cat ~/.config/{qt_tool}/{qt_tool}.conf'")
      assert f"/.config/{qt_tool}/vogix-colors.conf" in qt_conf, f"{qt_tool}.conf does not point at the vogix colours: {qt_conf}"
  # the night block comes first, so a polarity flip is a media change, not a rewrite
  gtk4_css = machine.succeed("su - vogix -c 'cat ~/.config/gtk-4.0/vogix.css'")
  assert "@media (prefers-color-scheme: dark)" in gtk4_css and "@media (prefers-color-scheme: light)" in gtk4_css

  # yoga uses night/day for dark/light polarities
  yoga_dark_colors = yoga_colors['night']

  print("=== Test: SWITCH VARIANT Dark→Light ===")

  # Get current symlink target BEFORE switch (current-theme is in state dir)
  current_before = machine.succeed(f"su - vogix -c 'readlink {current_theme}'")
  print(f"Before switch - 'current' symlink: {current_before.strip()}")
  assert "night" in current_before.lower(), "Expected to start with night (dark) variant"

  # Store config contents for ALL apps before switch
  app_configs_before = {}
  for app_name in app_sections:
      app_section_match = re.search(rf'\[apps\."{app_name}"\].*?config_path = "([^"]+)"', manifest_content, re.DOTALL)
      if not app_section_match:
          app_section_match = re.search(rf'\[apps\.{app_name}\].*?config_path = "([^"]+)"', manifest_content, re.DOTALL)

      if not app_section_match:
          continue

      config_path = app_section_match.group(1)
      config_content = machine.succeed(f"su - vogix -c 'cat {config_path} 2>/dev/null || echo NOTFOUND'")

      if "NOTFOUND" not in config_content:
          app_configs_before[app_name] = config_content

  print(f"Captured config for {len(app_configs_before)} apps before switch")

  # Capture mtime BEFORE switch (for apps with touch reload method)
  app_mtimes_before = {}
  for app_name in app_configs_before.keys():
      app_section_match = re.search(rf'\[apps\."{app_name}"\](.*?)(?=\[|$)', manifest_content, re.DOTALL)
      if not app_section_match:
          app_section_match = re.search(rf'\[apps\.{app_name}\](.*?)(?=\[|$)', manifest_content, re.DOTALL)

      if app_section_match:
          app_section = app_section_match.group(1)
          reload_method_match = re.search(r'reload_method = "([^"]+)"', app_section)
          if reload_method_match and reload_method_match.group(1) == "touch":
              config_path_match = re.search(r'config_path = "([^"]+)"', app_section)
              if config_path_match:
                  config_path = config_path_match.group(1)
                  mtime_cmd = f"su - vogix -c 'stat -c %Y {shlex.quote(config_path)} 2>/dev/null || echo 0'"
                  mtime_result = machine.succeed(mtime_cmd).strip()
                  app_mtimes_before[app_name] = (int(mtime_result), config_path)
                  print(f"  Captured mtime for {app_name}: {mtime_result}")

  # tmux (AP14b): Home Manager's tmux.conf sources vogix.conf before the
  # user's own lines; a running server shows the theme, and the user's line wins
  tmux_conf = machine.succeed("su - vogix -c 'cat ~/.config/tmux/tmux.conf'")
  assert 0 <= tmux_conf.find("tmux/vogix.conf") < tmux_conf.find('pane-border-style "fg=default"'), f"tmux.conf does not source vogix.conf before the user's lines: {tmux_conf}"
  machine.succeed("su - vogix -c 'tmux new-session -d -s vogix-test'")
  tmux_active_before = machine.succeed("su - vogix -c 'tmux show -gv pane-active-border-style'").strip()
  assert tmux_active_before.startswith("fg=#"), f"tmux shows no vogix colour: {tmux_active_before}"
  tmux_user = machine.succeed("su - vogix -c 'tmux show -gv pane-border-style'").strip()
  assert tmux_user == "fg=default", f"the user's tmux line lost to vogix: {tmux_user}"

  # fish (#33): an interactive fish picks the vogix theme
  assert "fish" in app_sections, f"fish is not a themed app: {app_sections}"
  fish_normal_cmd = "su - vogix -c 'fish -i -c \"echo \\$fish_color_normal > ~/fish-normal\" </dev/null >/dev/null 2>&1; cat ~/fish-normal'"
  fish_normal_before = (machine.succeed(fish_normal_cmd).split() or [""])[0]  # fish 4.9 appends --theme=vogix
  assert re.fullmatch(r"[0-9a-fA-F]{6}", fish_normal_before), f"fish shows no vogix colour: {fish_normal_before}"

  # Starship (#15): HM's STARSHIP_CONFIG is vogix's merged file, the user's
  # setting survives in it, and a prompt module prints the palette in truecolour
  assert "starship" in app_sections, f"starship is not a themed app: {app_sections}"
  hm_vars = machine.succeed("su - vogix -c 'cat /etc/profiles/per-user/vogix/etc/profile.d/hm-session-vars.sh ~/.nix-profile/etc/profile.d/hm-session-vars.sh 2>/dev/null; true'")
  assert "/.config/starship/starship.toml" in hm_vars, f"STARSHIP_CONFIG is not vogix's file: {hm_vars}"
  machine.fail("su - vogix -c 'test -e ~/.local/state/home-manager/gcroots/current-home/home-files/.config/starship/starship.toml'")
  starship_conf = machine.succeed("su - vogix -c 'cat ~/.config/starship/starship.toml'")
  assert "add_newline = false" in starship_conf, f"the user's starship setting was lost: {starship_conf}"
  starship_cmd = "su - vogix -c 'STARSHIP_CONFIG=$HOME/.config/starship/starship.toml starship module directory'"
  starship_before = machine.succeed(starship_cmd)
  assert "38;2;" in starship_before, f"starship printed no truecolour: {starship_before!r}"

  # fzf (#38): fzf in a terminal paints the theme's background, and Home
  # Manager's session variables point FZF_DEFAULT_OPTS_FILE at vogix's file
  assert "fzf" in app_sections, f"fzf is not a themed app: {app_sections}"
  def fzf_paint():
      machine.succeed("su - vogix -c 'tmux new-session -d -s fzf -x 40 -y 5 \"printf a | FZF_DEFAULT_OPTS_FILE=$HOME/.config/fzf/vogix-colors fzf\"'")
      machine.sleep(2)
      screen = machine.succeed("su - vogix -c 'tmux capture-pane -p -e -t fzf; tmux kill-session -t fzf'")
      return sorted(set(re.findall(r"48;2;[0-9]+;[0-9]+;[0-9]+", screen)))
  fzf_before = fzf_paint()
  assert fzf_before, "fzf painted no truecolour background"
  assert "/.config/fzf/vogix-colors" in hm_vars, f"FZF_DEFAULT_OPTS_FILE is not vogix's file: {hm_vars}"

  # lazygit (#9): lazygit in a terminal paints the theme in truecolour, and
  # Home Manager's LG_CONFIG_FILE lists vogix.yml before the user's config.yml
  assert "lazygit" in app_sections, f"lazygit is not a themed app: {app_sections}"
  machine.succeed("su - vogix -c 'mkdir -p ~/lazygit-repo && cd ~/lazygit-repo && git init -q'")
  def lazygit_paint():
      machine.succeed("su - vogix -c 'tmux new-session -d -s lg -x 100 -y 30 \"cd ~/lazygit-repo && LG_CONFIG_FILE=$HOME/.config/lazygit/vogix.yml,$HOME/.config/lazygit/config.yml lazygit\"'")
      machine.sleep(3)
      screen = machine.succeed("su - vogix -c 'tmux capture-pane -p -e -t lg; tmux kill-session -t lg'")
      return sorted(set(re.findall(r"38;2;[0-9]+;[0-9]+;[0-9]+", screen)))
  lazygit_before = lazygit_paint()
  assert lazygit_before, "lazygit painted no truecolour"
  lg_files = re.search(r'LG_CONFIG_FILE="([^"]*)"', hm_vars)
  assert lg_files and lg_files.group(1).split(",") == [f"/home/vogix/.config/lazygit/{f}" for f in ("vogix.yml", "config.yml")], \
      f"LG_CONFIG_FILE does not list vogix.yml before config.yml: {lg_files and lg_files.group(1)}"

  # Helix (#25) in the running app (AT1): hx paints the colour its vogix theme
  # file holds, read back from a tmux pane as truecolour SGR. Yazi (#23) stays
  # proved by its file: it loads a flavor only once a terminal answers its probe,
  # and a detached tmux has none (research/AT1.md)
  import tomllib
  PAINT_TRIES = 20
  def background_sgr(hex_color):
      digits = hex_color.lstrip("#")
      return "48;2;" + ";".join(str(int(digits[i:i + 2], 16)) for i in (0, 2, 4))
  def wait_for_paint(session, sgrs, message):
      screen = ""
      for _ in range(PAINT_TRIES):
          screen = machine.succeed(f"su - vogix -c 'tmux capture-pane -p -e -t {session}'")
          if all(sgr in screen for sgr in sgrs):
              return screen
          machine.sleep(1)
      painted = sorted(set(re.findall(r"48;2;[0-9]+;[0-9]+;[0-9]+", screen)))
      text = machine.succeed(f"su - vogix -c 'tmux capture-pane -p -t {session}'").strip()
      raise AssertionError(f"{message}; the pane paints {painted} and shows {text[-600:]!r}")
  def helix_background():
      theme = tomllib.loads(machine.succeed("su - vogix -c 'cat ~/.config/helix/themes/vogix.toml'"))
      return background_sgr(theme["ui.background"]["bg"])
  helix_before = helix_background()
  machine.succeed("su - vogix -c 'tmux new-session -d -s hx -x 80 -y 24 hx'")
  helix_screen_before = wait_for_paint("hx", [helix_before], f"hx does not paint its theme's ui.background {helix_before}")

  # bash LS_COLORS (#34): Home Manager's ~/.dir_colors carries vogix's role
  # codes, bash's LS_COLORS is built from it, and ls paints a directory with
  # its di code
  status, dir_colors = machine.execute("su - vogix -c 'cat ~/.dir_colors'")
  assert status == 0, "no ~/.dir_colors: Home Manager's dircolors is not on"
  tar_code = re.search(r"^\.tar ([0-9;]+)$", dir_colors, re.M)
  ls_colors = machine.succeed("su - vogix -c 'bash -ic \"echo \\$LS_COLORS\" 2>/dev/null'").strip()
  assert tar_code and f"*.tar={tar_code.group(1)}" in ls_colors, f"bash's LS_COLORS is not vogix's: {ls_colors[:160]}"
  di = re.search(r"(?:^|:)di=([0-9;]+)", ls_colors)
  ls_out = machine.succeed("su - vogix -c 'mkdir -p ~/ls-check/directory && bash -ic \"ls --color=always ~/ls-check\" 2>/dev/null'")
  assert di and f"\x1b[{di.group(1)}m" in ls_out, f"ls did not paint the directory with di: {ls_out!r}"

  # OSC1e: shells already open when the theme switches. Two ptys are held by
  # copies of util-linux script, which log everything their pty receives: an
  # ordinary one, and one named alacritty, an emulator vogix themes by config
  machine.succeed("cat > /home/vogix/hold-pty.sh <<'HOLD'\nnohup sh -c \"tail -f /dev/null | $1 -q -f $HOME/$2.log -c 'sleep 600'\" >/dev/null 2>&1 &\nHOLD\nchown vogix /home/vogix/hold-pty.sh")
  machine.succeed("su - vogix -c 'cp \"$(command -v script)\" ~/alacritty'")
  machine.succeed("su - vogix -c 'sh ~/hold-pty.sh script open-shell'")
  machine.succeed("su - vogix -c 'sh ~/hold-pty.sh ~/alacritty themed-emulator'")
  machine.wait_until_succeeds("su - vogix -c 'test -e ~/open-shell.log && test -e ~/themed-emulator.log'", timeout=10)

  # SWITCH TO LIGHT VARIANT
  switch_output = machine.succeed("su - vogix -c 'vogix theme set -v light 2>&1'")
  print(f"Switch command output:\n{switch_output}")
  # OSC1e: the open shell's pty got the new palette, and the config-themed
  # emulator's pty got nothing
  machine.sleep(2)
  open_log = machine.succeed("su - vogix -c 'cat -v ~/open-shell.log'")
  assert "]4;0;rgb:" in open_log, f"the open shell's terminal got no palette: {open_log[:200]!r}"
  day_background = re.search(r"^color0 #([0-9a-f]{6})$", machine.succeed("su - vogix -c 'cat ~/.config/terminal-palette/palette'"), re.M)
  assert day_background, "no color0 in the terminal-palette file"
  hexcode = day_background.group(1)
  assert f"]4;0;rgb:{hexcode[0:2]}/{hexcode[2:4]}/{hexcode[4:6]}" in open_log, f"the open shell's terminal kept the old colour: {open_log[-300:]!r}"
  themed_log = machine.succeed("su - vogix -c 'cat -v ~/themed-emulator.log'")
  assert "]4;" not in themed_log, f"a config-themed emulator's pty was pushed: {themed_log[:200]!r}"
  # terminal-palette (OSC1d): a themed app, and the switch reports no failed push
  assert "terminal-palette" in app_sections, f"terminal-palette is not a themed app: {app_sections}"
  assert "- terminal-palette:" not in switch_output, f"the palette push failed: {switch_output}"
  machine.wait_until_succeeds(f"su - vogix -c 'tmux show -gv pane-active-border-style' | grep -vxF {tmux_active_before}", timeout=30)
  fish_normal_after = (machine.succeed(fish_normal_cmd).split() or [""])[0]  # fish 4.9 appends --theme=vogix
  assert fish_normal_after != fish_normal_before, f"a new fish kept the old colour: {fish_normal_after}"
  assert machine.succeed(starship_cmd) != starship_before, "starship kept the old colour after the switch"
  assert fzf_paint() != fzf_before, "fzf painted the old background after the switch"
  assert lazygit_paint() != lazygit_before, "lazygit painted the old colours after the switch"
  # AT1: the hx started before the switch repaints the new theme (SIGUSR1)
  helix_after = helix_background()
  assert helix_after != helix_before, f"the helix theme file kept {helix_before}"
  assert helix_after not in helix_screen_before, f"hx already painted {helix_after} before the switch"
  wait_for_paint("hx", [helix_after], f"the running hx did not repaint its theme's new ui.background {helix_after}")
  machine.succeed("su - vogix -c 'tmux kill-session -t hx'")

  new_state = machine.succeed("su - vogix -c 'vogix theme status'")
  # status shows actual variant name (day), not polarity (light)
  assert "day" in new_state.lower()
  print("✓ Status command reports 'day' (light) variant")

  # CLI outputs "Applied" when switch completes (may also show "Reloaded" if apps were reloaded)
  assert "Applied" in switch_output or "Reloaded" in switch_output, f"FAILED: Switch didn't complete! Output: {switch_output}"
  print("✓ Theme switch completed successfully")

  # CRITICAL: Check that 'current' symlink actually changed
  current_after = machine.succeed(f"su - vogix -c 'readlink {current_theme}'")
  print(f"After switch - 'current' symlink: {current_after.strip()}")

  assert current_before != current_after, "'current' symlink didn't change!"
  assert "day" in current_after.lower(), "'current' symlink doesn't point to day (light) variant!"
  print("✓ 'current' symlink changed from night to day")

  # Verify mtime was updated for apps with touch reload method
  # NOTE: For pre-generated Nix configs, the symlink points to immutable /nix/store paths,
  # so touch -h updates the symlink's mtime (not the target). For template-cached configs,
  # the target is writable. Either way, the important thing is that the symlink target changed.
  if len(app_mtimes_before) > 0:
      print(f"\n  Verifying symlink targets changed for {len(app_mtimes_before)} apps with 'touch' reload method:")
      for app_name, (mtime_before, check_path) in app_mtimes_before.items():
          # Check that the resolved symlink target changed (different file content)
          # This is more robust than mtime checks for Nix store paths
          target_cmd = f"su - vogix -c 'readlink -f {shlex.quote(check_path)} 2>/dev/null || echo NOTFOUND'"
          target_after = machine.succeed(target_cmd).strip()
          print(f"    {app_name}: resolved target = {target_after}")
          
          # The target should contain 'day' (light variant) after the switch
          if "day" in target_after.lower():
              print(f"    ✓ {app_name}: symlink now points to day (light) variant")
          elif "NOTFOUND" in target_after:
              raise AssertionError(f"FAILED: {app_name} config symlink broken! Path: {check_path}")
          else:
              # For non-Nix paths (template cache), also accept mtime change
              mtime_cmd = f"su - vogix -c 'stat -c %Y {shlex.quote(check_path)} 2>/dev/null || echo 0'"
              mtime_after = int(machine.succeed(mtime_cmd).strip())
              if mtime_after > mtime_before:
                  print(f"    ✓ {app_name}: mtime updated (cached config)")
              else:
                  raise AssertionError(
                      f"FAILED: {app_name} neither symlink target changed to day variant "
                      f"nor mtime updated! Path: {check_path}, Target: {target_after}"
                  )
      print("✓ All app configs point to correct variant")

  # Verify ALL app configs changed and have correct light colors
  # yoga uses 'day' for its light polarity variant
  light_bg = yoga_colors['day']['base00'].lower()
  light_palette = {v.lower() for v in yoga_colors['day'].values() if isinstance(v, str) and v.startswith('#')}
  for app_name in app_configs_before.keys():
      app_section_match = re.search(rf'\[apps\."{app_name}"\].*?config_path = "([^"]+)"', manifest_content, re.DOTALL)
      if not app_section_match:
          app_section_match = re.search(rf'\[apps\.{app_name}\].*?config_path = "([^"]+)"', manifest_content, re.DOTALL)

      if not app_section_match:
          continue

      config_path = app_section_match.group(1)
      config_after = machine.succeed(f"su - vogix -c 'cat {config_path} 2>/dev/null || echo NOTFOUND'")
      # Qt colour schemes write #AARRGGBB (opaque: #ff…); read them as #rrggbb
      if app_name in ("qt5ct", "qt6ct"):
          config_after = config_after.lower().replace("#ff", "#")

      assert "NOTFOUND" not in config_after, f"{app_name} config not found after switch!"

      # Check if app has theme_file_path (hybrid app)
      app_section_match = re.search(rf'\[apps\."{app_name}"\](.*?)(?=\[|$)', manifest_content, re.DOTALL)
      if not app_section_match:
          app_section_match = re.search(rf'\[apps\.{app_name}\](.*?)(?=\[|$)', manifest_content, re.DOTALL)

      theme_file_match = None
      if app_section_match:
          app_section_content = app_section_match.group(1)
          theme_file_match = re.search(r'theme_file_path = "([^"]+)"', app_section_content)

      has_theme_file = theme_file_match is not None

      # baud's files carry both polarities (the theme's night and day), so a
      # variant switch leaves them as they are: baud shows the other half
      # when the desktop's light/dark flips (the colorScheme hook)
      # gtk-4.0's vogix.css carries both polarities too (GTK follows the
      # desktop's color-scheme itself)
      if app_name in ("baud", "gtk-4.0"):
          assert app_configs_before[app_name] == config_after, f"{app_name}: theme files changed on a variant switch"
          print(f"  ✓ {app_name}: both halves unchanged by a variant switch")
          continue

      if not has_theme_file:
          assert app_configs_before[app_name] != config_after, f"{app_name} config didn't change after switch!"
          # An app draws in some of the day palette, not always base00
          # (fcitx5's panel is background_surface)
          if "#" in config_after:
              assert has_light_color(config_after, light_palette), \
                  f"{app_name}: Expected a light color after switch"
          print(f"  ✓ {app_name}: config changed and has correct light colors")

  print(f"\n✓ ALL {len(app_configs_before)} app configs verified - colors switched from dark to light!")

  # Switch back to dark (night)
  machine.succeed("su - vogix -c 'vogix theme set -v dark'")
  current_back = machine.succeed(f"su - vogix -c 'readlink {current_theme}'")
  assert "night" in current_back.lower(), "Failed to switch back to night (dark)!"
  print("✓ Switched back to night (dark) variant")

  print("\n=== Test: Switch Theme and Verify Symlink Changes ===")

  # Candidates are vogix16 themes (all_themes) that are also staged under
  # ~/.local/share/vogix/themes. Both halves matter: appearance.prebuiltThemes
  # decides what is built, so the discovered set alone would assert directories
  # for a theme nobody staged; and this block switches with `-t` only, which
  # keeps the current scheme, so a staged base16 theme like catppuccin would
  # be looked up under vogix16 and not found.
  staged_dirs = machine.succeed(f"su - vogix -c 'ls {vogix_themes}'").split()
  staged_themes = {d.rsplit('-', 1)[0] for d in staged_dirs}
  theme_names = sorted((set(all_themes.keys()) & staged_themes) - {'yoga'})

  if len(theme_names) == 0:
      print("⚠ Only yoga theme staged, skipping theme switch test")
  else:
      themes_to_test = theme_names[:3]  # Test first 3

      for theme_name in themes_to_test:
          print(f"\n--- Testing theme: {theme_name} ---")

          # Theme directories use actual variant names (e.g., night/day), not polarities (dark/light)
          # Just verify the theme directory exists with at least one variant
          theme_dir_cmd = f"su - vogix -c 'ls {vogix_themes}/ | grep \"^{theme_name}-\" | head -1'"
          theme_variant = machine.succeed(theme_dir_cmd).strip()
          assert theme_variant, f"No variant directories found for theme {theme_name}"
          print(f"✓ {theme_name} theme has variant directories (found: {theme_variant})")

          current_before = machine.succeed(f"su - vogix -c 'readlink {current_theme}'")
          alacritty_before = machine.succeed("su - vogix -c 'cat ~/.config/alacritty/alacritty.toml 2>/dev/null || echo NOTFOUND'")

          machine.succeed(f"su - vogix -c 'vogix theme set -t {theme_name}'")
          new_state = machine.succeed("su - vogix -c 'vogix theme status'")
          assert theme_name in new_state, f"Status doesn't show {theme_name} theme!"
          print(f"✓ Status command reports '{theme_name}' theme")

          current_after = machine.succeed(f"su - vogix -c 'readlink {current_theme}'")

          assert current_before != current_after, f"'current' symlink didn't change when switching to {theme_name}!"
          assert theme_name in current_after.lower(), f"'current' symlink doesn't point to {theme_name} theme!"
          print(f"✓ 'current' symlink changed to {theme_name}")

          alacritty_after = machine.succeed("su - vogix -c 'cat ~/.config/alacritty/alacritty.toml 2>/dev/null || echo NOTFOUND'")
          if alacritty_before != "NOTFOUND" and alacritty_after != "NOTFOUND":
              assert alacritty_before != alacritty_after, f"App config didn't change after switching to {theme_name}!"
              print("✓ App config updated (colors changed)")

          machine.succeed("su - vogix -c 'vogix theme set -t yoga'")
          current_back = machine.succeed(f"su - vogix -c 'readlink {current_theme}'")
          assert "yoga" in current_back.lower(), "Failed to switch back to yoga!"
          print(f"✓ Successfully switched back to yoga from {theme_name}")

      print(f"\n✓ All {len(themes_to_test)} tested themes switch correctly!")

  print("\n" + "="*60)
  print("THEME SWITCHING TESTS PASSED!")
  print("="*60)
''
