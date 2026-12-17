{
  config,
  lib,
  pkgs,
  ...
}:

# Readeck read-later, rootless as rootless-readeck (n = 2). The image runs as
# root inside, which maps to rootless-readeck on the host. The config is read
# only from the store, the secret key comes from the environment, so readeck
# never writes its config.
let
  user = "rootless-readeck";
  data = "/fast/shared/apps/readeck";
  configFile = pkgs.writeText "readeck.toml" ''
    [main]
    log_level = "info"
    data_directory = "/readeck"

    [server]
    host = "0.0.0.0"
    port = 8000
    base_url = "https://read.wa.gd"
    allowed_hosts = ["read.wa.gd"]

    [extractor]
    # the defaults, plus the tailnet, so saved urls can't reach it
    denied_ips = [
      "0.0.0.0/8",
      "127.0.0.0/8",
      "10.0.0.0/8",
      "172.16.0.0/12",
      "192.168.0.0/16",
      "169.254.0.0/16",
      "100.64.0.0/10",
      "::1/128",
      "fc00::/7",
      "fe80::/10",
      "fd7a:115c:a1e0::/48"
    ]
  '';
in
{
  imports = [ (import ../../../common/rootless.nix "readeck" 2) ];

  systemd.tmpfiles.rules = [
    "d ${data} 0700 ${user} ${user} -"
  ];

  virtualisation.oci-containers.containers.readeck = {
    image = "codeberg.org/readeck/readeck:0.23.6";
    cmd = [
      "/bin/readeck"
      "serve"
      "-config"
      "/etc/readeck/config.toml"
    ];
    # nginx in front, only on localhost
    ports = [ "127.0.0.1:8094:8000" ];
    # READECK_SECRET_KEY
    environmentFiles = [ config.age.secrets.readeck.path ];
    volumes = [
      "${data}:/readeck"
      "${configFile}:/etc/readeck/config.toml:ro"
    ];
  };
}
