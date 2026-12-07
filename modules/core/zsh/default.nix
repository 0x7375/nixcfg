{
  flake.modules.generic.core =
    {
      lib,
      config,
      options,
      pkgs,
      ...
    }:
    {
      options.me.zshHistoryDir = lib.mkOption {
        type = lib.types.str;
        default = "$XDG_STATE_HOME/zsh";
      };

      config = {
        programs.zsh = {
          enable = true;
          enableCompletion = false;
        };

        hj.xdg.config.files."zsh/.zshrc".text =
          # zsh
          ''
            source /etc/profile

            source ${pkgs.zsh-autosuggestions}/share/zsh-autosuggestions/zsh-autosuggestions.zsh
            export ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=8"
            export ZSH_AUTOSUGGEST_STRATEGY=(history)
            export ZSH_AUTOSUGGEST_USE_ASYNC=1

            source ${pkgs.zsh-syntax-highlighting}/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
            source ${pkgs.zsh-history-substring-search}/share/zsh-history-substring-search/zsh-history-substring-search.zsh
            source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh

            source $ZDOTDIR/completion.zsh
            source $ZDOTDIR/opts.zsh
            source $ZDOTDIR/widgets.zsh
            source $ZDOTDIR/bindings.zsh
            source $ZDOTDIR/set-prompt.sh
            source $ZDOTDIR/global-aliases.zsh
            source $ZDOTDIR/longcmd-notify.zsh 2>/dev/null
            source $ZDOTDIR/history.zsh

            zle_highlight=('paste:none')

            # allow any character to resume terminal after ctrl+s
            stty ixany

            set_prompt
          '';

        hj.xdg.config.files."zsh/global-aliases.zsh".text = # zsh
          ''
            alias -g @nout="> /dev/null"
            alias -g @nerr="2> /dev/null"
            alias -g @null="> /dev/null 2>&1"
            alias -g @d="@null & disown"

            _smart_copy() {
              local data=$(cat)
              if [[ -n "$SSH_TTY" ]]; then
                printf '\033]52;c;%s\a' "$(printf '%s' "$data" | base64 | tr -d '\n')" > "$SSH_TTY"
              else
                printf '%s' "$data" | ${if (options ? me.desktop) then config.me.desktop.copy else "/dev/null"}
              fi
            }

            alias -g @copy="| _smart_copy"
          '';

        hj.xdg.config.files."zsh/history.zsh".text =
          let
            historyMerge =
              pkgs.runCommandCC "zsh-history-merge"
                {
                  nativeBuildInputs = [ pkgs.rustc ];
                }
                ''
                  mkdir -p "$out/bin"
                  rustc --edition=2021 -O ${./merge-history.rs} \
                    -o "$out/bin/zsh-history-merge"
                '';
          in
          # zsh
          ''
            hist_dir="${config.me.zshHistoryDir}"
            hist_local="$XDG_STATE_HOME/zsh-local"
            hist_merged="$hist_local/history"
            hist_lock="$hist_local/.lock"

            zmodload zsh/system || return 1

            # Only hist_dir is synchronized.
            (
              umask 077
              mkdir -p "$hist_dir" "$hist_local" || exit 1
              touch "$hist_lock" || exit 1
              zsystem flock "$hist_lock" || exit 1
              if [[ ! -s "$hist_local/machine_id" ]]; then
                uuidgen > "$hist_local/machine_id" || exit 1
              fi
            ) || return 1

            machine_id=$(< "$hist_local/machine_id")
            HOSTFILE="$hist_dir/$(hostname)_''${machine_id}_history"

            [[ -e "$HOSTFILE" ]] || (umask 077; touch "$HOSTFILE") || return 1

            HISTSIZE=5000000
            SAVEHIST=0
            unset HISTFILE
            unsetopt sharehistory appendhistory incappendhistory incappendhistorytime
            setopt histfcntllock

            # The subshell releases the lock on exit.
            merge_histories() (
              zsystem flock "$hist_lock" || return 1
              ${historyMerge}/bin/zsh-history-merge "$hist_dir" "$hist_merged"
              return $?
            )

            history-refresh() {
              merge_histories && fc -RI "$hist_merged"
            }

            history_append() (
              emulate -L zsh
              setopt extendedhistory histfcntllock
              zsystem flock "$hist_lock" || return 1
              fc -p || return 1
              HISTSIZE=10
              SAVEHIST=10
              builtin print -rs -- "$1" || return 1
              fc -A "$HOSTFILE"
            )

            zshaddhistory() {
              _HISTLINE="''${1%$'\n'}"
              return 2
            }

            precmd() {
              local -i rc=$?
              emulate -L zsh

              # command did not fail, is not empty, does not start with space, is not a single word
              if (( rc == 0 || rc == 130 || rc == 3 || rc == 4 || rc == 139 )) \
                && [[ -z $NO_HISTORY ]] \
                && [[ -n $_HISTLINE && $_HISTLINE != ' '* ]] \
                && [[ ! $_HISTLINE =~ '^[a-zA-Z0-9_-]+$' ]]; then
                history_append "$_HISTLINE"
              fi

              unset _HISTLINE
              return $rc
            }

            merge_histories
            [[ -f $hist_merged ]] && fc -R "$hist_merged"
          '';

        hj.xdg.config.files."zsh/opts.zsh".text = # zsh
          ''
            setopt globdots
            setopt nobeep
            setopt menucomplete
            setopt interactivecomments
            setopt histignorespace
            setopt histignoredups
            setopt banghist
            setopt histignorealldups
            setopt histfindnodups
            setopt prompt_subst
            setopt autopushd
            setopt pushdsilent
          '';

        hj.xdg.config.files."zsh/set-prompt.sh".text = # zsh
          ''
            function get_git_info() {
                local -r ref=$(${lib.getExe pkgs.git} rev-parse --abbrev-ref HEAD 2>/dev/null)

                local branch
                if [[ $ref == "HEAD" ]]; then
                  branch=$(${lib.getExe pkgs.git} rev-parse --short HEAD 2>/dev/null)
                else
                  branch=$ref
                fi

                local dirty_status=""
                
                ${lib.getExe' pkgs.coreutils-full "timeout"} 0.05s ${lib.getExe pkgs.git} diff-index --quiet HEAD -- 2>/dev/null
                local exit_code=$?
                
                if [[ $exit_code == 124 ]]; then
                    dirty_status="?"
                elif [[ $exit_code != 0 ]]; then
                    dirty_status="*"
                fi

                if [[ -n $branch ]]; then
                    ${lib.getExe' pkgs.coreutils-full "echo"} " $branch$dirty_status"
                fi
            }

            function get_env() {
                if [[ -n $VIRTUAL_ENV ]]; then
                    msg=venv
                elif [[ -n $DIRENV_LOADED ]]; then
                    msg=direnv
                elif [[ -n $NIX_SHELL_PACKAGES ]]; then
                    local pkgs=$(echo "$NIX_SHELL_PACKAGES" | tr ' ' '\n' | sed 's/-[0-9].*//' | sort -u)
                    local count=$(echo "$pkgs" | wc -l)
                    if [ "$count" -le 3 ]; then
                        msg=$(echo "$pkgs" | paste -sd, -)
                    else
                        local first=$(echo "$pkgs" | head -3 | paste -sd, -)
                        msg="$first+$((count - 3))"
                    fi
                elif [[ -n $NIX_BUILD_TOP ]]; then
                    msg=develop
                fi

                [[ -n $msg ]] && echo "($msg) "
            }

            function get_prompt_symbol() {
                if [[ $SHLVL -gt ${
                  if pkgs.stdenv.hostPlatform.isLinux then "1" else "2"
                } || -n ''${DIRENV_LOADED-} ]]; then
                    echo " ::"
                elif [[ $USER = "root" ]]; then
                    echo " #"
                else
                    echo " %%"
                fi
            }

            function get_machine_info() {
                if pgrep -u $(logname) sshd > /dev/null 2>&1; then
                    [[ -n ''${ZSH_VERSION-} ]] && echo "%F{yellow}%n%F{reset}@%F{cyan}%m:"
                    [[ -n ''${BASH_VERSION-} ]] && echo "\[\033[33m\]\u\[\033[0m\]@\[\033[36m\]\h:\[\033[0m\]"
                elif [[ $USER != "${config.me.user}" ]]; then
                    [[ -n ''${ZSH_VERSION-} ]] && echo "%F{yellow}%n:"
                    [[ -n ''${BASH_VERSION-} ]] && echo "\[\033[33m\]\u:\[\033[0m\]"
                fi
            }

            function set_prompt {
                # Last character is U+202F to navigate previous/next prompt in tmux (show unicode with ga in vim)
                if [[ -n ''${ZSH_VERSION-} ]]; then
                  PS1='%(?.%f.%F{red}$? )$(get_machine_info)%F{reset}$(get_env)%~%F{cyan}$(get_git_info)%F{reset}$(get_prompt_symbol)%f '
                elif [[ -n ''${BASH_VERSION-} ]]; then
                  PS1='\[\033[31m\]$(r=$?; [ $r -ne 0 ] && printf "$r ")\[\033[0m\]$(get_machine_info)$(get_env)\w\[\033[36m\]$(get_git_info)\[\033[0m\]$(get_prompt_symbol) '
                fi
            }
          '';

        hj.xdg.config.files."zsh/widgets.zsh".text = # zsh
          ''
            function lf() {
                export LF_CD_FILE=/var/tmp/.lfcd-$$

                command ${lib.getExe pkgs.lf} "$@"

                # remove mounted archives
                mount | ${lib.getExe' pkgs.gawk "awk"} '/archivemount/ { print $3 }' | while read -r mntdir
                do
                    if [[ "$OSTYPE" == "darwin"* ]]; then
                        umount "$mntdir"
                    else
                        umount "$mntdir" -l
                    fi
                    rmdir "$mntdir" 2>/dev/null
                done

                # handle cd to last directory
                if [[ -s $LF_CD_FILE ]]; then
                    cd "$(< "$LF_CD_FILE")"
                    \rm "$LF_CD_FILE"
                fi
                unset LF_CD_FILE
            }
            # don't use a widget because of https://github.com/gokcehan/lf/issues/585

            autoload -U edit-command-line
            zle -N edit-command-line

            fzf-file-widget() {
              local -r selected=$(${lib.getExe pkgs.fd} . --min-depth 2 --hidden \
                | ${lib.getExe pkgs.fzf} --height 40% --reverse --no-separator --query="''${LBUFFER##* }")

              if [[ -n $selected ]]; then
                LBUFFER="''${LBUFFER% *} $selected"
                [[ $LBUFFER == " $selected" ]] && LBUFFER="$selected"
              fi
              zle reset-prompt
            }
            zle -N fzf-file-widget

            fzf-history-widget() {
              emulate -L zsh
              zmodload zsh/parameter || return 1

              local selected=$(
                builtin printf '%s\t%s\000' "''${(kv)history[@]}" \
                  | ${lib.getExe pkgs.fzf} \
                    --read0 --no-multi --scheme=history \
                    --delimiter=$'\t' --nth=2.. \
                    --height 40% --reverse --no-separator --query="$LBUFFER"
              )

              if [[ -n $selected ]]; then
                local num="''${selected%%$'\t'*}"
                [[ $num == <-> ]] && zle vi-fetch-history -n "$num"
              fi
              zle reset-prompt
            }
            zle -N fzf-history-widget

            ks() {
              if ! command -v kdeconnect-cli &> /dev/null; then
                echo "kdeconnect is not installed."
                return 1
              fi

              local device=$(kdeconnect-cli --list-available --name-only | ${lib.getExe pkgs.fzf} --height 40% --reverse)

              if [ -z "$device" ]; then
                return 1
              fi
              
              echo "Sharing with $device"
              if [[ -z $1 ]]; then
                kdeconnect-cli --send-clipboard -n "$device"
              elif [[ -f $1 || "$1" =~ ^https?:// ]]; then
                kdeconnect-cli --share "$@" -n "$device"
              else
                kdeconnect-cli --share-text "$1" -n "$device"
              fi
            }
          '';

        hj.xdg.config.files."zsh/completion.zsh".text = # zsh
          ''
            mkdir -p $XDG_CACHE_HOME/zsh > /dev/null
            autoload -U compinit && compinit -d $XDG_CACHE_HOME/zsh/zcompdump

            zmodload zsh/complist

            # force zsh not to show completion menu, which allows fzf-tab to capture the unambiguous prefix
            zstyle ':completion:*' menu no

            zstyle ':fzf-tab:*' use-fzf-default-opts yes
            zstyle ':fzf-tab:*' fzf-flags --no-separator

            zstyle ':fzf-tab:*' switch-group 'alt-h' 'alt-l'
            zstyle ':fzf-tab:*' fzf-bindings 'ctrl-l:toggle+down'
            zstyle ':fzf-tab:*' continuous-trigger 'ctrl-i'

            zstyle ':completion:*:descriptions' format '[%d]'

            zstyle ':completion:*' use-ip true

            # zstyle ':completion:*' menu yes select
            # zstyle ':completion:*' matcher-list ''' 'm:{a-zA-Z}={A-Za-z}' 'r:|=*' 'l:|=* r:|=*'

            # zstyle ':completion:*:*:*:*:descriptions' format '%F{green}-- %d --%f'
            # zstyle ':completion:*:messages' format ' %F{purple} -- %d --%f'
            # zstyle ':completion:*:warnings' format ' %F{red}-- no matches found --%f'
            # zstyle ':completion:*' group-name '''

            zstyle ':completion:*' use-cache on
            zstyle ':completion:*' cache-path "$XDG_CACHE_HOME/zsh/zcompcache"
          '';

        hj.xdg.config.files."zsh/bindings.zsh".text = # zsh
          ''
            bindkey -e

            bindkey '\ev' edit-command-line

            bindkey '^G' fzf-history-widget
            bindkey '^T' fzf-file-widget

            bindkey -s '^O' "lf^M"

            export KEYTIMEOUT=1  

            # shift-tab in completion
            bindkey '^[[Z' reverse-menu-complete

            bindkey -M menuselect '^P' up-line-or-history
            bindkey -M menuselect '^N' down-line-or-history

            bindkey -M menuselect '^[' undo

            bindkey -M menuselect '/' history-incremental-search-forward

            bindkey '^P' history-substring-search-up
            bindkey '^N' history-substring-search-down

            HISTORY_SUBSTRING_SEARCH_ENSURE_UNIQUE=1
            HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_FOUND=
            HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_NOT_FOUND=
          '';
      };
    };

  flake.modules.nixos.core = {
    persistUser.directories = [
      ".cache/zsh"
      ".local/state/zsh"
      ".local/state/zsh-local"
    ];
  };

  flake.modules.nixos.desktop =
    { pkgs, lib, ... }:
    let
      inherit (lib) getExe getExe';
    in
    {
      hj.xdg.config.files."zsh/longcmd-notify.zsh".text =
        let
          activeWindow = lib.optionalString pkgs.stdenv.hostPlatform.isLinux "${getExe' pkgs.mango "mmsg"} get all-monitors | jq -r '.monitors[] | select(.active == true) | .active_client.title'";
        in
        # zsh
        ''
          [[ -z $WAYLAND_DISPLAY ]] && return 0

          time_threshold=10
          time_taken=0
          cmd=""
          start_window_id=""

          long_command_alert_start() {
            time_taken=$(${getExe' pkgs.coreutils "date"} +%s)
            cmd="$1"
            start_window_id=$(${activeWindow})
          }

          long_command_alert_end() {
            if [[ $time_taken -gt 0 ]]; then
              local duration=$(($(${getExe' pkgs.coreutils "date"} +%s) - $time_taken))
              if [[ $duration -gt $time_threshold ]]; then
                if ! original_window_is_focused; then
                  duration=$(get_duration "$duration")
                  ${getExe pkgs.my.notify} -i brand-powershell "Shell" "Command done: $duration $cmd"
                fi
              fi
              time_taken=0
            fi
          }

          get_duration() {
            local duration=$1
            if [[ $duration -gt 3600 ]]; then
              duration=$((duration / 3600))
              minutes=$((duration % 60))
              duration="''${duration}h''${minutes:+''${minutes}m}"
            elif [[ $duration -ge 60 ]]; then
              duration=$((duration / 60))
              seconds=$((duration % 60))
              duration="''${duration}m''${seconds:+''${seconds}s}"
            else
              duration="''${duration}s"
            fi
            echo "$duration"
          }

          original_window_is_focused() {
            local current_window_id=$(${activeWindow})
            [[ $current_window_id == $start_window_id ]]
          }

          autoload -U add-zsh-hook
          add-zsh-hook preexec long_command_alert_start
          add-zsh-hook precmd long_command_alert_end
        '';
    };
}
