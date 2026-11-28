{
  flake.modules.nixos.naitoh =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    let
      inherit (lib) getExe;
    in
    {
      sops.secrets.coordinates.owner = config.me.user;

      systemd.services.auto-theme = {
        description = "Automatic theme switching based on solar elevation";
        wantedBy = [ "multi-user.target" ];
        after = [ "time-sync.target" ];
        wants = [ "time-sync.target" ];

        path = [ pkgs.sunwait ];

        environment.TINTED_DIR = config.vars.TINTED_DIR;

        serviceConfig = {
          User = config.me.user;
          Restart = "on-failure";
          RestartSec = 5;
        };

        script = ''
          coordinates=$(cat ${config.sops.secrets.coordinates.path})
          IFS=: read -r lat lon <<< "$coordinates"

          location=("''${lat}N" "''${lon}E")
          previous=""

          while true; do
            status=0
            sunwait poll angle 3 "''${location[@]}" >/dev/null || status=$?

            case "$status" in
              2) theme=light ;;
              3) theme=dark ;;
              *) exit 1 ;;
            esac

            ${getExe pkgs.my.swap-theme} "$theme"

            sunwait wait angle 3 "''${location[@]}"
            sleep 2
          done
        '';
      };
    };
}
