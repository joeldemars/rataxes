{
  config,
  pkgs,
  lib,
  ...
}:

{
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv6.conf.all.forwarding" = 1;
  };

  sops = {
    secrets = {
      "wireguard/privateKey" = { };
      "ddclient/porkbunApiKeys" = { };
      "acme/environment" = { };
    };
  };

  networking.wireguard.interfaces = {
    wg0 = {
      ips = [
        "10.16.73.1/24"
        "fd00:1673::1/64"
      ];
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

  users.users.caddy.extraGroups = [
    "acme"
    "authelia-main"
    "forgejo"
    "grafana"
    "tuwunel"
  ];

  services.caddy = {
    enable = true;
    extraConfig = ''
      (common) {
        tls /var/lib/acme/joeldemars.com/fullchain.pem /var/lib/acme/joeldemars.com/key.pem
        encode zstd gzip
        header {
          Strict-Transport-Security "max-age=31536000; includeSubDomains"
          X-Content-Type-Options "nosniff"
          Referrer-Policy "strict-origin-when-cross-origin"
          -Server
        }
      }
      (auth) {
        forward_auth {args[0]} unix//run/authelia-main/authelia.sock {
          uri /api/authz/forward-auth
          copy_headers Remote-User Remote-Groups Remote-Name Remote-Email
        }
      }
      (public_proxy) {
        import common
        reverse_proxy {args[0]}
      }
      (proxy) {
        import auth *
        import public_proxy {args[0]}
      }
      (static) {
        import common
        import auth *
        root * {args[0]}
        try_files {path} /index.html
        file_server
      }
    '';
    virtualHosts = {
      "joeldemars.com".extraConfig = ''
        import common
        reverse_proxy /.well-known/matrix/* https://matrix.joeldemars.com
      '';
      "ai.joeldemars.com".extraConfig = "import proxy 127.0.0.1:3080";
      "auth.joeldemars.com".extraConfig = "import public_proxy unix//run/authelia-main/authelia.sock";
      "budget.joeldemars.com".extraConfig = "import proxy 127.0.0.1:5006";
      "chat.joeldemars.com".extraConfig = "import static ${pkgs.cinny}";
      "dns.joeldemars.com".extraConfig = "import proxy 127.0.0.1:3000";
      "ffsync.joeldemars.com".extraConfig = "import proxy 127.0.0.1:5000";
      "git.joeldemars.com".extraConfig = "import proxy unix//run/forgejo/forgejo.sock";
      "matrix.joeldemars.com".extraConfig = "import public_proxy unix//run/tuwunel/tuwunel.sock";
      "matrix-rtc.joeldemars.com".extraConfig = ''
        import common
        @jwt_service path /sfu/get* /healthz* /get_token*
        handle @jwt_service {
          reverse_proxy 127.0.0.1:8081
        }
        handle {
          reverse_proxy 127.0.0.1:7880
        }
      '';
      "media.joeldemars.com".extraConfig = "import proxy 127.0.0.1:8096";
      "notify.joeldemars.com".extraConfig = ''
        import common
        import auth *
        reverse_proxy 127.0.0.1:3004 {  # ntfy gives an error when
          header_up -Authorization      # user doesn't exist, even
        }                               # for world-accessible endpoints
      '';
      "pdf.joeldemars.com".extraConfig = "import static ${pkgs.bentopdf}";
      "photos.joeldemars.com".extraConfig = "import proxy 127.0.0.1:2283";
      "search.joeldemars.com".extraConfig = "import proxy 127.0.0.1:8888";
      "status.joeldemars.com".extraConfig = "import proxy unix//run/grafana/grafana.sock";
      "todo.joeldemars.com".extraConfig = "import proxy 127.0.0.1:3005";
      "users.joeldemars.com".extraConfig = "import proxy 127.0.0.1:17170";
      "vault.joeldemars.com".extraConfig = ''
        import auth /admin*
        import public_proxy 127.0.0.1:8000
      '';
    };
  };

  services.adguardhome = {
    enable = true;
    mutableSettings = false;
    settings = {
      http.doh.insecure_enabled = true;
      users = [ ];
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
    }
    // (
      let
        domain_rewrite = pkgs.writeText "wireguard-domain-rewrite.txt" ''
          ||joeldemars.com^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;A;10.16.73.1
          ||joeldemars.com^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;AAAA;fd00:1673::1
        '';
        hostname_rewrite = pkgs.writeText "wireguard-hostname-rewrite.txt" ''
          rataxes^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;A;10.16.73.1
          rataxes^$client=10.16.73.0/24|fd00:1673::/64,dnsrewrite=NOERROR;AAAA;fd00:1673::1
        '';
      in
      {
        filtering.safe_fs_patterns = [
          domain_rewrite
          hostname_rewrite
        ];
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
      }
    );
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

  security.acme = {
    acceptTerms = true;
    certs."joeldemars.com" = {
      environmentFile = config.sops.secrets."acme/environment".path;
      dnsProvider = "porkbun";
      reloadServices = [ "caddy.service" ];
      extraDomainNames = [ "*.joeldemars.com" ];
    };
  };

  # Open ports in the firewall.
  networking.firewall.allowedTCPPorts = [
    22
    80
    443
    445
    2222
    7881
  ];
  networking.firewall.allowedUDPPorts = [
    53
    443
    7882
    51821
  ];
}
