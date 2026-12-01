{ lib
, rustPlatform
, fetchFromGitHub
}:

# cargo-gc: runs a Cargo command (`cargo gc build`, `cargo gc test`) and then removes the target-dir
# units no run in the last N generations used (research/cargo-gc.md; decisions/0274 pins the rev). Same recipe as
# mynixos/packages/cargo-gc, so the host profile and this devenv run one binary. The crates.io name is an
# unrelated placeholder, so it comes from a pinned upstream commit; there are no release tags yet.
rustPlatform.buildRustPackage {
  pname = "cargo-gc";
  version = "0.1.0-unstable-2026-11-28";

  src = fetchFromGitHub {
    owner = "leostera";
    repo = "cargo-gc";
    rev = "60c1b2a112f68719b69a0023a683c345c10c24ce";
    hash = "sha256-98WHNa6v5PNr/Ljc3Hr+ilTsnH+mW2XU52f946ZtN0I=";
  };

  cargoHash = "sha256-5a0Tydk3JhXvsJnVFpPiSPhZWLOM1ifi9/n3tIPnLRc=";

  # Its tests drive real Cargo builds (tests/cargo_gc.rs), which need the network.
  doCheck = false;

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/cargo-gc --help | grep -qi "usage"
    runHook postInstallCheck
  '';

  meta = {
    description = "Garbage-collects Cargo target dirs by what recent builds used";
    homepage = "https://github.com/leostera/cargo-gc";
    license = lib.licenses.mit;
    mainProgram = "cargo-gc";
  };
}
