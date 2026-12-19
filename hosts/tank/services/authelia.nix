{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

# Authelia, one login with password and one-time code for the services on
# tank. The services log in through it with oidc, the users live in a file
# in agenix.
#
# Runs as a plain service, sandboxed by the nixos module: its own user, no
# capabilities, a read only system. Secrets come in as systemd credentials,
# none of them end up in the nix store.
#
# There is no mail, so codes and links for the users are written to
# ${state}/notification.txt instead.
let
  name = "main";
  user = "authelia-${name}";
  state = "/var/lib/${user}";
  port = 9091;
  secret = file: config.age.secrets.${file}.path;

  # the clients have their secrets as digests, read from the credentials
  # when authelia starts. Kept out of the settings below, as the nix store
  # is readable by everyone and the template must stay unquoted.
  clients = pkgs.writeText "authelia-clients.yaml" ''
    identity_providers:
      oidc:
        clients:
          - client_id: immich
            client_name: Immich
            client_secret: {{ mustEnv "CREDENTIALS_DIRECTORY" | printf "%s/immich" | secret | msquote }}
            public: false
            authorization_policy: two_factor
            consent_mode: implicit
            redirect_uris:
              - https://immich.wa.gd/auth/login
              - https://immich.wa.gd/user-settings
              - app.immich:///oauth-callback
            scopes:
              - openid
              - profile
              - email
            response_types:
              - code
            grant_types:
              - authorization_code
            access_token_signed_response_alg: none
            userinfo_signed_response_alg: none
            token_endpoint_auth_method: client_secret_post
  '';
in
{
  services.authelia.instances.${name} = {
    enable = true;
    secrets = {
      jwtSecretFile = secret "authelia-jwt";
      sessionSecretFile = secret "authelia-session";
      storageEncryptionKeyFile = secret "authelia-storage";
      oidcHmacSecretFile = secret "authelia-oidc-hmac";
      oidcIssuerPrivateKeyFile = secret "authelia-oidc-key";
    };
    settingsFiles = [ clients ];
    settings = {
      theme = "auto";
      # the module's default is debug, more about each login than needed
      log.level = "info";
      server.address = "tcp://127.0.0.1:${toString port}/";

      authentication_backend = {
        file.path = secret "authelia-users";
        # the users file is read only, new passwords go through agenix
        password_reset.disable = true;
      };

      totp.issuer = "tank";

      # every client asks for password and one-time code
      access_control.default_policy = "two_factor";

      session.cookies = [
        {
          domain = "wa.gd";
          authelia_url = "https://auth.wa.gd";
          remember_me = "3M";
        }
      ];

      # one hour locked out after five wrong logins in ten minutes
      regulation = {
        max_retries = 5;
        find_time = "10m";
        ban_time = "1h";
      };

      storage.local.path = "${state}/db.sqlite3";
      notifier.filesystem.filename = "${state}/notification.txt";
    };
  };

  systemd.services.${user} = {
    # agenix keeps the paths when a secret changes, so a hash of each one
    # restarts authelia when it is rotated. Not the path in the nix store,
    # that changes with every other file in nix-env too.
    restartTriggers = map (file: builtins.hashFile "sha256" "${inputs.nix-env}/${file}.age") [
      "authelia-jwt"
      "authelia-session"
      "authelia-storage"
      "authelia-oidc-hmac"
      "authelia-oidc-key"
      "authelia-users"
      "authelia-immich"
    ];
    serviceConfig = {
      LoadCredential = [ "immich:${secret "authelia-immich"}" ];
      # the module only makes /home read only, nothing there is needed
      ProtectHome = lib.mkForce true;
    };
  };

  services.nginx.virtualHosts."auth.wa.gd" = {
    useACMEHost = "wa.gd";
    forceSSL = true;
    locations."/".proxyPass = "http://127.0.0.1:${toString port}";
  };
}
