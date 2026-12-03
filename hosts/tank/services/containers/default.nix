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
    # TEMP disabled
    # ./unbound.nix
    ./ha.nix
    # TEMP disabled
    # ./navidrome.nix
    # ./wallabag.nix
  ];

  # TEMP disabled
  extraServices.freshrss.enable = false;
}
