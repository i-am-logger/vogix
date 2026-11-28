# vogix's unsafe sites only fall, to forbid(unsafe_code) (decision 0109, row VU1).
#
# Counts `unsafe {`, `unsafe fn` and `unsafe impl` in every Rust file of the
# workspace, and fails unless the count is exactly `budget`. A rise is new
# unsafe; a fall that leaves `budget` unchanged is a ratchet not taken. Each
# VU1 step lowers `budget` in the commit that removes its sites, and the last
# one reaches 0, when the root crate takes `[lints] workspace = true`.
# Plan: research/vu1.md.
{ pkgs }:

let
  budget = 0;
  fs = pkgs.lib.fileset;
in
pkgs.runCommand "vogix-unsafe-count"
{
  src = fs.toSource {
    root = ../..;
    fileset = fs.fileFilter (file: file.hasExt "rs") ../..;
  };
  nativeBuildInputs = [ pkgs.gnugrep pkgs.findutils ];
} ''
  # awk counts matching lines like grep -c, and exits 0 when there are none.
  count=$(find "$src" -name '*.rs' -exec cat {} + \
    | awk '/unsafe *(\{|fn|impl)/ { n++ } END { print n + 0 }')
  if [ "$count" -ne ${toString budget} ]; then
    echo "unsafe-count: $count sites, budget ${toString budget}" >&2
    find "$src" -name '*.rs' -exec awk '/unsafe *(\{|fn|impl)/ { print FILENAME ":" FNR ": " $0 }' {} + >&2
    exit 1
  fi
  echo "unsafe-count: $count sites, budget ${toString budget}" > "$out"
''
