{
  config,
  lib,
  pkgs,
  ...
}:

# Example of a rootless container, copy this when moving others off root.
#
# - podman.user runs the systemd unit, podman and the container as
#   podman-rootless (hosts/common/podman-user.nix), not root
# - networks are per user, so create them in preStart (runs as that user)
# - host ports must be >= 1024
# - data dirs: container root maps to podman-rootless (uid 1010), container
#   uid N maps to 2000000000 + N - 1, so own dirs to match the image, e.g.
#
#     systemd.tmpfiles.rules = [
#       # image runs as root inside
#       "d /var/lib/hello 0750 podman-rootless podman-rootless -"
#       # image runs as uid 1000 inside -> 2000000000 + 1000 - 1
#       "d /var/lib/hello 0750 2000000999 2000000999 -"
#     ];
#     volumes = [ "/var/lib/hello:/data" ];
{
  virtualisation.oci-containers.containers."hello" = {
    podman.user = "podman-rootless";
    image = "docker.io/traefik/whoami"; # fully qualified, rootless has its own image store
    extraOptions = [ "--network=web" ];
    ports = [ "8080:80" ];
  };

  systemd.services.podman-hello.preStart = ''
    podman network exists web || podman network create web
  '';
}
