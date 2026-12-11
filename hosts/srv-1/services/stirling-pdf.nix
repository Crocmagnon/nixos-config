{ pkgs, ... }:
{
  services.stirling-pdf = {
    enable = true;
    # stirling-pdf 3 marks its default build unfree (proprietary login and extras), which Hydra
    # does not build: srv-1 would compile it with gradle. The MIT build is in the cache. It has
    # no built-in login, which changes nothing here: login is disabled below and the vhost is
    # behind the Authelia portal.
    package = pkgs.stirling-pdf-free;
    environment = {
      # Spring Boot : SERVER_ADDRESS (SERVER_HOST était ignoré, Stirling écoutait sur tout le tailnet
      # sans passer par le portail).
      SERVER_ADDRESS = "127.0.0.1";
      # SERVER_SSL_ENABLED = "false";
      SERVER_PORT = 8004;
      SECURITY_ENABLELOGIN = "false";
      SYSTEM_DEFAULTLOCALE = "fr-FR";
      SYSTEM_MAXFILESIZE = "2000";
    };
  };

  services.caddy.virtualHosts."pdf.srv-1.augendre.info".extraConfig = ''
    import common_headers
    import internal
    import sso
    reverse_proxy localhost:8004
  '';
}
