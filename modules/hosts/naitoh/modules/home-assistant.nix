{
  flake.modules.nixos.naitoh =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    let
      stateDir = "/data/main/.state/home-assistant";

      configuration =
        pkgs.writeText "configuration.yaml"
          # yaml
          ''
            default_config:

            homeassistant:
              name: Home
              time_zone: ${config.time.timeZone}
              unit_system: metric
              currency: EUR
              country: FR

            automation: !include automations.yaml
            script: !include scripts.yaml
            scene: !include scenes.yaml

            recorder:
              purge_keep_days: 7

            auth_oidc:
              client_id: "04db64b6-3287-4dcb-89e7-cf48826c67b2"
              discovery_url: "https://id.0xaa.me/.well-known/openid-configuration"
              display_name: "Pocket ID"
              roles:
                admin: "admins"
              features:
                default_redirect: true
          '';
    in
    {
      me.services.home-assistant = {
        subdomain = "ha";
        port = 8123;
      };

      systemd.tmpfiles.settings.home-assistant = {
        "${stateDir}".d = {
          group = "root";
          user = "root";
          mode = "0700";
        };

        "${stateDir}/automations.yaml".f.argument = "[]";
        "${stateDir}/scripts.yaml".f.argument = "{}";
        "${stateDir}/scenes.yaml".f.argument = "[]";
      };

      virtualisation.oci-containers.containers.home-assistant =
        let
          name = "ghcr.io/home-assistant/home-assistant";
          version = "2026.12.0";
        in
        {
          image = name + ":" + version;

          imageFile = pkgs.dockerTools.pullImage {
            imageName = name;
            imageDigest = "sha256:c9919da0a62f34530d1c640e15c4ec145e86360e22c30d6c55fb59304824f6b6";
            sha256 = "sha256-izsSdebmRlM11+MJ8TYnoD1P56yaZl6h/Su+oDvUSn0=";

            finalImageTag = version;
          };

          extraOptions = [
            "--network=host"
            "--cap-add=NET_ADMIN"
            "--cap-add=NET_RAW"
          ];

          volumes = [
            "${stateDir}:/config"
            "${configuration}:/config/configuration.yaml:ro"
            "/run/dbus:/run/dbus:ro"
          ];

          environment.TZ = config.time.timeZone;
        };
    };
}
