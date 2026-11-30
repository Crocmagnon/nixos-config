{ config, ... }:
let
  servicesToStop = [
    # Paperless
    "paperless-consumer.service"
    "paperless-scheduler.service"
    "paperless-task-queue.service"
    "paperless-web.service"
    # Servarr
    "jellyfin.service"
    "prowlarr.service"
    "sonarr.service"
    "radarr.service"
    "transmission.service"
    # KOSync (SQLite)
    "crosspoint-sync.service"
    # reader-hub (SQLite) : le timer aussi, sinon son prochain déclenchement démarrerait
    # reader-hub-poll, en conflit avec ce job, et arrêterait la sauvegarde.
    "reader-hub.service"
    "reader-hub-poll.service"
    "reader-hub-poll.timer"
    # BookOrbit : fichiers cohérents avec le dump PostgreSQL de la nuit.
    "bookorbit.service"
  ];
in
{
  services.restic.backups = {
    local = {
      initialize = true;
      createWrapper = true;
      environmentFile = config.age.secrets."s3-restic-srv-1-creds".path;
      passwordFile = config.age.secrets."restic-password".path;
      paths = [
        "/var/lib/paperless"
        "/var/lib/radarr"
        "/var/lib/sonarr"
        "/var/lib/prowlarr"
        # prowlarr et readeck (DynamicUser : /var/lib/readeck n'est qu'un lien,
        # restic ne le suit pas). Readeck y stocke le contenu des articles, sa
        # base PostgreSQL est chez OVH.
        "/var/lib/private"
        "/var/lib/transmission"
        "/var/lib/jellyfin"
        # Ancienne bibliothèque calibre-web (service retiré le 30/11/2026, remplacé par BookOrbit) :
        # données gardées et sauvegardées tant que Gabriel n'a pas décidé de les supprimer.
        "/var/lib/calibre-web"
        "/var/lib/authelia-main"
        # BookOrbit : données (APP_DATA_PATH), copie de la bibliothèque, et dump de sa base
        # (postgresqlBackup, bookorbit.nix), fait avant ce job (cf. `after` plus bas).
        "/var/lib/bookorbit"
        "/var/backup/postgresql"
        # "/var/lib/media"
      ];
      repository = "s3:https://s3.sbg.io.cloud.ovh.net/restic-srv-1-gaugendre";
      pruneOpts = [
        # Par défaut forget groupe par host+paths : chaque changement de
        # `paths` laissait l'ancien groupe figé, conservé indéfiniment.
        "--group-by host"
        "--keep-within-daily 7d"
        "--keep-within-weekly 1m"
      ];
      timerConfig = {
        OnCalendar = "02:00";
        Persistent = true;
      };
      progressFps = 0.01; # every 100s

      # Services are stopped via systemd conflicts (see below)

      backupCleanupCommand = ''
        # Restart services after backup. --no-block : ces services sont en conflicts
        # avec ce job, leur démarrage attend donc qu'il soit arrêté ; en attendant ici,
        # le post-stop s'interbloquait jusqu'au timeout (90 s) et le job finissait en échec.
        systemctl start --no-block ${builtins.concatStringsSep " " servicesToStop}
      '';
    };
  };

  # Extend the systemd service to stop conflicting services during backup
  systemd.services.restic-backups-local = {
    conflicts = servicesToStop;
    # Le dump de la base BookOrbit (01:15) doit précéder la sauvegarde, même quand les deux
    # timers rattrapent ensemble une échéance manquée (Persistent, au démarrage).
    after = servicesToStop ++ [ "postgresqlBackup-bookorbit.service" ];
    # Le module lance backup puis `forget --prune` dans la même unité : une
    # seule sonde couvre les deux.
    wants = [ "healthchecks@restic-backup:start.service" ];
    onSuccess = [ "healthchecks@restic-backup:success.service" ];
    onFailure = [ "healthchecks@restic-backup:failure.service" ];
  };

}
