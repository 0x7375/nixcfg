{
  flake.modules.nixos.naitoh =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    let
      inherit (config.me) services;
      inherit (services.ntfy) port url;
    in
    {
      options.me.ntfyNotify = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = toString (
          pkgs.writeShellScript "ntfy-notify"
            # bash
            ''
              ${lib.getExe pkgs.curl} -fsS \
                  --output /dev/null \
                  --connect-timeout 5 \
                  --max-time 15 \
                  --retry 5 \
                  --retry-connrefused \
                  --retry-delay 2 \
                  --header @- \
                  --data-raw "$1" \
                "http://127.0.0.1:${toString config.me.services.ntfy.port}/status" \
                <<< "Authorization: Bearer $(< "${config.sops.secrets."ntfy/token".path}")"
            ''
        );
      };

      config = {
        me.services.ntfy = {
          subdomain = "notify";
          port = 8719;
        };

        me.hostSecrets."ntfy/token" = { };
        me.hostSecrets."ntfy/pw_hash" = { };

        sops.templates."ntfy-env".content =
          # ini
          ''
            NTFY_AUTH_USERS='publisher:${config.sops.placeholder."ntfy/pw_hash"}:user'
            NTFY_AUTH_TOKENS='publisher:${config.sops.placeholder."ntfy/token"}'
          '';

        persist.directories = [
          {
            directory = "/var/lib/private/ntfy-sh";
            user = "nobody";
            group = "nogroup";
            mode = "0755";
          }
        ];

        services.ntfy-sh = {
          enable = true;
          environmentFile = config.sops.templates."ntfy-env".path;

          settings = {
            base-url = url;
            listen-http = "127.0.0.1:${toString port}";

            auth-file = "/var/lib/ntfy-sh/user.db";
            auth-default-access = "read-only";
            auth-access = [ "publisher:*:rw" ];
            enable-signup = false;
          };
        };

        systemd.units."service.d/10-notify-on-failure.conf".text = ''
          [Unit]
          OnFailure=service-failure-notify@%N.service
        '';

        # notify on any service failure
        systemd.units."service-failure-notify@.service.d/10-notify-on-failure.conf".enable = false;
        # blacklist a noisy service with
        # systemd.units."servicename.service.d/10-notify-on-failure.conf".enable = false;

        systemd.services."service-failure-notify@" =
          let
            failureNotifier = pkgs.writeShellApplication {
              name = "service-failure-notify";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.systemd
              ];
              text = ''
                unit="$1"
                url="http://127.0.0.1:${toString port}/status"

                notify() {
                  ${config.me.ntfyNotify} "Service $unit failed" || true
                }

                unresolved() {
                  local state
                  state="$(systemctl show --property=ActiveState --value "$unit" 2>/dev/null || true)"

                  case "$state" in
                    failed|activating|deactivating) return 0 ;;
                    *) return 1 ;;
                  esac
                }

                wait_and_check() {
                  local remaining="$1"

                  while (( remaining > 0 )); do
                    sleep 5
                    remaining=$((remaining - 5))

                    if ! unresolved; then
                      return 1
                    fi
                  done

                  return 0
                }

                notify

                for delay in 320 600 2700; do
                  wait_and_check "$delay" || exit 0
                  notify
                done

                while true; do
                  wait_and_check 86400 || exit 0
                  notify
                done
              '';
            };
          in
          {
            description = "Send notification when a service fails";
            after = [ "ntfy-sh.service" ];
            requires = [ "ntfy-sh.service" ];

            serviceConfig = {
              Type = "exec";

              LoadCredential = [
                "ntfy_token:${config.sops.secrets."ntfy/token".path}"
              ];

              ExecStart = "${failureNotifier}/bin/service-failure-notify %i";
            };
          };
      };
    };
}
