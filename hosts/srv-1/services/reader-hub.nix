# reader-hub : serveur de synchro des liseuses (Kobo, Xteink X4/CrossPoint) avec Readeck, tranche
# Readeck seule. Code : Crocmagnon/reader-hub (flake, paquet `reader-hub`).
#
# Deux unités, un même état (SQLite + EPUB dans /var/lib/private/reader-hub, DynamicUser,
# sauvegardé par restic avec /var/lib/private) :
#   - reader-hub.service      `serve`, écoute 127.0.0.1:8020 derrière Caddy ;
#   - reader-hub-poll.service `poll`, oneshot lancé chaque minute par un timer, lit Readeck
#     (jeton agenix reader-hub-readeck-gaugendre, donné via LoadCredential) et envoie les
#     changements des liseuses. Sonde healthchecks `reader-hub` (le slug est créé au premier
#     ping `start?create=1`, voir healthchecks.nix ; période et délai de grâce à régler à la main).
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
    description = "reader-hub (interrogation de Readeck)";
    restartIfChanged = false;
    wants = [
      "network-online.target"
      "healthchecks@reader-hub:start.service"
    ];
    # Ordre seulement : attendre Readeck quand tout démarre ensemble (boot), sans le démarrer.
    after = [
      "network-online.target"
      "readeck.service"
    ];
    onSuccess = [ "healthchecks@reader-hub:success.service" ];
    onFailure = [ "healthchecks@reader-hub:failure.service" ];
    environment.READER_HUB_CONFIG = configFile;
    serviceConfig = common // {
      Type = "oneshot";
      ExecStart = "${pkgs.reader-hub}/bin/reader-hub poll";
      LoadCredential = "readeck-gaugendre:${config.age.secrets."reader-hub-readeck-gaugendre".path}";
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
