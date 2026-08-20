{ config, pkgs, lib, ... }:

{
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv6.conf.all.forwarding" = 1;
  };

  sops = {
    secrets = {
      "wireguard/privateKey" = {};
      "ddns-updater/api_key" = {};
      "ddns-updater/secret_api_key" = {};
    };
    templates."ddns-updater-config.json" = {
      owner = "ddns-updater";
      group = "ddns-updater";
      content = ''
        {
          "settings": [
            {
              "provider": "porkbun",
              "domain": "joeldemars.com,*.joeldemars.com",
              "api_key": "${config.sops.placeholder."ddns-updater/api_key"}",
              "secret_api_key": "${config.sops.placeholder."ddns-updater/secret_api_key"}",
              "ip_version": "ipv4"
            },
            {
              "provider": "porkbun",
              "domain": "joeldemars.com,*.joeldemars.com",
              "api_key": "${config.sops.placeholder."ddns-updater/api_key"}",
              "secret_api_key": "${config.sops.placeholder."ddns-updater/secret_api_key"}",
              "ip_version": "ipv6",
              "ipv6_suffix": "::c126:32e0:c60:997a/64"
            }
          ]
        }
      '';
    };
  };

  networking.wireguard.interfaces = {
    wg0 = {
      ips = [ "10.16.73.1/24" "fd00:1673::1/64" ];
      listenPort = 51821;
      privateKeyFile = config.sops.secrets."wireguard/privateKey".path;
      postSetup = "${pkgs.wireguard-tools}/bin/wg addconf wg0 /mnt/tub/wireguard/peers.conf";
    };
  };

  networking.nat = {
    enable = true;
    enableIPv6 = true;
    externalInterface = "enp3s0";
    internalInterfaces = [ "wg0" ];
    internalIPv6s = [ "fd00:1673::/64" ];
  };

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;

  services.caddy = {
    enable = true;
    globalConfig = ''
      servers {
        # trusted_proxies static private_ranges
      }
    '';
    extraConfig = ''
      (public_proxy) {
        encode zstd gzip
        reverse_proxy localhost:{args[0]}
      }
      (proxy) {
        forward_auth localhost:9091 {
          uri /api/authz/forward-auth
          header_up -Remote-User
          copy_headers Remote-User Remote-Groups Remote-Name Remote-Email
        }
        import public_proxy {args[0]}
      }
    '';
    virtualHosts = {
      "joeldemars.com" = {
        extraConfig = "reverse_proxy /.well-known/matrix/* https://matrix.joeldemars.com";
      };
      "matrix.joeldemars.com".extraConfig = "import public_proxy 6167";
      "matrix-rtc.joeldemars.com".extraConfig = ''
        @jwt_service {
          path /sfu/get* /healthz* /get_token*
        }
        handle @jwt_service {
          import public_proxy 8081
        }
        handle {
          import public_proxy 7880
        }
      '';
      "test.joeldemars.com" = {
        extraConfig = "respond {http.request.remote.host}";
      };
      "auth.joeldemars.com" = {
        extraConfig = "import public_proxy 9091";
      };
      "ldap.joeldemars.com" = {
        extraConfig = "import proxy 17170";
      };
      "dns.joeldemars.com" = {
        extraConfig = "import proxy 3000";
      };
      "search.joeldemars.com".extraConfig = "import proxy 8888";
      "vault.joeldemars.com".extraConfig = ''
        forward_auth /admin* localhost:9091 {
          uri /api/authz/forward-auth
        }
        import public_proxy 8000
      '';
      "media.joeldemars.com".extraConfig = "import proxy 8096";
      "git.joeldemars.com".extraConfig = "import proxy 3001";
      "budget.joeldemars.com".extraConfig = "import proxy 5006";
      "photos.joeldemars.com".extraConfig = "import proxy 2283";
      "status.joeldemars.com".extraConfig = "import proxy 3002";
      "notify.joeldemars.com".extraConfig = "import proxy 3004";
    };
  };

  services.adguardhome = {
    enable = true;
    mutableSettings = false;
    settings = {
      http.doh.insecure_enabled = true;
      users = [];
      dhcp.enabled = false;
      dns = {
        ratelimit = 0;
        upstream_mode = "parallel";
        upstream_dns = [
          "https://dns.quad9.net/dns-query"
          "tls://dns.quad9.net"
          "https://dns.cloudflare.com/dns-query"
          "tls://one.one.one.one"
          "quic://dns.quad9.net"
        ];
        bootstrap_dns = [
          "9.9.9.9"
          "149.112.112.112"
          "2620:fe::9"
          "2620:fe::fe"
        ];
      };
      tls = {
        enabled = false;
      };
    } // (let
      domain_rewrite = pkgs.writeText "wireguard-domain-rewrite.txt" ''
        ||joeldemars.com^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;A;10.16.73.1
        ||joeldemars.com^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;AAAA;fd00:1673::1
      '';
    in {
      filtering.safe_fs_patterns = [ domain_rewrite ];
      filters = [
        {
          name = "AdGuard DNS filter";
          url = "https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt";
          enabled = true;
        }
        {
          name = "WireGuard domain rewrite";
          url = domain_rewrite;
          enabled = true;
        }
      ];
    });
  };

  users.users.ddns-updater = {
    isSystemUser = true;
    group = "ddns-updater";
  };
  users.groups.ddns-updater = {};
  systemd.services.ddns-updater.serviceConfig = {
    User = "ddns-updater";
    Group = "ddns-updater";
    DynamicUser = lib.mkForce false;
  };
  services.ddns-updater = {
    enable = true;
    environment = {
      SERVER_ENABLED = "no";
      CONFIG_FILEPATH = config.sops.templates."ddns-updater-config.json".path;
    };
  };

  # Open ports in the firewall.
  networking.firewall.allowedTCPPorts = [ 22 80 443 445 2222 7881 ];
  networking.firewall.allowedUDPPorts = [ 53 443 7882 51821 ];
}
