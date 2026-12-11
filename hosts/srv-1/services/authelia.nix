# Authelia : une seule connexion (passkey) pour les services internes.
# Conception : dans l'historique git, docs/superpowers/specs/2026-11-24-sso-{authelia,paperless}-design.md
#
# - Portail et fournisseur OIDC sur auth.srv-1.augendre.info, public : un enregistrement DNS
#   explicite prend le pas sur le wildcard *.srv-1 → Tailscale, pour se connecter à Readeck et
#   Miniflux (publics eux aussi) hors tailnet. Les vhosts `import sso` restent sur le tailnet.
# - Clients OIDC : readeck, miniflux, paperless, paperless-app (app Swift, public), reader-hub (UI web, sur le tailnet), bookorbit (tailnet),
#   claude-chef-ui-* (vue web de claude-chef-ui, hors srv-1, un client public par machine). Derrière le portail (`import sso`) : stirling,
#   prowlarr, radarr, sonarr, transmission.
# - Ajouter un utilisateur : éditer authelia-users.age (hash : `authelia crypto hash generate argon2`),
#   puis déployer : Authelia redémarre seul (restartTriggers ci-dessous).
#
# Retirer Authelia (les comptes locaux d'avant n'ont jamais été supprimés ; ceux créés par l'OIDC,
# comme ceux de Claire dans Readeck et Miniflux, n'ont pas de mot de passe connu : en définir un) :
#   1. miniflux.nix : retirer DISABLE_LOCAL_AUTH et les OAUTH2_* dans le MÊME déploiement, et
#      remettre WEBAUTHN = 1 (passkeys Miniflux, toujours en base).
#   2. readeck.nix : retirer `auth.oidc` ET READECK_AUTH_OIDC_PROVIDERS_0_CLIENT_SECRET de
#      readeck-env dans le même déploiement (le secret seul crée un provider incomplet et Readeck
#      refuse de démarrer). Les comptes restent marqués externes (l'UI refuse d'en changer mot de
#      passe, username, email) : `readeck user -u <nom> -detach` les libère.
#      Ne pas redescendre readeck en 0.22 après les migrations 0.23 (pas sûr ; 26.11 a la 0.23.6).
#   3. paperless.nix : retirer les PAPERLESS_* du SSO et le blocage de /admin/login/, et
#      PAPERLESS_SOCIALACCOUNT_PROVIDERS de paperless-env (comptes et mots de passe inchangés).
#   4. servarr.nix : retirer `settings.auth.method = "External"` (le login Forms des *arr revient)
#      et le `header_up Authorization` de Transmission (sa demande de mot de passe revient).
#   5. Retirer les `import sso`, ce fichier (et avec lui le snippet (sso)), son import dans
#      default.nix, le chemin restic, les secrets authelia-* et caddy-transmission-env
#      (agenix-rules.nix, default.nix, EnvironmentFile de caddy.nix), la section SSO de CLAUDE.md.
#   6. Facultatif : rm -rf /var/lib/authelia-main sur srv-1. Rien à faire côté DNS.
#   Mots de passe locaux oubliés : `readeck user -u <nom> -p <mdp>`, `miniflux -reset-password`,
#   `paperless-manage changepassword <nom>`.
{ config, ... }:
let
  secret = name: config.age.secrets."authelia-${name}".path;
  stateDir = "/var/lib/authelia-main";
  port = 9092; # 9091 est pris par le RPC de Transmission
in
{
  services.authelia.instances.main = {
    enable = true;
    secrets = {
      jwtSecretFile = secret "jwt";
      storageEncryptionKeyFile = secret "storage-key";
      oidcHmacSecretFile = secret "oidc-hmac";
      oidcIssuerPrivateKeyFile = secret "oidc-jwk";
    };
    settings = {
      server.address = "tcp://127.0.0.1:${toString port}/";
      log.format = "text";
      # Pas debug (défaut du module) : chaque requête du portail y logue utilisateur, IP et URL.
      log.level = "info";

      authentication_backend = {
        file.path = secret "users";
        # Fichier agenix en lecture seule : on modifie les comptes dans le repo.
        password_change.disable = true;
        password_reset.disable = true;
      };

      webauthn.enable_passkey_login = true;

      # Portail public : limite les essais de mot de passe, par utilisateur seulement. Pas de mode
      # "ip" : iCloud Private Relay fait sortir les iPhone par des IP Cloudflare partagées
      # (2a09:bac2::/32), dont le bannissement bloquait nos propres appareils, même via le tailnet.
      # Lever un bannissement : `authelia storage bans {user,ip} list|revoke` en SSH.
      regulation = {
        modes = [ "user" ];
        max_retries = 3;
        find_time = "10m";
        ban_time = "1h";
      };

      session.cookies = [
        {
          # Pas augendre.info : le cookie partirait vers les sous-domaines hébergés ailleurs.
          domain = "srv-1.augendre.info";
          authelia_url = "https://auth.srv-1.augendre.info";
          remember_me = "1M";
        }
      ];

      storage.local.path = "${stateDir}/db.sqlite3";
      # Pas de serveur mail : les codes de vérification se lisent ici, en SSH.
      notifier.filesystem.filename = "${stateDir}/notification.txt";

      access_control = {
        default_policy = "deny";
        rules = [
          {
            domain = [
              "books.srv-1.augendre.info"
              "pdf.srv-1.augendre.info"
              "prowlarr.srv-1.augendre.info"
              "radarr.srv-1.augendre.info"
              "sonarr.srv-1.augendre.info"
              "transmission.srv-1.augendre.info"
            ];
            policy = "one_factor";
            subject = "group:admins";
          }
          {
            # Sans aucune règle two_factor, Authelia masque l'enregistrement des passkeys.
            # Ce domaine ne sert à rien d'autre (rien n'y répond).
            domain = "enable-passkeys.srv-1.augendre.info";
            policy = "two_factor";
          }
        ];
      };

      identity_providers.oidc = {
        # Clients OIDC (Readeck, Miniflux, Paperless) : ouverts au groupe famille (Claire). Readeck et
        # Miniflux lui créent un compte à sa première connexion. Le portail exige group:admins.
        authorization_policies = {
          # claude-chef-ui : la vue web montre les sessions Claude Code et leurs transcripts.
          # two_factor : une passkey seule n'est qu'un facteur, Authelia demande aussi le mot de passe.
          admins_seulement = {
            default_policy = "deny";
            rules = [
              {
                policy = "two_factor";
                subject = [ "group:admins" ];
              }
            ];
          };
          admins_et_famille = {
            default_policy = "deny";
            rules = [
              {
                policy = "one_factor";
                subject = [
                  "group:admins"
                  "group:famille"
                ];
              }
            ];
          };
        };
        clients = [
          {
            client_id = "readeck";
            client_name = "Readeck";
            client_secret = "$pbkdf2-sha512$310000$E/1jGuUBjdUidFoQcRqf4Q$vrrGGVANn1li9EqUvEK/MZNmduRROxjoqDp0nwe7GngLRz.HTjz.59MCuKjRkyhcliTrgTq5CpzMbEpEuYyVkQ";
            authorization_policy = "admins_et_famille";
            consent_mode = "implicit"; # nos propres apps : pas d'écran de consentement
            redirect_uris = [ "https://readeck.augendre.info/login/oidc" ];
            scopes = [
              "openid"
              "email"
              "profile"
              "groups"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "client_secret_basic";
          }
          {
            client_id = "miniflux";
            client_name = "Miniflux";
            client_secret = "$pbkdf2-sha512$310000$myTRgc3WbJCoTid5Afv9qQ$xVgyegwRRAzAPtzI6eyr0dMdId2DhsB8VLF7TMXDB2hgnhdbniK6ONb8OZ1hR/j0jYYSCZcTkhGDps8Fc1pnsg";
            authorization_policy = "admins_et_famille";
            consent_mode = "implicit"; # nos propres apps : pas d'écran de consentement
            redirect_uris = [ "https://reader.augendre.info/oauth2/oidc/callback" ];
            scopes = [
              "openid"
              "email"
              "profile"
            ];
            token_endpoint_auth_method = "client_secret_basic";
          }
          {
            client_id = "paperless";
            client_name = "Paperless";
            client_secret = "$pbkdf2-sha512$310000$njU3whPMnNU4V5UGSSUkLw$gWhmHruh4Ba41pNdRUtYpnAXFB0fswLh9UdYVCkhX/8P3y88Yg3XL4.ec9r9xEErog//yDJrswmRd4kqRnUvJg";
            authorization_policy = "admins_et_famille";
            consent_mode = "implicit";
            # provider_id "authelia" dans PAPERLESS_SOCIALACCOUNT_PROVIDERS (paperless-env).
            redirect_uris = [ "https://paperless.augendre.info/accounts/oidc/authelia/login/callback/" ];
            scopes = [
              "openid"
              "email"
              "profile"
            ];
            token_endpoint_auth_method = "client_secret_basic";
          }
          {
            # App Swift Paperless (OIDC dès Paperless 3, https://swift-paperless.app/oidc/) : elle exige
            # un client public (pas de secret dans l'app), PKCE, et ce rappel. Client à part pour que
            # le client web « paperless » garde son secret. provider_id « authelia-app » dans
            # PAPERLESS_SOCIALACCOUNT_PROVIDERS (paperless-env) : l'app présente à Paperless le jeton
            # obtenu auprès d'Authelia, qui en vérifie l'audience (client_id) contre ses providers.
            client_id = "paperless-app";
            client_name = "Paperless (app Swift)";
            public = true;
            authorization_policy = "admins_et_famille";
            consent_mode = "implicit";
            redirect_uris = [ "x-paperless://oidc-callback" ];
            scopes = [
              "openid"
              "email"
              "profile"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "none";
          }
          {
            # UI web de reader-hub (tailnet seulement) ; secret : reader-hub-oidc-client-secret.age.
            # Sa propre liste d'utilisateurs (`login`) est la seconde barrière après la politique.
            client_id = "reader-hub";
            client_name = "reader-hub";
            client_secret = "$pbkdf2-sha512$310000$nAvAUCAs0d2UzRmmI1gtIQ$g5lypk.9kvsgdu7uqgIPm5cxnQ6fn9ytO8YsvO04q51w/gQbBot8bdBOarCZDXdurw5VoNYdmxkhhJnYY6fA/g";
            authorization_policy = "admins_et_famille";
            consent_mode = "implicit";
            redirect_uris = [ "https://reader-hub.srv-1.augendre.info/web/auth/callback" ];
            scopes = [
              "openid"
              "profile"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "client_secret_basic";
          }
          {
            # BookOrbit (tailnet seulement) ; secret : bookorbit-oidc-client-secret.age, saisi dans
            # le fournisseur OIDC de BookOrbit (en base). BookOrbit envoie le secret dans le corps
            # de la requête (client_secret_post) et relie la connexion au compte local du même nom
            # (preferred_username).
            client_id = "bookorbit";
            client_name = "BookOrbit";
            client_secret = "$pbkdf2-sha512$310000$SNT5U3Cz3Mkh/NcAjZ3avA$Q0HnsI6X7HrZfZL3.gS13kBL0ThUG6GNFUii5CTo19TKtOnO.KHbhoKIMDX7JMJQeScBAgaxaOQ1RUxt/xkBYQ";
            authorization_policy = "admins_et_famille";
            consent_mode = "implicit";
            redirect_uris = [ "https://bookorbit.srv-1.augendre.info/oauth2-callback" ];
            scopes = [
              "openid"
              "email"
              "profile"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "client_secret_post";
          }
          {
            # Vue web de claude-chef-ui (desktop-gab), hors srv-1 : https://localhost:8743 et
            # `tailscale serve`. Client public : sans secret, PKCE obligatoire. Plan :
            # Crocmagnon/claude-chef-ui, docs/plans/2026-12-05-authelia-oidc.md.
            client_id = "claude-chef-ui-desktop-gab";
            client_name = "claude-chef-ui (desktop-gab)";
            public = true;
            authorization_policy = "admins_seulement";
            consent_mode = "implicit";
            redirect_uris = [
              "https://localhost:8743/auth/callback"
              "https://desktop-gab.taila7a600.ts.net/auth/callback"
            ];
            scopes = [
              "openid"
              "profile"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "none";
          }
          {
            client_id = "claude-chef-ui-framework-gab";
            client_name = "claude-chef-ui (framework-gab)";
            public = true;
            authorization_policy = "admins_seulement";
            consent_mode = "implicit";
            redirect_uris = [
              "https://localhost:8743/auth/callback"
              "https://framework-gab.taila7a600.ts.net/auth/callback"
            ];
            scopes = [
              "openid"
              "profile"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "none";
          }
          {
            # Serveur de dev du bureau, sous un nom à nous (sdev.g4b.ovh, terraform-ovh), port fixe ;
            # localhost:21761 pour un tunnel SSH (ssh -L 21761:127.0.0.1:21761), même port des deux côtés :
            # 8743 est pris sur le poste par sa propre vue web.
            client_id = "claude-chef-ui-bureau";
            client_name = "claude-chef-ui (bureau)";
            public = true;
            authorization_policy = "admins_seulement";
            consent_mode = "implicit";
            redirect_uris = [
              "https://sdev.g4b.ovh:21761/auth/callback"
              "https://localhost:21761/auth/callback"
            ];
            scopes = [
              "openid"
              "profile"
            ];
            require_pkce = true;
            pkce_challenge_method = "S256";
            token_endpoint_auth_method = "none";
          }
        ];
      };
    };
  };

  # Authelia ne relit pas le fichier des utilisateurs, et `file.watch` ne verrait pas le changement :
  # agenix fait pointer /run/agenix vers un nouveau dossier au lieu de réécrire le fichier.
  # Son empreinte (et non son chemin, qui est celui de tout le dépôt) ne change qu'avec lui.
  systemd.services.authelia-main.restartTriggers = [
    (builtins.hashFile "sha256" config.age.secrets."authelia-users".file)
  ];

  # Portail Authelia (`import sso`), en plus de `import internal`. Caddy retire de lui-même
  # les en-têtes Remote-* envoyés par le client avant de copier ceux d'Authelia.
  services.caddy.extraConfig = ''
    (sso) {
      forward_auth 127.0.0.1:${toString port} {
        uri /api/authz/forward-auth
        copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
      }
    }
  '';

  # Public, comme Readeck et Miniflux qui en dépendent pour leur connexion.
  services.caddy.virtualHosts."auth.srv-1.augendre.info".extraConfig = ''
    import common_headers
    reverse_proxy 127.0.0.1:${toString port}
  '';
}
