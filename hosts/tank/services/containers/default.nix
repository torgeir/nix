{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ./echo.nix
    ./nginx.nix
    ./immich.nix
    ./unbound.nix
    ./ha.nix
    ./miniflux.nix
    ./readeck.nix
    # TEMP disabled
    # ./navidrome.nix
  ];
}
