{ self, ... }:

{
  flake.modules.generic.core =
    {
      config,
      inputs,
      pkgs,
      lib,
      ...
    }:
    let
      fast = inputs.multiverse.multiverse.${pkgs.stdenv.hostPlatform.system}.fast;

      mkMv =
        fromFinal: source:
        let
          withMeta =
            attr: pkg:
            let
              original = lib.attrByPath (lib.splitString "." attr) { } source;
            in
            pkg
            // {
              __mvFinalMetaAttr = if fromFinal then attr else null;

              meta = (pkg.meta or { }) // {
                mainProgram =
                  if fromFinal && (original.__mvFinalMetaAttr or null) == attr then
                    throw "Multiverse: recursive metadata lookup for '${attr}'. Use (mv.withPkgs prev) inside overlays."
                  else
                    original.meta.mainProgram or (lib.getName pkg);
              };
            };

          wrap = builtins.mapAttrs withMeta;
        in
        fast
        // {
          latest = wrap fast.latest;
          at = rev: wrap (fast.at rev);
          versions = builtins.mapAttrs (attr: builtins.mapAttrs (_: withMeta attr)) fast.versions;

          withPkgs = mkMv false;
        };

      mv = mkMv true pkgs;
    in
    {
      nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) config.unfree-packages;

      _module.args.mv = mv;

      nixpkgs.overlays = [
        (final: prev: {
          my = prev.my or { } // self.packages.${final.stdenv.hostPlatform.system};
        })
      ];

      nixpkgs.flake = {
        setFlakeRegistry = false;
        setNixPath = false;
      };

      packages = [ mv.latest.tack ];

      nix =
        let
          flakes = lib.filterAttrs (_: input: lib.isType "flake" input) inputs;
          nixPath = lib.mapAttrsToList (n: _: "${n}=flake:${n}") flakes;
        in
        {
          extraOptions = ''
            warn-dirty = false
            trusted-users = root ${config.me.user}

            connect-timeout = 10
            stalled-download-timeout = 10
            # still build when a cache fails
            fallback = true
          '';

          inherit nixPath;
          package = pkgs.lix;
          channel.enable = false;
          settings = {
            flake-registry = "";
            experimental-features = [ "nix-command flakes" ];
            use-xdg-base-directories = true;
            substituters = [ "https://nix-community.cachix.org" ];
            trusted-public-keys = [ "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=" ];
            extra-deprecated-features = [
              "or-as-identifier"
              "broken-string-escape"
              "broken-string-indentation"
            ];
            keep-going = true;
            log-lines = 20;
            nix-path = nixPath;
          };
          registry = {
            mv.flake = inputs.multiverse;
            n.flake = inputs.nixpkgs;
            nixpkgs.flake = inputs.nixpkgs;
            t = {
              from.type = "indirect";
              from.id = "tmpl";
              to.type = "git";
              to.url = "https://codeberg.org/0x7E/templates";
            };
            nixcfg = {
              from.type = "indirect";
              from.id = "nixcfg";
              to.type = "git";
              to.url = "file://${config.me.flakeDir}";
            };
          };
        };
    };

  flake.modules.nixos.core =
    { mv, config, ... }:
    {
      nixpkgs.overlays = [
        (final: prev: {
          comma = prev.comma.override {
            nix = final.lix;
          };

          # adapted from: https://github.com/NixOS/nix/pull/15297
          lix = prev.lix.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./nix_shell_packages_env_var.patch ];
            doCheck = false;
            doInstallCheck = false;
          });

          # nix = final.unstable.nix.override {
          #   nix-cli = final.unstable.nix.nix-cli.overrideAttrs (old: {
          #     patches = (old.patches or [ ]) ++ [ ./nix_shell_packages_env_var.patch ];
          #   });
          # };
        })
      ];

      nix.optimise = {
        automatic = true;
        dates = [ "weekly" ];
      };

      persistUser.directories = [
        ".config/nixcfg"
        ".cache/nix"
        ".local/share/nix"
        ".local/state/nd"
        ".local/state/nix"
      ];

      programs.nh = {
        enable = true;
        package = mv.latest.nh;
        flake = config.me.flakeDir;
        clean = {
          enable = true;
          dates = "weekly";
          extraArgs = "--keep 5 --no-gcroots";
        };
      };
    };

  flake.modules.generic.secrets =
    {
      config,
      ...
    }:
    {
      sops.secrets.github_token.owner = config.me.user;
      vars.NH_GITHUB_TOKEN_FILE = config.sops.secrets.github_token.path;
    };
}
