{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

let
  automounts = [
    "torgeir"
    "music"
    "delt"
  ];
  homeManagerSessionVars = "/etc/profiles/per-user/$USER/etc/profile.d/hm-session-vars.sh";
in
{

  nixpkgs.overlays = [ (import ./overlay.nix { inherit inputs; }) ];

  imports = [
    inputs.agenix.nixosModules.default

    # ./modules/openrgb.nix
    ./hardware-configuration.nix
    ./realtime-audio.nix
    ./network-order.nix
    ../../modules/_1password.nix
    ../../modules/qmk.nix
    ../../modules/qemu.nix
    ../../modules/noson.nix
    # ../../modules/nginx.nix
    ../../modules/headtracking.nix
    ../../modules/docker-sbx.nix
    ../../modules/bluetooth.nix
    ../../modules/allow-unfree.nix
    ../../modules/yubikey.nix
  ];

  # printer on:  sudo nixos-rebuild test --flake .#torgnix-printer
  # printer off: sudo nixos-rebuild test --flake .#torgnix (or reboot)

  networking.hostName = "torgnix";

  boot.loader.systemd-boot = {
    enable = true;
    # number of generations to keep. each one with a new kernel costs ~80MB
    # on the 512MB /boot, keep it low so it never fills up
    configurationLimit = 3;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # give up on a unit that won't stop after 20s instead of systemd's default
  # 90s, so nothing can hold up a shutdown or reboot for long.
  systemd.settings.Manager.DefaultTimeoutStopSec = "20s";
  systemd.user.settings.Manager.DefaultTimeoutStopSec = "20s";

  # Restrict vfat /boot permissions so bootctl random-seed is not world-readable.
  fileSystems."/boot".options = lib.mkForce [ "umask=0077" ];

  boot.kernelParams = [
    # resolution during boot
    "video=DP-1:1920x1080@60Hz"
    "video=DP-2:1920x1080@60Hz"

    # "cgroup_enable=cpuset"

    # https://web.archive.org/web/20171228022907/https://blog.le-vert.net/?p=24
    # https://askubuntu.com/questions/1272026/acpi-bios-error-bug-could-not-resolve-symbol-sb-pcio-sato-prto-gtf-dssp

    # fix wierd bus size thunderbolt usb pci rescan not able to hotplug?
    # https://forum.level1techs.com/t/asrock-x570-phantom-tb3-itx-and-linux-no-bus-number-available-for-hot-added-bridge/156951/7
    # https://bbs.archlinux.org/viewtopic.php?id=253050
    "pci=assign-busses,hpbussize=0x33,realloc"

    # If the keyboard is dead at the LUKS prompt after a warm reboot again
    # (journalctl -b -k | grep -E "cb10|error -32"), try uncommenting this.
    # Makes the kernel go slower with the Keebio Nyquist during USB setup:
    # g = delay init, n = delay control messages
    # "usbcore.quirks=cb10:5156:gn"
  ];

  # mounts
  # https://discourse.nixos.org/t/systemd-mounts-and-systemd-automounts-options-causing-an-error/13796/5
  boot.supportedFilesystems = [
    "cifs"
  ];

  systemd.mounts = map (mount: {
    description = "Mount ${mount}";
    what = "//tank.wa.gd/${mount}";
    where = "/run/mount/${mount}";
    type = "cifs";
    options = "_netdev,x-systemd.requires=agenix.service,credentials=${
      config.age.secrets."smb-torgeir-credentials".path
    },uid=1000,gid=100,iocharset=utf8,rw,vers=2.0,cache=none";
  }) automounts;

  systemd.automounts = map (mount: {
    description = "Automount /${mount}";
    where = "/run/mount/${mount}";
    wantedBy = [ "multi-user.target" ];
  }) automounts;

  # https://github.com/jakeisnt/nixcfg/blob/main/modules/security.nix#L4

  # # TODO # dummy video device
  # boot.kernelModules = [ "v4l2loopback" ];
  # boot.extraModprobeConfig = ''
  #   options v4l2loopback devices=1 video_nr=100 card_label="GStreamer_to_OBS" exclusive_caps=1
  # '';

  # amd gpu
  boot.initrd.kernelModules = [ "amdgpu" ];
  hardware.graphics.enable = true;
  environment.variables.AMD_VULKAN_ICD = "RADV";
  # leaving the below out performs better than with amdvlk
  # hardware.graphics.extraPackages = with pkgs; [ amdvlk ];

  # wireless
  # networking.wireless.enable = true;
  # networking.networkmanager.enable = true;
  #
  # firewall
  networking.firewall.enable = true;
  networking.firewall.allowedTCPPorts = [
    # 80
    443
    # 7860
    8080
    # 11434
  ];
  networking.firewall.allowedUDPPorts = [ 4242 ];

  # prevent boot wait for dhcp
  networking.dhcpcd.wait = "background";
  networking.useDHCP = lib.mkDefault false;
  # motherboard, 2.5G dongle
  networking.interfaces.enp165s0 = {
    # networking.interfaces.enp173s0f3u3 = {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = "192.168.20.10";
        prefixLength = 24;
      }
    ];
  };
  # dock, 2.5G dongle
  # if all else fails and its the wrong name
  # sudo ip link set enp9s0u1u1 up
  # sudo ifconfig enp9s0u1u1 192.168.50.10 netmask 255.255.255.0
  networking.interfaces.enp9s0u1u2 = {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = "192.168.50.10";
        prefixLength = 24;
      }
    ];
  };
  networking.defaultGateway = "192.168.50.1";
  networking = {
    domain = "wa.gd";
    nameservers = [
      "192.168.50.1"
      "192.168.20.1"
    ];
  };

  environment.systemPackages = with pkgs; [

    zstd

    deno

    nixd
    nixfmt

    cadaver # webdav, emacs
    glib # provide gio which emacs use for /davs:

    zoom-us

    git
    kdePackages.ark
    wget
    unzip
    python3
    p7zip
    pciutils # e.g. lspci
    usbutils # e.g. lsusb
    net-tools # arp
    dig
    cmake
    gnumake
    coreutils
    lm_sensors

    # rx6800xt
    amdgpu_top

    # yubikey bio
    pam_u2f # setup keys: pamu2fcfg > ~/.config/Yubico/u2f_keys
    yubikey-manager # unlock with: ykman fido access verify-pin
    yubioath-flutter # gui to set fingerprints

    tailscale

    clojure
    leiningen

    krita

    # docker rootless
    slirp4netns

    wooz
  ];

  services.tailscale.enable = false;

  # avoid tailscaled derp flap log spam
  systemd.services.tailscaled.serviceConfig = {
    LogRateLimitIntervalSec = "30s";
    LogRateLimitBurst = 5;
  };

  programs.thunar.enable = true;
  programs.thunar.plugins = with pkgs; [
    thunar-archive-plugin
    thunar-volman
  ];
  services.tumbler.enable = true; # thunar thumbnails
  services.gvfs.enable = true; # thunar mount, trash, other functionalities

  # fix missing xdg session vars
  environment.extraInit = ''
    [[ -f ${homeManagerSessionVars} ]] && source ${homeManagerSessionVars}
  '';

  # slack wayland
  # https://nixos.wiki/wiki/Slack
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  hardware.amdgpu.overdrive.ppfeaturemask = "0xffffffff";
  hardware.amdgpu.overdrive.enable = true;

  # add .local/bin/ to front of path
  environment.localBinInPath = true;

  programs = {

    # amd gpu
    # https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/hardware/corectrl.nix
    # https://gitlab.com/corectrl/corectrl/-/wikis/Setup#full-amd-gpu-controls

    corectrl = {
      enable = true;
      package = pkgs.stable.corectrl;
    };
    # svg loader for gdk-pixbuf, swaybar draws a sad face for svg tray icons (corectrl) without it
    gdk-pixbuf.modulePackages = [ pkgs.librsvg ];

    #gamemode.enable = true;
    steam.enable = true;
    steam.extraCompatPackages = [ pkgs.proton-ge-bin ];
    steam.protontricks.enable = true;
  };

  # here, and not home-manager, as my own config is in dotfiles/
  programs.sway = {
    enable = true;
    wrapperFeatures.gtk = true;
  };
  services.dbus.enable = true;
  services.dbus.packages = [ pkgs.rtkit ];

  # sway needs polkit
  security.polkit = {
    enable = true;
    extraConfig = ''
      polkit.addRule(function(action, subject) {
        polkit.log("User " +  subject.user + " is attempting action " + action.id + " from PID " + subject.pid);
      });
    '';
  };
  # silence polkit errors about missing directories
  systemd.tmpfiles.rules = [
    "d /run/polkit-1/rules.d 0755 root root -"
    "d /usr/local/share/polkit-1/rules.d 0755 root root -"
    "d /run/polkit-1/actions 0755 root root -"
    "d /etc/polkit-1/actions 0755 root root -"
    "d /usr/local/share/polkit-1/actions 0755 root root -"
  ];

  # only wheels sudo
  security.sudo = {
    enable = true;
    execWheelOnly = true;
  };

  # audit, https://xeiaso.net/blog/paranoid-nixos-2021-07-18/
  security.auditd.enable = false;
  security.audit.enable = false;
  security.audit.rules = [ "-a exit,always -F arch=b64 -S execve" ];

  # ssh
  services.openssh = {
    enable = false;
    allowSFTP = false;
    settings = {
      passwordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
    extraConfig = ''
      AllowTcpForwarding yes
      X11Forwarding no
      AllowAgentForwarding no
      AllowStreamLocalForwarding no
      AuthenticationMethods publickey
    '';
  };

  # https://github.com/NixOS/nixpkgs/blob/nixos-unstable/nixos/modules/security/pam.nix#L163
  security.pam.u2f = {
    enable = true;
    # don't require both pw and biometrics
    control = "sufficient";
    # send que when to biometric touch
    settings.cue = true;
    # debug to stdout
    #debug = true;
    #interactive = true;
  };

  # auto login torgeir
  # services.getty.autologinUser = lib.mkForce "torgeir";

  # support yubikey for sudo and login
  security.pam.services.torgeir.u2fAuth = true;

  # tty1: username preset to torgeir, still asks for password/yubikey.
  # Other ttys (ctrl+alt+F2..) keep the normal username prompt.
  # asDropin: only override ExecStart, keep the rest of the getty@ template
  systemd.services."getty@tty1".overrideStrategy = "asDropin";
  systemd.services."getty@tty1".serviceConfig.ExecStart = [
    ""
    "${pkgs.util-linux}/bin/agetty --login-program ${pkgs.shadow}/bin/login --issue-file /etc/issue:/etc/issue.d:/run/issue:/run/issue.d --skip-login --login-options '-p -- torgeir' --noclear --keep-baud %I 115200,38400,9600 $TERM"
  ];

  # thunderbolt
  # owc 11-port dock
  services.hardware.bolt.enable = true;

  # save ssds
  services.fstrim.enable = true;

  # containerization
  extraServices.podman.enable = true;
  users.users.torgeir.subUidRanges = [
    {
      startUid = 100000;
      count = 65536;
    }
  ];
  users.users.torgeir.subGidRanges = [
    {
      startGid = 100000;
      count = 65536;
    }
  ];
  # cgroupfs avoids systemd D-Bus dependency; podman defaults to systemd which isn't available rootless on NixOS
  virtualisation.containers.containersConf.settings = {
    engine.cgroup_manager = "cgroupfs";
  };

  # zram instead of swap
  zramSwap = {
    enable = true;
    algorithm = "zstd";
  };

  # moar https://github.com/NixOS/nixos-hardware

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  #
  # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "23.05";

}
