{ nixpkgs-unstable }:
final: prev:
let
  unstable = import nixpkgs-unstable {
    system = final.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
in
{
  # Only claude-code is ahead on unstable: btop, prek, gh, mise, readeck and fresh-editor have the
  # same version in 26.11 (checked 2026-12-04).
  inherit (unstable) claude-code;
}
