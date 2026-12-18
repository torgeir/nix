{ inputs, ... }:

{
  age = {
    secrets = {
      smb-maja-password = {
        file = "${inputs.nix-env}/smb-maja-password.age";
      };
      smb-torgeir-password = {
        file = "${inputs.nix-env}/smb-torgeir-password.age";
      };
      immich-db-password = {
        file = "${inputs.nix-env}/immich-db-password.age";
        owner = "rootless-immich";
      };
      immich-postgres = {
        file = "${inputs.nix-env}/immich-postgres.age";
        owner = "rootless-immich";
      };
      acme-cloudflare = {
        file = "${inputs.nix-env}/tank-acme-cf.age";
        owner = "acme";
      };
      miniflux-db = {
        file = "${inputs.nix-env}/miniflux-db.age";
        owner = "rootless-miniflux";
      };
      miniflux = {
        file = "${inputs.nix-env}/miniflux.age";
        owner = "rootless-miniflux";
      };
      readeck = {
        file = "${inputs.nix-env}/readeck.age";
        owner = "rootless-readeck";
      };
      scrobble = {
        file = "${inputs.nix-env}/scrobble.age";
        owner = "rootless-navidrome";
      };
      # the status page pushes alerts to this Home Assistant webhook. The
      # container reads it, the app gets it as a systemd credential.
      home-webhook = {
        file = "${inputs.nix-env}/home-webhook.age";
        owner = "rootless-ha";
      };
      webdav = {
        file = "${inputs.nix-env}/webdav-htpasswd.age";
        owner = "wwwrun"; # apache user
      };
    };
  };
}
