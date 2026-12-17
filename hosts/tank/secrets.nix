{
  age = {
    secrets = {
      smb-maja-password = {
        file = ../../secrets/smb-maja-password.age;
      };
      smb-torgeir-password = {
        file = ../../secrets/smb-torgeir-password.age;
      };
      immich-db-password = {
        file = ../../secrets/immich-db-password.age;
      };
      immich-postgres = {
        file = ../../secrets/immich-postgres.age;
      };
      acme-cloudflare = {
        file = ../../secrets/tank-acme-cf.age;
        owner = "acme";
      };
      miniflux-db = {
        file = ../../secrets/miniflux-db.age;
        owner = "rootless-miniflux";
      };
      miniflux = {
        file = ../../secrets/miniflux.age;
        owner = "rootless-miniflux";
      };
      #wallabag-env = {
      #  file = ../../secrets/wallabag-env.age;
      #};
      #wallabag-postgres = {
      #  file = ../../secrets/wallabag-postgres.age;
      #};
      #scrobble = {
      #  file = ../../secrets/scrobble.age;
      #};
      webdav = {
        file = ../../secrets/webdav-htpasswd.age;
        owner = "wwwrun"; # apache user
      };
    };
  };
}
