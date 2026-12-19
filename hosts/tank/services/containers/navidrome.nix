{
  config,
  lib,
  pkgs,
  ...
}:

# Navidrome, rootless as rootless-navidrome (n = 3). The image runs as root
# inside, which maps to rootless-navidrome on the host, so its own data dir is
# owned by it. The music library is only read, mounted read only, and keeps its
# owners and modes (it's also a samba share).
let
  user = "rootless-navidrome";
  data = "/fast/shared/apps/navidrome/data";
  music = "/fast/shared/music";
  tankAddress = (lib.head config.networking.interfaces.eno1.ipv4.addresses).address;
in
{
  imports = [ (import ../../../common/rootless.nix "navidrome" 3) ];

  # the dir itself only, not recursive, the music is left alone
  systemd.tmpfiles.rules = [
    "d ${data} 0700 ${user} ${user} -"
  ];

  virtualisation.oci-containers.containers.navidrome = {
    image = "docker.io/deluan/navidrome:0.65.0";
    environment = {
      TZ = "Europe/Oslo";
      ND_LOGLEVEL = "info";
      ND_LASTFM_ENABLED = "true";
      # login through authelia: nginx passes the user in Remote-User, see
      # authelia.nix. Only trusted from nginx, which rootless podman shows
      # the container as tank's own address.
      ND_EXTAUTH_TRUSTEDSOURCES = "${tankAddress}/32";
      ND_EXTAUTH_LOGOUTURL = "https://auth.wa.gd/logout";
    };
    # last.fm api key and secret, an old key, new ones need last.fm pro
    environmentFiles = [ config.age.secrets.scrobble.path ];
    volumes = [
      "${data}:/data"
      "${music}:/music:ro"
    ];
    # nginx in front, only on localhost
    ports = [ "127.0.0.1:4533:4533" ];
  };
}
