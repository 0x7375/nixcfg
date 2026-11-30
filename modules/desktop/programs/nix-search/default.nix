{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      ...
    }:
    {
      persistUser.directories = [
        ".cache/nix-search-tv"
      ];

      systemd.timers.clone-repos = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "daily";
          Persistent = true;
        };
      };

      systemd.services.clone-repos.serviceConfig = {
        Type = "oneshot";
        User = config.me.user;
        ExecStart = lib.getExe config.me.cloneRepos;
      };
    };

  flake.modules.darwin.desktop =
    {
      config,
      lib,
      ...
    }:
    {
      launchd.user.agents.clone-repos = {
        command = lib.getExe config.me.cloneRepos;

        serviceConfig = {
          RunAtLoad = true;
          StartCalendarInterval = {
            Hour = 0;
            Minute = 0;
          };
          StandardOutPath = "/tmp/clone-repos.log";
          StandardErrorPath = "/tmp/clone-repos.log";
        };
      };
    };

  flake.modules.generic.desktop =
    {
      pkgs,
      lib,
      inputs,
      ...
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
    in
    {
      options.me.cloneRepos = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        default = pkgs.writeShellApplication {
          name = "clone-repos";

          runtimeInputs = with pkgs; [
            git
            openssh
            coreutils
          ];

          text = ''
            mkdir -p "$HOME/repos"
            status=0

            while read -r name url; do
              [[ -z "$name" ]] && continue
              target="$HOME/repos/$name"

              if [[ -d "$target" ]]; then
                git -C "$target" pull --ff-only || status=1
              else
                git clone --depth=1 --single-branch --no-tags \
                  "$url" "$target" || status=1
              fi
            done <<EOF
            home-manager https://github.com/nix-community/home-manager
            nix-darwin https://github.com/nix-darwin/nix-darwin
            nixpkgs https://github.com/nixos/nixpkgs
            EOF

            exit "$status"
          '';
        };
      };

      config = {
        nixpkgs.overlays = [
          (final: prev: {
            # fork with stable package version in preview aswell
            nix-search-tv = prev.nix-search-tv.overrideAttrs {
              src = final.fetchFromGitHub {
                owner = "0x7375";
                repo = "nix-search-tv";
                rev = "439e6c1a2bf598d892ab1364e96a462d8ed4b554";
                hash = "sha256-1HFhLBX5SMi4HcRLK/zXocZ+lcCpHWEeeczQ8fUYGgA=";
              };
            };
          })
        ];

        packages = [ pkgs.nix-search-tv ];

        hj.xdg.config.files."nix-search-tv/config.json" = {
          generator = lib.generators.toJSON { };
          value = {
            indexes = [
              "nixpkgs"
              "nixos"
              "home-manager"
              "noogle"
              "darwin"
            ];
            experimental = {
              options_file.hjem =
                inputs.hjem.packages.${system}.docs-json
                + "/share/doc/hjem/options.json";
              package_versions.stable = "nixos-26.05";
            };
          };
        };

        programs.tmux.extraConfig = # tmux
          ''
            bind-key m new-window ${lib.getExe (pkgs.writeShellScriptBin "nst" (builtins.readFile ./nix-search-fzf.sh))}
          '';
      };
    };
}
