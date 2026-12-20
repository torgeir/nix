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
      # htpasswd for torgeir and supernote, bcrypt
      radicale-users = {
        file = "${inputs.nix-env}/radicale-users.age";
        owner = "rootless-radicale";
      };
      # the status page pushes alerts to this Home Assistant webhook. The
      # container reads it, the app gets it as a systemd credential.
      home-webhook = {
        file = "${inputs.nix-env}/home-webhook.age";
        owner = "rootless-ha";
      };
      # authelia gets these as systemd credentials, read by root. Only the
      # users file is read by authelia itself. The digests of the oidc
      # clients are in services/authelia.nix, next to the clients.
      authelia-jwt.file = "${inputs.nix-env}/authelia-jwt.age";
      authelia-session.file = "${inputs.nix-env}/authelia-session.age";
      authelia-storage.file = "${inputs.nix-env}/authelia-storage.age";
      authelia-oidc-hmac.file = "${inputs.nix-env}/authelia-oidc-hmac.age";
      authelia-oidc-key.file = "${inputs.nix-env}/authelia-oidc-key.age";
      authelia-users = {
        file = "${inputs.nix-env}/authelia-users.age";
        owner = "authelia-main";
      };
      # the plain oidc client secrets, for the services themselves
      readeck-oidc = {
        file = "${inputs.nix-env}/readeck-oidc.age";
        owner = "rootless-readeck";
      };
      miniflux-oidc = {
        file = "${inputs.nix-env}/miniflux-oidc.age";
        owner = "rootless-miniflux";
      };
      webdav = {
        file = "${inputs.nix-env}/webdav-htpasswd.age";
        owner = "wwwrun"; # apache user
      };
    };
  };
}
