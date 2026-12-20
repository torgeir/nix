{
  config,
  lib,
  pkgs,
  ...
}:

# Radicale caldav, rootless as rootless-radicale (n = 6). The image runs as
# uid 1000 inside, which maps to an anonymous high uid on the host that can't
# read the users secret or write the data dir. Root inside maps to
# rootless-radicale, which owns both, so it runs as root inside.
#
# Two users: torgeir owns the collections, supernote may read and write only
# torgeir/org, as the supernote plugin keeps its password in plain text.
let
  user = "rootless-radicale";
  data = "/fast/shared/apps/radicale";
  configFile = pkgs.writeText "radicale.ini" ''
    [server]
    hosts = 0.0.0.0:5232

    [auth]
    type = htpasswd
    htpasswd_filename = /etc/radicale/users
    htpasswd_encryption = bcrypt
    # the hashes are bcrypt cost 12, a sync makes many requests, so
    # remember a login for a minute instead of hashing every one
    cache_logins = true
    cache_successful_logins_expiry = 60
    # the default 1s delay after a wrong password stays

    [rights]
    type = from_file
    file = /etc/radicale/rights

    [storage]
    filesystem_folder = /var/lib/radicale/collections

    [web]
    # collections are made with curl, no web ui
    type = none
  '';
  # the first section that matches wins. Upper case is for collections,
  # lower case for the calendars in them
  rightsFile = pkgs.writeText "radicale-rights.ini" ''
    # everyone logged in can read the root, needed for discovery
    [root]
    user: .+
    collection:
    permissions: R

    # their own principal, and making calendars in it
    [principal]
    user: .+
    collection: {user}
    permissions: RW

    # their own calendars
    [own]
    user: .+
    collection: {user}/[^/]+
    permissions: rw

    # supernote only gets torgeir's org
    [supernote-org]
    user: supernote
    collection: torgeir/org
    permissions: rw
  '';
in
{
  imports = [ (import ../../../common/rootless.nix "radicale" 6) ];

  systemd.tmpfiles.rules = [
    "d ${data} 0700 ${user} ${user} -"
  ];

  virtualisation.oci-containers.containers.radicale = {
    image = "ghcr.io/kozea/radicale:3.9.3";
    user = "0:0";
    # nginx in front, only on localhost
    ports = [ "127.0.0.1:5232:5232" ];
    volumes = [
      "${data}:/var/lib/radicale"
      "${configFile}:/etc/radicale/config:ro"
      "${rightsFile}:/etc/radicale/rights:ro"
      # htpasswd, bcrypt
      "${config.age.secrets.radicale-users.path}:/etc/radicale/users:ro"
    ];
  };
}
