{
  config,
  lib,
  pkgs,
  ...
}:

{
  # answer dns queries from tailnet, to make local domain work

  services.unbound = {
    enable = true;

    settings =
      let
        ip = "100.103.93.10";
        # every nginx vhost, so a new one resolves on the tailnet too
        vhosts = lib.filter (name: name != "_") (lib.attrNames config.services.nginx.virtualHosts);
      in
      {
        server = {
          interface = [
            "127.0.0.1"
            "::1"
            ip
          ];

          access-control = [
            "127.0.0.0/8 allow"
            "::1/128 allow"
            "100.64.0.0/10 allow"
          ];

          # authoritative
          local-zone = [ "\"wa.gd.\" static" ];
          local-data = map (vhost: "\"${vhost}. A ${ip}\"") vhosts;
        };
        # forward unknown other domains
        "forward-zone" = [
          {
            name = ".";
            "forward-addr" = [ "192.168.20.1" ];
          }
        ];
      };
  };
}
