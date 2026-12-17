{ ... }:

# The status app on torgnix. Tank fetches its snapshot and prometheus its
# numbers, the page is on tank.
{
  imports = [ ../../modules/home-status.nix ];

  services.home-status = {
    enable = true;
    smart = true;
    # tank reaches the app and node_exporter, the firewall lets only it in
    listenAddress = "0.0.0.0";
    allowFrom = [ "192.168.20.20" ];
    filesystems = [
      "/"
      "/home"
      "/boot"
      "/backup"
    ];
    interfaces = [
      "enp165s0"
      "enp9s0u1u2"
    ];
  };
}
