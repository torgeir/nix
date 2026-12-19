# The machines dashboard in grafana: tank and torgnix side by side, from
# node_exporter and the status app. Pick one or both at the top. Written
# here so it is the same after every deploy, a copy saved in grafana can be
# changed freely.
let
  datasource = {
    type = "prometheus";
    uid = "prometheus";
  };
  m = ''machine=~"$machine"'';
  # the disks themselves, not partitions, zvols or device mapper
  disks = ''device=~"nvme[0-9]+n[0-9]+|sd[a-z]+"'';
  # the real network cards and tailscale, not the containers' own
  nics = ''device!~"lo|veth.*|podman.*|br-.*|virbr.*|tap.*|docker.*"'';

  # as on the status page: the zfs cache above its minimum is free to take.
  # 0 for a machine without zfs.
  memory = "100 * (1 - (node_memory_MemAvailable_bytes{${m}} + (clamp_min(node_zfs_arc_size{${m}} - node_zfs_arc_c_min, 0) or node_memory_MemTotal_bytes{${m}} * 0)) / node_memory_MemTotal_bytes)";

  target = i: t: {
    refId = builtins.elemAt [ "A" "B" "C" "D" ] i;
    expr = t.expr;
    legendFormat = t.legend or "{{machine}}";
    inherit datasource;
  };

  panel =
    type:
    {
      title,
      targets,
      unit ? "short",
      w ? 12,
      h ? 8,
      min ? null,
      max ? null,
      decimals ? null,
      thresholds ? null,
      mappings ? [ ],
      options ? { },
      custom ? { },
    }:
    {
      inherit
        type
        title
        w
        h
        datasource
        options
        ;
      targets = builtins.genList (i: target i (builtins.elemAt targets i)) (builtins.length targets);
      fieldConfig = {
        defaults = {
          inherit unit mappings custom;
        }
        // (if min == null then { } else { inherit min; })
        // (if max == null then { } else { inherit max; })
        // (if decimals == null then { } else { inherit decimals; })
        // (
          if thresholds == null then
            { }
          else
            {
              color.mode = "thresholds";
              thresholds = {
                mode = "absolute";
                steps = map (s: {
                  color = s.color;
                  value = s.value or null;
                }) thresholds;
              };
            }
        );
        overrides = [ ];
      };
    };

  curve =
    args:
    panel "timeseries" (
      args
      // {
        custom = {
          lineWidth = 1;
          fillOpacity = 10;
          showPoints = "never";
        };
        options = {
          legend = {
            displayMode = "list";
            placement = "bottom";
          };
          tooltip = {
            mode = "multi";
            sort = "desc";
          };
        };
      }
    );

  stat =
    args:
    panel "stat" (
      {
        w = 4;
        h = 4;
        # else grafana's own, red from 80, which uptime always is
        thresholds = [ green ];
      }
      // args
      // {
        options = {
          textMode = "value_and_name";
          colorMode = "background";
          graphMode = "none";
          reduceOptions.calcs = [ "lastNotNull" ];
        };
      }
    );

  green = {
    color = "green";
  };
  at = color: value: { inherit color value; };

  # Places the panels left to right under each row, 24 columns wide.
  layout =
    rows:
    let
      step =
        acc: row:
        let
          header = {
            type = "row";
            title = row.title;
            collapsed = false;
            id = acc.id;
            gridPos = {
              x = 0;
              y = acc.y;
              w = 24;
              h = 1;
            };
            panels = [ ];
          };
          place =
            s: p:
            let
              wrap = s.x + p.w > 24;
              x = if wrap then 0 else s.x;
              y = if wrap then s.y + s.h else s.y;
            in
            {
              x = x + p.w;
              inherit y;
              h = if wrap then p.h else (if p.h > s.h then p.h else s.h);
              id = s.id + 1;
              panels = s.panels ++ [
                (
                  removeAttrs p [
                    "w"
                    "h"
                  ]
                  // {
                    id = s.id;
                    gridPos = {
                      inherit x y;
                      inherit (p) w h;
                    };
                  }
                )
              ];
            };
          placed = builtins.foldl' place {
            x = 0;
            y = acc.y + 1;
            h = 0;
            id = acc.id + 1;
            panels = [ ];
          } row.panels;
        in
        {
          y = placed.y + placed.h;
          id = placed.id;
          panels = acc.panels ++ [ header ] ++ placed.panels;
        };
    in
    (builtins.foldl' step {
      y = 0;
      id = 1;
      panels = [ ];
    } rows).panels;
in
{
  uid = "maskiner";
  title = "Maskiner";
  timezone = "browser";
  refresh = "1m";
  # the cursor and the tooltip in every graph at once
  graphTooltip = 2;
  time = {
    from = "now-24h";
    to = "now";
  };
  schemaVersion = 39;
  templating.list = [
    {
      name = "machine";
      label = "Maskin";
      type = "query";
      inherit datasource;
      query = "label_values(node_uname_info, machine)";
      refresh = 1;
      multi = true;
      includeAll = true;
      current = {
        text = [ "All" ];
        value = [ "$__all" ];
      };
    }
  ];

  panels = layout [
    {
      title = "Nå";
      panels = [
        (stat {
          title = "Oppe i";
          unit = "dtdurations";
          targets = [ { expr = "time() - node_boot_time_seconds{${m}}"; } ];
        })
        (stat {
          title = "CPU";
          unit = "percent";
          decimals = 0;
          thresholds = [
            green
            (at "orange" 70)
            (at "red" 90)
          ];
          targets = [
            {
              expr = ''100 * (1 - avg by (machine) (rate(node_cpu_seconds_total{${m},mode="idle"}[5m])))'';
            }
          ];
        })
        (stat {
          title = "Minne";
          unit = "percent";
          decimals = 0;
          thresholds = [
            green
            (at "orange" 80)
            (at "red" 95)
          ];
          targets = [ { expr = memory; } ];
        })
        (stat {
          title = "Varmest";
          unit = "celsius";
          decimals = 0;
          thresholds = [
            green
            (at "orange" 70)
            (at "red" 85)
          ];
          targets = [ { expr = "max by (machine) (node_hwmon_temp_celsius{${m}})"; } ];
        })
        (stat {
          title = "Feilede tjenester";
          decimals = 0;
          thresholds = [
            green
            (at "red" 1)
          ];
          targets = [
            {
              expr = ''count by (machine) (node_systemd_unit_state{${m},state="failed"} == 1) or count by (machine) (node_uname_info{${m}}) * 0'';
            }
          ];
        })
        (stat {
          title = "Omstart venter";
          thresholds = [
            green
            (at "orange" 1)
          ];
          mappings = [
            {
              type = "value";
              options = {
                "0".text = "nei";
                "1".text = "ja";
              };
            }
          ];
          targets = [ { expr = "home_nixos_reboot_pending{${m}}"; } ];
        })
      ];
    }
    {
      title = "CPU og minne";
      panels = [
        (curve {
          title = "CPU";
          unit = "percent";
          min = 0;
          max = 100;
          targets = [
            {
              expr = ''100 * (1 - avg by (machine) (rate(node_cpu_seconds_total{${m},mode="idle"}[$__rate_interval])))'';
            }
          ];
        })
        (curve {
          title = "Last, 1 og 15 minutter";
          targets = [
            {
              expr = "node_load1{${m}}";
              legend = "{{machine}} 1m";
            }
            {
              expr = "node_load15{${m}}";
              legend = "{{machine}} 15m";
            }
          ];
        })
        (curve {
          title = "Minne i bruk, zfs-cachen over minimum regnet som ledig";
          unit = "percent";
          min = 0;
          max = 100;
          targets = [ { expr = memory; } ];
        })
        (curve {
          title = "ZFS-cache";
          unit = "bytes";
          min = 0;
          targets = [
            {
              expr = "node_zfs_arc_size{${m}}";
              legend = "{{machine}} brukt";
            }
            {
              expr = "node_zfs_arc_c_max{${m}}";
              legend = "{{machine}} maks";
            }
          ];
        })
      ];
    }
    {
      title = "Temperatur";
      panels = [
        (curve {
          title = "Sensorer";
          unit = "celsius";
          targets = [
            {
              expr = ''node_hwmon_temp_celsius{${m},chip!~"thermal.*"} * on (machine, chip) group_left (chip_name) node_hwmon_chip_names'';
              legend = "{{machine}} {{chip_name}} {{sensor}}";
            }
          ];
        })
        (curve {
          title = "Disker, fra smart";
          unit = "celsius";
          targets = [
            {
              expr = "home_disk_temperature_celsius{${m}}";
              legend = "{{machine}} {{disk}}";
            }
          ];
        })
      ];
    }
    {
      title = "Disk";
      panels = [
        (curve {
          title = "Plass brukt";
          unit = "percent";
          min = 0;
          max = 100;
          targets = [
            {
              expr = ''100 * (1 - node_filesystem_avail_bytes{${m},fstype=~"ext4|btrfs|vfat|zfs",mountpoint!~"/nix.*"} / node_filesystem_size_bytes)'';
              legend = "{{machine}} {{mountpoint}}";
            }
          ];
        })
        (curve {
          title = "Lest og skrevet, skrevet under null";
          unit = "Bps";
          targets = [
            {
              expr = "rate(node_disk_read_bytes_total{${m},${disks}}[$__rate_interval])";
              legend = "{{machine}} {{device}} lest";
            }
            {
              expr = "-rate(node_disk_written_bytes_total{${m},${disks}}[$__rate_interval])";
              legend = "{{machine}} {{device}} skrevet";
            }
          ];
        })
        (curve {
          title = "ZFS-pooler og kvoter";
          unit = "percent";
          min = 0;
          max = 100;
          targets = [
            {
              expr = "100 * home_zpool_allocated_bytes{${m}} / home_zpool_size_bytes";
              legend = "{{machine}} {{pool}}";
            }
            {
              expr = "100 * home_dataset_used_bytes{${m}} / (home_dataset_limit_bytes > 0)";
              legend = "{{machine}} {{dataset}}";
            }
          ];
        })
        (curve {
          title = "Slitasje, fra smart";
          unit = "percent";
          min = 0;
          targets = [
            {
              expr = "home_disk_wear_percent{${m}}";
              legend = "{{machine}} {{disk}}";
            }
          ];
        })
      ];
    }
    {
      title = "Nett";
      panels = [
        (curve {
          title = "Inn og ut, ut under null";
          unit = "Bps";
          w = 24;
          targets = [
            {
              expr = "rate(node_network_receive_bytes_total{${m},${nics}}[$__rate_interval])";
              legend = "{{machine}} {{device}} inn";
            }
            {
              expr = "-rate(node_network_transmit_bytes_total{${m},${nics}}[$__rate_interval])";
              legend = "{{machine}} {{device}} ut";
            }
          ];
        })
      ];
    }
  ];
}
