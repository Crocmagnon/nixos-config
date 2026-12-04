# reader-hub : serveur de synchro des liseuses (Kobo, Xteink X4/CrossPoint) avec Readeck,
# Miniflux et BookOrbit (livres, troisième source). Code : Crocmagnon/reader-hub (flake, paquet `reader-hub`).
#
# Deux unités, un même état (SQLite + EPUB dans /var/lib/private/reader-hub, DynamicUser,
# sauvegardé par restic avec /var/lib/private) :
#   - reader-hub.service      `serve`, écoute 127.0.0.1:8020 derrière Caddy ;
#   - reader-hub-poll.service `poll`, oneshot lancé chaque minute par un timer, lit Readeck,
#     Miniflux et BookOrbit (jetons agenix reader-hub-readeck-gaugendre,
#     reader-hub-miniflux-gaugendre et reader-hub-bookorbit-gaugendre, donnés via
#     LoadCredential) et leur envoie les changements des liseuses. Sonde healthchecks
#     `reader-hub` (le slug est créé au premier ping `start?create=1`, voir healthchecks.nix ;
#     période et délai de grâce à régler à la main).
# Le bouton « Interroger maintenant » de l'UI web (page Configuration) lance le même poll dans
# `serve`, pour les sources de l'utilisateur connecté : serve a donc aussi les trois jetons. Un
# verrou (<état>/poll.lock) empêche ce poll et celui du timer de tourner en même temps ; il ne
# pingue pas healthchecks.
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
#     -p LoadCredential=bookorbit-gaugendre:/run/agenix/reader-hub-bookorbit-gaugendre \
#     /run/current-system/sw/bin/reader-hub poll --confirm-deletions
#   sudo systemctl start reader-hub-poll.timer
#
# Groupes de collections (schéma v6) : dans l'UI web, les collections se rangent dans des groupes,
# et un groupe peut générer ses collections (une par étiquette, auteur ou série de ses sources).
# Les livres BookOrbit portent leur série. Un client qui ne connaît pas les groupes voit les
# collections générées à plat.
#
# Retour arrière (vers le schéma v5, sans groupes). La migration v6 ne fait qu'ajouter (des
# colonnes et une table), et le binaire v5 lit et écrit avec des listes de colonnes explicites :
# on garde donc la base.
#   1. sudo systemctl stop reader-hub-poll.timer ; attendre que
#      `systemctl is-active reader-hub-poll.service` ne dise plus active/activating ;
#      sudo systemctl stop reader-hub.service
#   2. Ramener la version du schéma (sinon le binaire v5 refuse la base, « newer than this
#      binary ») :
#      sudo sqlite3 /var/lib/private/reader-hub/reader-hub.db 'UPDATE schema_version SET version = 5'
#      (pas de sqlite3 sur srv-1 : `nix build --no-link --print-out-paths 'nixpkgs#sqlite^bin'`)
#      Les groupes sont alors ignorés. Les collections perdent leurs filtres par auteur et par
#      série, donc s'élargissent, et la prochaine sauvegarde d'une collection par le binaire v5
#      (PutLibraries supprime et réinsère tout) efface pour de bon le groupe et ces filtres de
#      toutes les collections.
#   3. Revenir sur le commit nixos-config en entier (nouvelle PR), puis déployer.
#   4. sudo systemctl start reader-hub.service reader-hub-poll.timer
# Pour revenir ensuite aux groupes sur cette base, remettre d'abord `version = 6` (les colonnes
# et la table de la v6 y sont toujours : rejouer la migration échouerait).
# Dernier recours, si la base elle-même pose problème : remettre
# /var/lib/private/reader-hub/reader-hub.db.slice-groups (copie `.backup` prise juste avant le
# déploiement, schéma en v5) à la place de reader-hub.db, en supprimant reader-hub.db-wal et
# reader-hub.db-shm, avec les unités arrêtées. Cela perd en plus la progression des liseuses
# synchronisée depuis le déploiement.
#
# Statuts en cases à cocher et tri aléatoire (schéma v7) : le statut d'une collection devient un
# masque de bits (1..7) au lieu d'une énumération, et le tri accepte « aléatoire ». La migration
# v7 convertit `libraries.status` et le `$.Status` des modèles de `library_groups.template`
# (anciennes valeurs 0 → tous les statuts, 1 → 3 ; 7 est un masque complet).
#
# Retour arrière (vers le schéma v6) : la conversion est destructive, il faut la défaire.
#   1. Arrêter les unités comme ci-dessus (timer, attendre le poll, puis reader-hub.service).
#   2. Avec sqlite3 (voir plus haut), sur /var/lib/private/reader-hub/reader-hub.db :
#      UPDATE libraries SET status = CASE status WHEN 7 THEN 0 WHEN 3 THEN 1 ELSE 0 END;
#      UPDATE library_groups SET template = json_set(template, '$.Status',
#        CASE json_extract(template, '$.Status') WHEN 7 THEN 0 WHEN 3 THEN 1 ELSE 0 END);
#      UPDATE schema_version SET version = 6;
#      (les statuts autres que « tous » et « non lus » sont perdus, ramenés à 0 ; les collections
#      au tri aléatoire sont à reprendre à la main)
#   3. Revenir sur le commit nixos-config en entier (nouvelle PR), puis déployer.
#   4. sudo systemctl start reader-hub.service reader-hub-poll.timer
# Dernier recours : remettre /var/lib/private/reader-hub/reader-hub.db.slice-status (copie
# `.backup` prise juste avant le déploiement, schéma en v6) à la place de reader-hub.db, en
# supprimant reader-hub.db-wal et reader-hub.db-shm, unités arrêtées (perd la progression des
# liseuses synchronisée depuis le déploiement).
#
# Séries exclues (schéma v8) : une collection, ou le modèle d'un groupe répété, peut exclure des
# séries (« Sauf les séries » dans l'UI web). La migration v8 ajoute seulement la colonne
# `libraries.excluded_series` (défaut '[]') ; les modèles de groupes portent le champ dans leur JSON.
#
# Retour arrière (vers le schéma v7). La migration ne fait qu'ajouter une colonne et le binaire v7
# lit et écrit avec des listes de colonnes explicites : on garde la base.
#   1. Arrêter les unités comme ci-dessus (timer, attendre le poll, puis reader-hub.service).
#   2. sudo sqlite3 /var/lib/private/reader-hub/reader-hub.db 'UPDATE schema_version SET version = 7'
#      (sqlite3 : voir plus haut). Les séries exclues sont alors ignorées, les collections
#      concernées s'élargissent, et la prochaine sauvegarde des collections ou d'un groupe par le
#      binaire v7 les efface pour de bon.
#   3. Revenir sur le commit nixos-config en entier (nouvelle PR), puis déployer.
#   4. sudo systemctl start reader-hub.service reader-hub-poll.timer
# Pour revenir ensuite aux séries exclues sur cette base, remettre d'abord `version = 8` (la
# colonne y est toujours : rejouer la migration échouerait).
# Dernier recours : remettre /var/lib/private/reader-hub/reader-hub.db.excluded-series (copie
# `.backup` prise juste avant le déploiement, schéma en v7) à la place de reader-hub.db, en
# supprimant reader-hub.db-wal et reader-hub.db-shm, unités arrêtées (perd la progression des
# liseuses synchronisée depuis le déploiement).
#
# Import de livres protégés par Adobe (page « Importer un livre » de l'UI web) : un .acsm, ou un
# EPUB/PDF Adobe, est téléchargé (acsmdownloader), débarrassé de sa DRM (adept_remove, de libgourou)
# puis envoyé à BookOrbit avec la clé reader-hub-bookorbit-gaugendre (qui doit avoir
# « Upload books » / library_upload et l'accès en écriture). Une seule activation Adobe pour toute
# l'instance (Adobe ID ga-adobe@, compte ByteBooks depuis la fin de l'Adobe ID en juin 2026),
# secrets reader-hub-adobe-{device,activation,devicesalt}, copie dans Bitwarden.
# Ces secrets ne servent qu'à amorcer la copie de travail /var/lib/private/reader-hub/adobe/ au
# premier démarrage : libgourou écrit dans activation.xml (un serveur de licences par libraire),
# la copie de travail fait donc foi (sauvegardée par restic) et un secret changé est ignoré (le
# binaire le logue). Pour changer d'activation : arrêter reader-hub.service, supprimer
# /var/lib/private/reader-hub/adobe/, redémarrer.
# Nouvelle activation (sur n'importe quelle machine, le dossier ne doit pas exister) :
#   nix shell nixpkgs#libgourou -c adept_activate -r -u <adobe-id> -O ./adept
# Les imports en échec (livre déjà téléchargé) attendent dans /var/lib/private/reader-hub/imports/
# et se relancent depuis la page.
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
      # Mises à jour des liseuses : reader-hub sert de pont vers les releases GitHub, une source par
      # board (X4 Pro : reader-xteink ; Kobo : reader-kobo) ; cache retéléchargeable, hors
      # sauvegarde (CacheDirectory).
      firmware = {
        cache_dir = "/var/cache/reader-hub/firmware";
        x4pro = {
          repo = "Crocmagnon/reader-xteink";
          tag_prefix = "xteink-";
          asset = "reader-xteink-{version}-{board}.bin";
        };
        kobo = {
          repo = "Crocmagnon/reader-kobo";
          tag_prefix = "kobo-";
          asset = "reader-kobo-{version}-{board}.zip";
          max_size = "64MiB";
        };
      };
      # Import de livres protégés par Adobe (page « Importer un livre ») : une activation pour toute
      # l'instance, voir le commentaire en tête.
      adobe = {
        device_file = "adobe-device";
        activation_file = "adobe-activation";
        device_key_file = "adobe-devicesalt";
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
          # 127.0.0.1 et pas localhost : BookOrbit n'écoute qu'en IPv4.
          bookorbit = {
            url = "http://127.0.0.1:8030";
            token_file = "bookorbit-gaugendre";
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
    # acsmdownloader et adept_remove pour l'import de livres protégés par Adobe.
    path = [ pkgs.libgourou ];
    serviceConfig = common // {
      ExecStart = "${pkgs.reader-hub}/bin/reader-hub serve";
      Restart = "on-failure";
      CacheDirectory = "reader-hub";
      LoadCredential = [
        "oidc-client-secret:${config.age.secrets."reader-hub-oidc-client-secret".path}"
        # « Ajouter à Readeck » depuis une liseuse : serve crée le signet pendant la synchro.
        "readeck-gaugendre:${config.age.secrets."reader-hub-readeck-gaugendre".path}"
        # Poll manuel depuis l'UI web (avec les jetons Readeck et BookOrbit).
        "miniflux-gaugendre:${config.age.secrets."reader-hub-miniflux-gaugendre".path}"
        # Import de livres : envoi à BookOrbit et activation Adobe (graine de la copie de travail).
        "bookorbit-gaugendre:${config.age.secrets."reader-hub-bookorbit-gaugendre".path}"
        "adobe-device:${config.age.secrets."reader-hub-adobe-device".path}"
        "adobe-activation:${config.age.secrets."reader-hub-adobe-activation".path}"
        "adobe-devicesalt:${config.age.secrets."reader-hub-adobe-devicesalt".path}"
      ];
    };
    # Le chemin du secret ne change pas avec lui : redémarrer quand son contenu change.
    restartTriggers = [
      (builtins.hashFile "sha256" config.age.secrets."reader-hub-oidc-client-secret".file)
      (builtins.hashFile "sha256" config.age.secrets."reader-hub-readeck-gaugendre".file)
      (builtins.hashFile "sha256" config.age.secrets."reader-hub-miniflux-gaugendre".file)
      (builtins.hashFile "sha256" config.age.secrets."reader-hub-bookorbit-gaugendre".file)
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
    description = "reader-hub (interrogation de Readeck, Miniflux et BookOrbit)";
    restartIfChanged = false;
    wants = [
      "network-online.target"
      "healthchecks@reader-hub:start.service"
    ];
    # Ordre seulement : attendre Readeck, Miniflux et BookOrbit quand tout démarre ensemble (boot), sans les
    # démarrer.
    after = [
      "network-online.target"
      "readeck.service"
      "miniflux.service"
      "bookorbit.service"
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
        "bookorbit-gaugendre:${config.age.secrets."reader-hub-bookorbit-gaugendre".path}"
      ];
    };
  };

  # Public, mais seulement l'API des liseuses et la sonde de santé.
  # Certificat RSA : la liseuse X4 Pro (wolfSSL sans SHA-384) ne valide pas la chaîne ECDSA
  # de Let's Encrypt (YE1, signée en ecdsa-with-SHA384) ; la chaîne RSA mène à ISRG X1.
  services.caddy.virtualHosts."reader-hub.srv-1-pub.augendre.info".extraConfig = ''
    import common_headers
    tls {
      key_type rsa2048
    }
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
