{
  config,
  pkgs,
  inputs,
  ...
}:

# Grafana, curves and dashboards from prometheus, see home.nix. A plain
# service like prometheus, as its own user with the module's sandbox.
#
# Logins only through authelia, there is no login form, no basic auth and
# no admin user of its own. Authelia's admins are admins here too, everyone
# else can look.
let
  port = 3000;
  vhost = "metrics.wa.gd";
  secret = file: config.age.secrets.${file}.path;
  authelia = "https://auth.wa.gd";
in
{
  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = port;
        domain = vhost;
        root_url = "https://${vhost}/";
      };

      # encrypts the secrets grafana keeps in its database, there are none
      # yet. A new key can't read the old ones.
      security = {
        secret_key = "$__file{${secret "grafana-secret-key"}}";
        cookie_secure = true;
        disable_initial_admin_creation = true;
      };

      auth.disable_login_form = true;
      "auth.basic".enabled = false;
      users.allow_sign_up = false;

      "auth.generic_oauth" = {
        enabled = true;
        name = "tank";
        # straight to authelia, there is nothing else to pick
        auto_login = true;
        client_id = "grafana";
        # client_secret from GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET, see below
        auth_url = "${authelia}/api/oidc/authorization";
        token_url = "${authelia}/api/oidc/token";
        api_url = "${authelia}/api/oidc/userinfo";
        auth_style = "InHeader";
        use_pkce = true;
        scopes = "openid profile email groups";
        login_attribute_path = "preferred_username";
        name_attribute_path = "name";
        email_attribute_path = "email";
        groups_attribute_path = "groups";
        # set again at every login
        allow_assign_grafana_admin = true;
        role_attribute_path = "contains(groups[*], 'admins') && 'GrafanaAdmin' || 'Viewer'";
        # a new user at the first login
        allow_sign_up = true;
      };

      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
      };
    };

    provision.dashboards.settings.providers = [
      {
        name = "tank";
        # changes in grafana are lost at the next deploy, save a copy
        allowUiUpdates = false;
        options.path = pkgs.writeTextDir "maskiner.json" (builtins.toJSON (import ./grafana-machines.nix));
      }
    ];

    provision.datasources.settings.datasources = [
      {
        name = "Prometheus";
        type = "prometheus";
        uid = "prometheus";
        url = config.services.home-status.prometheus;
        isDefault = true;
        jsonData.timeInterval = config.services.prometheus.globalConfig.scrape_interval;
      }
    ];
  };

  systemd.services.grafana = {
    serviceConfig.EnvironmentFile = secret "grafana-oidc";
    # agenix keeps the paths when a secret changes, see authelia.nix
    restartTriggers = map (file: builtins.hashFile "sha256" "${inputs.nix-env}/${file}.age") [
      "grafana-secret-key"
      "grafana-oidc"
    ];
  };

  age.secrets = {
    grafana-secret-key = {
      file = "${inputs.nix-env}/grafana-secret-key.age";
      owner = "grafana";
    };
    # read by systemd, not by grafana
    grafana-oidc.file = "${inputs.nix-env}/grafana-oidc.age";
  };

  services.nginx.virtualHosts.${vhost} = {
    useACMEHost = "wa.gd";
    forceSSL = true;
    locations."/" = {
      proxyPass = "http://127.0.0.1:${toString port}";
      # grafana live
      proxyWebsockets = true;
    };
  };
}
