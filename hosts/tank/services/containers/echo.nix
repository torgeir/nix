{
  config,
  lib,
  pkgs,
  ...
}:

# Example of a rootless container, copy this when moving others off root.
#
# - rootless.nix runs the systemd unit, podman and the container as a user
#   of its own, rootless-hello, pick an unused n for each container
# - networks are per user, so create them in preStart (runs as that user)
# - fully qualified images, each user has its own image store
# - host ports must be >= 1024
# - data dirs: container root maps to rootless-hello (uid 1100 + n), container
#   uid N maps to 2000000000 + n * 65536 + N - 1, so own dirs to match the
#   image, e.g. for n = 0
#
#     systemd.tmpfiles.rules = [
#       # image runs as root inside
#       "d /var/lib/hello 0750 rootless-hello rootless-hello -"
#       # image runs as uid 1000 inside -> 2000000000 + 0 * 65536 + 1000 - 1
#       "d /var/lib/hello 0750 2000000999 2000000999 -"
#     ];
#     volumes = [ "/var/lib/hello:/data" ];
{
  imports = [ (import ../../../common/rootless.nix "hello" 0) ];

  virtualisation.oci-containers.containers."hello" = {
    image = "docker.io/traefik/whoami:v1.12.0";
    extraOptions = [ "--network=web" ];
    ports = [ "8080:80" ];
  };

  systemd.services.podman-hello.preStart = ''
    podman network exists web || podman network create web
  '';
}
