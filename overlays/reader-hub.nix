{ reader-hub }:
final: prev: {
  inherit (reader-hub.packages.${prev.stdenv.hostPlatform.system}) reader-hub;
}
