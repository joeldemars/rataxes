{ config, pkgs, lib, ... }:

{

  sops = {
    secrets = {
      "grafana/environment" = {};
    };
  };

  services.prometheus = {
    enable = true;
    scrapeConfigs = [
      {
        job_name = "node";
        static_configs = [
          {
            targets = [ "127.0.0.1:9100" ];
          }
        ];
      }
    ];
    exporters.node.enable = true;
  };

  systemd.services.grafana.serviceConfig.EnvironmentFile = config.sops.secrets."grafana/environment".path;
  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = 3002;
        domain = "status.joeldemars.com";
      };
      security.secret_key = "$__env{SECRET_KEY}";
      "auth.anonymous" = {
        enabled = true;
        org_role = "Admin";
      };
    };
  };
}
