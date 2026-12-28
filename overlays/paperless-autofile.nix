{ paperless-autofile }:
final: prev: {
  inherit (paperless-autofile.packages.${prev.stdenv.hostPlatform.system}) paperless-autofile;
}
