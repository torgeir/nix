{
  config,
  lib,
  pkgs,
  ...
}:

# Immich photos, rootless as rootless-immich (n = 4). The server, machine
# learning, redis and postgres all run as that user and share the immich
# network, reaching each other by container name.
#
# Transposed from immich's recommended docker-compose.yml and example.env,
# check those for changes when an upgrade misbehaves.
#
# After a first install, set up in the web ui:
# - create the admin user, log in with it
# - Machine Learning Settings > URL: http://immich_machine_learning:3003
let
  user = "rootless-immich";
  root = "/fast/shared/apps/immich";
  upload = "${root}/upload";
  appdata = "${root}/appdata";
  version = "v3.4.3"; # 2026-12-16

  postgresUser = "immich";
  postgresDb = "immich";
  # the postgres image runs as uid 999 inside -> 2000000000 + 4 * 65536 + 999 - 1
  pgId = "2000263142";

  # all four start at once, --ignore so the ones losing the race don't fail
  createNetwork = ''
    podman network create --ignore immich
  '';
  # the render node only, card0 is root:video 660 and fails a rootless start
  gpu = [ "/dev/dri/renderD128" ];
in
{
  imports = [ (import ../../../common/rootless.nix "immich" 4) ];

  # the dirs themselves only, never recursive, there are lots of photos.
  # root inside the containers is rootless-immich on the host.
  systemd.tmpfiles.rules = [
    "d ${root} 0711 root root -"
    "d ${upload} 0700 ${user} ${user} -"
    "d ${appdata} 0711 root root -"
    "d ${appdata}/model-cache 0700 ${user} ${user} -"
    "d ${appdata}/pgsql 0700 ${pgId} ${pgId} -"
  ];

  # hardware acceleration for video transcoding
  hardware.graphics.enable = true;

  # the server, it also runs the background jobs since v2
  virtualisation.oci-containers.containers.immich = {
    image = "ghcr.io/immich-app/immich-server:${version}";
    networks = [ "immich" ];
    dependsOn = [
      "immich_postgres"
      "immich_redis"
    ];
    # nginx in front, only on localhost
    ports = [ "127.0.0.1:2283:2283" ];
    environment = {
      IMMICH_VERSION = version;
      DB_HOSTNAME = "immich_postgres";
      DB_USERNAME = postgresUser;
      DB_DATABASE_NAME = postgresDb;
      REDIS_HOSTNAME = "immich_redis";
      IMMICH_MACHINE_LEARNING_URL = "http://immich-machine-learning:3003";
    };
    # DB_PASSWORD
    environmentFiles = [ config.age.secrets.immich-db-password.path ];
    volumes = [
      "${upload}:/usr/src/app/upload"
      "/etc/localtime:/etc/localtime:ro"
    ];
    devices = gpu;
  };

  virtualisation.oci-containers.containers.immich_machine_learning = {
    image = "ghcr.io/immich-app/immich-machine-learning:${version}";
    podman.user = user;
    networks = [ "immich" ];
    # the url set in the web ui uses the container name, this one the env above
    extraOptions = [ "--network-alias=immich-machine-learning" ];
    environment = {
      IMMICH_VERSION = version;
      # the same models re-exported faster, same outputs, no jobs to re-run
      MACHINE_LEARNING_MODEL_REVISION = "v2";
    };
    volumes = [ "${appdata}/model-cache:/cache" ];
    devices = gpu;
  };

  # valkey, like upstream, only queues and cache, nothing to keep.
  # it warns on start without overcommit.
  boot.kernel.sysctl."vm.overcommit_memory" = 1;
  virtualisation.oci-containers.containers.immich_redis = {
    image = "docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd";
    podman.user = user;
    networks = [ "immich" ];
  };

  # History of manual steps in the database, inside
  # `podman exec -it immich_postgres psql -U immich -d immich`:
  # 1. first install, pgvecto-rs:
  #    ALTER SYSTEM SET shared_preload_libraries = 'vectors.so';
  # 2. vectorchord, after upgrading to 2.5.6:
  #    ALTER SYSTEM RESET shared_preload_libraries; SELECT pg_reload_conf();
  virtualisation.oci-containers.containers.immich_postgres = {
    image = "ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23";
    podman.user = user;
    networks = [ "immich" ];
    environment = {
      POSTGRES_USER = postgresUser;
      POSTGRES_DB = postgresDb;
    };
    # POSTGRES_PASSWORD, same as DB_PASSWORD
    environmentFiles = [ config.age.secrets.immich-postgres.path ];
    volumes = [ "${appdata}/pgsql:/var/lib/postgresql/data" ];
    extraOptions = [
      "--network-alias=immich-postgres"
      "--shm-size=128m"
    ];
  };

  systemd.services.podman-immich.preStart = createNetwork;
  systemd.services.podman-immich_machine_learning.preStart = createNetwork;
  systemd.services.podman-immich_redis.preStart = createNetwork;
  systemd.services.podman-immich_postgres.preStart = createNetwork;
}
