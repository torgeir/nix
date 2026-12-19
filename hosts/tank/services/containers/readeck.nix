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

    [customize]
    extra_templates = "/etc/readeck/templates"

    # login through authelia. The client secret comes from the environment,
    # into this first provider. A linked user can't log in with a password,
    # `readeck user -detach` undoes the link.
    [[auth.oidc.providers]]
    name = "tank"
    url = "https://auth.wa.gd"
    client_id = "readeck"
    # readeck sets the group at every login, everyone else is a user
    groups = [["admins", "admin"]]
    # new users get an account at their first login
    provisioning = true
  '';

  # experimental readeck feature, layout/head.html.tmpl lands in <head>.
  # The menus (display options, sort, export, ...) use popover, missing in
  # older webviews, so they never close there.
  # Without popover, hide them and show one while its button has focus.
  templates = pkgs.writeTextDir "layout/head.html.tmpl" ''
    <style nonce="{{ cspnonce .ctx }}">
      @supports not selector(:popover-open) {
        .bookmark-reader-control, .dropdown-menu { position: relative; }
        .bookmark-reader-control > [popover],
        .dropdown-menu > [popover] { display: none; }
        .bookmark-reader-control:focus-within > [popover],
        .dropdown-menu:focus-within > [popover] {
          display: block;
          position: absolute;
          top: 100%;
          left: 0;
          z-index: 50;
        }
        .dropdown-menu-right:focus-within > [popover] {
          left: auto;
          right: 0;
        }
      }
    </style>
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
    # READECK_SECRET_KEY, READECK_AUTH_OIDC_PROVIDERS_0_CLIENT_SECRET
    environmentFiles = [
      config.age.secrets.readeck.path
      config.age.secrets.readeck-oidc.path
    ];
    volumes = [
      "${data}:/readeck"
      "${configFile}:/etc/readeck/config.toml:ro"
      "${templates}:/etc/readeck/templates:ro"
    ];
  };
}
