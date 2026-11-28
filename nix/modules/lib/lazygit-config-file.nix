# lazygit's config.yml, which every LG_CONFIG_FILE entry needs to exist
# (ConfigFilePolicyErrorIfMissing, lazygit pkg/config/app_config.go) (#9, #9b, #9c).
# Checked by nix/checks/lazygit-config-file.nix.
{
  # After linkGeneration: make an empty config.yml when none exists, as
  # lazygit does itself without the variable; never touch a file or link.
  ensure = directory: ''
    if [ ! -e "${directory}/config.yml" ] && [ ! -L "${directory}/config.yml" ]; then
      $DRY_RUN_CMD mkdir -p "${directory}"
      $DRY_RUN_CMD touch "${directory}/config.yml"
    fi
  '';

  # Before checkLinkTargets, once Home Manager writes config.yml (the user
  # set programs.lazygit.settings): remove the empty file ensure made, so
  # Home Manager's link doesn't refuse to clobber it. Only an empty, regular,
  # non-link file is ever removed.
  release = directory: ''
    if [ -f "${directory}/config.yml" ] && [ ! -L "${directory}/config.yml" ] && [ ! -s "${directory}/config.yml" ]; then
      $DRY_RUN_CMD rm "${directory}/config.yml"
    fi
  '';
}
