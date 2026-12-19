{
  virtualisation.oci-containers.containers = {
    test = {
      image = "python:3.15-slim@sha256:5983850b940f437e4bd323858be75fbdcca783d988d0101e4de0b7f4c56d74f5";
      ports = [ "127.0.0.1:9001:8080" ];
      volumes = [
        "${./test_headers.py}:/app/app.py"
      ];
      cmd = [
        "python"
        "/app/app.py"
      ];
    };
  };

  services.caddy.virtualHosts."test.augendre.info".extraConfig = ''
    import common_headers
    import internal
    redir localhost:9001
  '';

}
