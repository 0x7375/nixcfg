{
  flake.modules.nixos.naitoh =
    { config, pkgs, ... }:
    {
      services.watchdogd.enable = true;
      boot.kernelParams = [
        "panic=10"
        "iTCO_wdt.nowayout=1"
      ];

      systemd.services.crash-notifier = {
        description = "Notify if previous boot ended in a crash";
        wantedBy = [ "multi-user.target" ];
        after = [
          "network-online.target"
          "ntfy-sh.service"
        ];

        wants = [
          "network-online.target"
          "ntfy-sh.service"
        ];

        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          StateDirectory = "crash-notifier";

          LoadCredential = [
            "ntfy_token:${config.sops.secrets."ntfy/token".path}"
          ];
        };

        script =
          # bash
          ''
            MARKER="/var/lib/crash-notifier/clean_exit"

            if [ ! -f "$MARKER" ]; then
              for i in {1..10}; do
                ${config.me.ntfyNotify} "Server crashed, rebooted" && break
                echo "Notification failed. Retrying in 5s..."
                sleep 5
              done
            fi

            rm -f "$MARKER"
          '';

        preStop = ''
          touch /var/lib/crash-notifier/clean_exit
        '';
      };
    };
}
