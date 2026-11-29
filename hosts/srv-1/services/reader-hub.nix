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
# La config (sans secret) est générée ici depuis un attrset ; un `token_file` relatif se résout
# dans $CREDENTIALS_DIRECTORY.
#
# Ajouter une liseuse (affiche son jeton une seule fois ; sur srv-1, dans un service transitoire
# qui prend le même utilisateur dynamique et le même répertoire d'état que reader-hub.service) :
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
# Retour arrière (vers la tranche Readeck seule) : revenir sur le commit nixos-config en entier,
# pour que le binaire et sa config reviennent ensemble (le binaire de la tranche 1 refuse les
# champs `miniflux`, `max_count` et `public_url`). Avant de déployer ce revert : arrêter
# reader-hub-poll.timer, reader-hub-poll.service et reader-hub.service, puis remettre
# /var/lib/private/reader-hub/reader-hub.db.slice1 (copie prise avant le déploiement) à la place
# de reader-hub.db, en supprimant reader-hub.db-wal et reader-hub.db-shm. Cela perd la
# progression des liseuses enregistrée depuis le déploiement, documents Readeck compris. Ne pas
# laisser tourner le binaire de la tranche 1 sur la base v2 : il ne refuserait rien, mais
# pousserait vers Readeck les documents Miniflux en attente (son poller ne route pas par source).
# Si la copie est trop ancienne pour être remise, supprimer plutôt les envois Miniflux en attente :
#   DELETE FROM outbound WHERE doc_id IN (SELECT id FROM documents WHERE source = 'miniflux')
#
# Public sur reader-hub.srv-1-pub.augendre.info (joker DNS existant), /api/v1/* et /healthz
# seulement : tout est authentifié par le jeton de la liseuse.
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
      users = [
        {
          id = "gaugendre";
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
          libraries = [
            {
              id = "readeck";
              name = "Readeck";
              sources = [ "readeck" ];
              status = "not_read";
              sort = [
                {
                  field = "added";
                  desc = true;
                }
              ];
            }
            {
              id = "flux";
              name = "Flux";
              sources = [ "miniflux" ];
              status = "not_read";
              sort = [
                {
                  field = "added";
                  desc = true;
                }
              ];
              max_count = 50;
            }
          ];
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
    };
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
}
