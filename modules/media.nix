 { config, pkgs, lib, ... }:

{
  sops = {
    secrets = {
      "smtp/username" = {};
      "smtp/password" = {};
      "immich/clientSecret" = {
        owner = "immich";
        group = "immich";
      };
    };
  };

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver
      intel-compute-runtime-legacy1
    ];
  };

  systemd.services.jellyfin.unitConfig.requiresMountsFor = [ "/mnt/tub/media" ];
  services.jellyfin = {
    enable = true;
    dataDir = "/mnt/tub/jellyfin";
    #forceEncodingConfig = true;
    hardwareAcceleration = {
      enable = true;
      type = "qsv";
      device = "/dev/dri/renderD128";
    };
    transcoding = {
      hardwareDecodingCodecs = {
        h264 = true;
        hevc = true;
        mpeg2 = true;
        vc1 = true;
        vp8 = true;
        hevc10bit = false;
      };
      enableHardwareEncoding = true;
      hardwareEncodingCodecs.hevc = true;
    };
  };

  services.samba = {
    enable = true;
    settings = {
      global = {
        security = "user";
        "map to guest" = "Bad User";
        "guest account" = "nobody";
      };
      "media" = {
        "path" = "/mnt/tub/media";
        "browseable" = "yes";
        "read only" = "no";
        "guest ok" = "yes";
        "create mask" = "0644";
        "directory mask" = "0777";
        "force user" = "nobody";
        "force group" = "nogroup";
      };
      "data" = {
        "path" = "/mnt/tub/data";
        "browseable" = "yes";
        "read only" = "no";
        "guest ok" = "yes";
        "create mask" = "0644";
        "directory mask" = "0777";
        "force user" = "nobody";
        "force group" = "nogroup";
      };
    };
  };

  systemd.services.immich.unitConfig.requiresMountsFor = [ "/mnt/tub/immich" ];
  services.immich = {
    enable = true;
    package = pkgs.unstable.immich;
    host = "127.0.0.1";
    mediaLocation = "/mnt/tub/immich";
    settings = {
      server.externalDomain = "https://photos.joeldemars.com";
      oauth = {
        enabled = true;
        autoLaunch = true;
        autoRegister = true;
        clientId = "immich";
        clientSecret._secret = config.sops.secrets."immich/clientSecret".path;
        issuerUrl = "https://auth.joeldemars.com";
        scope = "openid email profile immich_scope";
        roleClaim = "immich_role";
        storageLabelClaim = "uid";
      };
      passwordLogin.enabled = false;
      ffmpeg = {
        accel = "qsv";
        accelDecode = true;
        targetVideoCodec = "hevc";
        crf = 28;
        maxBitrate = "3M";
        acceptedVideoCodecs = [ "h264" "hevc" "vp9" "av1" ];
        transcode = "bitrate";
      };
    };
  };
}
