{ self, ... }:

{
  flake.modules.generic.syncthing =
    {
      config,
      lib,
      ...
    }:
    let
      h = lib.mapAttrs (name: _: name) config.me.hosts;
      inherit (h)
        cray
        woz

        cutler
        mach

        geim
        yoshino
        ;

      inherit (groups)
        linux
        windows
        macOS
        android
        pc
        ;

      groups = rec {
        linux = [
          cray
          woz
        ];
        windows = [ cutler ];
        macOS = [ mach ];
        pc = linux ++ windows ++ macOS;
        android = [
          geim
        ];
      };
    in
    {
      me.syncthing.folders = {
        ds = {
          path = "games/ds";
          devices = linux ++ windows;
        };
        switch = {
          path = "games/switch";
          devices = linux ++ windows;
        };
        gamecube = {
          path = "games/gamecube";
          devices = linux ++ windows;
        };
        dolphin = {
          path = ".local/share/dolphin-emu/StateSaves";
          serverPath = "dolphin";
          devices = linux ++ windows;
        };
        ryujinx = {
          path = ".config/Ryujinx";
          serverPath = "ryujinx";
          devices = linux ++ windows;
          ignorePatterns = [
            "!/bis/user"
            "!/bis/system/save"
            "**"
          ];
        };
        windows = {
          path = "windows";
          devices = linux ++ windows;
        };
        zsh_history = {
          path = ".local/state/zsh";
          serverPath = "zsh";
          devices = linux ++ macOS;
        };
        pictures = {
          path = "pictures";
          devices = pc ++ android;
        };
        documents = {
          path = "documents";
          devices = windows ++ linux ++ android;
        };
        photos = {
          path = "photos";
          devices = pc ++ android;
        };
        perso = {
          path = "perso";
          devices = linux;
        };
        uni = {
          path = "uni";
          devices = linux;
        };
        universite = {
          path = "documents/pdf/universite";
          devices = android;
        };
        courses = {
          path = "courses";
          devices = pc ++ android ++ [ yoshino ];
        };
        notes = {
          path = "notes";
          devices = pc ++ android;
        };
      };
    };

  flake.modules.nixos.syncthing =
    {
      pkgs,
      config,
      ...
    }:
    {
      # allow watching more files
      boot.kernel.sysctl."fs.inotify.max_user_watches" = 524288;

      services.syncthing = {
        enable = true;
        package = pkgs.syncthing;
        overrideDevices = true;
        overrideFolders = true;
        guiPasswordFile = config.sops.secrets.syncthing_pw.path;
        key = config.sops.secrets."syncthing/key".path;
        cert = "${pkgs.writeText "cert" ''
          -----BEGIN CERTIFICATE-----
          ${config.me.host.syncthing.cert}
          -----END CERTIFICATE-----
        ''}";
        settings = {
          options = {
            urAccepted = -1;
            relaysEnabled = false;
          };
          gui.user = "admin";
        };
      };
    };

  flake.modules.nixos.syncthingClient =
    { config, ... }:
    let
      inherit (config.me) user server home;
    in
    {
      imports = [
        self.modules.generic.syncthing
        self.modules.nixos.syncthing
      ];

      persistUser.directories = [ ".config/syncthing" ];
      programs.fuse.userAllowOther = true;

      me.hostSecrets."syncthing/key".owner = user;
      me.syncthing.dataRoot = "${home}/";
      sops.secrets.syncthing_pw.owner = user;

      services.syncthing = {
        inherit user;
        dataDir = home;
        settings.devices.${server}.id = config.me.hosts.${server}.syncthing.id;
      };

      systemd.services.syncthing-init.after = [ "graphical.target" ];
    };

  flake.modules.nixos.naitoh =
    {
      lib,
      config,
      ...
    }:
    let
      inherit (config.me) hostname;
    in
    lib.mkMerge [
      {
        me.services.syncthing = {
          subdomain = "sync";
          port = 8384;
          sso = true;
          proxyAuthSecret = "syncthing/basic_auth";

          proxyExtraConfig = ''
            header_up Host {upstream_hostport}
          '';
        };

        me.hostSecrets."syncthing/key".owner = "syncthing";
        sops.secrets.syncthing_pw.owner = "syncthing";

        users.users.syncthing.extraGroups = [ "media" ];

        me.syncthing.dataRoot = "/data/main/syncthing/";

        persist.directories = [ "/var/lib/syncthing" ];

        services.syncthing = {
          enable = lib.mkForce true;
          openDefaultPorts = true;
          settings.devices =
            let
              syncthingHosts = lib.filterAttrs (n: v: v.syncthing.id != null && n != hostname) config.me.hosts;
            in
            lib.mapAttrs (_: v: { inherit (v.syncthing) id; }) syncthingHosts;
        };

        systemd.tmpfiles.settings.syncthing."/data/main/syncthing".d = {
          group = "syncthing";
          mode = "0755";
          user = "syncthing";
        };

      }
      (
        let
          dir = "/data/main/syncthing/zsh";
          user = config.me.user;
        in
        {
          me.zshHistoryDir = dir;
          services.syncthing.settings.folders.zsh_history.ignorePerms = true;

          systemd.tmpfiles.rules = [
            "d ${dir} 0700 syncthing syncthing - -"
            "a+ ${dir} - - - - u:${user}:rwx,d:u::rwx,d:u:${user}:rwx,d:u:syncthing:rwx,d:g::---,d:m::rwx,d:o::---"
            "a+ ${dir}/*_history - - - - u:${user}:rw-,u:syncthing:rw-,g::---,m::rw-,o::---"
          ];
        }
      )
    ];

  flake.modules.darwin.mach =
    {
      secrets,
      config,
      lib,
      ...
    }:
    let
      inherit (config.me) user home hostname;
      cfg = config.me.syncthing;

      activeFolders = lib.filterAttrs (_: f: lib.elem hostname f.devices) cfg.folders;
    in
    {
      imports = [ self.modules.generic.syncthing ];

      hj.files = lib.mapAttrs' (
        _: f:
        lib.nameValuePair "${f.path}/.stignore" {
          text = lib.concatLines (cfg.defaultPatterns ++ f.ignorePatterns);
          type = "copy";
        }
      ) activeFolders;

      sops.secrets."syncthing/config" = {
        owner = user;
        sopsFile = "${secrets}/mach/config.xml";
        format = "binary";
        key = "";
      };

      me.hostSecrets."syncthing/key" = {
        owner = user;
      };

      system.activationScripts.postActivation.text =
        let
          inherit (config.sops) secrets;
        in
        # bash
        lib.mkAfter ''
          dir="${home}/Library/Application Support/Syncthing"
          mkdir -p "$dir"

          cp -f ${secrets."syncthing/config".path} "$dir/config.xml"
          cp -f ${secrets."syncthing/key".path} "$dir/key.pem"

          cat << 'EOF' > "$dir/cert.pem"
          -----BEGIN CERTIFICATE-----
          ${config.me.host.syncthing.cert}
          -----END CERTIFICATE-----
          EOF

          chown -R ${user}: "$dir"
          chmod 600 "$dir/config.xml" "$dir/key.pem" "$dir/cert.pem"
        '';
    };
}
