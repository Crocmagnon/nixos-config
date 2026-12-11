{ config, ... }:
{
  imports = [
    ./paperless-downloader.nix
    ./paperless-hass-sync.nix
  ];

  services.caddy.virtualHosts."paperless.augendre.info".extraConfig = ''
    import common_headers
    import internal
    # Admin Django gardée, mais sans son formulaire de mot de passe : on y entre avec la session
    # ouverte par l'OIDC (PAPERLESS_DISABLE_REGULAR_LOGIN ne couvre pas l'admin).
    @adminLogin path /admin/login /admin/login/*
    respond @adminLogin 403
    reverse_proxy localhost:9002
  '';

  # paperless-ngx 3 (https://docs.paperless-ngx.com/migration-v3/): the database migration was
  # one-way. Notes that still matter:
  # - Barcodes: the engine is zxing-cpp (pyzbar in v2).
  # - OIDC (Authelia): v3 may fail the callback with `invalid_client` unless the provider sets
  #   `token_auth_method`; set in paperless-env (client_secret_post, with an empty secret: public
  #   client).
  # - The Swift Paperless app logs in through OIDC (https://swift-paperless.app/oidc/).
  # - Search is Tantivy: a bare term no longer matches notes or custom fields (use notes.note: /
  #   custom_fields.value:).
  # - Allauth computes the client IP differently: if login returns 403 behind Caddy, set
  #   PAPERLESS_TRUSTED_PROXIES = "127.0.0.1" (and PAPERLESS_ALLAUTH_TRUSTED_PROXY_COUNT = 1).
  # - The scheduler's ExecStartPre runs `migrate` then the full Tantivy reindex, under systemd's
  #   default 90 s start timeout: past it, the reindex is killed and restarted from scratch.

  # agenix déchiffre paperless-env toujours au même chemin : sans ce hash, un changement du seul
  # secret (provider OIDC compris) ne redémarre pas les services qui le gardent chargé.
  # paperless-exporter (minuteur) le relit à chaque passage.
  systemd.services =
    let
      onEnvChange.restartTriggers = [
        (builtins.hashFile "sha256" config.age.secrets."paperless-env".file)
      ];
    in
    {
      paperless-web = onEnvChange;
      paperless-scheduler = onEnvChange // {
        # Reindex after the v3 upgrade (see above). TODO(27.05): the upgrade is long done: remove.
        serviceConfig.TimeoutStartSec = "30min";
      };
      paperless-consumer = onEnvChange;
      paperless-task-queue = onEnvChange;
    };

  services.paperless = {
    enable = true;
    tesseractLanguages = null;
    port = 9002;
    dataDir = "/var/lib/paperless";
    consumptionDirIsPublic = true; # this is required for others to write in
    domain = "paperless.augendre.info";
    exporter = {
      enable = true;
      onCalendar = "01:30";
      settings = {
        # default
        compare-checksums = true;
        delete = true;
        no-color = true;
        no-progress-bar = true;
        # custom
        no-archive = true;
        no-thumbnail = true;
        split-manifest = true;
      };
    };
    environmentFile = config.age.secrets."paperless-env".path;
    settings = {
      PAPERLESS_USE_X_FORWARD_HOST = true;
      PAPERLESS_USE_X_FORWARD_PORT = true;
      PAPERLESS_TIME_ZONE = "Europe/Paris";
      # French OCR. `tesseractLanguages = null` keeps the cached all-languages tesseract instead
      # of building one for "fra".
      PAPERLESS_OCR_LANGUAGE = "fra";
      # The date parser follows the OCR language (fr): set it apart so English dates
      # ("September 25") are still recognised.
      PAPERLESS_DATE_PARSER_LANGUAGES = "fr+en";
      PAPERLESS_CONSUMER_ENABLE_BARCODES = true;
      PAPERLESS_CONSUMER_BARCODE_STRING = "PATCHT";
      # A duplicate (same checksum as an existing document, trash included) is refused and, with
      # this, also removed from the consumption dir instead of lingering there (v2 consumer.py).
      # paperless-ngx 3 imports duplicates by default; this setting keeps refusing and deleting them.
      PAPERLESS_CONSUMER_DELETE_DUPLICATES = true;
      PAPERLESS_TASK_WORKERS = 1;
      PAPERLESS_OCR_USER_ARGS = {
        invalidate_digital_signatures = true;
      };
      PAPERLESS_WEBSERVER_WORKERS = 1;
      PAPERLESS_FILENAME_FORMAT = "{{ created_year }}/{{ correspondent }}/{{ title }}";
      # Dates printed on many documents but never their issue date: births (Gabriel, Claire,
      # Juliette) and job start dates (OVH, Ax'home).
      PAPERLESS_IGNORE_DATES = "1995-10-24,1995-10-16,2025-08-02,2023-04-03,2026-01-05";
      # Connexion OIDC via Authelia (authelia.nix), client public partagé avec l'app Swift. Le provider
      # est dans paperless-env, à côté des autres secrets :
      # PAPERLESS_SOCIALACCOUNT_PROVIDERS='{"openid_connect":{"APPS":[{"provider_id":"authelia",
      #   "name":"Authelia","client_id":"paperless","secret":"","settings":{"server_url":
      #   "https://auth.srv-1.augendre.info","token_auth_method":"client_secret_post",
      #   "oauth_pkce_enabled":true}}]}}'
      # Secret vide : allauth ne l'envoie pas et poste client_id + code_verifier (client public).
      # Rattacher un compte existant : « Mon profil » → connecter Authelia. Pas de création de compte.
      PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
      PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS = false;
      # Login web par mot de passe coupé (comptes rattachés). L'API l'accepte toujours : les apps
      # mobiles, et le secours si Authelia tombe.
      PAPERLESS_DISABLE_REGULAR_LOGIN = true;
      PAPERLESS_REDIRECT_LOGIN_TO_SSO = true;
    };
  };
}
