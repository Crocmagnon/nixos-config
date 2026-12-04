{
  services.stirling-pdf = {
    enable = true;
    # TODO(26.11): stirling-pdf 3 (3.2.2 in 26.11) marks its default build unfree (proprietary
    # login and extras). allowUnfree lets it evaluate, but Hydra does not build unfree packages:
    # srv-1 would compile it with gradle. Switch to the MIT build, which is in the cache:
    # `package = pkgs.stirling-pdf-free;` (make the file a `{ pkgs, ... }:` function). It has no built-in login,
    # which changes nothing here: login is disabled below and the vhost is behind the Authelia portal.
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
