# The lazygit config.yml step keeps lazygit loadable and the user's file
# untouched (#9b), run against a sandbox HOME (no VM):
# (a) no config.yml: it's made empty, and lazygit loads both listed files;
# (b) a hand-edited config.yml stays byte for byte;
# (c) a link (Home Manager's store link) is left alone.
# lazygit has no non-interactive exit after loading its config, so it runs
# without a terminal and must not fail on a missing listed file.
{ pkgs }:

let
  ensureConfigFile = import ../modules/lib/lazygit-config-file.nix;
  directory = "$HOME/.config/lazygit";
in
pkgs.runCommand "vogix-lazygit-config-file" { nativeBuildInputs = [ pkgs.lazygit pkgs.diffutils ]; } ''
  set -eu
  DRY_RUN_CMD=
  export HOME=$TMPDIR/home XDG_STATE_HOME=$TMPDIR/state XDG_CACHE_HOME=$TMPDIR/cache
  mkdir -p ${directory}
  printf '{}\n' > ${directory}/vogix.yml

  # (a)
  ${ensureConfigFile directory}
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
  ${ensureConfigFile directory}
  cmp -s $TMPDIR/hand-edited.yml ${directory}/config.yml \
    || { echo "FAILED (b): a hand-edited config.yml changed"; exit 1; }

  # (c)
  rm ${directory}/config.yml
  printf 'gui: {}\n' > $TMPDIR/store-config.yml
  ln -s $TMPDIR/store-config.yml ${directory}/config.yml
  ${ensureConfigFile directory}
  [ "$(readlink ${directory}/config.yml)" = "$TMPDIR/store-config.yml" ] && cmp -s $TMPDIR/store-config.yml <(printf 'gui: {}\n') \
    || { echo "FAILED (c): the link was replaced or its target changed"; exit 1; }

  echo "lazygit config.yml step: (a), (b), (c) hold"
  touch $out
''
