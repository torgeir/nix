# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:

{

  nixpkgs.overlays = [ (import ./overlay.nix { inherit pkgs inputs; }) ];

  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    ./realtek-interface.nix
    # TEMP disabled
    # ./local-llm.nix
  ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  # ~80MB per kernel on the 500MB /boot, 5 always fits
  boot.loader.systemd-boot.configurationLimit = 5;
  boot.loader.efi.canTouchEfiVariables = true;

  # No onboard HDA codec present; avoid noisy probe errors on boot.
  boot.blacklistedKernelModules = [ "snd_hda_intel" ];

  # Override generated /boot (vfat) permissions so loader random-seed is not world-readable.
  fileSystems."/boot".options = lib.mkForce [ "umask=0077" ];

  networking.hostName = "tank";
  networking.useDHCP = lib.mkDefault false;
  # don't bother waiting, they will come
  networking.dhcpcd.wait = "background";
  # 10G
  networking.interfaces.eno1 = {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = "192.168.20.20";
        prefixLength = 24;
      }
    ];
  };
  # 5G
  networking.interfaces.eno2 = {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = "192.168.50.20";
        prefixLength = 24;
      }
    ];
  };
  networking.defaultGateway = "192.168.20.1";
  networking = {
    domain = "wa.gd";
    nameservers = [
      "192.168.50.1"
      "192.168.20.1"
    ];
  };

  # without this services.unbound (?) setup messes up /etc/resolv.conf
  services.resolved.enable = false;
  networking.resolvconf.enable = false;
  environment.etc."resolv.conf".text = ''
    domain wa.gd
    nameserver 192.168.20.1
    nameserver ::1
    options trust-ad edns0
  '';

  # Select internationalisation properties.
  console = {
    # Provide Terminus fonts explicitly so setfont can find Lat2-Terminus16.
    packages = [ pkgs.terminus_font ];
    font = "Lat2-Terminus16";
    useXkbConfig = true; # use xkb.options in tty.
  };

  # Enable sound.
  # hardware.pulseaudio.enable = true;
  # OR
  # services.pipewire = {
  #   enable = true;
  #   pulse.enable = true;
  # };

  # TODO after more ram
  # zram instead of swap
  zramSwap = {
    enable = true;
    algorithm = "zstd";
  };

  # nix search wget
  environment.systemPackages = with pkgs; [
    net-tools # arp
    inetutils # telnet
    pciutils # lspci
    tcpdump

    unzip
    git
    wget
    neovim

    # temps
    lm_sensors
    smartmontools

    fastfetch
  ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # TEMP disabled
  services.tailscale.enable = false;

  # services.open-webui = {
  #   enable = true;
  #   host = "0.0.0.0";
  #   port = 8080;
  #   openFirewall = true;
  #   environment = {
  #     SCARF_NO_ANALYTICS = "True";
  #     DO_NOT_TRACK = "True";
  #     ANONYMIZED_TELEMETRY = "False";
  #     ENABLE_OLLAMA_API = "False";
  #     OPENAI_API_BASE_URL = "http://127.0.0.1:13305";
  #     OPENAI_API_KEY = "lemonade";
  #   };
  # };

  # Use dbus-broker (migrate via `nixos-rebuild boot` + reboot, not live switch).
  services.dbus.implementation = "broker";

  services.openssh = {
    enable = true;
    ports = [ 24 ];
    settings = {
      AllowUsers = [ "torgeir" ];
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
    # only allow ssh from mgmt (vlan 50) and tailscale, not the lan
    openFirewall = false;
  };
  networking.firewall.interfaces.eno2.allowedTCPPorts = [ 24 ];
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 24 ];

  # sudo accepts a signature from the forwarded ssh agent instead of the
  # password, checked against the root owned /etc/ssh/authorized_keys.d
  security.pam.sshAgentAuth.enable = true;
  security.pam.services.sudo.sshAgentAuth = true;

  networking.firewall.enable = true;
  networking.firewall.allowedTCPPorts = [
    53 # dns lookup from tailscale, this node is dns server
    # 8080
    # 11434
  ];
  networking.firewall.allowedUDPPorts = [
    53 # dns lookup from tailscale
  ];

  # Allow asymmetric routing: traffic arrives on eno1 (VLAN 20), replies via eno2 (VLAN 50)
  networking.firewall.checkReversePath = "loose"; # or false

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  # system.copySystemConfiguration = true;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "24.11"; # Did you read the comment?

}
