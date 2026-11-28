# LS_COLORS by role (#34). dircolors codes name ANSI indices, and vogix's
# palette push (home-manager module, OSC 4) themes ANSI 0-15 from the console
# mapping (templates/vogix16/console.palette.vogix, lib/console-palette.nix),
# so these codes stay fixed while every theme switch re-colours them. Each
# code is the ANSI index of a role in that one mapping.
{ lib }:

let
  consoleSlots = (import ./console-palette.nix { inherit lib; }).slots.vogix16;
  sgrBold = "01";
  sgrForeground = "3";
  sgrBrightForeground = "9";
  normalAnsiCount = 8;

  indexOf = role:
    lib.lists.findFirstIndex (slot: slot == role)
      (throw "dircolors: the console mapping has no ANSI slot for ${role}")
      consoleSlots;
  foreground = role:
    let index = indexOf role;
    in if index < normalAnsiCount
    then "${sgrForeground}${toString index}"
    else "${sgrBrightForeground}${toString (index - normalAnsiCount)}";
  bold = role: "${sgrBold};${foreground role}";
  extensions = role: names: lib.genAttrs (map (name: ".${name}") names) (_: foreground role);
in
{
  DIR = bold "link";
  LINK = bold "active";
  EXEC = bold "success";
  ORPHAN = bold "danger";
  MISSING = foreground "danger";
  FIFO = foreground "warning";
  SOCK = bold "highlight";
  BLK = bold "warning";
  CHR = bold "warning";
  SETUID = bold "danger";
  SETGID = bold "warning";
  STICKY = bold "link";
  OTHER_WRITABLE = bold "link";
  STICKY_OTHER_WRITABLE = bold "link";
}
// extensions "warning" [ "tar" "gz" "xz" "zst" "zip" "7z" "bz2" ]
// extensions "highlight" [ "png" "jpg" "jpeg" "svg" "gif" "webp" "mp4" "mkv" "webm" "mp3" "flac" "ogg" ]
  // extensions "foreground_comment" [ "bak" "swp" "tmp" "orig" ]
