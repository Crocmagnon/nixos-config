# BookOrbit : magasin de livres, appelé à remplacer calibre-web (source « livres » de reader-hub).
#
# - Écoute 127.0.0.1:8030, derrière Caddy sur bookorbit.srv-1.augendre.info, tailnet seulement.
# - Base PostgreSQL locale créée par le module (seul PostgreSQL de srv-1 : Readeck, Miniflux et
#   Paperless sont chez OVH). Sauvegarde : dump quotidien (postgresqlBackup, 01:15) dans
#   /var/backup/postgresql, que restic emporte avec /var/lib/bookorbit (restic.nix).
# - Secrets : bookorbit-env.age (JWT_SECRET, SETUP_BOOTSTRAP_TOKEN, BOOK_REQUEST_ENCRYPTION_KEY). Connexion par Authelia (client
#   OIDC `bookorbit` dans authelia.nix) : le fournisseur se règle dans l'UI d'administration de
#   BookOrbit (en base), avec le secret de bookorbit-oidc-client-secret.age. Un login OIDC est relié
#   au compte local de même nom (« allow local linking ») ; pas de création automatique de compte.
# - /var/lib/bookorbit/library : bibliothèque (copiée de calibre-web à la migration, propriétaire bookorbit),
#   La bibliothèque BookOrbit garde « écrire les métadonnées dans les fichiers »
#   désactivé (file_write_enabled, défaut).
# - /var/lib/bookorbit/migration-import : racine autorisée de l'import « Calibre-Web Automated »
#   (copies de app.db et metadata.db de calibre-web). Ne sert qu'à l'import initial.
#
# calibre-web et ses données ont été supprimés le 30/11/2026 (BookOrbit les remplace ; pas d'OPDS).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  port = 8030;
  stateDir = "/var/lib/bookorbit";
in
{
  services.bookorbit = {
    enable = true;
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

  systemd.services.bookorbit = {
    # Le chemin du secret ne change pas avec lui : redémarrer quand son contenu change.
    restartTriggers = [
      (builtins.hashFile "sha256" config.age.secrets."bookorbit-env".file)
    ];
    serviceConfig = {
      # BookOrbit n'écoute que 10 à 35 s après son lancement (3 min au boot). Sans cette attente,
      # `after = [ "bookorbit.service" ]` laisse partir reader-hub-poll trop tôt, et il échoue après
      # chaque sauvegarde restic. Préfixe `-` : une attente trop longue n'arrête pas BookOrbit.
      ExecStartPost = "-${lib.getExe pkgs.curl} --silent --fail --output /dev/null --max-time 5 --retry 600 --retry-delay 1 --retry-connrefused --retry-max-time 480 http://127.0.0.1:${toString port}/api/v1/health";
      # Plus que l'attente ci-dessus : au-delà, systemd arrêterait BookOrbit.
      TimeoutStartSec = "10min";
    };
  };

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
