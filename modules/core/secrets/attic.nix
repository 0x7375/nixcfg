{
  flake.modules.nixos.secrets =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.me.services.attic) url;

      queue = "/nix/var/nix/gcroots/attic-upload";

      # Queue successful build outputs and protect them from garbage collection.
      enqueue = pkgs.writeShellScript "attic-enqueue" ''
        set -eu
        umask 077

        ${pkgs.coreutils}/bin/mkdir -p "${queue}"

        read -ra outputs <<< "$OUT_PATHS"

        for store_path in "''${outputs[@]}"; do
          ${pkgs.coreutils}/bin/ln -sfnT \
            "$store_path" "${queue}/''${store_path##*/}"
        done
      '';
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

      packages = [ pkgs.attic-client ];

      systemd.timers.attic-upload = {
        description = "Upload queued Nix store paths";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "minutely";
          AccuracySec = "5s";
        };
      };

      systemd.services.attic-upload = {
        description = "Upload queued Nix store paths to Attic";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];

        path = [ pkgs.coreutils ];

        unitConfig.ConditionPathExistsGlob = "${queue}/*";

        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = "1h";
          LoadCredential = [
            "token:${config.sops.secrets.attic_access_token.path}"
          ];
        };

        script = ''
          set -eu
          shopt -s nullglob

          roots=( "${queue}"/* )

          if (( ''${#roots[@]} == 0 )); then
            exit 0
          fi

          TOKEN=$(cat "$CREDENTIALS_DIRECTORY/token")
          ${lib.getExe pkgs.attic-client} login local ${url} "$TOKEN"

          # Upload queued paths in batches.
          for ((i = 0; i < ''${#roots[@]}; i += 128)); do
            batch=( "''${roots[@]:i:128}" )
            paths=()

            for root in "''${batch[@]}"; do
              paths+=( "/nix/store/''${root##*/}" )
            done

            ${lib.getExe pkgs.attic-client} push local:default "''${paths[@]}"

            # Release GC roots only after a successful upload.
            rm -- "''${batch[@]}"
          done
        '';
      };

      nix.settings = {
        post-build-hook = "${enqueue}";
        substituters = [ "${url}/default" ];
        trusted-public-keys = [ "default:GKUOd1hX08e34VYAfhecGYKfYfzChemDnzO9E3Mv6qE=" ];
        netrc-file = config.sops.templates.attic_netrc.path;
      };
    };
}
