# Files the recurring Paperless documents of the inbox by explicit rules (agenix
# paperless-autofile-rules). See https://github.com/Crocmagnon/paperless-autofile.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  systemd.timers.paperless-autofile = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # Never at 01:30 or 02:00: the export and restic stop Paperless then (up to 4 min), which
      # would fail a run in progress. ExecStartPre outlasts the stop for a run that starts during it.
      OnCalendar = "*:2/5";
      Persistent = true;
    };
  };

  systemd.services.paperless-autofile = {
    restartIfChanged = false;
    wants = [ "healthchecks@paperless-autofile:start.service" ];
    # Ordering only: wait for Paperless when both start together (boot), never start it.
    after = [ "paperless-web.service" ];
    onSuccess = [ "healthchecks@paperless-autofile:success.service" ];
    onFailure = [ "healthchecks@paperless-autofile:failure.service" ];
    environment = {
      PAPERLESS_URL = "http://localhost:${toString config.services.paperless.port}";
      PAPERLESS_TOKEN_FILE = "%d/token";
    };
    serviceConfig = {
      Type = "oneshot";
      # Paperless is "started" before it listens, so `after` is not enough.
      ExecStartPre = "${lib.getExe pkgs.curl} --silent --fail --output /dev/null --max-time 5 --retry 300 --retry-delay 1 --retry-connrefused --retry-max-time 300 http://localhost:${toString config.services.paperless.port}/accounts/login/";
      ExecStart = "${lib.getExe' pkgs.paperless-autofile "paperless-autofile"} run -rules %d/rules.toml";
      DynamicUser = true;
      LoadCredential = [
        "token:${config.age.secrets."paperless-autofile-token".path}"
        "rules.toml:${config.age.secrets."paperless-autofile-rules".path}"
      ];
    };
  };
}
