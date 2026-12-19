{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ./containers
    ./authelia.nix
    ./grafana.nix
    ./logs.nix
  ];

  extraServices.podman.enable = true;

  virtualisation.oci-containers.backend = "podman";

  # podman ps only lists the containers of who runs it, and the rootless
  # ones run as users of their own. This lists all of them.
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "podman-ps-all" ''
      # the rootless users can't enter the caller's home dir
      cd /
      {
        printf 'NAME\tUSER\tSTATUS\tIMAGE\n'
        for user in $(getent passwd | cut -d: -f1 | grep '^rootless-'); do
          sudo -u "$user" XDG_RUNTIME_DIR="/run/user/$(id -u "$user")" \
            podman ps --format "{{.Names}}\t$user\t{{.Status}}\t{{.Image}}"
        done
        sudo podman ps --format "{{.Names}}\troot\t{{.Status}}\t{{.Image}}"
      } | column -t -s $'\t'
    '')
  ];
}
