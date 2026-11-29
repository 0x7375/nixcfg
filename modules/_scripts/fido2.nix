{
  config,
  lib,
  writeScript,
  writeShellScriptBin,
  symlinkJoin,
  coreutils,
  expect,
  age,
  age-plugin-fido2prf,
  noctalia,
}:

let
  decryptIdentity = config.me.host.securityKey.prfPath;

  encryptIdentities = [
    config.me.hosts.mainKey.securityKey.prfPath
    config.me.hosts.backupKey.securityKey.prfPath
  ];

  encryptArgs = lib.escapeShellArgs (
    lib.concatMap (identity: [
      "-i"
      "${identity}"
    ]) encryptIdentities
  );

  expectScript =
    writeScript "fido2-expect"
      # expect
      ''
        #!${lib.getExe expect} -f
        set outfile [lindex $argv 0]
        set infile  [lindex $argv 1]
        set ageargs [lrange $argv 2 end]
        gets stdin pin

        log_user 0
        set timeout -1

        spawn ${lib.getExe age} {*}$ageargs -o $outfile $infile

        expect {
            -re {PIN.*: $} { send -- "$pin\r"; exp_continue }
            -re {.*waiting.*} { exit 1 }
            timeout { exit 1 }
            eof
        }

        catch {wait} result
        set code [lindex $result 3]
        if {$code ne "" && $code != 0} { exit 1 }
        if {![file exists $outfile]} { exit 1 }
        exit 0
      '';

  common =
    # bash
    ''
      export PATH="${
        lib.makeBinPath [
          coreutils
          age
          age-plugin-fido2prf
        ]
      }:$PATH"

      pin_loop() {
        local PIN_FILE="$XDG_RUNTIME_DIR/noctalia_password"
        local CMD_DESC="$1"; shift
        local RETRY=0
        local PIN

        while true; do
          rm -f "$PIN_FILE"
          mkfifo -m 600 "$PIN_FILE" || return 1

          ${lib.getExe noctalia} msg panel-open me/ask-password:ask-password "$RETRY::$CMD_DESC" >/dev/null 2>&1 || {
            rm -f "$PIN_FILE"
            return 1
          }

          PIN=$(cat "$PIN_FILE")
          rm -f "$PIN_FILE"
          [ -z "$PIN" ] && return 1

          if printf "%s\n" "$PIN" | ${expectScript} "$@"; then
            ${lib.getExe noctalia} msg panel-close me/ask-password:ask-password >/dev/null 2>&1
            return 0
          fi

          RETRY=1
        done
      }
    '';
in
symlinkJoin {
  name = "fido2";

  paths = [
    (writeShellScriptBin "fido2-decrypt" ''
      ${common}

      [ "$#" -eq 1 ] || exit 1

      IDFILE=${lib.escapeShellArg "${decryptIdentity}"}
      SECFILE="$1"
      OUTFILE=$(mktemp -p "$XDG_RUNTIME_DIR") || exit 1

      trap 'shred -u "$OUTFILE" 2>/dev/null || rm -f "$OUTFILE"' EXIT

      pin_loop "age -d -i $(basename "$IDFILE") $(basename "$SECFILE")" \
        "$OUTFILE" "$SECFILE" -d -i "$IDFILE" \
        && cat "$OUTFILE"
    '')

    (writeShellScriptBin "fido2-encrypt" ''
      ${common}

      INFILE=$(mktemp -p "$XDG_RUNTIME_DIR") || exit 1
      OUTFILE=$(mktemp -p "$XDG_RUNTIME_DIR") || {
        rm -f "$INFILE"
        exit 1
      }

      trap 'shred -u "$INFILE" "$OUTFILE" 2>/dev/null || rm -f "$INFILE" "$OUTFILE"' EXIT

      cat > "$INFILE" || exit 1

      pin_loop "age -e $*" \
        "$OUTFILE" "$INFILE" -e ${encryptArgs} "$@" \
        && cat "$OUTFILE"
    '')
  ];
}
