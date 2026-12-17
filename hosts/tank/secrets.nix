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
      };
      immich-postgres = {
        file = "${inputs.nix-env}/immich-postgres.age";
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
      #wallabag-env = {
      #  file = "${inputs.nix-env}/wallabag-env.age";
      #};
      #wallabag-postgres = {
      #  file = "${inputs.nix-env}/wallabag-postgres.age";
      #};
      #scrobble = {
      #  file = "${inputs.nix-env}/scrobble.age";
      #};
      webdav = {
        file = "${inputs.nix-env}/webdav-htpasswd.age";
        owner = "wwwrun"; # apache user
      };
    };
  };
}
