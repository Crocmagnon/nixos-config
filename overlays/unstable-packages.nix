{ nixpkgs-unstable }:
final: prev:
let
  unstable = import nixpkgs-unstable {
    system = final.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
in
{
  # claude-code follows unstable to get releases sooner (same version as 26.11 on 2026-12-11);
  # btop, prek, gh, mise, readeck and fresh-editor are the same in 26.11 and no longer listed.
  inherit (unstable) claude-code;
}
