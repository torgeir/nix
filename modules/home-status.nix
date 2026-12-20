{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

# The status app, pkgs/home, on one machine: what it watches, the smart
# timer and node_exporter. The machine showing the page (tank) adds nginx and
# prometheus itself, see hosts/tank/home.nix.
#
# The app only reads. It runs as a dynamic user, smartctl needs root so a
# timer writes its output for the app to read.
let
  cfg = config.services.home-status;
  inherit (lib) mkOption mkEnableOption types;

  home = pkgs.callPackage ../pkgs/home { };
  smartDir = "/var/lib/home-smart";
  nodeExporterPort = 9100;

  linkType = types.submodule {
    options = {
      name = mkOption { type = types.str; };
      url = mkOption { type = types.str; };
      icon = mkOption {
        type = types.str;
        default = "";
        description = "Image url to use instead of the icon the service has.";
      };
      last = mkOption {
        type = types.bool;
        default = false;
        description = "Put the tile after the others.";
      };
    };
  };

  # one link per nginx vhost, named by its first label
  vhostLinks = map (
    vhost:
    let
      name = lib.head (lib.splitString "." vhost);
    in
    {
      inherit name;
      url = "https://${vhost}/";
      icon = cfg.icons.${name} or "";
      last = lib.elem name cfg.lastLinks;
    }
  ) (lib.filter (name: name != "_") (lib.attrNames config.services.nginx.virtualHosts));

  # names and images only, never anything secret: the page shows all of it
  appConfig = pkgs.writeText "home.json" (
    builtins.toJSON {
      inherit (cfg)
        machine
        zfs
        units
        filesystems
        interfaces
        peers
        ;
      revision = inputs.self.shortRev or inputs.self.dirtyShortRev or "unknown";
      containers = lib.mapAttrsToList (name: container: {
        inherit name;
        inherit (container) image;
      }) config.virtualisation.oci-containers.containers;
      links = lib.optionals config.services.nginx.enable vhostLinks ++ cfg.extraLinks;
      smartDir = if cfg.smart then smartDir else "";
      prometheus = if cfg.prometheus == null then "" else cfg.prometheus;
      alertWebhook = if cfg.alerts.webhook == null then "" else cfg.alerts.webhook;
      pageUrl = cfg.alerts.pageUrl;
      grafana = if cfg.logs.grafana == null then "" else cfg.logs.grafana;
      lokiDatasource = cfg.logs.datasource;
    }
  );

  # tcp ports the machines in allowFrom may reach
  ports = [
    cfg.port
    nodeExporterPort
  ];
in
{
  options.services.home-status = {
    enable = mkEnableOption "the home status app";

    machine = mkOption {
      type = types.str;
      default = config.networking.hostName;
    };
    listenAddress = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "Also used by node_exporter.";
    };
    port = mkOption {
      type = types.port;
      default = 8095;
    };
    zfs = mkOption {
      type = types.bool;
      default = false;
    };
    smart = mkOption {
      type = types.bool;
      default = false;
      description = "Check the disks with smartctl every 30 minutes.";
    };
    units = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Systemd services to show, besides the containers.";
    };
    extraLinks = mkOption {
      type = types.listOf linkType;
      default = [ ];
      description = "Services to link to, besides the nginx vhosts.";
    };
    lastLinks = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Vhost links, by first label, whose tiles go after the others.";
    };
    icons = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Image urls for vhost links, by first label, for services that only show their icon after a login.";
    };
    filesystems = mkOption {
      type = types.listOf types.str;
      default = [ "/" ];
    };
    interfaces = mkOption {
      type = types.listOf types.str;
      default = [ ];
    };
    peers = mkOption {
      type = types.listOf (
        types.submodule {
          options = {
            name = mkOption { type = types.str; };
            url = mkOption { type = types.str; };
          };
        }
      );
      default = [ ];
      description = "Other machines running the app, shown on this page too.";
    };
    prometheus = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Where to fetch the curves from.";
    };
    logs = {
      grafana = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Grafana to link each service's logs to, null for no links.";
      };
      datasource = mkOption {
        type = types.str;
        default = "loki";
        description = "Uid of the loki datasource in that grafana.";
      };
    };
    alerts = {
      webhook = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Home Assistant webhook url without the id, null for no pushing.";
      };
      webhookIdFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "File with the secret webhook id, handed to the app as a credential.";
      };
      pageUrl = mkOption {
        type = types.str;
        default = "";
        description = "Where the page is, the notifications link to it.";
      };
    };
    allowFrom = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Addresses that may reach the app and node_exporter through the firewall.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.home = {
      description = "Status page for the machines at home";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      path = [ config.systemd.package ] ++ lib.optional cfg.zfs config.boot.zfs.package;
      serviceConfig = {
        ExecStart = "${lib.getExe home} -listen ${cfg.listenAddress}:${toString cfg.port} -config ${appConfig} -state /var/lib/home/alerts.json";
        Restart = "on-failure";
        DynamicUser = true;
        # remembers which alerts were pushed
        StateDirectory = "home";
        LoadCredential = lib.optional (
          cfg.alerts.webhookIdFile != null
        ) "webhook:${cfg.alerts.webhookIdFile}";

        # zpool and zfs talk to the kernel through /dev/zfs, nothing else
        DevicePolicy = "closed";
        DeviceAllow = lib.optional cfg.zfs "/dev/zfs rw";
        # unix for systemctl over dbus, inet for the links and peers
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
      };
    };

    systemd.services.home-smart = lib.mkIf cfg.smart {
      description = "Write SMART health of every disk as json for the status page";
      path = [ pkgs.smartmontools ];
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "home-smart";
      };
      script = ''
        for disk in /dev/sd? /dev/nvme?; do
          [ -e "$disk" ] || continue
          out="${smartDir}/$(basename "$disk").json"
          # smartctl exits non-zero on warnings too, they end up in the json
          smartctl -j -a "$disk" > "$out.tmp" || true
          mv "$out.tmp" "$out"
        done
      '';
    };

    systemd.timers.home-smart = lib.mkIf cfg.smart {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "30min";
      };
    };

    services.home-status.units = lib.optional cfg.smart "home-smart.service";

    # load, memory, disk space, network, temperatures and systemd, kept by
    # prometheus. Runs as a dynamic user too.
    services.prometheus.exporters.node = {
      enable = true;
      inherit (cfg) listenAddress;
      port = nodeExporterPort;
      enabledCollectors = [ "systemd" ];
    };

    networking.firewall = lib.mkIf (cfg.allowFrom != [ ]) (
      if config.networking.nftables.enable then
        {
          extraInputRules = ''
            ip saddr { ${lib.concatStringsSep ", " cfg.allowFrom} } tcp dport { ${
              lib.concatMapStringsSep ", " toString ports
            } } accept
          '';
        }
      else
        {
          extraCommands = lib.concatMapStrings (
            from:
            lib.concatMapStrings (port: ''
              iptables -A nixos-fw -p tcp -s ${from} --dport ${toString port} -j nixos-fw-accept
            '') ports
          ) cfg.allowFrom;
        }
    );
  };
}
