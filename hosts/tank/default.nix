{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

{
  imports = [
    inputs.agenix.nixosModules.default

    ../common
    ../common/torgeir.nix
    ../common/podman-user.nix

    ../../modules/acme.nix

    ./configuration.nix
    ./secrets.nix
    ./zfs.nix
    ./samba.nix
    ./webdav.nix
    ./services
  ];
}
