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

  # the services logging in with oidc. Each has the digest of its client
  # secret in authelia-<id>.age, but for a public one. Most run in a
  # container of the same name.
  oidcClients = [
    {
      id = "immich";
      name = "Immich";
      redirects = [
        "https://immich.wa.gd/auth/login"
        "https://immich.wa.gd/user-settings"
        "app.immich:///oauth-callback"
      ];
      authMethod = "client_secret_post";
    }
    {
      id = "readeck";
      name = "Readeck";
      redirects = [ "https://read.wa.gd/login/oidc" ];
      # admins is mapped to readeck's admin group, see readeck.nix
      scopes = [ "groups" ];
      authMethod = "client_secret_basic";
    }
    {
      id = "miniflux";
      name = "Miniflux";
      redirects = [ "https://rss.wa.gd/oauth2/oidc/callback" ];
      authMethod = "client_secret_basic";
    }
    {
      id = "grafana";
      name = "Grafana";
      redirects = [ "https://metrics.wa.gd/login/generic_oauth" ];
      # admins is mapped to grafana's admin role, see grafana.nix
      scopes = [ "groups" ];
      authMethod = "client_secret_basic";
      pkce = true;
      # grafana reads the role from the token it gets at login, without
      # asking authelia for the rest
      idTokenClaims = [
        "groups"
        "email"
        "preferred_username"
        "name"
      ];
      # a plain service, see grafana.nix
      container = false;
    }
    {
      id = "homeassistant";
      name = "Home Assistant";
      redirects = [ "https://ha.wa.gd/auth/oidc/callback" ];
      # no secret, pkce instead, and only ha.wa.gd gets the code back
      public = true;
      pkce = true;
      # on the host network, see ha.nix
      container = false;
    }
  ];

  # the clients with a secret
  confidential = lib.filter (c: !(c.public or false)) oidcClients;

  # the services nginx asks authelia about first. userHeader passes the
  # user on to a service that trusts it, open paths skip authelia and get
  # no user from nginx, so a client can't name one itself.
  forwardAuth = {
    "home.wa.gd" = { };
    # the apps use navidrome's own passwords on /rest, the subsonic api
    "music.wa.gd" = {
      userHeader = true;
      open."/rest/" = "http://127.0.0.1:4533";
    };
  };

  # Kept out of the settings below, as the client secrets are read from the
  # credentials when authelia starts, through a template that must stay
  # unquoted. Written as json, which is yaml too, with the template in
  # place of each @secret-<id>@.
  clients = pkgs.writeText "authelia-clients.yaml" (
    lib.replaceStrings (map (c: ''"@secret-${c.id}@"'') confidential)
      (map (
        c: ''{{ mustEnv "CREDENTIALS_DIRECTORY" | printf "%s/${c.id}" | secret | msquote }}''
      ) confidential)
      (
        builtins.toJSON {
          identity_providers.oidc.claims_policies = lib.listToAttrs (
            map (c: {
              name = c.id;
              value.id_token = c.idTokenClaims;
            }) (lib.filter (c: c ? idTokenClaims) oidcClients)
          );
          identity_providers.oidc.clients = map (
            c:
            {
              client_id = c.id;
              client_name = c.name;
              public = c.public or false;
              authorization_policy = "two_factor";
              consent_mode = "implicit";
              redirect_uris = c.redirects;
              scopes = [
                "openid"
                "profile"
                "email"
              ]
              ++ c.scopes or [ ];
              response_types = [ "code" ];
              grant_types = [ "authorization_code" ];
              access_token_signed_response_alg = "none";
              userinfo_signed_response_alg = "none";
              token_endpoint_auth_method = c.authMethod or "none";
            }
            // lib.optionalAttrs (!(c.public or false)) { client_secret = "@secret-${c.id}@"; }
            // lib.optionalAttrs (c.pkce or false) {
              require_pkce = true;
              pkce_challenge_method = "S256";
            }
            // lib.optionalAttrs (c ? idTokenClaims) { claims_policy = c.id; }
          ) oidcClients;
        }
      )
  );

  # nginx asks authelia about each request, unknown visitors are sent to
  # the login and back
  authRequest = ''
    auth_request /internal/authelia/authz;
    auth_request_set $user $upstream_http_remote_user;
    auth_request_set $redirection_url $upstream_http_location;
    error_page 401 =302 $redirection_url;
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

      session = {
        cookies = [
          {
            domain = "wa.gd";
            authelia_url = "https://auth.wa.gd";
            # without remember me, a day without use or a week in all.
            # authelia's own five minutes and an hour logged out mid use.
            inactivity = "1d";
            expiration = "1w";
            remember_me = "3M";
          }
        ];
        # kept in valkey, not in memory, so a restart doesn't log everyone out
        redis.host = config.services.redis.servers.authelia.unixSocket;
      };

      # ten minutes locked out after five wrong logins in ten minutes
      regulation = {
        max_retries = 5;
        find_time = "10m";
        ban_time = "10m";
      };

      storage.local.path = "${state}/db.sqlite3";
      notifier.filesystem.filename = "${state}/notification.txt";
    };
  };

  # The logins, on disk. Only a socket, no port, readable by its group,
  # every change written within a second.
  services.redis = {
    # for every redis on tank, this is the only one
    package = pkgs.valkey;
    # immich.nix already sets vm.overcommit_memory for its own valkey
    vmOverCommit = false;
    servers.authelia = {
      enable = true;
      appendOnly = true;
    };
  };
  users.users.${user}.extraGroups = [ config.services.redis.servers.authelia.group ];

  systemd.services.${user} = {
    requires = [ "redis-authelia.service" ];
    after = [ "redis-authelia.service" ];
    # agenix keeps the paths when a secret changes, so a hash of each one
    # restarts authelia when it is rotated. Not the path in the nix store,
    # that changes with every other file in nix-env too.
    restartTriggers = map (file: builtins.hashFile "sha256" "${inputs.nix-env}/${file}.age") (
      [
        "authelia-jwt"
        "authelia-session"
        "authelia-storage"
        "authelia-oidc-hmac"
        "authelia-oidc-key"
        "authelia-users"
      ]
      ++ map (c: "authelia-${c.id}") confidential
    );
    serviceConfig = {
      LoadCredential = map (c: "${c.id}:${secret "authelia-${c.id}"}") confidential;
      # the module only makes /home read only, nothing there is needed
      ProtectHome = lib.mkForce true;
    };
  };

  # The services fetch authelia's oidc settings at this name. Looked up
  # through the router it is tank's own address, which rootless podman also
  # gives the container itself, so the request never leaves it. host-gateway
  # is an address podman sends on to tank.
  virtualisation.oci-containers.containers =
    lib.genAttrs (map (c: c.id) (lib.filter (c: c.container or true) oidcClients))
      (_: {
        extraOptions = [ "--add-host=auth.wa.gd:host-gateway" ];
      });

  age.secrets = lib.listToAttrs (
    map (c: {
      name = "authelia-${c.id}";
      value.file = "${inputs.nix-env}/authelia-${c.id}.age";
    }) confidential
  );

  services.nginx.virtualHosts = {
    "auth.wa.gd" = {
      useACMEHost = "wa.gd";
      forceSSL = true;
      locations."/".proxyPass = "http://127.0.0.1:${toString port}";
    };
  }
  // lib.mapAttrs (_vhost: opts: {
    locations = {
      # set in the location, as nginx drops the vhost's headers in a
      # location with headers of its own
      "/".extraConfig = lib.optionalString (opts.userHeader or false) ''
        proxy_set_header Remote-User $user;
      '';
      "/internal/authelia/authz" = {
        proxyPass = "http://127.0.0.1:${toString port}/api/authz/auth-request";
        extraConfig = ''
          internal;
          # the request to authelia itself, else it asks about itself
          auth_request off;
          proxy_set_header X-Original-Method $request_method;
          proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
          proxy_set_header Content-Length "";
          proxy_set_header Connection "";
          proxy_pass_request_body off;
        '';
      };
    }
    // lib.mapAttrs (_path: backend: {
      proxyPass = backend;
      extraConfig = ''
        auth_request off;
        proxy_set_header Remote-User "";
      '';
    }) (opts.open or { });
    # every location of the vhost, a new one is protected too
    extraConfig = authRequest;
  }) forwardAuth;
}
