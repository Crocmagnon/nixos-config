# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build Commands

```bash
# Deploy: srv-1 fetches the pushed current branch from GitHub and switches itself
mise run srv-1

# Build without switching (dry run; works with the nix from pacman on Arch)
nix build .#nixosConfigurations.srv-1.config.system.build.toplevel --dry-run

# Check flake validity
nix flake check

# Update flake inputs
nix flake update

# Update a single input
nix flake update <input-name>
```

## Secrets Management

Secrets are managed with agenix, in `hosts/srv-1/age` (system-level, decrypted at
boot with the host SSH key).

The directory is named `age/`, not `secrets/`: Claude Code refuses to read
anything under a path segment called `secrets`, which blocked reading the rules
file itself. `.claude/settings.json` denies what actually matters instead --
running `age`/`agenix` and reading `*.age`.

```bash
cd hosts/srv-1/age
agenix -e <secret-name>.age

# After changing recipients
agenix -r
```

`hosts/srv-1/age/default.nix` derives `age.secrets` from `agenix-rules.nix` (the rules file the
agenix CLI discovers; `secrets.nix` is deprecated) by
`mapAttrs'`, so adding a server secret is one rule + one `agenix -e`, no module
edit.

The desktops run Arch: there `agenix` is the fish function `agenix` from the
dotfiles repo (`nix run --inputs-from <this repo> agenix`, nix from pacman), which
forces `-i ~/.config/agenix/identity.txt`: the CLI has no env var or config file
for the identity, and `~/.ssh/id_ed25519` has a passphrase age cannot get from
kwallet. That passphrase-less age key (`age-keygen`; deployed by the dotfiles
repo, git-crypt-encrypted as
`dot_config/private_agenix/encrypted_private_identity.txt`, also in Bitwarden) is
a recipient of the srv-1 store. The SSH keys stay recipients as a fallback
(`agenix -i ~/.ssh/id_ed25519 -e ...` if the age key is lost).

## NixOS Release Upgrades

What to change or check when moving to the next NixOS release is left in comments next to the
affected config, flagged `TODO(<release>)`, e.g. `TODO(27.05)`. Before the upgrade,
`git grep 'TODO(27.05)'` lists them; resolve each and remove its flag. Notes found while
reviewing release notes go there too, not in a separate checklist.

## Merging Changes

Every change goes through a pull request, for traceability, but nobody waits for `pr-build`: it
re-downloads the whole closure and takes a long time. Once the change builds locally (the srv-1
dry build), merge it right away with `gh pr merge <N> --squash --admin` (the repository only
allows squash merges; `--admin` bypasses the required check), then deploy. If it builds locally,
it builds on GitHub. The main session merges, never a subagent it spawned.

## Automatic Updates

- `.github/workflows/update-flake-lock.yml` runs `nix flake update` every Monday at 03:00 UTC and
  pushes it to the fixed branch `update-flake-lock`, opening the PR `flake.lock: update`. If that
  PR is still open, it adds a commit on top of its branch (fix-up commits are kept, never
  force-pushed); otherwise it restarts the branch from `main`. It pushes with the
  `FLAKE_UPDATE_TOKEN` secret (fine-grained PAT, this repo only, Contents + Pull requests
  read/write): what `GITHUB_TOKEN` pushes triggers no workflow, so `pr-build` would not run.
  When the PAT expires, the job fails on authentication: create a new one and
  `gh secret set FLAKE_UPDATE_TOKEN`.
- `.github/workflows/pr-build.yml` runs on every PR to `main` and every push to it. It builds srv-1
  at the PR base and at the PR merged into `main`, then posts a single, edited-in-place comment:
  `dix` between both runtime closures (~5 GiB from the cache; `dix` on unbuilt `.drv` files
  diffs the *build* closure and drowns the signal), or, if the PR does not build, its `error:`
  lines and the end of the log, and the check goes red. The check is required on `main`, hence
  no paths filter (a skipped required check blocks the PR). A base that no longer builds (a
  `withPlugins` hash drifts upstream with no input change) does not fail the check: only the PR
  build does, and the report then has no `dix`.
- Typical red check on the weekly PR: a pinned fixed-output hash that a bump invalidates, e.g.
  `caddy.withPlugins` in `hosts/srv-1/services/caddy.nix` on a caddy bump. Copy the `got:` hash
  from the report into the file and push on `update-flake-lock`; `pr-build` reruns.
- `.github/workflows/auto-fix.yml`: when `pr-build` fails on `update-flake-lock`, Claude
  (`anthropics/claude-code-action`, `CLAUDE_CODE_OAUTH_TOKEN` secret from `claude setup-token`,
  valid one year) gets one attempt at a fix from the `build-log` artifact `pr-build` uploads on
  failure. Two jobs: Claude runs with no write credential (`persist-credentials: false`,
  read-only `GITHUB_TOKEN`). It drafts a first patch from the log without building, then checks
  and iterates with the srv-1 `nix build` (Read/Edit/Glob/Grep plus that exact command, with and
  without `-L`; a Bash prefix rule such as `nix build:*` or `nix eval:*` would allow
  `--expr`/`--option`, i.e. arbitrary code on the runner). Its diff goes out as an artifact, and
  a fresh runner applies it and pushes it with the PAT; `pr-build` then rebuilds and reports.
  **One attempt per bump**: only a PR that, compared with `main`, still changes nothing but
  `flake.lock` gets one, and only on a run's first attempt -- once a fix (Claude's or yours) is
  in, or on a manual re-run, nothing happens. Merging `main` into the branch ("Update branch")
  does not count as a fix. It never merges; the required check stays the gate. To trigger it
  again on the same bump, close and reopen the PR.
- Podman images (`virtualisation.oci-containers`) are pinned as `image = "name:version@sha256:…";`
  and bumped by Renovate (`renovate.json`, regex manager, one grouped `containers` PR every
  Monday). Keep that exact one-line form: Renovate only sees images that match it. Never use a
  floating tag (`latest`, `stable`): `oci-containers` only pulls a missing image, so it would
  never update.
- `hosts/srv-1/auto-upgrade.nix`: `system.autoUpgrade` applies `github:Crocmagnon/nixos-config`
  (`main`, its committed `flake.lock`, never `--update-input`) every night at 04:00–04:30
  Europe/Paris, after a running restic. **Whatever is on `main` reaches production overnight.**
  A branch tried with `mise run srv-1` is replaced by `main` the next night.
- `mise run srv-1` runs `nixos-rebuild` in a transient systemd unit (`nixos-rebuild-manual`) and only
  follows its journal over SSH: a switch that restarts `tailscaled` drops the Tailscale SSH session,
  and when the rebuild ran inside that session it was killed halfway through activation (services
  stopped, never started again). If the connection drops, `ssh srv-1 journalctl -fu nixos-rebuild-manual`.
- Reboots only when kernel, initrd or modules change, and only within 04:00–06:00. The module
  always runs `nixos-rebuild boot` first: outside the window (e.g. restic ran past 06:00) the new
  generation becomes the boot default but is **not activated**, and the unit still succeeds
  ("Outside of configured reboot window, skipping." in the journal, also in the healthchecks
  ping body). The next reboot -- the next in-window night, or any manual or provider reboot --
  applies it. If that happens every night, srv-1 silently stops updating with green pings:
  compare `readlink /run/booted-system/kernel` with `readlink /nix/var/nix/profiles/system/kernel`.
- Reported to healthchecks as `nixos-upgrade` (start/success/failure, like restic). The check is
  created by the first run; its period (1 day) and grace are set by hand in the healthchecks UI.

## Architecture

This is a NixOS flake configuration for a single machine, **srv-1** (server, uses
disko for disk management, agenix for secrets). The former desktops
(framework-gab, desktop-gab) now run Arch and are configured elsewhere.

### Module Hierarchy

**System-level** (`modules/nixos/common/`): base config (nix settings, fish, basic packages, home-manager setup)
- `default.nix` → Entry point, imports `save-disk.nix`, `home-manager.nix`, `users.nix`
- `users.nix` → User definition (gaugendre + root), SSH keys, passwordless sudo
- `home-manager.nix` → HM config for gaugendre + root

**Home-manager** (`modules/home/`):
- `gaugendre/home.nix` → User config (imports `shared/`, `git.nix`)
- `shared/` → Reusable modules for both users (fish, bat, eza, starship, helix, fresh, theme-auto) — imported by both gaugendre and root
- `root/home.nix` → Root user HM config

**Shared helpers** (`lib/`):
- `identity.nix` → Single source of truth for `fullName` / `email`. Imported via `let identity = import .../lib/identity.nix` in git, Caddy ACME, etc.

**Host-specific** (`hosts/srv-1/`):
- `configuration.nix` → Entry point, imports hardware + `modules/nixos/common`
- `network-vars.nix` → Declares `host.network.{ipv6,ipv6gw,interface,tailscaleIp}` options (typed, via `lib.mkOption`). Consumed by `network.nix` and Caddy vhosts as `config.host.network.*`.
- `services/default.nix` → Aggregates all service imports. `configuration.nix` just imports `./services`.

### Key Patterns

- Home-manager is configured via `modules/nixos/common/home-manager.nix` with `useGlobalPkgs = true`
- srv-1 does **not** load `catppuccin.nixosModules.catppuccin` at the NixOS level (only the home-manager module, for gaugendre and root).
- The **terminal** stack does not use the fixed `lib/catppuccin.nix` flavor: it follows the light/dark theme of the terminal the SSH session comes from, at runtime. fish, bat and claude detect it themselves; a fish hook (`__theme_auto`, registered on `--on-variable fish_terminal_color_theme`) drives starship, eza and helix. The shared logic lives in `modules/home/shared/theme-auto.nix`. Each replaced upstream module is switched off individually (`catppuccin.{fish,bat,starship,eza,helix}.enable = false`). `lib/catppuccin.nix` stays `latte` as the fallback whenever the terminal does not answer. Design: git history, `git log -- docs/superpowers/specs/2026-09-18-terminal-theme-auto-switch-design.md`.
- helix needs `editor.true-color = true`: `COLORTERM` is not forwarded over SSH and the `xterm-256color` terminfo does not advertise RGB, so on srv-1 helix silently rejected every Catppuccin theme and fell back to its default one.
- helix's theme name is the constant `catppuccin`; `~/.config/helix/themes/catppuccin.toml` only holds an `inherits` line and is **not** managed by home-manager (a `home.activation` seeds it). `SIGUSR1` makes helix re-read `config.toml` and re-apply the theme *named* there, discarding any runtime `:theme`, which is why the indirection lives in the file rather than the name.
- `calme-{latte,mocha}` (`modules/home/shared/helix-themes/`) are installed but **not** the default — the `theme-auto.nix` hook points at `catppuccin-*`; reach them with `:theme calme-latte`. They are catppuccin reorganised along <https://tonsky.me/blog/syntax-highlighting/>: only strings, constants, comments and the keyword that *introduces* a definition get a colour, everything else falls back to the text colour. They `inherits` the `catppuccin-*` themes — which must therefore stay installed — and override nothing but the syntax section, so UI chrome, markdown markup and diff colours are still catppuccin's. Helix exposes no `@function.definition` capture (no query has one), so a theme cannot tell a definition from a call: `keyword.function` (`fn`, `def`, `lambda`, `func`, closures included) is what marks a definition instead. `class`, `trait`, `impl` and go's `type` sit in the catch-all `@keyword` alongside `pub`/`global`/`as` and are out of reach without patching the queries. In latte the comment background carries the signal rather than the foreground (catppuccin's `yellow` on a pale yellow background would sit at ~2:1 contrast), which also means `cursorline` is hidden on comment lines.
- `overlays/unstable-packages.nix` replaces a fixed list of packages (only claude-code today) by their nixpkgs-unstable version, under their usual `pkgs.<package>` name. To get another one from unstable, add it to that list.
- `flake.nix` uses a local `mkHost` helper to factor common modules (`home-manager`, `unstable-packages` overlay). The host only declares its `extraModules` and `extraOverlays`.

### Caddy Internal Access (srv-1)

To restrict a Caddy virtualHost to internal/Tailscale access, `import internal` in the virtualHost's `extraConfig` is sufficient. The `(internal)` snippet (defined in `hosts/srv-1/services/caddy.nix`) handles both:

1. `bind ${config.host.network.tailscaleIp}` — listen only on the Tailscale interface
2. IP-based access control via `client_ip` matcher (private ranges + Tailscale CGNAT)

Both are required: without `bind`, Caddy still listens on all interfaces even though the IP filter would reject external requests. Both live in the snippet so a vhost cannot import only one half.

### Public vhosts for "internal" services (srv-1)

Services that must be reachable without Tailscale but are not meant to be pretty URLs live under
`*.srv-1-pub.augendre.info` (public wildcard DNS, see terraform-ovh). Publish only the paths the
clients need and answer 404 to the rest (`@x not path …` + `respond @x 404`: `respond` runs before
`handle` here, see `order respond after header`). Example: `reader-hub.nix`.
When the app's own login has no brute-force protection, check the credentials in Caddy instead
(`basic_auth`, bcrypt hash from an agenix env file) and hand the app a fixed identity: see the
public OPDS in `calibre-web.nix` (calibre-web 0.6.26 does not rate-limit OPDS Basic auth).

### SSO (Authelia, srv-1)

`hosts/srv-1/services/authelia.nix` runs Authelia on `auth.srv-1.augendre.info` (portal + OIDC provider). It is **public**, like Readeck and Miniflux that sign in through it: an explicit public DNS record overrides the wildcard `*.srv-1.augendre.info`, which points at srv-1's Tailscale IP for everything else. Password attempts are limited by `regulation`, per user only: per-IP bans hit the shared iCloud Private Relay egress IPs our iPhones go out through (even on the tailnet, since the DNS is public). One passkey logs into every service below. Its header comment holds the removal procedure. Design: git history, `git log -- docs/superpowers/specs/2026-11-24-sso-authelia-design.md` (and `…-sso-paperless-design.md`).

- **Prefer native OIDC** when the app supports it (Readeck, Miniflux, Paperless, reader-hub's web UI, which stays on the tailnet): no portal in front, so mobile apps and API keys keep working. Declare the client in `authelia.nix` with the pbkdf2 *digest* of its secret (safe in this public repo); the plain secret goes in the app's agenix env file. `consent_mode = "implicit"` only for our own apps.
- **claude-chef-ui** (the Claude Code web view) runs off srv-1, on the desktops and on a work dev server (`sdev.g4b.ovh`): one **public** client per machine (`claude-chef-ui-<machine>`, no secret, PKCE required), policy `admins_seulement` (`group:admins` only, not `famille`; `two_factor`: a passkey alone is one factor, so Authelia also asks for the password). It keeps its own rate-limited Basic auth as a fallback when Authelia is unreachable, accepted only locally (`localhost`, or an SSH tunnel to `127.0.0.1`). The work client also declares `https://localhost:21761/auth/callback` for a tunnel `ssh -L 21761:127.0.0.1:21761` (8743 is taken on the desktop by its own web view); that tunnel only works once the work dev server also listens on `127.0.0.1` (`-listen` made repeatable, claude-chef-ui phase B). Until then it leads nowhere, not even the Authelia login: tunnel to `<NAT address>:21761` instead, through which only the Authelia login works (the connection does not come from loopback, so the password alone is refused). Plan: `Crocmagnon/claude-chef-ui`, `docs/plans/2026-12-05-authelia-oidc.md`.
- **Otherwise `import sso`** next to `import internal` puts the vhost behind the portal (`forward_auth`). Add its domain to `access_control.rules`, or Authelia denies it (`default_policy = "deny"`). **Every service behind `import sso` must listen on `127.0.0.1` only**, not just those that trust `Remote-User`: `tailscale0` is a trusted firewall interface, so anything listening on all interfaces is reachable from the whole tailnet without the portal (it happened to the \*arr with `auth.method = "External"`, then to Stirling whose `SERVER_HOST` was ignored). Check with `sudo ss -ltnp` after deploying; Jellyfin has no option for it, an `ExecStartPre` in `servarr.nix` enforces it in `network.xml`. Caddy's `forward_auth` drops a client-sent `Remote-User` by itself; a path left out of the portal does not, so strip it there (`request_header -Remote-User`, see `/opds` in `calibre-web.nix`).
- Groups: `admins` (the owner) reaches everything; `famille` (Claire) only the OIDC apps (Readeck, Miniflux, Paperless), through the `admins_et_famille` authorization policy; Readeck (`provisioning`) and Miniflux (`OAUTH2_USER_CREATION`) create the account on first login, Paperless does not (accounts are linked by hand). Every portal rule requires `group:admins`, so a new user outside `admins` gets nothing until a rule grants it.
- The session cookie is scoped to `srv-1.augendre.info`, not `augendre.info`, so it never reaches subdomains hosted elsewhere. It does reach the `*.srv-1` vhosts that are not behind the portal (Jellyfin, recettes-cabas): accepted risk, a compromised one could replay the session.
- Localhost is now an unauthenticated zone: the \*arr (`External`) and Calibre-web (trusts `Remote-User`) no longer ask anything on `127.0.0.1`, and Caddy's admin API (`:2019`) is open there too. Anything running on srv-1 with host networking reaches them, so keep Miniflux's `FETCHER_ALLOW_PRIVATE_NETWORKS = 0` (every account, Claire's included, could make it fetch local URLs). `INTEGRATION_ALLOW_PRIVATE_NETWORKS` stays on: Miniflux counts the Tailscale range as private and the Readeck integration needs it.
- **Public OIDC apps keep no password login.** Miniflux: `DISABLE_LOCAL_AUTH = 1` (UI and API Basic auth). Readeck has no such option and still accepts the old password of an account linked to OIDC, so Caddy answers 403 to `POST /login` and `/login/mfa*` (`readeck.nix`). Check this before making another OIDC app public.
- Users live in the agenix secret `authelia-users.age` (Authelia cannot write to it: password change/reset are disabled). With no mail server, verification codes are written to `/var/lib/authelia-main/notification.txt` on srv-1.
- The `two_factor` rule on `enable-passkeys.srv-1.augendre.info` is not dead code: without any `two_factor` rule, Authelia hides passkey registration.
