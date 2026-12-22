# Tags unread Readeck bookmarks by theme with Claude, for offline filtering on KoReader.
# See Crocmagnon/readlist-tagger's docs/superpowers/specs/2026-11-21-readeck-support-design.md.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  systemd.timers.readeck-tagger = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "minutely";
      Persistent = true;
    };
  };

  systemd.services.readeck-tagger = {
    restartIfChanged = false;
    wants = [
      "network-online.target"
      "healthchecks@readeck-tagger:start.service"
    ];
    # Ordering only: wait for Readeck when both start together (boot), never start it.
    after = [
      "network-online.target"
      "readeck.service"
    ];
    onSuccess = [ "healthchecks@readeck-tagger:success.service" ];
    onFailure = [ "healthchecks@readeck-tagger:failure.service" ];
    path = [ pkgs.claude-code ];
    # claude writes its config under $HOME: the state directory.
    environment = {
      HOME = "/var/lib/readeck-tagger";
      READECK_URL = "http://localhost:8006";
    };
    serviceConfig = {
      Type = "oneshot";
      # Readeck is "started" a few seconds before it listens (more at boot), so `after` is not
      # enough. Waiting here and not in readeck.service keeps its restart on failure immediate.
      ExecStartPre = "${lib.getExe pkgs.curl} --silent --fail --output /dev/null --max-time 5 --retry 300 --retry-delay 1 --retry-connrefused --retry-max-time 300 http://127.0.0.1:8006/api/info";
      ExecStart = "${pkgs.readeck-tagger}/bin/readeck-tagger";
      DynamicUser = true;
      StateDirectory = "readeck-tagger";
      WorkingDirectory = "/var/lib/readeck-tagger";
      # READECK_TOKEN, CLAUDE_CODE_OAUTH_TOKEN.
      EnvironmentFile = config.age.secrets."readeck-tagger-env".path;
    };
  };
}
