{
  config,
  lib,
  pkgs,
  ...
}:

let
  # sonoff zigbee 3.0 dongle plus, the stable name for /dev/ttyUSB0
  zigbee = "/dev/serial/by-id/usb-Silicon_Labs_Sonoff_Zigbee_3.0_USB_Dongle_Plus_0001-if00-port0";
in
{
  virtualisation.oci-containers.containers."ha" = {
    # pinned, upgrade by bumping it here
    image = "ghcr.io/home-assistant/home-assistant:2026.12.2";
    environment = {
      "TZ" = "Europe/Oslo";
    };
    volumes = [
      "/etc/localtime:/etc/localtime:ro"
      "/home/torgeir/homeassistant/data:/config:rw"
    ];
    # zha has /dev/ttyUSB0 stored as its path, keep it inside
    devices = [ "${zigbee}:/dev/ttyUSB0" ];
    log-driver = "journald";
    # not privileged, only the zigbee dongle is passed in. host network for
    # discovery (mdns, ssdp) and the homekit bridge
    extraOptions = [
      "--network=host"
    ];
  };

  # homekit bridge pairing
  networking.firewall.interfaces.eno1 = {
    allowedTCPPorts = [ 21064 ];
    allowedUDPPorts = [ 5353 ];
  };
}
