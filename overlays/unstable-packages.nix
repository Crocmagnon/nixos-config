{ nixpkgs-unstable }:
final: prev:
let
  unstable = import nixpkgs-unstable {
    system = final.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
in
{
  # TODO(26.11): checked 2026-12-04: 26.11 has the same versions as unstable for btop, prek, gh,
  # mise, readeck and fresh-editor, all in cache.nixos.org (fresh-editor without the oniguruma
  # workaround below): drop them. Only claude-code is ahead on unstable; keep it if wanted.
  inherit (unstable)
    btop
    claude-code
    prek
    gh
    mise
    readeck # 0.23 : connexion OIDC (Authelia)
    ;

  # The unstable package sets RUSTONIG_SYSTEM_LIBONIG (link the system
  # oniguruma) but does not provide oniguruma itself, so onig_sys cannot
  # find it with pkg-config.
  fresh-editor = unstable.fresh-editor.overrideAttrs (old: {
    buildInputs = (old.buildInputs or [ ]) ++ [ unstable.oniguruma ];
  });
}
