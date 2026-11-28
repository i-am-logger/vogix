# lazygit needs every LG_CONFIG_FILE entry to exist
# (ConfigFilePolicyErrorIfMissing, lazygit pkg/config/app_config.go): make an
# empty config.yml when none exists, as lazygit does itself without the
# variable, and never touch an existing file or link (#9, #9b). Checked by
# nix/checks/lazygit-config-file.nix.
directory: ''
  if [ ! -e "${directory}/config.yml" ] && [ ! -L "${directory}/config.yml" ]; then
    $DRY_RUN_CMD mkdir -p "${directory}"
    $DRY_RUN_CMD touch "${directory}/config.yml"
  fi
''
