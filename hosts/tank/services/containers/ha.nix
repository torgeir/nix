{
  config,
  lib,
  pkgs,
  ...
}:

# Home Assistant, rootless as rootless-ha (n = 5). The image runs as root
# inside, which maps to rootless-ha on the host, so the config dir is owned by
# it. Edit the config as yourself with
#
#   sudoedit -u rootless-ha /fast/shared/apps/homeassistant/configuration.yaml
#
# and restart it with `sudo systemctl restart podman-ha`. The automation that
# pushes the status page alerts is in automations-home.yaml next to it, out of
# reach of the automation editor.
#
# The old config in /home/torgeir/homeassistant/data is no longer used.
let
  user = "rootless-ha";
  data = "/fast/shared/apps/homeassistant";
  # sonoff zigbee 3.0 dongle plus, the stable name for /dev/ttyUSB0
  zigbee = "/dev/serial/by-id/usb-Silicon_Labs_Sonoff_Zigbee_3.0_USB_Dongle_Plus_0001-if00-port0";

  # login through authelia, read through before it was pinned. Upgrade by
  # reading the new version too, then bumping it here.
  oidcAuth = pkgs.fetchzip {
    # the release, not the tag, it has the built style.css too
    url = "https://github.com/christiaangoossens/hass-oidc-auth/releases/download/v1.4.0/hass-oidc-auth.zip";
    stripRoot = false;
    hash = "sha256-+t0U+X9gtHw4vuBY5ZccKU3Z+j/Kgqsr5XhTgk5hE7E=";
  };
in
{
  imports = [ (import ../../../common/rootless.nix "ha" 5) ];

  # the zigbee dongle is root:dialout 660
  users.users.${user}.extraGroups = [ "dialout" ];

  systemd.tmpfiles.rules = [
    "d ${data} 0750 ${user} ${user} -"
  ];

  virtualisation.oci-containers.containers."ha" = {
    # pinned, upgrade by bumping it here
    image = "ghcr.io/home-assistant/home-assistant:2026.12.2";
    environment = {
      "TZ" = "Europe/Oslo";
    };
    volumes = [
      "/etc/localtime:/etc/localtime:ro"
      "${data}:/config"
      # the webhook id the status page pushes alerts to, read with
      # !include by the automation in automations-home.yaml
      "${config.age.secrets.home-webhook.path}:/secrets/home-webhook:ro"
      # read only, so hacs or the ui can't swap it for another version.
      # joserfc and aiofiles, which it needs, are in the image already.
      "${oidcAuth}:/config/custom_components/auth_oidc:ro"
    ];
    # zha has /dev/ttyUSB0 stored as its path, keep it inside
    devices = [ "${zigbee}:/dev/ttyUSB0" ];
    log-driver = "journald";
    extraOptions = [
      # host network for discovery (mdns, ssdp) and the homekit bridge
      "--network=host"
      # keep rootless-ha's dialout group, so the dongle can be opened
      "--group-add=keep-groups"
    ];
  };

  # homekit bridge pairing (21064), sonos event callbacks (1400)
  networking.firewall.interfaces.eno1 = {
    allowedTCPPorts = [
      21064
      1400
    ];
    allowedUDPPorts = [ 5353 ];
  };
}
