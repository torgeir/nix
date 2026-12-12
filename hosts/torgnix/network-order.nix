{ config, lib, ... }:

# The scripted network-addresses-<iface> services are not ordered against
# network.target. Network mounts (cifs etc.) are ordered after network.target,
# so on shutdown systemd removed the addresses in parallel with unmounting the
# shares, which then couldn't reach the server and hung until the 90s stop
# timeout. Ordering every interface's address setup before network.target
# makes anything after network.target stop first, while the network is up.
{
  systemd.services = lib.mapAttrs' (
    name: _: lib.nameValuePair "network-addresses-${name}" { before = [ "network.target" ]; }
  ) config.networking.interfaces;
}
