# reader-hub : serveur de synchro des liseuses (Kobo, Xteink X4/CrossPoint) avec Readeck et
# Miniflux. Code : Crocmagnon/reader-hub (flake, paquet `reader-hub`).
#
# Deux unités, un même état (SQLite + EPUB dans /var/lib/private/reader-hub, DynamicUser,
# sauvegardé par restic avec /var/lib/private) :
#   - reader-hub.service      `serve`, écoute 127.0.0.1:8020 derrière Caddy ;
#   - reader-hub-poll.service `poll`, oneshot lancé chaque minute par un timer, lit Readeck et
#     Miniflux (jetons agenix reader-hub-readeck-gaugendre et reader-hub-miniflux-gaugendre,
#     donnés via LoadCredential) et leur envoie les changements des liseuses. Sonde healthchecks
#     `reader-hub` (le slug est créé au premier ping `start?create=1`, voir healthchecks.nix ;
#     période et délai de grâce à régler à la main).
# Les deux ont `User = "reader-hub"` : systemd alloue alors le même utilisateur dynamique
# (nom fixe) aux deux, ils se partagent donc le répertoire d'état.
#
# La config (sans secret) est générée ici depuis un attrset ; un `token_file` (ou
# `client_secret_file`) relatif se résout dans $CREDENTIALS_DIRECTORY.
#
# UI web : https://reader-hub.srv-1.augendre.info, tailnet seulement, connexion par Authelia
# (client OIDC `reader-hub` dans authelia.nix, secret reader-hub-oidc-client-secret.age donné à
# reader-hub.service seul via LoadCredential). Le `login` d'un utilisateur est son nom Authelia ;
# sans `login`, pas d'accès web. C'est là qu'on ajoute et révoque les liseuses et qu'on modifie
# les collections. Les collections vivent en base : la migration v3 a marqué l'utilisateur
# existant comme initialisé, et une clé `libraries` serait ignorée (le binaire le logue).
# Si `web` est mal configuré, `serve` refuse de démarrer, et coupe aussi l'API des liseuses.
#
# Secours sans l'UI web : ajouter une liseuse (affiche son jeton une seule fois ; sur srv-1, dans
# un service transitoire qui prend le même utilisateur dynamique et le même répertoire d'état que
# reader-hub.service) :
#   sudo systemd-run --pipe --wait --collect -p DynamicUser=yes -p User=reader-hub \
#     -p StateDirectory=reader-hub -p Environment=READER_HUB_CONFIG=/etc/reader-hub.json \
#     /run/current-system/sw/bin/reader-hub device-add --user gaugendre --name <nom> \
#     --client kobo|crosspoint
#
# Confirmer une suppression massive refusée (le poll échoue tant qu'une comparaison complète
# supprimerait trop de documents d'un coup) :
#   sudo systemctl stop reader-hub-poll.timer
#   # attendre que `systemctl is-active reader-hub-poll.service` ne dise plus active/activating
#   sudo systemd-run --pipe --wait --collect -p DynamicUser=yes -p User=reader-hub \
#     -p StateDirectory=reader-hub -p Environment=READER_HUB_CONFIG=/etc/reader-hub.json \
#     -p LoadCredential=readeck-gaugendre:/run/agenix/reader-hub-readeck-gaugendre \
#     -p LoadCredential=miniflux-gaugendre:/run/agenix/reader-hub-miniflux-gaugendre \
#     /run/current-system/sw/bin/reader-hub poll --confirm-deletions
#   sudo systemctl start reader-hub-poll.timer
#
# Retour arrière (vers la tranche 2, sans UI web). La migration v3 ne fait qu'ajouter, et le
# binaire de la tranche 2 lit avec des listes de colonnes explicites : on garde donc la base.
#   1. sudo systemctl stop reader-hub-poll.timer ; attendre que
#      `systemctl is-active reader-hub-poll.service` ne dise plus active/activating ;
#      sudo systemctl stop reader-hub.service
#   2. Ramener la version du schéma (sinon le binaire de la tranche 2 refuse la base, « newer
#      than this binary ») :
#      sudo sqlite3 /var/lib/private/reader-hub/reader-hub.db 'UPDATE schema_version SET version = 2'
#      (pas de sqlite3 sur srv-1 : `nix build --no-link --print-out-paths 'nixpkgs#sqlite^bin'`)
#   3. Revenir sur le commit nixos-config en entier (nouvelle PR), pour que le binaire et sa
#      config (avec `libraries`) reviennent ensemble, puis déployer.
#   4. sudo systemctl start reader-hub.service reader-hub-poll.timer
# Perdu : les liseuses ajoutées sur le web (le binaire de la tranche 2 les accepte encore,
# leurs lignes restent) et les modifications de collections (la config `libraries` reprend la
# main). Le client Authelia et le secret laissés derrière sont sans danger.
# Pour revenir ensuite à la tranche web sur cette base, remettre d'abord `version = 3` (les
# colonnes et la table de la v3 y sont toujours : rejouer la migration échouerait).
# Dernier recours, si la base elle-même pose problème : remettre
# /var/lib/private/reader-hub/reader-hub.db.slice2 (copie `.backup` prise juste avant le
# déploiement) à la place de reader-hub.db, en supprimant reader-hub.db-wal et reader-hub.db-shm,
# avec les unités arrêtées et le schéma alors déjà en v2. Cela perd en plus la progression des
# liseuses synchronisée depuis le déploiement.
#
# Public sur reader-hub.srv-1-pub.augendre.info (joker DNS existant), /api/v1/* et /healthz
# seulement : tout est authentifié par le jeton de la liseuse. L'UI web (/ et /web*) n'est servie
# que sur reader-hub.srv-1.augendre.info (`import internal`).
{
  config,
  pkgs,
  ...
}:
let
  port = 8020;
  configFile = pkgs.writeText "reader-hub.json" (
    builtins.toJSON {
      listen = "127.0.0.1:${toString port}";
      state_dir = "/var/lib/reader-hub";
      web = {
        url = "https://reader-hub.srv-1.augendre.info";
        device_url = "https://reader-hub.srv-1-pub.augendre.info";
        oidc = {
          issuer = "https://auth.srv-1.augendre.info";
          client_id = "reader-hub";
          client_secret_file = "oidc-client-secret";
        };
      };
      users = [
        {
          id = "gaugendre";
          login = "gaugendre"; # nom d'utilisateur Authelia
          readeck = {
            url = "http://localhost:8006";
            token_file = "readeck-gaugendre";
          };
          # public_url = BASE_URL de Miniflux : les images qu'il sert via son proxy sont alors
          # récupérées sur localhost.
          miniflux = {
            url = "http://localhost:8001";
            public_url = "https://reader.augendre.info/";
            token_file = "miniflux-gaugendre";
          };
        }
      ];
    }
  );
  common = {
    DynamicUser = true;
    User = "reader-hub";
    StateDirectory = "reader-hub";
  };
in
{
  environment.etc."reader-hub.json".source = configFile;
  environment.systemPackages = [ pkgs.reader-hub ];

  systemd.services.reader-hub = {
    description = "reader-hub (synchro des liseuses)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    environment.READER_HUB_CONFIG = configFile;
    serviceConfig = common // {
      ExecStart = "${pkgs.reader-hub}/bin/reader-hub serve";
      Restart = "on-failure";
      LoadCredential = "oidc-client-secret:${config.age.secrets."reader-hub-oidc-client-secret".path}";
    };
    # Le chemin du secret ne change pas avec lui : redémarrer quand son contenu change.
    restartTriggers = [
      (builtins.hashFile "sha256" config.age.secrets."reader-hub-oidc-client-secret".file)
    ];
  };

  systemd.timers.reader-hub-poll = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "minutely";
      Persistent = true;
    };
  };

  systemd.services.reader-hub-poll = {
    description = "reader-hub (interrogation de Readeck et Miniflux)";
    restartIfChanged = false;
    wants = [
      "network-online.target"
      "healthchecks@reader-hub:start.service"
    ];
    # Ordre seulement : attendre Readeck et Miniflux quand tout démarre ensemble (boot), sans les
    # démarrer.
    after = [
      "network-online.target"
      "readeck.service"
      "miniflux.service"
    ];
    onSuccess = [ "healthchecks@reader-hub:success.service" ];
    onFailure = [ "healthchecks@reader-hub:failure.service" ];
    environment.READER_HUB_CONFIG = configFile;
    serviceConfig = common // {
      Type = "oneshot";
      ExecStart = "${pkgs.reader-hub}/bin/reader-hub poll";
      LoadCredential = [
        "readeck-gaugendre:${config.age.secrets."reader-hub-readeck-gaugendre".path}"
        "miniflux-gaugendre:${config.age.secrets."reader-hub-miniflux-gaugendre".path}"
      ];
    };
  };

  # Public, mais seulement l'API des liseuses et la sonde de santé.
  services.caddy.virtualHosts."reader-hub.srv-1-pub.augendre.info".extraConfig = ''
    import common_headers
    @not_api not path /api/v1/* /healthz
    respond @not_api 404
    reverse_proxy 127.0.0.1:${toString port}
  '';

  # UI web, tailnet seulement.
  services.caddy.virtualHosts."reader-hub.srv-1.augendre.info".extraConfig = ''
    import common_headers
    import internal
    @not_web not path / /web /web/*
    respond @not_web 404
    reverse_proxy 127.0.0.1:${toString port}
  '';
}
