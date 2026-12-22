{
  config,
  pkgs,
  lib,
  ...
}:

{
  sops = {
    secrets = {
      "smtp/username" = { };
      "smtp/password" = { };
      "searxng/environment" = { };
      "forgejo/databasePassword" = { };
      "forgejo/hostRunnerToken" = { };
      "forgejo/podmanRunnerToken" = { };
      "grafana/environment" = { };
      "vikunja/environment" = { };
      "librechat/environment" = { };
      "meilisearch/masterKey" = { };
      "actual/client_secret" = {
        owner = "actual";
        group = "actual";
      };
      "tuwunel/client_secret" = {
        owner = "tuwunel";
        group = "tuwunel";
      };
      "firefox-syncserver/environment" = { };
    };
    templates."vaultwarden_smtp.env" = {
      owner = "vaultwarden";
      group = "vaultwarden";
      content = ''
        SMTP_USERNAME=${config.sops.placeholder."smtp/username"}
        SMTP_PASSWORD=${config.sops.placeholder."smtp/password"}
        SMTP_FROM=${config.sops.placeholder."smtp/username"}
      '';
    };
  };

  systemd.services.forgejo.unitConfig.RequireMountsFor = [ "/mnt/tub/forgejo" ];
  services.forgejo = {
    enable = true;
    stateDir = "/mnt/tub/forgejo";
    database.passwordFile = config.sops.secrets."forgejo/databasePassword".path;
    settings = {
      server = {
        ROOT_URL = "https://git.joeldemars.com/";
        PROTOCOL = "http+unix";
        HTTP_ADDR = "/run/forgejo/forgejo.sock";
        UNIX_SOCKET_PERMISSION = "660";
        SSH_PORT = 2222;
        START_SSH_SERVER = true;
      };
      #openid = {
      #  ENABLE_OPENID_SIGNIN = true;
      #  ENABLE_OPENID_SIGNUP = true;
      #  WHITELISTED_URIS = "auth.joeldemars.com";
      #};
      oauth2_client = {
        ENABLE_AUTO_REGISTRATION = true;
      };
      service = {
        # DISABLE_REGISTRATION = false;
        ENABLE_INTERNAL_SIGNIN = false;
        ALLOW_ONLY_EXTERNAL_REGISTRATION = true;
        # SHOW_REGISTRATION_BUTTON = true;
      };
    };
  };

  users.groups.forgejo-runner = { };
  users.users.forgejo-runner = {
    isSystemUser = true;
    group = "forgejo-runner";
  };
  systemd.services.forgejo-runner-rataxes = {
    serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = lib.mkForce "forgejo-runner";
      Group = lib.mkForce "forgejo-runner";
    };
  };
  security.sudo.extraRules = [
    {
      users = [ "forgejo-runner" ];
      runAs = "root";
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
  virtualisation.podman.enable = true;
  services.forgejo-runner = {
    instances = {
      rataxes = {
        enable = true;
        secrets.server.connections."git.joeldemars.com".token_url =
          config.sops.secrets."forgejo/hostRunnerToken".path;
        settings = {
          runner.labels = [ "rataxes:host" ];
          server.connections."git.joeldemars.com" = {
            url = "https://git.joeldemars.com";
            uuid = "6172ca89-2673-4023-8c05-55a4c3dd37bd";
          };
        };
      };
      podman = {
        enable = true;
        secrets.server.connections."git.joeldemars.com".token_url =
          config.sops.secrets."forgejo/podmanRunnerToken".path;
        settings = {
          runner.labels = [
            "nixos:docker://docker.io/nixos/nix"
          ];
          server.connections."git.joeldemars.com" = {
            url = "https://git.joeldemars.com";
            uuid = "17e9380e-2b3c-45a4-9127-461252619b41";
          };
        };
      };
    };
  };

  #systemd.services.actual.serviceConfig.EnvironmentFile = config.sops.secrets."actual/environment".path;
  systemd.services.actual.unitConfig.RequireMountsFor = [ "/mnt/tub/actual" ];
  users.users.actual = {
    isSystemUser = true;
    group = "actual";
  };
  users.groups.actual = { };
  services.actual = {
    enable = true;
    user = "actual";
    group = "actual";
    settings = {
      hostname = "127.0.0.1";
      port = 5006;
      dataDir = "/mnt/tub/actual";
      loginMethod = "openid";
      allowedLoginMethods = [ "openid" ];
      openId = {
        discoveryURL = "https://auth.joeldemars.com";
        client_id = "actual";
        client_secret._secret = config.sops.secrets."actual/client_secret".path;
        server_hostname = "https://budget.joeldemars.com";
        authMethod = "openid";
      };
    };
  };

  services.searx = {
    enable = true;
    environmentFile = config.sops.secrets."searxng/environment".path;
    settings = {
      ui.query_in_title = true;
      search.formats = [
        "html"
        "json"
      ];
      use_default_settings.engines.remove = [
        "brave"
        "brave.images"
        "brave.videos"
        "brave.news"
      ];
    };
  };

  users.users.vaultwarden = {
    isSystemUser = true;
    group = "vaultwarden";
  };
  users.groups.vaultwarden = { };
  systemd.services.vaultwarden.serviceConfig = {
    User = "vaultwarden";
    Group = "vaultwarden";
    DynamicUser = lib.mkForce false;
  };
  services.vaultwarden = {
    enable = true;
    environmentFile = config.sops.templates."vaultwarden_smtp.env".path;
    config = {
      ROCKET_ADDRESS = "127.0.0.1";
      DOMAIN = "https://vault.joeldemars.com";
      DISABLE_ADMIN_TOKEN = "true";
      SIGNUPS_ALLOWED = "false";
      IP_HEADER = "X-Forwarded-For";
      SMTP_HOST = "smtp.gmail.com";
    };
  };
  environment.etc."fail2ban/filter.d/vaultwarden.conf".text = ''
    [INCLUDES]
    before = common.conf
    [Definition]
    failregex = ^%(__prefix_line)s\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}\]\[vaultwarden::api::identity\]\[ERROR\] Username or password is incorrect\. Try again\. IP: <ADDR>\. Username: <F-USER>.*</F-USER>\.$
    ignoreregex =
  '';

  # The ZFS dataset for each of the other services is mounted under /mnt/tub,
  # but because of requirements for systemd StateDirectory, an exception is made here.
  systemd.services.matrix-tuwunel.unitConfig.RequireMountsFor = [ "/var/lib/private/tuwunel" ];
  services.matrix-tuwunel = {
    enable = true;
    stateDirectory = "tuwunel";
    settings = {
      global = {
        unix_socket_path = "/run/tuwunel/tuwunel.sock";
        server_name = "joeldemars.com";
        well_known = {
          client = "https://matrix.joeldemars.com";
          server = "matrix.joeldemars.com:443";
          livekit_url = "https://matrix-rtc.joeldemars.com";
        };
        identity_provider = [
          {
            brand = "Authelia";
            name = "Authelia";
            client_id = "tuwunel";
            client_secret_file = config.sops.secrets."tuwunel/client_secret".path;
            issuer_url = "https://auth.joeldemars.com";
            callback_url = "https://matrix.joeldemars.com/_matrix/client/unstable/login/sso/callback/tuwunel";
          }
        ];
        new_user_displayname_suffix = "";
        login_with_password = false;
      };
    };
  };

  sops.secrets."livekit/keyFile" = { };
  services.livekit = {
    enable = true;
    keyFile = config.sops.secrets."livekit/keyFile".path;
    settings = {
      port = 7880;
      rtc = {
        tcp_port = 7881;
        udp_port = 7882;
        use_external_ip = true;
      };
    };
  };

  systemd.services.lk-jwt-service.environment = {
    LIVEKIT_FULL_ACCESS_HOMESERVERS = "joeldemars.com";
  };
  services.lk-jwt-service = {
    enable = true;
    keyFile = config.sops.secrets."livekit/keyFile".path;
    livekitUrl = "wss://matrix-rtc.joeldemars.com";
    port = 8081;
  };

  services.ntfy-sh = {
    enable = true;
    settings = {
      base-url = "https://notify.joeldemars.com";
      listen-http = "127.0.0.1:3004";
    };
  };

  systemd.services.vikunja.unitConfig.RequireMountsFor = [ "/var/lib/private/vikunja" ];
  services.vikunja = {
    enable = true;
    environmentFiles = [ config.sops.secrets."vikunja/environment".path ];
    frontendHostname = "todo.joeldemars.com";
    frontendScheme = "https";
    port = 3005;
    settings = {
      auth = {
        local.enabled = false;
        openid = {
          enabled = true;
          providers.authelia = {
            name = "Authelia";
            authurl = "https://auth.joeldemars.com";
            clientid = "vikunja";
          };
        };
      };
    };
  };

  services.librechat = {
    enable = true;
    enableLocalDB = true;
    dataDir = "/mnt/tub/librechat";
    credentialsFile = config.sops.secrets."librechat/environment".path;
    env = {
      HOST = "127.0.0.1";
      PORT = 3080;
      ALLOW_EMAIL_LOGIN = false;
      ALLOW_SOCIAL_LOGIN = true;
      ALLOW_SOCIAL_REGISTRATION = true;
      DOMAIN_CLIENT = "https://ai.joeldemars.com";
      DOMAIN_SERVER = "https://ai.joeldemars.com";
      OPENID_BUTTON_LABEL = "Log in with Authelia";
      OPENID_CALLBACK_URL = "/oauth/openid/callback";
      OPENID_CLIENT_ID = "librechat";
      OPENID_IMAGE_URL = " https://auth.joeldemars.com/favicon.ico";
      OPENID_ISSUER = "https://auth.joeldemars.com/.well-known/openid-configuration";
      OPENID_SCOPE = "openid profile email";
    };
    meilisearch.enable = true;
    settings = {
      version = "1.3.12";
      endpoints.custom = [
        {
          name = "DeepInfra";
          apiKey = "\${DEEPINFRA_API_KEY}";
          baseURL = "https://api.deepinfra.com/v1/openai";
          models = {
            default = [ "deepseek-ai/DeepSeek-V4.1-Flash" ];
            fetch = true;
          };
          titleModel = "meta-llama/Meta-Llama-3.1-8B-Instruct-Turbo";
        }
      ];
      interface = {
        contextUsage = true;
        contextCost = true;
      };
    };
  };
  services.mongodb.package = pkgs.mongodb-ce;
  services.meilisearch.masterKeyFile = config.sops.secrets."meilisearch/masterKey".path;

  services.firefox-syncserver = {
    enable = true;
    singleNode = {
      enable = true;
      url = "https://ffsync.joeldemars.com";
    };
    secrets = config.sops.secrets."firefox-syncserver/environment".path;
    database.type = "postgresql";
    settings.port = 5000;
  };
}
