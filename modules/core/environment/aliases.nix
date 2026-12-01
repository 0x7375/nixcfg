{
  flake.modules.nixos.core =
    { pkgs, lib, ... }:
    {
      aliases.open = "${lib.getExe' pkgs.xdg-utils "xdg-open"}";
    };

  flake.modules.generic.core =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      inherit (lib) getExe getExe';
      git = "${getExe' pkgs.git "git"}";
    in
    {
      aliases = {
        np = "nix profile";
        ns = "nix shell";
        nb = "nix build";
        nr = "nix run";
        nl = "nix repl";

        sw = "nd switch";

        extract = "${getExe' pkgs.atool "aunpack"}";
        compress = "${getExe' pkgs.atool "apack"}";

        mkdir = "mkdir -vp";
        rm = "rm -v";
        cp = "cp -v";
        mv = "mv -v";

        # makes sudo work with aliases
        sudo = "sudo ";
        su = "su -";

        free = "${getExe' pkgs.procps "free"} -h";
        df = "${getExe' pkgs.coreutils "df"} -h";
        du = "${getExe' pkgs.coreutils "du"} -h";

        ffmpeg = "${getExe' pkgs.ffmpeg-full "ffmpeg"} -hide_banner";

        qalc = "${getExe pkgs.libqalculate} -s autocalc";

        grep = "${getExe' pkgs.gnugrep "grep"} --color=always";
        ls = "${getExe' pkgs.coreutils "ls"} --color --group-directories-first -h";
        ll = "${getExe' pkgs.coreutils "ls"} -lha --color --group-directories-first";
        lsblk = "${getExe' pkgs.util-linux "lsblk"} -o NAME,FSTYPE,SIZE,MOUNTPOINT";
        tree = "${getExe pkgs.tree} -L 4";
        dif = "${getExe' pkgs.diffutils "diff"} --color";
        bc = "${getExe pkgs.bc} -l";

        so = "exec $SHELL";

        py = "python";

        temp = "temp=\"mktemp -d\"; cd $temp";
        ".." = "cd ..";
        "..." = "cd ../..";
        "...." = "cd ../../..";

        sys = "systemctl";
        jrl = "journalctl";

        doc = "cargo doc --no-deps";
        log = "${git} log --ext-diff";
        show = "${git} show --ext-diff";
      }
      // (lib.genAttrs [
        "diff"
        "status"
        "add"
        "commit"
        "push"
        "pull"
        "clone"
        "branch"
        "remote"
        "revert"
        "restore"
        "stash"
        "switch"
        "worktree"
        "checkout"
        "fetch"
        "rebase"
        "cherry-pick"
        "reflog"
        "resign"
      ] (name: "${git} ${name}"))

      // (lib.genAttrs [
        "run"
        "check"
        "clippy"
      ] (name: "cargo ${name}"));

      environment.interactiveShellInit =
        let
          cdDotfiles =
            string:
            # bash
            ''
              pushd ${config.me.flakeDir} >/dev/null
              ${string}
              popd >/dev/null
            '';
        in
        # bash
        ''
          # setup a socket that will be used to open files remotely from tmux
          v() {
            if [ -n "$TMUX" ]; then
              local session=$(tmux display-message -p '#S' 2>/dev/null)
              [ -n "$session" ] && command nvim --listen "/tmp/nvim-$session.sock" "$@" 2> /dev/null || command nvim "$@"
              return
            fi

            command nvim "$@"
          }

          fixpdf() {
              ${getExe' pkgs.poppler-utils "pdftocairo"} -pdf "$1" "''${1%.pdf}-fixed.pdf"
          }

          bump-nvim() {
            ${cdDotfiles
              # bash
              ''
                if ! ${git} diff --quiet -- .tack/pins.lock.json ||
                   ! ${git} diff --cached --quiet -- .tack/pins.lock.json; then
                  echo "Lockfile has uncommitted changes" >&2
                  return 1
                fi

                tack update miv || return

                if ${git} diff --quiet -- .tack/pins.lock.json; then
                  echo "miv already up to date"
                  return 0
                fi

                ${git} commit --only -m "chore: update miv" -- .tack/pins.lock.json
              ''
            }
          }

          nix() {
            local allow_unfree=0
            local parse_options=1
            local -a args=()

            for arg in "$@"; do
              if (( parse_options )) && [[ "$arg" == "--" ]]; then
                parse_options=0
                args+=("$arg")
              elif (( parse_options )) && [[ "$arg" == "--unfree" ]]; then
                allow_unfree=1
              else
                args+=("$arg")
              fi
            done

            if (( allow_unfree )); then
              set -- "''${args[@]}"

              case "$1" in
                flake|profile)
                  local cmd=$1
                  local subcmd=''${2-}
                  if [[ -n "$subcmd" ]]; then
                    shift 2
                    NIXPKGS_ALLOW_UNFREE=1 command nix "$cmd" "$subcmd" --impure "$@"
                  else
                    NIXPKGS_ALLOW_UNFREE=1 command nix "$@"
                  fi
                  ;;
                *)
                  local cmd=$1
                  shift
                  NIXPKGS_ALLOW_UNFREE=1 command nix "$cmd" --impure "$@"
                  ;;
              esac
            else
              command nix "$@"
            fi
          }

          r() {
            ${getExe' pkgs.coreutils "realpath"} $(where $1);
          }

          _nix_eval_sanitized() {
              local target="$1"
              local sanitize='x: if builtins.isList x then map (builtins.mapAttrs (k: v: let res = builtins.tryEval v; in if res.success then res.value else "<error>")) x else x'
              local result

              if result=$(nix eval --json --apply "$sanitize" "$target" 2>/dev/null); then
                  printf "%s\n" "$result" | jq -rC
              else
                  nix eval "$target"
              fi
          }

          nhv() {
              local target="path:$FLAKE#nixosConfigurations.''${2:-$HOST}.config.hjem.users.$USER.$1"
              _nix_eval_sanitized "$target"
          }

          nv() {
              local system=''${SYSTEM:-nixos}
              [[ $(uname) == "Darwin" ]] && system=darwin
              local target="path:$FLAKE#''${system}Configurations.''${2:-$HOST}.config.$1"
              _nix_eval_sanitized "$target"
          }
        '';
    };

  flake.modules.nixos.secrets = { config, ... }: {
    environment.shellInit = # bash
      ''
        export GITHUB_TOKEN=$(cat "${config.sops.secrets.github_token.path}")
      '';
  };
}
