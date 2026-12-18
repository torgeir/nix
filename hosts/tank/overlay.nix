{ inputs, pkgs }:
_final: _prev: {
  lemonade-server = pkgs.callPackage ../../pkgs/lemonade-server/lemonade-server.nix {
    httplib = pkgs.httplib;
  };
}
