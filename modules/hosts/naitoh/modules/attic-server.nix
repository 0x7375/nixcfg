{
  flake.modules.nixos.naitoh =
    { mv, config, ... }:
    let
      inherit (config.me.services.attic) port url;
      # stable attic failed to watch store properly
      attic = mv.versions.attic-server."0-unstable-2026-07-06";
    in
    {
      me.hostSecrets.attic_server_token = { };
      sops.templates."attic.env".content =
        # bash
        ''
          ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=${config.sops.placeholder.attic_server_token}
        '';

      persist.directories = [
        {
          directory = "/var/lib/private/atticd";
          user = "nobody";
          group = "nogroup";
          mode = "0755";
        }
      ];

      services.atticd = {
        enable = true;
        package = attic;
        environmentFile = config.sops.templates."attic.env".path;
        settings = {
          listen = "127.0.0.1:${toString port}";
          api-endpoint = url + "/";
          jwt = { };

          chunking = {
            nar-size-threshold = 64 * 1024;
            min-size = 16 * 1024;
            avg-size = 256 * 1024;
            max-size = 256 * 1024;
          };

          garbage-collection = {
            default-retention-period = "6 months";
          };
        };
      };
    };
}
