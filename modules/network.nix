{ config, pkgs, lib, ... }:

{
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv6.conf.all.forwarding" = 1;
  };

  sops = {
    secrets = {
      "wireguard/privateKey" = {};
      "ddclient/porkbunApiKeys" = {};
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

  users.users.caddy.extraGroups = [ "authelia-main" "forgejo" "grafana" "tuwunel" ];

  services.caddy = {
    enable = true;
    enableReload = false;
    globalConfig = "admin off";
    extraConfig = ''
      (headers) {
        header {
          Strict-Transport-Security "max-age=31536000; includeSubDomains"
          X-Content-Type-Options "nosniff"
          Referrer-Policy "strict-origin-when-cross-origin"
          -Server
        }
      }
      (public_proxy) {
        encode zstd gzip
        import headers
        reverse_proxy {args[0]}
      }
      (proxy) {
        forward_auth unix//run/authelia-main/authelia.sock {
          uri /api/authz/forward-auth
          header_up -Remote-User
          copy_headers Remote-User Remote-Groups Remote-Name Remote-Email
        }
        import public_proxy {args[0]}
      }
    '';
    virtualHosts = {
      "joeldemars.com" = {
        extraConfig = ''
          import headers
          reverse_proxy /.well-known/matrix/* https://matrix.joeldemars.com
        '';
      };
      "matrix.joeldemars.com".extraConfig = "import public_proxy unix//run/tuwunel/tuwunel.sock";
      "matrix-rtc.joeldemars.com".extraConfig = ''
        @jwt_service {
          path /sfu/get* /healthz* /get_token*
        }
        handle @jwt_service {
          import public_proxy 127.0.0.1:8081
        }
        handle {
          import public_proxy 127.0.0.1:7880
        }
      '';
      "todo.joeldemars.com".extraConfig = "import proxy 127.0.0.1:3005";
      "test.joeldemars.com" = {
        extraConfig = "respond {http.request.remote.host}";
      };
      "auth.joeldemars.com" = {
        extraConfig = "import public_proxy unix//run/authelia-main/authelia.sock";
      };
      "ldap.joeldemars.com" = {
        extraConfig = "import proxy 127.0.0.1:17170";
      };
      "dns.joeldemars.com" = {
        extraConfig = "import proxy 127.0.0.1:3000";
      };
      "search.joeldemars.com".extraConfig = "import proxy 127.0.0.1:8888";
      "vault.joeldemars.com".extraConfig = ''
        forward_auth /admin* unix//run/authelia-main/authelia.sock {
          uri /api/authz/forward-auth
        }
        import public_proxy 127.0.0.1:8000
      '';
      "media.joeldemars.com".extraConfig = "import proxy 127.0.0.1:8096";
      "git.joeldemars.com".extraConfig = "import proxy unix//run/forgejo/forgejo.sock";
      "budget.joeldemars.com".extraConfig = "import proxy 127.0.0.1:5006";
      "photos.joeldemars.com".extraConfig = "import proxy 127.0.0.1:2283";
      "status.joeldemars.com".extraConfig = "import proxy unix//run/grafana/grafana.sock";
      "notify.joeldemars.com".extraConfig = ''
        import headers
        forward_auth unix//run/authelia-main/authelia.sock {
          uri /api/authz/forward-auth
        }
        encode zstd gzip
        reverse_proxy 127.0.0.1:3004 {  # ntfy gives an error when
          header_up -Authorization      # user doesn't exist, even
        }                               # for world-accessible endpoints
      '';
      "ai.joeldemars.com".extraConfig = "import proxy 127.0.0.1:3080";
      "pdf.joeldemars.com".extraConfig = ''
        import headers
        forward_auth unix//run/authelia-main/authelia.sock {
          uri /api/authz/forward-auth
        }
        encode zstd gzip
        root * ${pkgs.bentopdf}
        try_files {path} /index.html
        file_server
      '';
      "chat.joeldemars.com".extraConfig = ''
        import headers
        forward_auth unix//run/authelia-main/authelia.sock {
          uri /api/authz/forward-auth
        }
        encode zstd gzip
        root * ${pkgs.cinny}
        try_files {path} /index.html
        file_server
      '';
      "ffsync.joeldemars.com".extraConfig = "import proxy 127.0.0.1:5000";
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
        bind_hosts = [
          "127.0.0.1"
          "192.168.86.129"
          "10.16.73.1"
          "::1"
          "fd00:1673::1"
        ];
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
        hostsfile_enabled = false;
      };
      tls = {
        enabled = false;
      };
    } // (let
      domain_rewrite = pkgs.writeText "wireguard-domain-rewrite.txt" ''
        ||joeldemars.com^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;A;10.16.73.1
        ||joeldemars.com^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;AAAA;fd00:1673::1
      '';
      hostname_rewrite = pkgs.writeText "wireguard-hostname-rewrite.txt" ''
        rataxes^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;A;10.16.73.1
        rataxes^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;AAAA;fd00:1673::1
      '';
    in {
      filtering.safe_fs_patterns = [ domain_rewrite hostname_rewrite ];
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
        {
          name = "WireGuard hostname rewrite";
          url = hostname_rewrite;
          enabled = true;
        }
      ];
    });
  };

  services.ddclient = {
    enable = true;
    secretsFile = config.sops.secrets."ddclient/porkbunApiKeys".path;
    domains = [
      "joeldemars.com"
      "*.joeldemars.com"
    ];
    usev4 = "webv4";
    usev6 = "disabled";
    protocol = "porkbun";
    extraConfig = "root-domain=joeldemars.com";
  };

  # Open ports in the firewall.
  networking.firewall.allowedTCPPorts = [ 22 80 443 445 2222 7881 ];
  networking.firewall.allowedUDPPorts = [ 53 443 7882 51821 ];
}
