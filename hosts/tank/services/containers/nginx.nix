{
  config,
  lib,
  pkgs,
  ...
}:

{
  extraServices.acme-cloudflare = {
    enable = true;
    staging = false;
    environmentFile = config.age.secrets."acme-cloudflare".path;
  };

  networking.firewall.allowedTCPPorts = [
    443
  ];

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;

    virtualHosts = {
      # unknown names end up here instead of in the first vhost, refuse
      # them: tls handshake rejected, plain http closed without reply
      "_" = {
        default = true;
        rejectSSL = true;
        locations."/".return = "444";
      };
      "tank.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/".extraConfig = ''
          add_header Content-Type text/plain;
          return 200 'awyeah!';
        '';
      };
      "ha.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:8123";
          proxyWebsockets = true;
        };
      };
      "hello.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:8080";
          proxyWebsockets = true;
        };
      };
      "rss.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:8093";
        };
      };
      "read.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:8094";
        };
      };
      # caldav, see radicale.nix. No authelia, the clients only do basic
      # auth. Local nets and tailscale only.
      "cal.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        extraConfig = ''
          allow 192.168.20.0/24;
          allow 192.168.40.0/24;
          allow 192.168.50.0/24;
          allow 100.64.0.0/10;
          deny all;
        '';
        locations."/" = {
          proxyPass = "http://127.0.0.1:5232";
        };
      };
      "music.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:4533";
          proxyWebsockets = true;
        };
      };
      "dav.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:8092";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_pass_header Authorization;
            proxy_set_header Authorization $http_authorization;
            # Rewrite Destination header for WebDAV MOVE: Apache receives the
            # external https URL and tries to reach it directly, causing 502.
            # Rewrite it to http://127.0.0.1:8092 so Apache resolves it locally.
            set $fixed_destination $http_destination;
            if ($fixed_destination ~* ^https://dav\.wa\.gd(.*)$) {
              set $fixed_destination http://127.0.0.1:8092$1;
            }
            proxy_set_header Destination $fixed_destination;
          '';
        };
      };
      # not in use for now
      # "ai.wa.gd" = {
      #   useACMEHost = "wa.gd";
      #   forceSSL = true;
      #   locations."/" = {
      #     proxyPass = "http://127.0.0.1:13305";
      #     proxyWebsockets = true;
      #     extraConfig = ''
      #       proxy_buffering off;
      #       proxy_cache off;
      #       proxy_read_timeout 300s;
      #       proxy_send_timeout 300s;
      #       client_max_body_size 100M;
      #     '';
      #   };
      # };
      "immich.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:2283";
          proxyWebsockets = true;
        };
        extraConfig = ''
          proxy_read_timeout 600s;
          proxy_send_timeout 600s;
          send_timeout       600s;
          client_max_body_size 50000M;
        '';
      };
    };
  };

}
