{
  flake.modules.nixos.secrets =
    {
      config,
      lib,
      pkgs,
      mv,
      ...
    }:
    let
      inherit (config.me.services.attic) url;
      # stable attic failed to watch store properly
      attic = mv.versions.attic-client."0-unstable-2026-07-06";
    in
    {
      sops.secrets.attic_access_token.owner = config.me.user;

      sops.templates.attic_netrc = {
        owner = config.me.user;
        content = ''
          machine cache.0xaa.me
          login attic
          password ${config.sops.placeholder.attic_access_token}
        '';
      };

      packages = [ attic ];

      systemd.services.attic-watch-store = {
        description = "Attic watch store";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        environment.ATTIC_SERVER = url;
        startLimitIntervalSec = 0;
        serviceConfig = {
          LoadCredential = [ "token:${config.sops.secrets.attic_access_token.path}" ];

          ExecStartPre = pkgs.writeShellScript "attic-login" ''
            TOKEN=$(cat $CREDENTIALS_DIRECTORY/token)
            ${lib.getExe pkgs.attic-client} login local ${url} $TOKEN
          '';
          ExecStart = "${lib.getExe attic} watch-store default";
          Restart = "always";
          RestartSec = 15;
          KillMode = "control-group";
          KillSignal = "SIGTERM";
        };
      };

      nix.settings = {
        substituters = [ "${url}/default" ];
        trusted-public-keys = [ "default:VbeXg6jEaGj+UQTVyrZIMsyUCZy8Qooy4DiRyrqsikM=" ];
        netrc-file = config.sops.templates.attic_netrc.path;
      };
    };
}
