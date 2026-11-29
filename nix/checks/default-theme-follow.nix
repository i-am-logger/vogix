# The current-theme link follows a changed default only while it still points at
# the default activation applied last (AWR7, the architect's rule); anything else
# is the user's own pick and stays. Runs Home Manager's real vogixSetup step in
# the build sandbox, from two starting states.
{ pkgs
, home-manager
, self
}:
let
  home = "/build/home";
  inherit ((home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      self.homeManagerModules.default
      {
        home = {
          username = "owner";
          homeDirectory = home;
          stateVersion = "26.05";
        };
        programs.vogix = {
          enable = true;
          appearance.prebuiltThemes = [ "aware" ];
          enableDaemon = false;
        };
      }
    ];
  })) config;
  setup = pkgs.writeShellScript "vogix-setup" config.home.activation.vogixSetup.data;
  themes = "${home}/.local/share/vogix/themes";
  link = "${home}/.local/state/vogix/current-theme";
  record = "${home}/.local/state/vogix/default-theme";
in
pkgs.runCommand "vogix-default-theme-follow" { nativeBuildInputs = [ pkgs.coreutils ]; } ''
  export DRY_RUN_CMD= VERBOSE_ECHO=true HOME=${home}
  start() { rm -rf ${home}; mkdir -p ${home}/.local/state/vogix; ln -sfT "$1" ${link}; printf '%s\n' "$2" > ${record}; }
  # 1. Still on the default applied last (yoga-night): it follows the new default.
  start ${themes}/yoga-night ${themes}/yoga-night
  bash ${setup} > follow.log 2>&1 || { cat follow.log; exit 1; }
  got=$(readlink ${link})
  [ "$got" = "${themes}/aware-night" ] || { echo "the old default did not follow: link is $got, want ${themes}/aware-night"; exit 1; }
  [ "$(cat ${record})" = "${themes}/aware-night" ] || { echo "the applied default was not recorded"; exit 1; }
  # 2. The user's own pick (desert-night): it stays.
  start ${themes}/desert-night ${themes}/yoga-night
  bash ${setup} > pick.log 2>&1 || { cat pick.log; exit 1; }
  got=$(readlink ${link})
  [ "$got" = "${themes}/desert-night" ] || { echo "the user's pick was replaced: link is $got"; exit 1; }
  echo "a link on the old default follows it; the user's pick stays" > $out
''
