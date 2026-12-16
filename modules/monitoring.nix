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

  systemd.services.grafana.serviceConfig.EnvironmentFile =
    config.sops.secrets."grafana/environment".path;
  services.grafana = {
    enable = true;
    settings = {
      server = {
        protocol = "socket";
        socket = "/run/grafana/grafana.sock";
        socket_mode = "0660";
        domain = "status.joeldemars.com";
      };
      security.secret_key = "$__env{SECRET_KEY}";
      "auth.anonymous" = {
        enabled = true;
        org_role = "Admin";
      };
    };
    provision = {
      enable = true;
      dashboards.settings.providers = [
        {
          name = "default";
          options.path = "/etc/grafana/dashboards";
        }
      ];
    };
  };

  environment.etc."grafana/dashboards/node-exporter.json".source = pkgs.fetchurl {
    url = "https://grafana.com/api/dashboards/1860/revisions/45/download";
    hash = "sha256-GExrdAnzBtp1Ul13cvcZRbEM6iOtFrXXjEaY6g6lGYY=";
  };
}
