# The vogix GRUB theme: a gfxmenu theme.txt rendered ENTIRELY from the
# palette: no bitmaps and no fonts to convert, so the boot menu is in the
# machine owner's colours by construction, the same palette the plymouth
# splash, console and greeter use. Build-time: a runtime `vogix theme set`
# reaches it at the next rebuild.
{ runCommand
, colors
}:

let
  themeTxt = ''
    desktop-color: "${colors.background}"
    title-text: ""

    + boot_menu {
      left = 25%
      top = 30%
      width = 50%
      height = 40%
      item_color = "${colors.foreground_text}"
      selected_item_color = "${colors.active}"
    }

    + progress_bar {
      id = "__timeout__"
      left = 25%
      top = 75%
      width = 50%
      height = 20
      show_text = true
      text = "@TIMEOUT_NOTIFICATION_MIDDLE@"
      border_color = "${colors.background}"
      bg_color = "${colors.background_surface}"
      fg_color = "${colors.active}"
      text_color = "${colors.foreground_comment}"
    }
  '';
in
runCommand "vogix-grub"
{
  inherit themeTxt;
  passAsFile = [ "themeTxt" ];
} ''
  mkdir $out
  cp $themeTxtPath $out/theme.txt
''
