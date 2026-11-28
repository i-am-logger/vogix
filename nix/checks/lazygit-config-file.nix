# The lazygit config.yml step keeps lazygit loadable and the user's file
# untouched (#9b), run against a sandbox HOME (no VM):
# (a) no config.yml: it's made empty, and lazygit loads both listed files;
# (b) a hand-edited config.yml stays byte for byte;
# (c) a link (Home Manager's store link) is left alone.
# (d) once Home Manager writes config.yml, only the empty regular file is removed.
# lazygit has no non-interactive exit after loading its config, so it runs
# without a terminal and must not fail on a missing listed file.
{ pkgs }:

let
  lazygitConfigFile = import ../modules/lib/lazygit-config-file.nix;
  directory = "$HOME/.config/lazygit";
in
pkgs.runCommand "vogix-lazygit-config-file" { nativeBuildInputs = [ pkgs.lazygit pkgs.diffutils ]; } ''
  set -eu
  DRY_RUN_CMD=
  export HOME=$TMPDIR/home XDG_STATE_HOME=$TMPDIR/state XDG_CACHE_HOME=$TMPDIR/cache
  mkdir -p ${directory}
  printf '{}\n' > ${directory}/vogix.yml

  # (a)
  ${lazygitConfigFile.ensure directory}
  [ -f ${directory}/config.yml ] && [ ! -s ${directory}/config.yml ] \
    || { echo "FAILED (a): config.yml was not made empty"; exit 1; }
  status=0
  LG_CONFIG_FILE=${directory}/vogix.yml,${directory}/config.yml timeout 20 lazygit < /dev/null > $TMPDIR/lazygit.out 2>&1 || status=$?
  echo "lazygit without a terminal exited $status"
  if grep -q "config.yml: no such file or directory" $TMPDIR/lazygit.out; then
    echo "FAILED (a): lazygit could not load a listed file"; cat $TMPDIR/lazygit.out; exit 1
  fi

  # (b)
  printf 'gui:\n  showIcons: false\n' > ${directory}/config.yml
  cp ${directory}/config.yml $TMPDIR/hand-edited.yml
  ${lazygitConfigFile.ensure directory}
  cmp -s $TMPDIR/hand-edited.yml ${directory}/config.yml \
    || { echo "FAILED (b): a hand-edited config.yml changed"; exit 1; }

  # (c)
  rm ${directory}/config.yml
  printf 'gui: {}\n' > $TMPDIR/store-config.yml
  ln -s $TMPDIR/store-config.yml ${directory}/config.yml
  ${lazygitConfigFile.ensure directory}
  [ "$(readlink ${directory}/config.yml)" = "$TMPDIR/store-config.yml" ] && cmp -s $TMPDIR/store-config.yml <(printf 'gui: {}\n') \
    || { echo "FAILED (c): the link was replaced or its target changed"; exit 1; }


  # (d) once Home Manager writes config.yml: release removes only the empty
  # regular file ensure made, never a file with content or a link
  rm ${directory}/config.yml
  ${lazygitConfigFile.ensure directory}
  ${lazygitConfigFile.release directory}
  [ ! -e ${directory}/config.yml ] || { echo "FAILED (d): the empty config.yml ensure made was kept"; exit 1; }
  printf 'gui:\n  showIcons: false\n' > ${directory}/config.yml
  ${lazygitConfigFile.release directory}
  cmp -s $TMPDIR/hand-edited.yml ${directory}/config.yml || { echo "FAILED (d): release removed or changed a file with content"; exit 1; }
  rm ${directory}/config.yml
  : > $TMPDIR/empty-target.yml
  ln -s $TMPDIR/empty-target.yml ${directory}/config.yml
  ${lazygitConfigFile.release directory}
  [ -L ${directory}/config.yml ] || { echo "FAILED (d): release removed a link"; exit 1; }

  echo "lazygit config.yml step: (a), (b), (c), (d) hold"
  touch $out
''
