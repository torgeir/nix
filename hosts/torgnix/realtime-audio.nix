{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
{

  # realtime kernel
  #musnix.kernel.realtime = true;
  #musnix.kernel.packages = pkgs.linuxPackages_6_11_rt;
  # torgeir: removed musnix rtirq, postcommandscript does the same better
  #
  # or, latest kernels has realtime audio improvements
  # boot.kernelPackages = pkgs.linuxKernel.packages.linux_zen;
  # is realtime nescessary?

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # make helix native activation happy
  environment.etc.machine-id.source = ./machine-id;
  # Chatgpt suggests this instead
  # # Use systemd.tmpfiles.rules to create the symlink
  # systemd.tmpfiles.rules = [
  #   "L /etc/machine-id - - - - /var/lib/dbus/machine-id"
  # ];

  # # Ensure the /var/lib/dbus/machine-id has the correct content
  # environment.etc."var/lib/dbus/machine-id".text =
  #   builtins.readFile /path/to/your/static/machine-id;

  boot.blacklistedKernelModules = [
    # blacklist pci sound card, use usb arturia audiofuse
    "snd_hda_intel"

    # https://discourse.nixos.org/t/how-to-disable-bluetooth/9483
    # blacklist bluetooth
    # "bluetooth"
    # "btusb"

    # blacklist wifi
    "cfg80211"
  ];

  # minimize latency
  # set SCHED_FIFO and pin all xhci IRQ threads to isolated CPUs 24-27
  boot.postBootCommands = ''
    #!/usr/bin/env bash

    # fix nix paths
    export PATH=/run/current-system/sw/bin/:$PATH

    priority=94
    cpus="24-27"

    for irq in $(cat /proc/interrupts | grep "xhci_hcd" | awk '{gsub(/:/, "", $1); print $1}'); do
      pid=$(pgrep "irq/$irq-")
      [ -z "$pid" ] && continue
      thread=$(ps -p $pid -o comm= 2>/dev/null)
      logger -p user.info "[realtime audio]: setting SCHED_FIFO priority $priority for $thread (pid $pid, irq $irq)"
      chrt -f -p $priority $pid
      echo $cpus > /proc/irq/$irq/smp_affinity_list
      logger -p user.info "[realtime audio]: irq $irq ($thread) now on cpus $(cat /proc/irq/$irq/smp_affinity_list)"
    done
  '';

  # check what is set with
  #   cat /proc/cmdline
  boot.kernelParams = [
    # make threads out of irqs, for preemt_dynamic kernels
    "threadirqs"
    # not needed for rt kernels
    "preempt=full"

    "isolcpus=24-27" # Isolate 4 CPUs for audio IRQs
    "nohz_full=24-27"
    "rcu_nocbs=24-27"
    "irqaffinity=0-23" # Keep other IRQs on otther cpus

    # TODO torgeir
    "usbhid.mousepoll=0" # Reduce USB polling overhead
    "usbcore.autosuspend=-1"
    "printk.devkmsg=on" # Disable message rate limiting
    # TODO torgeir this was not needed, still does not work with vkbdcfg
    #vkb, http://forum.vkb-sim.pro/viewtopic.php?f=25&t=7381&p=61644&hilit=linux#p61644
    #"usbhid.quirks=0x231d:0x012c:0x040,0x231d:0x0125:0x040"
  ];

  # limit swappiness, but really i use zram instead
  boot.kernel.sysctl = {
    "vm.swappiness" = 10;
    # This tells the kernel: "Don't delay USB processing to throttle log messages."
    "kernel.printk_ratelimit" = 0; # Disable printk rate limiting
    "kernel.printk_ratelimit_burst" = 0;

    "vm.dirty_ratio" = 10; # Default 20
    "vm.dirty_background_ratio" = 3; # Default 10
  };

  # disable wifi
  networking.wireless.enable = false;

  # https://gitlab.freedesktop.org/pipewire/pipewire/-/wikis/Performance-tuning
  # https://linuxmusicians.com/viewtopic.php?t=25556
  # https://github.com/chmaha/ArchProAudio
  # https://nixos.wiki/wiki/PipeWire
  #   pw-dump to check pipewire config
  #   systemctl --user status pipewire wireplumber
  #   systemctl --user restart pipewire wireplumber
  services.pipewire = {
    package = pkgs.pipewire;
    enable = true;
    audio.enable = true;
    wireplumber.enable = true;
    alsa.enable = true; # alsa support
    pulse.enable = true; # pipewire pulse emulation
    wireplumber.extraConfig."98-alsa-no-pop" = {
      "monitor.alsa.rules" = [
        {
          matches = [
            { "device.name" = "~alsa_card.usb-Neural_DSP_Quad_Cortex.*"; }
          ];
          actions = {
            update-props = {
              "device.profile" = "pro-audio";
              "api.alsa.rate" = 48000;
              # "api.alsa.period-size" = 1024;
              "api.alsa.period-size" = 128;
              "api.alsa.period-num" = 3;
              "api.alsa.headroom" = 32;
              "api.alsa.disable-mmap" = true;
              "audio.channels" = 8;
              "audio.position" = "AUX0,AUX1,AUX2,AUX3,AUX4,AUX5,AUX6,AUX7";
            };
          };
        }
        {
          matches = [
            { "device.name" = "~alsa_card.usb-ARTURIA_AudioFuse.*"; }
          ];
          actions = {
            update-props = {
              "device.profile" = "pro-audio";
              "api.alsa.rate" = 48000;
              "api.alsa.period-size" = 128;
              "api.alsa.period-num" = 3;
              "api.alsa.headroom" = 32;
            };
          };
        }
        {
          matches = [
            { "node.name" = "~alsa_input.usb-Neural_DSP_Quad_Cortex.*"; }
            { "node.name" = "~alsa_output.usb-Neural_DSP_Quad_Cortex.*"; }
          ];
          actions = {
            update-props = {
              "node.driver" = false;
              "node.pause-on-idle" = false;
              # qc need these 3?
              "api.alsa.disable-mmap" = true;
              "resample.disable" = true;
              "channelmix.disable" = true;
            };
          };
        }
        {
          matches = [
            { "node.name" = "~alsa_input.usb-ARTURIA_AudioFuse.*"; }
            { "node.name" = "~alsa_output.usb-ARTURIA_AudioFuse.*"; }
          ];
          actions = {
            update-props = {
              "node.driver" = true;
              "priority.driver" = 10000;
            };
          };
        }
        {
          # Ableton Move as an audio interface: 44.1k only, its own USB clock,
          # so it follows the AudioFuse and gets resampled. The default
          # 32-frame period overruns constantly (snd_pcm_mmap_commit: Broken pipe).
          # Measured 2026-12-12: 64/64 overruns ~10/min, 256/256 clean for 4+ min (+~4 ms).
          # 128/128 looked like ~1 burst/min at first, but over a longer session the capture
          # side (front:3c) climbed from 5 to ~70 Broken pipe per minute, so 256 it is.
          matches = [
            { "node.name" = "~alsa_input.usb-Ableton_Ableton_Move.*"; }
            { "node.name" = "~alsa_output.usb-Ableton_Ableton_Move.*"; }
          ];
          actions = {
            update-props = {
              "api.alsa.period-size" = 256;
              "api.alsa.period-num" = 3;
              "api.alsa.headroom" = 256;
              "session.suspend-timeout-seconds" = 0;
            };
          };
        }
        {
          # The rule above does not reach the Move's capture side: PipeWire keeps it
          # at 128 x 3 (buffer 384, node.max-latency 192/44100), even after a replug.
          # Any graph quantum above that overruns every cycle, which sounds like a
          # phasey "laser" comb. Firefox (3600/48000) and the Sonos sinks pushed the
          # graph to 2048. Measured 2026-12-13: 2048 ~23 errors/s, 256 ~4-9/s, 128 none.
          # So hold the graph at 128 while the Move's input runs. A global
          # clock.force-quantum (reaper-pw-*) overrides this; keep it <= 128 then.
          matches = [
            { "node.name" = "~alsa_input.usb-Ableton_Ableton_Move.*"; }
          ];
          actions = {
            update-props = {
              "node.force-quantum" = 128;
            };
          };
        }
      ];
    };
  };

  # reach sonos-es
  services.avahi.enable = true;
  # airplay timing exchange ports
  services.pipewire.raopOpenFirewall = true;
  # load pw airplay discovery module
  services.pipewire.extraConfig.pipewire = {
    "50-pipewire-to-airplay" = {
      "context.modules" = [
        {
          name = "libpipewire-module-raop-discover";
          args = { };
        }
      ];
    };
  };
  # RAOP sink volumes are persisted by WirePlumber in ~/.local/state/wireplumber/stream-properties
  # keyed by media.name (e.g. "RAOP to Bedroom"). Set all Sonos sinks at once:
  #   pw-dump | jq -r '.[] | select((.info.props["node.name"] // "") | startswith("raop_sink")) | .id' | xargs -I{} wpctl set-volume {} 0.3

  services.pipewire.extraConfig.pipewire."10-clock" = {
    "context.properties" = {
      "default.clock.quantum" = 128;
      "default.clock.allowed-rates" = [
        44100 # pw to sonos, nescessary
        48000
      ];
    };
  };

  # jack
  #
  # adjust pipewire settings at runtime
  # ~direct monitoring, some pops
  #   pw-metadata -n settings 0 clock.force-quantum 48
  # reasonable latency, few/no pops
  #   pw-metadata -n settings 0 clock.force-quantum 480
  #
  # https://linuxmusicians.com/viewtopic.php?t=26271
  #
  # Remember to
  #   systemctl --user restart pipewire wireplumber
  services.pipewire.extraConfig.jack."override" = {
    # set jack quantum at runtime instead: pw-metadata -n settings 0 clock.force-quantum 128
    # node.force-quantum = 48;  # 0.001s
    # node.force-quantum = 128; # 0.0026s
    # node.force-quantum = 256; # 0.005s
    # node.force-quantum = 480; # 0.01s
  };

  services.pipewire.configPackages = [
    (pkgs.writeTextDir "share/pipewire/pipewire.conf" (
      builtins.replaceStrings [ "rt.prio       = 88" ] [ "rt.prio       = 94" ] (
        builtins.readFile "${pkgs.pipewire}/share/pipewire/pipewire.conf"
      )
    ))
  ];

  # help reaper control cpu latency, when you start it from audio group user
  # control power mgmt from userspace (audio) group
  # https://wiki.linuxaudio.org/wiki/system_configuration#quality_of_service_interface
  #
  # Run "udevadm monitor" and do what you want to monitor, e.g. plug something
  services.udev.extraRules = ''
    # vkb device cfg
    SUBSYSTEM=="usb", ATTRS{idVendor}=="231d", ATTRS{idProduct}=="012c", MODE="0666"
    SUBSYSTEM=="usb", ATTRS{idVendor}=="231d", ATTRS{idProduct}=="0125", MODE="0666"

    DEVPATH=="/devices/virtual/misc/cpu_dma_latency", OWNER="root", GROUP="audio", MODE="0660"

    # set scheduler for nvme
    # cat /sys/block/*/queue/scheduler
    ACTION=="add|change", KERNEL=="nvme[0-9]*", ATTR{queue/scheduler}="none"

    # restart dhcpcd on sleep wake
    ACTION=="remove", SUBSYSTEM=="usb", DRIVERS=="usb", ATTRS{idVendor}=="1c75", ATTRS{idProduct}=="af02", RUN+="${pkgs.systemd}/bin/systemctl --no-block stop dhcpcd.service"
    ACTION=="add", SUBSYSTEM=="usb", DRIVERS=="usb", ATTRS{idVendor}=="1c75", ATTRS{idProduct}=="af02", RUN+="${pkgs.systemd}/bin/systemctl --no-block restart dhcpcd.service"

    # Bring up the Ableton Move's USB network (cdc_ncm, "Ableton Move USB Ethernet").
    # Left DOWN, nothing drains the Move's usb0, Link's UDP send queue there fills
    # within a minute and Link's network thread blocks in send_to(), which stops
    # Move->Schwung (Link Audio) dead. The link only needs to be up; no IP needed.
    ACTION=="add", SUBSYSTEM=="net", ATTRS{idVendor}=="2982", ATTRS{idProduct}=="1959", RUN+="${pkgs.iproute2}/bin/ip link set dev $name up"

    # let audiofuse-cli talk to the arturia audiofuse without sudo
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="1c75", ATTRS{idProduct}=="af02", MODE="0660", GROUP="audio"

    # prevent ps4 touchpad acting as mouse
    # usb
    #ACTION=="add|change", ATTRS{name}=="Sony Interactive Entertainment Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
    # bluetooth
    #ACTION=="add|change", ATTRS{name}=="Wireless Controller Touchpad", ENV{LIBINPUT_IGNORE_DEVICE}="1"
  '';

  # force full perf cpu mode
  # cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
  # obs: corecontrol also controls this
  powerManagement.cpuFreqGovernor = "performance";

  # These settings go well with reaper
  #   Thread priority: Highest (recommended)
  #   Behavior: 8 - Aggressive
  #   Anticipate FX processing [x]
  #   Allow live FX processing off (5950x)
  #
  # enable realtime kit, so that pipewire's realtime priority can be adjusted automatically
  # https://gitlab.freedesktop.org/pipewire/pipewire/-/wikis/Performance-tuning#rtkit
  # rtkit != rtirq
  security.rtkit.enable = true;
  systemd.services.rtkit-daemon.serviceConfig.ExecStart = [
    ""
    # claude raised max-realtime-priority from 88 to 94
    "${pkgs.rtkit}/libexec/rtkit-daemon --scheduling-policy=FIFO --our-realtime-priority=95 --max-realtime-priority=94 --min-nice-level=-19 --rttime-usec-max=2000000 --users-max=100 --processes-per-user-max=1000 --threads-per-user-max=10000 --actions-burst-sec=10 --actions-per-burst-max=1000 --canary-cheep-msec=30000 --canary-watchdog-msec=60000"
  ];

  systemd.user.services.reaper-rt = {
    description = "Set REAPER/yabridge RT priority";
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.writeShellScript "reaper-rt" ''
        while true; do
          # Check if REAPER is running
          if ! ${pkgs.procps}/bin/pgrep -x reaper > /dev/null 2>&1; then
            sleep 30
            continue
          fi

          # REAPER main process
          for p in $(${pkgs.procps}/bin/pgrep -x reaper); do
            if ${pkgs.util-linux}/bin/chrt -f -p 92 $p 2>/dev/null; then
              echo "Set REAPER PID $p to priority 92"
            fi
            if ${pkgs.util-linux}/bin/taskset -cp 24-27 $p 2>/dev/null; then
              echo "Pinned REAPER PID $p to CPUs 24-27"
            fi
          done

          # Yabridge processes
          for p in $(${pkgs.procps}/bin/pgrep -f yabridge-host); do
            if ${pkgs.util-linux}/bin/chrt -f -p 92 $p 2>/dev/null; then
              echo "Set yabridge-host PID $p to priority 92"
            fi
          done

          # Wineserver
          for p in $(${pkgs.procps}/bin/pgrep -x wineserver); do
            if ${pkgs.util-linux}/bin/chrt -f -p 92 $p 2>/dev/null; then
              echo "Set wineserver PID $p to priority 92"
            fi
          done

          sleep 30
        done
      ''}";
      Restart = "always";
      RestartSec = 5;
    };
    wantedBy = [ "default.target" ];
  };

  # logrotate less
  systemd.timers.logrotate.timerConfig = {
    OnCalendar = lib.mkForce "weekly";
    Persistent = true;
  };

  # allow realtime for pipewire and user audio group
  #   memlock:  lock audio buffers in RAM, prevents swap-induced xruns
  #   rtprio:   request SCHED_FIFO threads (rtkit caps this at 94)
  #   nice:     lower nice value for audio processes
  #   nofile:   prevent "too many open files" with heavy plugin loads
  security.pam.loginLimits = [
    {
      domain = "@audio";
      item = "memlock";
      type = "-";
      value = "unlimited";
    }
    {
      domain = "@audio";
      item = "rtprio";
      type = "-";
      value = "98";
    }
    {
      domain = "@audio";
      item = "nice";
      type = "-";
      value = "-11";
    }
    {
      domain = "@audio";
      item = "nofile";
      type = "soft";
      value = "99999";
    }
    {
      domain = "@audio";
      item = "nofile";
      type = "hard";
      value = "99999";
    }
  ];

  environment.systemPackages = with pkgs; [
    perf

    # e.g. audiofuse-cli --set phono=on
    inputs.audiofuse-cli.packages.${pkgs.stdenv.hostPlatform.system}.default

    cpuset

    sysstat # iostat etc
    iotop # e.g. sudo iotop -d 0.1 -a
    lsof # e.g. lsof -p $(pidof wineserver)

    jalv
    lilv # provides tools like lv2ls

    bolliedelayxt-lv2

    # piano
    pkgs.stable.linuxsampler # add lv2 path /run/current-system/sw/lib/lv2/ to reaper, rescan
    qsampler # launch this and add channel, select plugin and the .gig piano file

    (writeScriptBin "reaper-pw" "pw-metadata -n settings 0 clock.force-quantum $1")
    (writeScriptBin "reaper-pw-48" "pw-metadata -n settings 0 clock.force-quantum 48")
    (writeScriptBin "reaper-pw-64" "pw-metadata -n settings 0 clock.force-quantum 64")
    (writeScriptBin "reaper-pw-96" "pw-metadata -n settings 0 clock.force-quantum 96")
    (writeScriptBin "reaper-pw-144" "pw-metadata -n settings 0 clock.force-quantum 144")
    (writeScriptBin "reaper-pw-256" "pw-metadata -n settings 0 clock.force-quantum 256")
    (writeScriptBin "reaper-pw-512" "pw-metadata -n settings 0 clock.force-quantum 512")
  ];
  # https://magazine.odroid.com/article/setting-irq-cpu-affinities-improving-irq-performance-on-the-odroid-xu4/
  # services.irqbalance.enable = true;

  environment.variables = {
    DSSI_PATH = "$HOME/.dssi:$HOME/.nix-profile/lib/dssi:/run/current-system/sw/lib/dssi";
    LADSPA_PATH = "$HOME/.ladspa:$HOME/.nix-profile/lib/ladspa:/run/current-system/sw/lib/ladspa";
    LV2_PATH = "$HOME/.lv2:$HOME/.nix-profile/lib/lv2:/run/current-system/sw/lib/lv2";
    LXVST_PATH = "$HOME/.lxvst:$HOME/.nix-profile/lib/lxvst:/run/current-system/sw/lib/lxvst";
    VST_PATH = "$HOME/.vst:$HOME/.nix-profile/lib/vst:/run/current-system/sw/lib/vst";
  };

}
