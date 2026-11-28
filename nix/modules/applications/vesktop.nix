# Discord through Vesktop (#48): the same theme as vencord.nix, written to
# ~/.config/vesktop/themes/vogix.theme.css (its own directory, so not
# vencord's configDir). With Home Manager's programs.vesktop on, the vogix
# Home Manager module also turns it on (enabledThemes); otherwise the user
# picks "vogix" once in Settings → Themes.
args: builtins.removeAttrs (import ./vencord.nix args) [ "configDir" ]
