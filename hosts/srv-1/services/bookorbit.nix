# BookOrbit : magasin de livres, appelé à remplacer calibre-web (source « livres » de reader-hub).
# Paquet et module pris de l'entrée nixpkgs-bookorbit (nixos-unstable épinglé, cf. flake.nix) :
# 26.05 n'a ni l'un ni l'autre.
#
# - Écoute 127.0.0.1:8030, derrière Caddy sur bookorbit.srv-1.augendre.info, tailnet seulement.
# - Base PostgreSQL locale créée par le module (seul PostgreSQL de srv-1 : Readeck et Miniflux sont
#   chez OVH, Paperless est en SQLite). Sauvegarde : dump quotidien (postgresqlBackup, 01:15) dans
#   /var/backup/postgresql, que restic emporte avec /var/lib/bookorbit (restic.nix).
# - Secrets : bookorbit-env.age (JWT_SECRET, SETUP_BOOTSTRAP_TOKEN, BOOK_REQUEST_ENCRYPTION_KEY). Connexion par Authelia (client
#   OIDC `bookorbit` dans authelia.nix) : le fournisseur se règle dans l'UI d'administration de
#   BookOrbit (en base), avec le secret de bookorbit-oidc-client-secret.age. Un login OIDC est relié
#   au compte local de même nom (« allow local linking ») ; pas de création automatique de compte.
# - /var/lib/bookorbit/library : copie de la bibliothèque calibre-web (rsync, propriétaire bookorbit),
#   jamais l'original. La bibliothèque BookOrbit garde « écrire les métadonnées dans les fichiers »
#   désactivé (file_write_enabled, défaut).
# - /var/lib/bookorbit/migration-import : racine autorisée de l'import « Calibre-Web Automated »
#   (copies de app.db et metadata.db de calibre-web). Ne sert qu'à l'import initial.
#
# calibre-web est retiré (30/11/2026) : ses données restent dans /var/lib/calibre-web, sauvegardées
# par restic. Pas d'OPDS pour les liseuses pour l'instant (décision de Gabriel).
{
  config,
  inputs,
  pkgs,
  ...
}:
let
  port = 8030;
  stateDir = "/var/lib/bookorbit";
  pkgsBookorbit = inputs.nixpkgs-bookorbit.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports = [ "${inputs.nixpkgs-bookorbit}/nixos/modules/services/web-apps/bookorbit.nix" ];

  services.bookorbit = {
    enable = true;
    package = pkgsBookorbit.bookorbit;
    environment = {
      PORT = port;
      HOST = "127.0.0.1";
      APP_URL = "https://bookorbit.srv-1.augendre.info";
      # Caddy, en local : IP du client et schéma lus dans X-Forwarded-*.
      TRUST_PROXY = "127.0.0.1";
      APP_DATA_PATH = "${stateDir}/data";
      MIGRATION_IMPORT_ROOT = "${stateDir}/migration-import";
    };
    environmentFile = config.age.secrets."bookorbit-env".path;
  };

  systemd.tmpfiles.settings.bookorbit = {
    "${stateDir}/data".d = {
      user = "bookorbit";
      group = "bookorbit";
      mode = "0750";
    };
    "${stateDir}/library".d = {
      user = "bookorbit";
      group = "bookorbit";
      mode = "0750";
    };
    "${stateDir}/migration-import".d = {
      user = "bookorbit";
      group = "bookorbit";
      mode = "0750";
    };
  };

  # Le chemin du secret ne change pas avec lui : redémarrer quand son contenu change.
  systemd.services.bookorbit.restartTriggers = [
    (builtins.hashFile "sha256" config.age.secrets."bookorbit-env".file)
  ];

  services.postgresqlBackup = {
    enable = true;
    databases = [ "bookorbit" ];
  };

  services.caddy.virtualHosts."bookorbit.srv-1.augendre.info".extraConfig = ''
    import common_headers
    import internal
    reverse_proxy 127.0.0.1:${toString port}
  '';
}
