{ config, pkgs, lib, ... }:

{
  sops = {
    secrets = {
      "smtp/username" = {};
      "smtp/password" = {};
      "authelia/forgejo_client_secret" = {};
      "authelia/actual_client_secret" = {};
      "authelia/immich_client_secret" = {};
      "authelia/tuwunel_client_secret" = {};
      "authelia/vikunja_client_secret" = {};
      "authelia/librechat_client_secret" = {};
      "lldap/jwt_secret" = {};
      "lldap/ldap_user_pass" = {};
    } // (lib.genAttrs [
      "authelia/jwtSecret"
      "authelia/sessionSecret"
      "authelia/storageEncryptionKey"
      "authelia/oidcHmacSecret"
      "authelia/oidcIssuerPrivateKey"
    ] (name: {
      owner = "authelia-main";
      group = "authelia-main";
    }));
    templates."lldap.env".content = ''
      LLDAP_JWT_SECRET=${config.sops.placeholder."lldap/jwt_secret"}
      LLDAP_LDAP_USER_PASS=${config.sops.placeholder."lldap/ldap_user_pass"}
    '';
    templates."authelia-ldap-smtp-oidc.yaml" = {
      owner = "authelia-main";
      group = "authelia-main";
      content = ''
        authentication_backend:
          ldap:
            address: "ldap://localhost:3890"
            implementation: "lldap"
            base_dn: "dc=joeldemars,dc=com"
            user: "uid=admin,ou=people,dc=joeldemars,dc=com"
            password: "${config.sops.placeholder."lldap/ldap_user_pass"}"
            attributes:
              given_name: "firstname"
              family_name: "lastname"
              extra:
                immichrole:
                  multi_valued: false
                  value_type: "string"
        notifier:
          smtp:
            address: "submission://smtp.gmail.com:587"
            username: "${config.sops.placeholder."smtp/username"}"
            password: "${config.sops.placeholder."smtp/password"}"
            sender: "${config.sops.placeholder."smtp/username"}"
        identity_providers:
          oidc:
            claims_policies:
              immich_policy:
                custom_claims:
                  immich_role:
                    attribute: "immichrole"
              tuwunel_policy:
                id_token: ["email", "name", "groups", "preferred_username"]
            scopes:
              immich_scope:
                claims:
                  - "immich_role"
            clients:
              - client_id: "forgejo"
                client_name: "Forgejo"
                client_secret: "${config.sops.placeholder."authelia/forgejo_client_secret"}"
                redirect_uris:
                  - "https://git.joeldemars.com/user/oauth2/Authelia/callback"
                authorization_policy: "one_factor"
                scopes: ["openid", "profile", "email", "groups"]
                consent_mode: "implicit"
              - client_id: "actual"
                client_name: "Actual Budget"
                client_secret: "${config.sops.placeholder."authelia/actual_client_secret"}"
                redirect_uris:
                  - "https://budget.joeldemars.com/openid/callback"
                authorization_policy: "two_factor"
              - client_id: "immich"
                client_name: "Immich"
                client_secret: "${config.sops.placeholder."authelia/immich_client_secret"}"
                redirect_uris:
                  - "https://photos.joeldemars.com/auth/login"
                  - "https://photos.joeldemars.com/user-settings"
                  - "app.immich:///oauth-callback"
                authorization_policy: "one_factor"
                scopes: ["openid", "profile", "email", "immich_scope"]
                claims_policy: "immich_policy"
                token_endpoint_auth_method: "client_secret_post"
                consent_mode: "implicit"
              - client_id: "tuwunel"
                client_name: "Tuwunel"
                client_secret: "${config.sops.placeholder."authelia/tuwunel_client_secret"}"
                claims_policy: "tuwunel_policy"
                redirect_uris:
                  - "https://matrix.joeldemars.com/_matrix/client/unstable/login/sso/callback/tuwunel"
                grant_types: ["refresh_token", "authorization_code"]
                response_modes: ["form_post"]
                token_endpoint_auth_method: "client_secret_post"
                consent_mode: implicit
              - client_id: "vikunja"
                client_name: "Vikunja"
                client_secret: "${config.sops.placeholder."authelia/vikunja_client_secret"}"
                redirect_uris:
                  - "https://todo.joeldemars.com/auth/openid/authelia"
                authorization_policy: "one_factor"
                consent_mode: implicit
              - client_id: "librechat"
                client_name: "LibreChat"
                client_secret: "${config.sops.placeholder."authelia/librechat_client_secret"}"
                token_endpoint_auth_method: "client_secret_post"
                redirect_uris:
                  - "https://ai.joeldemars.com/oauth/openid/callback"
                consent_mode: "implicit"
      '';
    };
  };

  systemd.services.lldap.unitConfig.RequireMountsFor = [ "/var/lib/lldap" ];
  services.lldap = {
    enable = true;
    environmentFile = config.sops.templates."lldap.env".path;
    settings = {
      force_ldap_user_pass_reset = "always";
      #jwt_secret_file = config.sops.secrets."lldap/jwt_secret".path;
      #ldap_user_pass_file = config.sops.secrets."lldap/ldap_user_pass".path;
      ldap_user_pass_file = "/dev/null"; # Passed in environment; fake value here to pass build-time assertion
      ldap_base_dn = "dc=joeldemars,dc=com";
    };
  };

  services.authelia.instances.main = {
    enable = true;
    secrets = {
      sessionSecretFile = config.sops.secrets."authelia/sessionSecret".path;
      jwtSecretFile = config.sops.secrets."authelia/jwtSecret".path;
      storageEncryptionKeyFile = config.sops.secrets."authelia/storageEncryptionKey".path;
      oidcHmacSecretFile = config.sops.secrets."authelia/oidcHmacSecret".path;
      oidcIssuerPrivateKeyFile = config.sops.secrets."authelia/oidcIssuerPrivateKey".path;
    };
    settingsFiles = [ config.sops.templates."authelia-ldap-smtp-oidc.yaml".path ];
    settings = {
      theme = "auto";
      server.address = "unix:///run/authelia-main/authelia.sock?umask=0117";
      access_control.rules = [
        #{
        #  domain = "vault.joeldemars.com";
        #  resources = "^/admin.*$";
        #  subject = "group:admin";
        #  policy = "two_factor";
        #}
        #{
        #  domain = "vault.joeldemars.com";
        #  resources = "^/admin.*$";
        #  policy = "deny";
        #}
        {
          domain = "notify.joeldemars.com";
          resources = "^/_matrix/push/v1/notify$";
          methods = [ "GET" ];
          policy = "bypass";
        }
        {
          domain_regex = "(dns|ldap|status|vault).joeldemars.com";
          subject = "group:admin";
          policy = "two_factor";
        }
        {
          domain_regex = "(media|search|git|budget|photos|notify|todo|ai|pdf).joeldemars.com";
          policy = "bypass";
          networks = [ "10.16.73.0/24" "fd00:1673::/64" "192.168.86.0/24" "fd00::/8" ];
        }
        {
          domain_regex = "(ai|git|notify|photos|todo|pdf).joeldemars.com";
          policy = "one_factor";
        }
        {
          domain = "search.joeldemars.com";
          policy = "one_factor";
        }
        {
          domain = "media.joeldemars.com";
          policy = "one_factor";
        }
        {
          domain = "dns.joeldemars.com";
          subject = "group:admin";
          policy = "two_factor";
        }
	{
          domain = "ldap.joeldemars.com";
          policy = "bypass";
          networks = [ "192.168.86.0/24" "10.16.73.0/24" "fd00:1673::/64" ];
        }
        {
          domain = "dns.joeldemars.com";
          policy = "bypass";
          networks = [ "10.16.73.0/24" ];
        }
      ];
      session.cookies = [
        {
          domain = "joeldemars.com";
          authelia_url = "https://auth.joeldemars.com";
        }
      ];
      storage.local.path = "/var/lib/authelia-main/db.sqlite3";
    };
  };

  systemd.services.authelia-main.serviceConfig = {
    RuntimeDirectory = "authelia-main";
    RuntimeDirectoryMode = "0750";
  };

  services.fail2ban = {
    enable = true;
    ignoreIP = [ "10.16.73.0/24" "fd00:1673::/64" ];
    jails = {
      DEFAULT.settings = {
        banidrmask = 64;
        banyropt = "True";
      };
      vaultwarden.settings = {
        filter = "vaultwarden";
        port = "80,443";
        journalmatch = "_SYSTEMD_UNIT=vaultwarden.service";
        bantime = "2h";
        findtime = "15m";
        maxretry = 4;
      };
      recidive.settings = {
        bantime = "4w";
        findtime = "1d";
        maxretry = 2;
      };
    };
  };
}
