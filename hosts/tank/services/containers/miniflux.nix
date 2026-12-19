{
  config,
  lib,
  pkgs,
  ...
}:

# Miniflux rss reader and its postgres, rootless as rootless-miniflux (n = 1).
# Both containers run as that user, networks are per user, so they share the
# miniflux network and reach each other by container name.
let
  user = "rootless-miniflux";
  data = "/fast/shared/apps/miniflux";
  # postgres:alpine runs as uid 70 inside -> 2000000000 + 1 * 65536 + 70 - 1
  pgId = "2000065605";
  createNetwork = ''
    podman network exists miniflux || podman network create miniflux
  '';
in
{
  imports = [ (import ../../../common/rootless.nix "miniflux" 1) ];

  systemd.tmpfiles.rules = [
    "d ${data} 0711 root root -"
    "d ${data}/postgres 0700 ${pgId} ${pgId} -"
  ];

  virtualisation.oci-containers.containers.miniflux-db = {
    image = "docker.io/library/postgres:18.7-alpine";
    podman.user = user;
    networks = [ "miniflux" ];
    environment = {
      POSTGRES_USER = "miniflux";
      POSTGRES_DB = "miniflux";
    };
    # POSTGRES_PASSWORD
    environmentFiles = [ config.age.secrets.miniflux-db.path ];
    # postgres 18+ keeps its data in /var/lib/postgresql/18/docker
    volumes = [ "${data}/postgres:/var/lib/postgresql" ];
  };

  virtualisation.oci-containers.containers.miniflux = {
    image = "docker.io/miniflux/miniflux:2.3.6-distroless";
    networks = [ "miniflux" ];
    dependsOn = [ "miniflux-db" ];
    # nginx in front, only on localhost
    ports = [ "127.0.0.1:8093:8080" ];
    environment = {
      LISTEN_ADDR = "0.0.0.0:8080";
      BASE_URL = "https://rss.wa.gd";
      RUN_MIGRATIONS = "1";
      CREATE_ADMIN = "1";
      ADMIN_USERNAME = "torgeir";
      # login through authelia. An existing user links the account once,
      # logged in with the password, in the settings. New users get an
      # account at their first login.
      OAUTH2_PROVIDER = "oidc";
      OAUTH2_OIDC_PROVIDER_NAME = "tank";
      OAUTH2_OIDC_DISCOVERY_ENDPOINT = "https://auth.wa.gd";
      OAUTH2_CLIENT_ID = "miniflux";
      OAUTH2_REDIRECT_URL = "https://rss.wa.gd/oauth2/oidc/callback";
      OAUTH2_USER_CREATION = "1";
    };
    # DATABASE_URL, ADMIN_PASSWORD, OAUTH2_CLIENT_SECRET
    environmentFiles = [
      config.age.secrets.miniflux.path
      config.age.secrets.miniflux-oidc.path
    ];
  };

  systemd.services.podman-miniflux-db.preStart = createNetwork;
  systemd.services.podman-miniflux.preStart = createNetwork;
}
