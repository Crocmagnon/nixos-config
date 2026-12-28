let
  # put the machine you want to deploy to here
  systems = {
    srv-1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOYUgVy/1tek8HFNIHmYsmTdisPMDTQI/l1Y8SP7zsxZ";
  };
  # put which users should also be able to decrypt the secret
  users = {
    gaugendre-laptop = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIBZRv1LUKsDbrjGJh051NCu40x9edBpERi68PgSzDW4";
    gaugendre-desktop = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK5cJpHZTB9Sf6vmFAtieZ/8ffzs5Q4m8n9XVfkcZxG/";
    gaugendre-age = "age1el8d8hfa76kta040rhva7u64pfkuc8d6sujttqrq0tf7je0wqetqkz5hd9";
  };
  allUsers = builtins.attrValues users;
in
{
  "ovh-keys.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "miniflux-db.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "ovh-ldp-token.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "readeck-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "readeck-tagger-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "s3-restic-srv-1-creds.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "paperless-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Paperless API token for paperless-autofile; raw token, not an env file.
  "paperless-autofile-token.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Filing rules of paperless-autofile (TOML). They name private correspondents: only copy, never
  # in clear in this public repository.
  "paperless-autofile-rules.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "restic-password.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "downloader-creds-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "recettes-cabas-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "healthchecks-api-key.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "tailscale-auth-key.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "rclone-config.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "transmission-credentials.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "authelia-jwt.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "authelia-storage-key.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "authelia-oidc-hmac.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "authelia-oidc-jwk.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "authelia-users.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "caddy-transmission-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Readeck API token (bookmarks read and write) for reader-hub; raw token, not an env file.
  "reader-hub-readeck-gaugendre.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Miniflux API key (full access: Miniflux has no read-only keys) for reader-hub; raw token.
  "reader-hub-miniflux-gaugendre.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Secret of the reader-hub OIDC client in Authelia (web UI); raw value, its digest is in authelia.nix.
  "reader-hub-oidc-client-secret.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # BookOrbit API key for reader-hub (owner gaugendre, write, library_download, library_upload); raw token.
  "reader-hub-bookorbit-gaugendre.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Adobe/ByteBooks activation of reader-hub's book import (libgourou `adept_activate`, Adobe ID
  # ga-adobe@): device.xml, activation.xml, devicesalt, raw files. Only seed the working copy in
  # /var/lib/private/reader-hub/adobe/ (see reader-hub.nix). Copy in Bitwarden.
  "reader-hub-adobe-device.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "reader-hub-adobe-activation.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  "reader-hub-adobe-devicesalt.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # BookOrbit env file: JWT_SECRET and SETUP_BOOTSTRAP_TOKEN (KEY=value lines).
  "bookorbit-env.age".publicKeys = allUsers ++ [ systems.srv-1 ];
  # Secret of the bookorbit OIDC client in Authelia; raw value, its digest is in authelia.nix.
  # BookOrbit keeps it in its database (OIDC provider set in its admin UI), not in a file.
  "bookorbit-oidc-client-secret.age".publicKeys = allUsers ++ [ systems.srv-1 ];
}
