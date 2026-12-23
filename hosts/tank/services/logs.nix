{
  config,
  lib,
  ...
}:

# Logs from every service in one place, read in grafana. Plain services,
# no containers, as their own users with the modules' sandboxes.
#
# Everything on tank already logs to journald, the rootless containers too
# (log-driver journald, the lines land in the system journal with
# _SYSTEMD_UNIT=podman-<name>.service and CONTAINER_NAME=<name>). Vector
# reads that one journal, gives each line a service and a level, and sends
# it to loki. Grafana asks loki, as it asks prometheus.
#
# Loki keeps 30 days, the journal itself still has the longer history.
# The data is next to prometheus, in the metrics dataset.
let
  metrics = "/fast/metrics";
  localhost = "127.0.0.1";
  lokiPort = 3100;
  loki = "http://${localhost}:${toString lokiPort}";
  lokiDir = "${metrics}/loki";
in
{
  systemd.tmpfiles.rules = [ "d ${lokiDir} 0700 loki loki -" ];

  systemd.services.loki = {
    # don't start and fill the root disk when the pool isn't there
    unitConfig.RequiresMountsFor = lokiDir;
  };

  services.loki = {
    enable = true;
    dataDir = lokiDir;
    configuration = {
      auth_enabled = false;
      analytics.reporting_enabled = false;
      server = {
        http_listen_address = localhost;
        http_listen_port = lokiPort;
        grpc_listen_address = localhost;
        grpc_listen_port = 9096;
        log_level = "warn";
      };
      # the parts of loki talk to each other over grpc, on loopback only.
      # Left out, they give each other eno1's address and queries hang.
      frontend.address = localhost;
      common = {
        instance_addr = localhost;
        path_prefix = lokiDir;
        replication_factor = 1;
        ring = {
          instance_addr = localhost;
          kvstore.store = "inmemory";
        };
        storage.filesystem = {
          chunks_directory = "${lokiDir}/chunks";
          rules_directory = "${lokiDir}/rules";
        };
      };
      schema_config.configs = [
        {
          from = "2026-12-01";
          store = "tsdb";
          object_store = "filesystem";
          schema = "v13";
          index = {
            prefix = "index_";
            period = "24h";
          };
        }
      ];
      limits_config.retention_period = "30d";
      compactor = {
        working_directory = "${lokiDir}/compactor";
        retention_enabled = true;
        delete_request_store = "filesystem";
      };
    };
  };

  services.vector = {
    enable = true;
    # the systemd-journal group, which can read the whole journal
    journaldAccess = true;
    settings = {
      sources.journal = {
        type = "journald";
        # its own lines would come back in, once for each one sent
        exclude_units = [ "vector.service" ];
        # the first start begins now, not at boot, loki refuses lines
        # older than a week. Later starts go on from where it stopped.
        since_now = true;
      };

      transforms.service = {
        type = "remap";
        inputs = [ "journal" ];
        source = ''
          # containers like home assistant color their lines, the journal
          # then keeps them as bytes, with the newline at the end
          message = strip_ansi_escape_codes(to_string(.message) ?? "")
          message = replace(message, r'\r?\n$', "")

          unit = to_string(._SYSTEMD_UNIT) ?? ""
          service = if exists(.CONTAINER_NAME) {
            to_string(.CONTAINER_NAME) ?? "container"
          } else if unit == "" {
            to_string(.SYSLOG_IDENTIFIER) ?? "kernel"
          } else {
            # one name for every ssh login, not a new one each time
            replace(replace(unit, r'^session-\d+\.scope$', "session"), r'\.(service|scope)$', "")
          }

          # the level the line names itself, the journal's priority is only
          # stdout or stderr for the containers. Tried in turn:
          #
          #   level=error, "level":"INFO"    logfmt and json
          #   ... ERROR (, LOG:, INFO ...    a word in capitals early on
          #   [error]                        nginx
          #   s6-rc: info: ...               s6 in the containers
          words = {
            "emerg": "emergency", "emergency": "emergency", "alert": "alert",
            "crit": "critical", "critical": "critical", "fatal": "critical", "panic": "critical",
            "err": "error", "error": "error", "warn": "warning", "warning": "warning",
            "notice": "notice", "info": "info", "log": "info", "debug": "debug", "trace": "debug",
          }
          head = truncate(message, 100)
          level = null
          m, err = parse_regex(message, r'\blevel"?\s*[=:]\s*"?(?P<l>[A-Za-z]+)')
          if err == null {
            level = get(words, [downcase(string!(m.l))]) ?? null
          }
          if level == null {
            m, err = parse_regex(head, r'(?:^|[\s\[\]])(?P<l>EMERG|ALERT|CRITICAL|CRIT|FATAL|PANIC|ERROR|WARNING|WARN|NOTICE|INFO|LOG|DEBUG|TRACE)\b')
            if err == null {
              level = get(words, [downcase(string!(m.l))]) ?? null
            }
          }
          if level == null {
            m, err = parse_regex(head, r'\[(?P<l>emerg|alert|crit|error|warn|notice|info|debug)\]')
            if err == null {
              level = get(words, [string!(m.l)]) ?? null
            }
          }
          if level == null {
            m, err = parse_regex(head, r'^\S+: (?P<l>info|warning|error|fatal): ')
            if err == null {
              level = get(words, [string!(m.l)]) ?? null
            }
          }
          if level == null {
            levels = ["emergency", "alert", "critical", "error", "warning", "notice", "info", "debug"]
            level = get(levels, [to_int(.PRIORITY) ?? 6]) ?? "info"
          }

          # the session bus finds systemd's service files twice, through
          # XDG_DATA_DIRS and through the system path, and says so as an
          # error at every login. Harmless, so not an error here.
          if (to_string(.SYSLOG_IDENTIFIER) ?? "") == "dbus-broker-launch" && starts_with(message, "Ignoring duplicate name ") {
            level = "info"
          }

          . = {
            "timestamp": .timestamp,
            "message": message,
            "service": service,
            "level": level,
            "host": .host,
            "unit": unit,
            "uid": to_string(._UID) ?? "",
          }
        '';
      };

      sinks.loki = {
        type = "loki";
        inputs = [ "service" ];
        endpoint = loki;
        # few labels, each combination is a stream of its own in loki
        labels = {
          service = "{{ service }}";
          level = "{{ level }}";
          host = "{{ host }}";
        };
        # searchable, but not a stream each
        structured_metadata = {
          unit = "{{ unit }}";
          uid = "{{ uid }}";
        };
        remove_label_fields = true;
        remove_structured_metadata_fields = true;
        encoding.codec = "text";
      };
    };
  };

  systemd.services.vector = {
    after = [ "loki.service" ];
    wants = [ "loki.service" ];
  };

  services.grafana.provision.datasources.settings.datasources =
    lib.mkIf config.services.grafana.enable
      [
        {
          name = "Loki";
          type = "loki";
          uid = "loki";
          url = loki;
        }
      ];
}
