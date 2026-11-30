{ inputs, ... }:

{
  flake.modules.generic.core =
    {
      lib,
      config,
      ...
    }:
    {
      imports = with lib; [
        (mkAliasOptionModule [ "packages" ] [ "environment" "systemPackages" ])
        (mkAliasOptionModule [ "vars" ] [ "environment" "variables" ])
        (mkAliasOptionModule [ "aliases" ] [ "environment" "shellAliases" ])
        (mkAliasOptionModule [ "activation" ] [ "system" "activationScripts" "postActivation" "text" ])
        (mkAliasOptionModule [ "preActivation" ] [ "system" "activationScripts" "preActivation" "text" ])
      ];

      options = {
        unfree-packages = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "List of unfree packages to allow installing.";
        };

        userActivation = lib.mkOption {
          type = lib.types.lines;
          default = "";
          description = "Alias for respective user activation method on macos/nixos, don't use single quotes on macos";
        };
      };

      config = {
        programs.nix-index-database.comma.enable = true;
        programs.nix-index.enable = true;

        nixpkgs.overlays = [
          (
            final: prev:
            let
              dir = ../_scripts;

              nixFiles = lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".nix" name) (
                builtins.readDir dir
              );

              callPackage = lib.callPackageWith (
                final
                // {
                  inherit inputs config;
                  pkgs = final;
                  inherit (final) my;
                }
              );
            in
            {
              my =
                (prev.my or { })
                // lib.mapAttrs' (
                  name: _: lib.nameValuePair (lib.removeSuffix ".nix" name) (callPackage (dir + "/${name}") { })
                ) nixFiles;
            }
          )
        ];
      };
    };

  flake.modules.nixos.docker =
    { pkgs, ... }:
    {
      virtualisation.podman = {
        enable = true;
        dockerSocket.enable = true;
        dockerCompat = true;
      };

      packages = [ pkgs.docker-compose ];
    };

  flake.modules.darwin.core =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    {
      system.activationScripts.postActivation.text = lib.mkIf (config.userActivation != "") ''
        sudo -H -u ${config.me.user} ${lib.getExe pkgs.bash} -c '
          ${config.userActivation}
        '
      '';
    };

  flake.modules.nixos.core =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    {
      persist.directories = [ "/var/cache/man" ];

      services.locate.enable = true;

      security.polkit.enable = true;

      system.userActivationScripts.userActivation.text = config.userActivation;

      documentation = {
        dev.enable = true;
        man.cache = {
          enable = true;
          generateAtRuntime = true;
        };
      };

      systemd.user.services.nixcfg-setup = {
        description = "Clone dotfiles repository";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = pkgs.writeShellScript "clone-dotfiles" ''
            if [[ ! -e ${config.me.flakeDir} ]]; then
              ${lib.getExe pkgs.git} -c core.sshCommand="${lib.getExe' pkgs.openssh "ssh"} -o StrictHostKeyChecking=accept-new" clone codeberg:0x7E/nixcfg ${config.me.flakeDir}
            fi
          '';
          RemainAfterExit = true;
        };
        wantedBy = [ "default.target" ];
      };
    };
}
