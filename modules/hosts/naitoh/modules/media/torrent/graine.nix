{
  flake.modules.nixos.naitoh =
    { config, pkgs, ... }:
    {
      me.services.graine = {
        subdomain = "graine";
        port = 3000;
        sso = true;
      };

      virtualisation.oci-containers.containers.graine =
        let
          name = "ghcr.io/0x7375/graine";
          version = "latest";
        in
        {
          image = name + ":" + version;

          imageFile = pkgs.dockerTools.pullImage {
            imageName = name;
            imageDigest = "sha256:3c3e2eee1ceed9d05dcbb8f560d012eb47febe4a2a2dc6667a58b7aed1e683ef";
            sha256 = "sha256-70AB9g3K10Lv60lHgjG81Fqe3fe5nXVlKUNxGJGIYaU=";

            finalImageTag = version;
          };

          extraOptions = [ "--network=host" ];

          volumes =
            let
              graineConfig = (pkgs.formats.toml { }).generate "graine.toml" {
                qbittorrent_address = "http://127.0.0.1:${toString config.nixflix.torrentClients.qbittorrent.webuiPort}";
                password_file = "/run/secrets/qbittorrent-pw";

                disk_path = "/data/shared";
                high_watermark = 0.85;
                low_watermark = 0.82;
                grace_days = 7;

                listen = "127.0.0.1:3000";
                interval_seconds = 3600;
                web_dir = "/opt/graine/web";

                managed_categories = [
                  "autobrr"
                  "sonarr"
                  "radarr"
                ];

                trackers = [
                  {
                    name = "DIGITALCORE";
                    hosts = [
                      "tracker.digitalcore.club"
                      "trackerprxy.digitalcore.club"
                    ];
                  }
                  {
                    name = "V3X";
                    hosts = [
                      "tk.v3x.tw"
                      "announce.v3x.club"
                    ];
                  }
                  {
                    name = "C411";
                    hosts = [
                      "c411.org"
                      "tk.c411.tw"
                    ];
                  }
                  {
                    name = "TR4KER";
                    hosts = [ "tk.tr4ker.net" ];
                  }
                  {
                    name = "SPEEDAPP";
                    hosts = [
                      "ramjet.speedapp.io"
                      "ramjet.speedapp.to"
                      "ramjet.speedappio.org"
                    ];
                  }
                  {
                    name = "SEEDCORE";
                    hosts = [ "seedcore.net" ];
                  }
                ];
              };
            in
            [
              "${graineConfig}:/etc/graine/config.toml:ro"
              "${config.sops.secrets."qbittorrent/pw".path}:/run/secrets/qbittorrent-pw:ro"
              "/var/lib/graine:/var/lib/graine"
              "/data/shared:/data/shared:ro"
            ];
        };

      systemd.tmpfiles.rules = [
        "d /var/lib/graine 0700 root root - -"
      ];

      persist.directories = [
        "/var/lib/graine"
      ];
    };
}
