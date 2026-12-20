{
  config,
  lib,
  pkgs,
  ...
}:

# The status page: how tank and torgnix are doing, with links to every
# service.
#
# Tank shows the page. It fetches torgnix' snapshot from its app, and keeps
# the history of both machines in prometheus, which the page draws curves
# from.
let
  torgnix = "192.168.20.10";
  prometheusPort = 9090;
  metrics = "/fast/metrics";

  # the services that get a small link back to the status page in the top
  # left of their pages. nginx adds it to the html on the way out, the
  # services don't know.
  backlinked = [
    "ha.wa.gd"
    "hello.wa.gd"
    "immich.wa.gd"
    "metrics.wa.gd"
    "music.wa.gd"
    "read.wa.gd"
    "rss.wa.gd"
  ];
  backlinkStyle = lib.concatStringsSep ";" [
    "position:fixed"
    "top:4px"
    # clear of the logo or menu button most apps have in the corner
    "left:48px"
    "z-index:2147483647"
    "padding:1px 10px"
    "border-radius:999px"
    "background:rgba(30,30,46,.8)"
    "color:#fff"
    "font:12px/1.6 system-ui,sans-serif"
    "text-decoration:none"
    "opacity:.7"
  ];
  backlink = ''
    # sub_filter can't read compressed html, ask the service for plain
    proxy_set_header Accept-Encoding "";
    # before </head>: the browser then closes head and makes the link the
    # first thing in body, so it is on top even where a strict csp drops
    # the style (read, rss)
    sub_filter '</head>' '<a href="https://home.wa.gd/" style="${backlinkStyle}">&larr; home</a></head>';
    sub_filter_once on;
  '';
in
{
  imports = [ ../../modules/home-status.nix ];

  services.home-status = {
    enable = true;
    zfs = true;
    smart = true;
    lastLinks = [
      "auth"
      "cal"
      "dav"
      "hello"
      "tank"
    ];
    # straight from the services, the vhosts ask for a login first
    icons = {
      home = "http://127.0.0.1:${toString config.services.home-status.port}/static/icon.svg";
      music = "http://127.0.0.1:4533/app/android-chrome-192x192.png";
      metrics = "http://127.0.0.1:${toString config.services.grafana.settings.server.http_port}/public/img/grafana_icon.svg";
    };
    units = [
      "nginx.service"
      "tailscaled.service"
      "zfs-zed.service"
      "smartd.service"
      "prometheus.service"
      "authelia-main.service"
      "grafana.service"
      "loki.service"
      "vector.service"
    ];
    filesystems = [
      "/"
      "/boot"
    ];
    interfaces = [
      "eno1"
      "eno2"
      "tailscale0"
    ];
    peers = [
      {
        name = "torgnix";
        url = "http://${torgnix}:8095";
      }
    ];
    prometheus = "http://127.0.0.1:${toString prometheusPort}/prometheus";
    # each service links to its lines in loki, see logs.nix
    logs.grafana = config.services.grafana.settings.server.root_url;
    # home assistant runs on the host network, the automation that pushes
    # to the phone is in automations-home.yaml in its config
    alerts = {
      webhook = "http://127.0.0.1:8123/api/webhook/";
      webhookIdFile = config.age.secrets.home-webhook.path;
      pageUrl = "https://home.wa.gd";
    };
  };

  # the history of both machines. Runs as its own user, prometheus, no root
  # and no container.
  #
  # the data is on the pool, in a dataset for metrics made by hand with
  #
  #   zfs create -o quota=50G -o atime=off fast/metrics
  #
  # and bound over the state dir, as the module wants it under /var/lib
  systemd.tmpfiles.rules = [ "d ${metrics}/prometheus 0700 prometheus prometheus -" ];
  systemd.services.prometheus = {
    # don't start and fill the root disk when the pool isn't there
    unitConfig.RequiresMountsFor = "${metrics}/prometheus";
    serviceConfig.BindPaths = [
      "${metrics}/prometheus:/var/lib/${config.services.prometheus.stateDir}"
    ];
  };
  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1";
    port = prometheusPort;
    # served under /prometheus/ next to the status page
    webExternalUrl = "https://home.wa.gd/prometheus/";
    retentionTime = "5y";
    globalConfig.scrape_interval = "1m";
    scrapeConfigs =
      let
        # the machine label is what the page's curves ask for
        machines = port: [
          {
            targets = [ "127.0.0.1:${toString port}" ];
            labels.machine = "tank";
          }
          {
            targets = [ "${torgnix}:${toString port}" ];
            labels.machine = "torgnix";
          }
        ];
      in
      [
        {
          job_name = "node";
          static_configs = machines 9100;
        }
        {
          job_name = "home";
          static_configs = machines config.services.home-status.port;
        }
      ];
  };

  services.nginx.virtualHosts =
    lib.genAttrs backlinked (_vhost: {
      locations."/".extraConfig = backlink;
    })
    // {
      "home.wa.gd" = {
        useACMEHost = "wa.gd";
        forceSSL = true;
        # local nets and tailscale only
        extraConfig = ''
          allow 192.168.20.0/24;
          allow 192.168.40.0/24;
          allow 192.168.50.0/24;
          allow 100.64.0.0/10;
          deny all;
        '';
        locations."/".proxyPass = "http://127.0.0.1:${toString config.services.home-status.port}";
        locations."/prometheus/".proxyPass = "http://127.0.0.1:${toString prometheusPort}";
      };
    };
}
