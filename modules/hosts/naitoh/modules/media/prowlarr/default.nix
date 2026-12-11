{
  flake.modules.nixos.naitoh =
    {
      lib,
      mv,
      config,
      ...
    }:
    {
      me.services.prowlarr = {
        subdomain = "indexer";
        inherit (config.nixflix.prowlarr.config.hostConfig) port;
        sso = true;
      };

      me.hostSecrets."prowlarr/api_key" = { };

      me.hostSecrets."indexers/c411" = { };
      me.hostSecrets."indexers/tr4ker" = { };
      me.hostSecrets."indexers/v3x" = { };
      me.hostSecrets."indexers/rutracker" = { };
      me.hostSecrets."indexers/speedapp" = { };
      me.hostSecrets."indexers/yggreborn" = { };
      me.hostSecrets."indexers/seedcore" = { };
      me.hostSecrets."indexers/digitalcore" = { };

      networking.enableIPv6 = false;

      systemd.services.prowlarr.preStart =
        let
          trackers = [
            "c411"
            "tr4ker"
            "v3x"
            "yggreborn-api"
          ];
        in
        # bash
        ''
          DATA_DIR="${config.nixflix.prowlarr.dataDir}"
          mkdir -p "$DATA_DIR/Definitions/Custom"

          ${lib.concatMapStrings (tracker: ''
            cp ${./${tracker}.yml} "$DATA_DIR/Definitions/Custom/${tracker}-custom.yml"
            chmod 644 "$DATA_DIR/Definitions/Custom/${tracker}-custom.yml"
          '') trackers}
        '';

      services.flaresolverr.package = mv.latest.flaresolverr;

      nixflix = {
        flaresolverr.enable = true;
        prowlarr = {
          enable = true;
          package = mv.latest.prowlarr;
          config = {
            apiKey._secret = config.sops.secrets."prowlarr/api_key".path;
            hostConfig = {
              bindAddress = "127.0.0.1";
              authenticationMethod = "external";
              authenticationRequired = "enabled";
              username = null;
              password = null;
            };
            indexers =
              let
                tags = [ "flaresolverr" ];
                withSolver = name: { inherit name tags; };
              in
              [
                { name = "Knaben"; }
                { name = "LimeTorrents"; }
                { name = "Nyaa.si"; }
                { name = "Tokyo Toshokan"; }
                (withSolver "1337x")
                (withSolver "Uindex")
                (withSolver "Torrent Downloads")
                {
                  name = "C411 (Custom)";
                  apikey._secret = config.sops.secrets."indexers/c411".path;
                  priority = 10;
                  multilang = true;
                  multilanguage = 5;
                }
                {
                  name = "TR4KER (Custom)";
                  apikey._secret = config.sops.secrets."indexers/tr4ker".path;
                  priority = 10;
                  multilang = true;
                  multilanguage = 5;
                }
                {
                  name = "V3X (Custom)";
                  apikey._secret = config.sops.secrets."indexers/v3x".path;
                  priority = 5;
                  multilang = true;
                  multilanguage = 5;
                }
                {
                  name = "YggReborn (API) (Custom)";
                  passkey._secret = config.sops.secrets."indexers/yggreborn".path;
                  priority = 10;
                  multilang = true;
                  multilanguage = 5;
                }
                {
                  name = "SpeedApp.io";
                  email = "revenge.spiritual345@0xaa.me";
                  password._secret = config.sops.secrets."indexers/speedapp".path;
                  priority = 15;
                }
                {
                  name = "SeedCore (API)";
                  apikey._secret = config.sops.secrets."indexers/seedcore".path;
                  priority = 15;
                }
                {
                  name = "DigitalCore (API)";
                  apikey._secret = config.sops.secrets."indexers/digitalcore".path;
                  priority = 12;
                }
                # not until this is merged ig https://github.com/FlareSolverr/FlareSolverr/pull/1809
                # (
                #   (withSolver "RuTracker.org")
                #   // {
                #     username = "seldom511";
                #     password._secret = config.sops.secrets."indexers/rutracker".path;
                #     russianLetters = true;
                #     addRussianToTitle = false;
                #     priority = 20;
                #   }
                # )
              ];
          };
        };
      };
    };
}
