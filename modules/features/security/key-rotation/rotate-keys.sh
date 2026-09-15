# rotate-keys: roll every credential this machine holds, in one run.
#
# Run it in a terminal, as yourself. Everything it makes goes into a file only you read
# ($HOME/rotation-<date>.txt, mode 600) THE MOMENT it exists, never to the screen: the
# whole point is that no value passes through a transcript, a screen, or an editor with a
# model attached. It asks you for exactly seven things, all typed hidden: the current B2
# master key (ID, then key), after you regenerate it in the console the new one, and for
# the root SSD its current passphrase and the new one twice. Root steps (the drives, the
# switch) go through sudo.
#
# Order, and why: the age key first, so everything after it is encrypted only to the new
# one; then every value that key guards (restic password, B2 bucket keys); then the vault
# (passphrase, keyfile), each added by the key that still exists, so no old secret is
# ever needed and a lost one cannot stop the run; then the root SSD's passphrase, the one
# credential here with no second key behind it, so its current value IS needed and is
# tested before anything changes; then fresh header backups of both containers, because
# an old header re-enables old keys; then verification, and only then the old age key is
# shredded and the secrets committed.
#
# The root SSD (since 2026-09-03): a passphrase keyslot, which is the fallback, and a
# TPM2 keyslot that unlocks it at boot (boot/tpm2-unlock.nix). It has no keyfile and
# never will, so luksChangeKey against the typed current passphrase is the only way to
# roll it, and the header step must run after any keyslot change on it, TPM2 enrolment
# included (`rotate-keys root S6`). ROOT_DEV empty skips all of it, for a host without
# an encrypted root.
#
# The root's new passphrase is TYPED, never generated, and the reason is where the
# record lives: $HOME is inside the volume that passphrase unlocks. A generated value the
# operator has never seen, sitting in a file behind the prompt that now demands it, is a
# permanent lockout one power cut away. Typed twice, the operator knows it before the
# disk changes; the record is a copy, not the only copy.
#
# `rotate-keys root` runs only the root halves of S4 and S6, then S7: the vault's
# passphrase and keyfile stay as they are. `rotate-keys root S6` takes only the root
# header, which every keyslot change on it needs (TPM2 enrolment, re-enrolment after
# lanzaboote). `rotate-keys S4 S6` rolls both drives.
#
# Resume from a step after a failure: `rotate-keys S4` skips S1..S3. S4 and S5 run
# together; resuming at S5 asks for the passphrase S4 set.
set -euo pipefail
shopt -s nullglob
: "${VAULT_UUID:?}" "${VAULT_MAPPER:?}" "${VAULT_MOUNT:?}" "${B2_ENDPOINT:?}" "${NIXOS_HOST:?}"
# B2_REPOS must be SET but may be EMPTY: key-rotation.nix empties it while restic is off,
# which is how the B2 steps are switched off. `:?` here would reject exactly that.
: "${B2_REPOS?}"
REPO=${REPO:-$HOME/nixos}
DATE=$(date -I)
REC=$HOME/rotation-$(date '+%Y-%m-%d_%H%M%S').txt   # one file per run, stamped like everything else
KEYDIR=$HOME/.config/sops/age; KEY=$KEYDIR/keys.txt
SECRETS=$REPO/secrets/secrets.yaml; RULES=$REPO/.sops.yaml
DEV=/dev/disk/by-uuid/$VAULT_UUID; KF=/run/secrets/vault/keyfile
LABEL=$(basename "$VAULT_MOUNT")
PART=all
# The root SSD alone: its halves of S4 and S6, then S7. A range after `root` narrows it,
# so `rotate-keys root S6` re-takes only the header (after a TPM2 enrolment, say).
if [ "${1:-}" = root ]; then PART=root; shift; set -- "${1:-S4}" "${2:-S6}"; fi
FROM=${1:-S1}; TO=${2:-S7}   # roll steps FROM..TO; S7 (verify + commit) always runs
[[ "$FROM" =~ ^S[1-7]$ && "$TO" =~ ^S[1-7]$ && ! "$TO" < "$FROM" ]] || { echo "usage: rotate-keys [FROM [TO]] | rotate-keys root   steps S1..S7, e.g. 'rotate-keys S2 S3' rolls only the restic password and the B2 keys; 'root' rolls only the root SSD passphrase and takes its header"; exit 2; }
USER=${USER:-$(id -un)}
export SOPS_AGE_KEY_FILE=$KEY
export GIT_PAGER=cat PAGER=cat   # the repo's commit hook runs git grep; no pager in a run
cd "$REPO"   # sops updatekeys finds .sops.yaml by walking up from the working directory

T=$(mktemp -d /dev/shm/rotate-keys.XXXXXX); chmod 700 "$T"
cleanup() { find "$T" -type f -exec shred -u {} + 2>/dev/null || true; rm -rf "$T"; }
trap cleanup EXIT
E=$T/nokeys; mkdir -p "$E"            # an empty XDG_CONFIG_HOME, so a decrypt test uses ONE key

say() { printf '\n== %s ==\n' "$*"; }
rec() { { printf '## %s  [set %s]\n' "$1" "$(date '+%Y-%m-%d %H:%M:%S %Z')"; cat; printf '\n\n'; } >>"$REC"; chmod 600 "$REC"; echo "   recorded: $1"; }
sec() { sops -d --extract "$1" "$SECRETS"; }
setsec() { sops --set "$1 $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$2")" "$SECRETS"; }
due() { [[ "$1" == S7 || ( ! "$1" < "$FROM" && ! "$1" > "$TO" ) ]]; }
vault_due() { [ "$PART" = all ] && due "$1"; }   # the vault halves of S4, S5, S6; off under `rotate-keys root`
root_due() { [ -n "${ROOT_DEV:-}" ] && [ -e "$ROOT_DEV" ] && due "$1"; }
# S2 and S3, and S7's repository check. Empty B2_REPOS means no cloud repository exists to
# roll a credential against, so there is nothing to roll and nothing to verify.
b2_due() { [ -n "$B2_REPOS" ] && due "$1"; }
jsonlen() { python3 -c 'import json,sys; print(len(json.load(sys.stdin)))'; }
repo_env() { eval "$(sec "[\"restic\"][\"b2-env-$1\"]" | sed -E "s/^([A-Z_]+)=(.*)$/export \\1='\\2'/")"; }

# Optional last part of S5: put the new keyfile where the running system reads it and
# prove the vault comes back through the system unit. A function called with `|| ...` so
# that NOTHING in here can abort the run: on 2026-09-03 a failure in this step killed the
# process before the header backup and the commit, which is how a finished rotation ended
# up recorded nowhere. Every command is therefore checked and returns rather than exits.
materialise_keyfile() {
  local cfg_root run_root a b
  cfg_root=$(nix eval --raw "path:$REPO#nixosConfigurations.$NIXOS_HOST.config.fileSystems.\"/\".device" 2>/dev/null || true)
  # --nofsroot, because on a btrfs root findmnt prints the subvolume too
  # ("/dev/mapper/cryptroot[/@]"), which resolves to nothing and would make this guard
  # refuse forever on exactly the machine the reinstall produces.
  run_root=$(findmnt -no SOURCE --nofsroot / 2>/dev/null || true)
  if [ -z "$cfg_root" ] || [ -z "$run_root" ]; then
    echo "   cannot read a root filesystem (configuration='$cfg_root' running='$run_root')."; return 1
  fi
  # readlink -e, not -f: -f happily returns a path whose final component does not exist,
  # so a configuration pointing at an absent mapper would compare as a real device.
  a=$(readlink -e "$cfg_root" 2>/dev/null || true)
  b=$(readlink -e "$run_root" 2>/dev/null || true)
  if [ -z "$a" ] || [ -z "$b" ] || [ "$a" != "$b" ]; then
    echo "   the configuration's root filesystem is $cfg_root"
    echo "   but this machine booted from $run_root."
    echo "   Switching would build a generation it cannot boot. NOT switching."
    return 1
  fi
  if findmnt -n "$VAULT_MOUNT" >/dev/null 2>&1; then
    sudo umount "$VAULT_MOUNT" 2>/dev/null \
      || { echo "   something holds $VAULT_MOUNT open; close it and re-run: rotate-keys S5"; return 1; }
    sudo mount "$VAULT_MOUNT" || { echo "   could not remount $VAULT_MOUNT; not switching."; return 1; }
  fi
  sudo -v || return 1
  echo "   switching so the new keyfile is materialised..."
  sudo nixos-rebuild switch --flake "$REPO#$NIXOS_HOST" 2>&1 | tee "$T/switch.log" >/dev/null \
    || { tail -5 "$T/switch.log"; echo "   the switch failed."; return 1; }
  sudo cat "$KF" | cmp -s - "$T/kf" || { echo "   $KF does not hold the new value after the switch."; return 1; }
  echo "   $KF holds the new value"
  sudo umount "$VAULT_MOUNT" 2>/dev/null || true
  sudo systemctl restart "systemd-cryptsetup@$VAULT_MAPPER.service" \
    || { echo "   the vault unit did not restart."; return 1; }
  sudo mount "$VAULT_MOUNT" || { echo "   $VAULT_MOUNT did not come back through the system unit."; return 1; }
  echo "   $VAULT_MOUNT re-opened by the keyfile through the system unit and mounted"
}

say "preflight"
touch "$REC"; chmod 600 "$REC"; printf '#### rotate-keys run started %s, steps %s to %s\n\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" "$FROM" "$TO" >>"$REC"
sops -d "$SECRETS" >/dev/null || { echo "the current age key does not open $SECRETS; stop."; exit 1; }
sudo -v
# The vault keyfile comes out of the repository, not out of $KF. sops-nix only
# materialises $KF when the RUNNING generation was built from the current secrets, which
# is not true right after a re-key, on a rolled-back generation, or on a freshly
# installed machine before its first switch. On 2026-09-03 that made a full run
# impossible: /run/secrets did not exist, so preflight failed before anything started.
# The repository is the source of truth; $KF is only a deployment of it, and S5b is where
# the deployment gets checked.
sops -d --extract '["vault"]["keyfile"]' "$SECRETS" | tr -d '\n' >"$T/kf.cur" \
  || { echo "cannot read the vault keyfile out of $SECRETS; stop."; exit 1; }
chmod 600 "$T/kf.cur"
sudo cryptsetup open --test-passphrase --key-file "$T/kf.cur" "$DEV" \
  || { echo "   the vault keyfile recorded in $SECRETS does not open the vault; stop before changing anything."; exit 1; }
echo "   secrets open, the recorded keyfile opens the vault, sudo ready, record file: $REC"

if due S1; then
  say "S1 age key"
  rm -f "$KEY.new"; age-keygen -o "$KEY.new" 2>"$T/pub"
  NEWPUB=$(sed -n 's/^Public key: //p' "$T/pub"); [ -n "$NEWPUB" ]
  CUR=$(grep -oE 'age1[a-z0-9]+' "$RULES" | head -1)
  sed -i "s|$CUR|$NEWPUB|" "$RULES"
  sops updatekeys -y "$SECRETS" >"$T/uk.log" 2>&1 || { cat "$T/uk.log"; exit 1; }
  XDG_CONFIG_HOME=$E SOPS_AGE_KEY_FILE=$KEY.new sops -d "$SECRETS" >/dev/null
  if XDG_CONFIG_HOME=$E SOPS_AGE_KEY_FILE=$KEY sops -d "$SECRETS" >/dev/null 2>&1; then echo "   old key still opens the file; stop."; exit 1; fi
  mv "$KEY" "$T/age.old"; mv "$KEY.new" "$KEY"; chmod 600 "$KEY"
  echo "   secrets re-encrypted to $NEWPUB; old key refused; new key in place"
  rec "age key (sops)" <"$KEY"
fi

# B2 was drained 2026-09-15 and the buckets deleted, so B2_REPOS is empty while restic is
# off and the next two steps are skipped with it. Announced rather than silently absent,
# because a numbered step vanishing from the output otherwise reads as a failure.
if [ -z "$B2_REPOS" ] && { due S2 || due S3; }; then
  say "S2 and S3 skipped: no cloud repositories (restic off, B2_REPOS empty)"
fi

if b2_due S2; then
  say "S2 restic repository password"
  OLD_PW=$(sec '["restic"]["password"]')
  NEW_PW=$(openssl rand -base64 32 | tr -d '\n'); printf '%s' "$NEW_PW" >"$T/rpw"
  rec "restic repository password (every repository)" <<<"$NEW_PW"
  for pair in $B2_REPOS; do r=${pair%%:*}; b=${pair#*:}; repo_env "$r"
    RESTIC_PASSWORD=$OLD_PW restic -q -r "s3:$B2_ENDPOINT/$b" key add --new-password-file "$T/rpw"
  done
  setsec '["restic"]["password"]' "$NEW_PW"
  for pair in $B2_REPOS; do r=${pair%%:*}; b=${pair#*:}; repo_env "$r"
    RESTIC_PASSWORD=$NEW_PW restic -q -r "s3:$B2_ENDPOINT/$b" snapshots --latest 1 >/dev/null
    for id in $(RESTIC_PASSWORD=$NEW_PW restic -r "s3:$B2_ENDPOINT/$b" key list --json | python3 -c 'import json,sys; print(" ".join(k["id"] for k in json.load(sys.stdin) if not k.get("current")))'); do
      RESTIC_PASSWORD=$NEW_PW restic -q -r "s3:$B2_ENDPOINT/$b" key remove "$id"
    done
    echo "   $b: opens with the new password, $(RESTIC_PASSWORD=$NEW_PW restic -r "s3:$B2_ENDPOINT/$b" key list --json | jsonlen) key"
  done
  unset OLD_PW NEW_PW AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
fi

if b2_due S3; then
  say "S3 B2 bucket keys, then the master key"
  read -rsp "   current master key ID: " MID; echo; read -rsp "   current master application key: " MKEY; echo
  b2v4 account authorize "$MID" "$MKEY" >/dev/null; unset MKEY
  STAMP=$(date +%Y-%m-%d-%H%M)
  for pair in $B2_REPOS; do r=${pair%%:*}; b=${pair#*:}
    out=$(b2v4 key create --bucket "$b" "$b-$STAMP" listBuckets,listFiles,readFiles,writeFiles)
    id=${out%% *}; k=${out##* }
    setsec "[\"restic\"][\"b2-env-$r\"]" "AWS_ACCESS_KEY_ID=$id"$'\n'"AWS_SECRET_ACCESS_KEY=$k"$'\n'
    rec "B2 application key: bucket $b" <<<"AWS_ACCESS_KEY_ID=$id"$'\n'"AWS_SECRET_ACCESS_KEY=$k"
    unset k
  done
  PW=$(sec '["restic"]["password"]')
  for pair in $B2_REPOS; do r=${pair%%:*}; b=${pair#*:}; repo_env "$r"
    RESTIC_PASSWORD=$PW restic -q -r "s3:$B2_ENDPOINT/$b" snapshots --latest 1 >/dev/null || { echo "   $b does NOT open with the new bucket key; stop."; exit 1; }
    echo "   $b: opens with the new bucket key"
  done
  unset PW AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  b2v4 key list | awk -v s="-$STAMP" '$2 !~ s {print $1, $2}' | while read -r id name; do
    [ -n "$id" ] && b2v4 key delete "$id" >/dev/null && echo "   deleted old key $name"
  done
  b2v4 account clear >/dev/null
  echo "   now, in the Backblaze console: Account > Application Keys > Generate New Master Application Key"
  for _try in 1 2 3; do
    read -rsp "   NEW master key ID: " NID; echo; read -rsp "   NEW master application key: " NKEY; echo
    if b2v4 account authorize "$NID" "$NKEY" >/dev/null 2>&1; then b2v4 account clear >/dev/null; echo "   new master key verified and cleared from the CLI"; break; fi
    echo "   not accepted by Backblaze; try again"; NKEY=""
  done
  [ -n "$NKEY" ] || { echo "   no working master key entered; stop (the bucket keys are done, rerun: rotate-keys S4 after fixing this in the console)"; exit 1; }
  rec "B2 master application key (ID, then key)" <<<"$NID"$'\n'"$NKEY"; unset NKEY
fi

if vault_due S4; then
  say "S4 vault passphrase"
  NEW_PASS=$(openssl rand -base64 30 | tr -d '\n=+/' | head -c 32); printf '%s' "$NEW_PASS" >"$T/pass"
  rec "vault $LABEL LUKS passphrase" <<<"$NEW_PASS"; unset NEW_PASS
  sudo -v
  sudo cryptsetup luksAddKey --key-file "$T/kf.cur" --new-keyfile "$T/pass" "$DEV"
  sudo cryptsetup open --test-passphrase --key-file "$T/pass" "$DEV" || { echo "   the new passphrase does not open the drive; stop."; exit 1; }
  echo "   new passphrase opens the drive (added by the current keyfile; no old passphrase needed)"
elif vault_due S5; then
  read -rsp "   the vault passphrase S4 set: " P; echo; printf '%s' "$P" >"$T/pass"; unset P
  sudo cryptsetup open --test-passphrase --key-file "$T/pass" "$DEV"
fi

if root_due S4; then
  say "S4 root SSD passphrase"
  # The one credential with nothing behind it: the root has a single passphrase slot and
  # no keyfile, so the current value is typed (hidden) and proven to open the container
  # BEFORE anything changes. A wrong one stops the run here with the disk untouched.
  read -rsp "   current root SSD passphrase: " RP; echo; printf '%s' "$RP" >"$T/root.cur"; unset RP
  sudo cryptsetup open --test-passphrase --key-file "$T/root.cur" "$ROOT_DEV" \
    || { echo "   that passphrase does not open the root SSD; stop, nothing changed."; exit 1; }
  # Typed, twice, never generated: see the header. It is also typed at every boot until
  # TPM2 unlock lands, so choose one a human can enter at a LUKS prompt.
  read -rsp "   new root SSD passphrase (typed at every boot; its record lives INSIDE this disk): " RN; echo
  [ -n "$RN" ] || { echo "   empty; stop, nothing changed."; exit 1; }
  read -rsp "   again: " RN2; echo
  [ "$RN" = "$RN2" ] || { echo "   the two entries differ; stop, nothing changed."; exit 1; }
  unset RN2
  printf '%s' "$RN" >"$T/root.new"; rec "root SSD LUKS passphrase (typed at every boot)" <<<"$RN"; unset RN
  # luksChangeKey replaces the slot the current passphrase opens with the new one in a
  # single operation; --key-file is the current, the positional file the new.
  sudo cryptsetup luksChangeKey --key-file "$T/root.cur" "$ROOT_DEV" "$T/root.new" \
    || { echo "   luksChangeKey failed; the current passphrase still opens the root SSD. Stop."; exit 1; }
  sudo cryptsetup open --test-passphrase --key-file "$T/root.new" "$ROOT_DEV" \
    || { echo "   the NEW root passphrase does not open the root SSD. Do not reboot; re-run with the record's value."; exit 1; }
  if sudo cryptsetup open --test-passphrase --key-file "$T/root.cur" "$ROOT_DEV" 2>/dev/null; then
    echo "   the OLD root passphrase still opens the root SSD; stop."; exit 1
  fi
  echo "   new root passphrase opens the root SSD; the old one is refused. Next boot asks for the new one."
fi

if vault_due S5; then
  say "S5 vault keyfile"
  sudo -v
  NEW_KF=$(openssl rand -base64 64 | tr -d '\n')
  printf '%s' "$NEW_KF" >"$T/kf"; chmod 600 "$T/kf"
  setsec '["vault"]["keyfile"]' "$NEW_KF"
  rec "vault $LABEL LUKS keyfile (the machine's own key)" <<<"$NEW_KF"
  unset NEW_KF

  # The keyslot is written from the tmpfs copy, never from $KF. Materialising the
  # secret first would put a `nixos-rebuild switch` in the middle of the rotation,
  # and on 2026-09-03 that switch built a generation from a disk layout staged for a
  # reinstall the machine had not had yet. The machine could not boot, the reboot
  # that recovered it killed the run, and the keyfile never reached a keyslot: the
  # rotation was left half applied, which is the one state this tool exists to avoid.
  # The two copies come from one variable, so they cannot disagree. Deployment is a
  # separate, optional step below.
  sudo cryptsetup luksAddKey --key-file "$T/pass" --new-keyfile "$T/kf" "$DEV" \
    || { echo "   could not add the new keyfile to a keyslot; stop."; exit 1; }
  sudo cryptsetup open --test-passphrase --key-file "$T/kf" "$DEV" \
    || { echo "   the new keyfile does not open the drive; stop."; exit 1; }
  echo "   new keyfile opens the drive"

  # Slot numbers come from a sed capture, not `grep -oE '[0-9]+'`: that reads the 2
  # in "luks2" as a second slot number, so every line yielded a phantom slot that
  # failed both tests and was then handed to luksKillSlot.
  keep=(); retire=()
  for s in $(sudo cryptsetup luksDump "$DEV" | sed -nE 's/^[[:space:]]+([0-9]+): luks2.*/\1/p'); do
    if sudo cryptsetup open --test-passphrase --key-slot "$s" --key-file "$T/pass" "$DEV" 2>/dev/null; then keep+=("$s=passphrase")
    elif sudo cryptsetup open --test-passphrase --key-slot "$s" --key-file "$T/kf" "$DEV" 2>/dev/null; then keep+=("$s=keyfile")
    else retire+=("$s"); fi
  done
  [ "${#keep[@]}" -ge 2 ] || { echo "   fewer than two verified slots; refusing to retire anything"; exit 1; }
  for s in "${retire[@]}"; do
    sudo cryptsetup luksKillSlot --key-file "$T/pass" "$DEV" "$s" || { echo "   could not retire slot $s; stop."; exit 1; }
    echo "   retired slot $s"
  done
  echo "   slots kept: ${keep[*]}"

  say "S5b materialise the new keyfile"
  materialise_keyfile || echo "   not done, and not needed: the keyfile is already in a keyslot and in $SECRETS."
fi

if vault_due S6; then
  say "S6 vault header backup"
  # One copy, stamped like everything else, in the home directory, for the Bitwarden
  # attachment: a header carries the keyslots, so every copy is a key, and the fewer
  # places it sits the better. Any older header found in the usual places is destroyed,
  # because an old header re-enables old keys. The recorded exception (2026-09-03,
  # Bitwarden uploads broken): a copy in nixos-files/drive-boot-keys/ on the vault and
  # the T7, which this sweep does not touch and does not refresh, so after a run replace
  # those by hand until the T7 is locked and Bitwarden takes the file.
  NEWH=$HOME/luks-header-${LABEL}_$(date '+%Y-%m-%d_%H%M%S').img
  for d in "$HOME" "$VAULT_MOUNT/inbox" "$HOME"/.local/share/Cryptomator/mnt/*/inbox; do
    for f in "$d"/luks-header-"${LABEL}"_*.img; do
      { shred -u "$f" 2>/dev/null || sudo shred -u "$f"; } && echo "   destroyed $f"
    done
  done
  sudo cryptsetup luksHeaderBackup "$DEV" --header-backup-file "$NEWH"; sudo chown "$USER" "$NEWH"; chmod 600 "$NEWH"
  sync; echo "   new header: $NEWH (attach this to Bitwarden, and replace the drive-boot-keys copies)"
fi

if root_due S6; then
  say "S6 root SSD header backup"
  # The same treatment as the vault's. Its keyslots are the passphrase and the TPM2
  # slot (boot/tpm2-unlock.nix), so this is re-taken after either changes.
  {
    NEWR=$HOME/luks-header-${ROOT_LABEL}_$(date '+%Y-%m-%d_%H%M%S').img
    for d in "$HOME" "$VAULT_MOUNT/inbox" "$HOME"/.local/share/Cryptomator/mnt/*/inbox; do
      for f in "$d"/luks-header-"${ROOT_LABEL}"_*.img; do
        { shred -u "$f" 2>/dev/null || sudo shred -u "$f"; } && echo "   destroyed $f"
      done
    done
    sudo cryptsetup luksHeaderBackup "$ROOT_DEV" --header-backup-file "$NEWR"; sudo chown "$USER" "$NEWR"; chmod 600 "$NEWR"
    sync; echo "   new root header: $NEWR (attach this to Bitwarden beside the vault's, and replace the drive-boot-keys copy)"
  }
fi

if due S7; then
  say "S7 verify"
  ok=1
  if XDG_CONFIG_HOME=$E SOPS_AGE_KEY_FILE=$KEY sops -d "$SECRETS" >/dev/null; then echo "   new age key opens the secrets"; else ok=0; fi
  if [ -f "$T/age.old" ]; then
    if XDG_CONFIG_HOME=$E SOPS_AGE_KEY_FILE=$T/age.old sops -d "$SECRETS" >/dev/null 2>&1; then echo "   OLD age key still opens the secrets"; ok=0; else echo "   old age key refused"; fi
  fi
  # Gated for the same reason the header checks below are: this check always ran, whatever
  # range was asked for, so once the buckets were deleted it failed EVERY invocation -
  # including `rotate-keys root`, which never touches B2. The failure lands after the
  # rolling, so the disks get new keys and `ok=0` then refuses to commit them.
  if [ -n "$B2_REPOS" ]; then
    PW=$(sec '["restic"]["password"]')
    for pair in $B2_REPOS; do r=${pair%%:*}; b=${pair#*:}; repo_env "$r"
      n=$(RESTIC_PASSWORD=$PW restic -r "s3:$B2_ENDPOINT/$b" key list --json 2>/dev/null | jsonlen || echo 0)
      if [ "$n" = 1 ]; then echo "   $b: opens, one key"; else echo "   $b: $n keys"; ok=0; fi
    done; unset PW AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  fi
  # Header checks only for a run that took headers: after a finished run they are
  # shredded (Bitwarden is their only home), so a partial run such as `rotate-keys S2 S3`
  # used to fail here on their absence and commit nothing.
  if vault_due S6; then
    h=$(find "$HOME" -maxdepth 1 -name "luks-header-${LABEL}_*.img" -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)
    n=$(cryptsetup luksDump "$h" 2>/dev/null | grep -cE '^\s+[0-9]+: luks2' || true)
    if [ "$n" = 2 ]; then echo "   header backup: two slots"; else echo "   header backup: $n slots"; ok=0; fi
  fi
  if [ "$PART" = all ]; then
    if findmnt -n "$VAULT_MOUNT" >/dev/null; then echo "   vault mounted"; else echo "   vault NOT mounted"; ok=0; fi
  fi
  if root_due S6; then
    hr=$(find "$HOME" -maxdepth 1 -name "luks-header-${ROOT_LABEL}_*.img" -printf '%T@ %p\n' | sort -rn | head -1 | cut -d' ' -f2-)
    if [ -n "$hr" ]; then
      nr=$(cryptsetup luksDump "$hr" 2>/dev/null | grep -cE '^\s+[0-9]+: luks2' || true)
      # One slot (the passphrase) until TPM2 unlock adds its own; two after. Zero is a
      # header of nothing and anything more is a slot nobody put there.
      if [ "$nr" = 1 ] || [ "$nr" = 2 ]; then echo "   root header backup: $nr slot(s)"; else echo "   root header backup: $nr slots"; ok=0; fi
    else
      echo "   no root header backup in $HOME"; ok=0
    fi
  fi
  if [ -f "$T/root.new" ]; then
    if sudo cryptsetup open --test-passphrase --key-file "$T/root.new" "$ROOT_DEV"; then echo "   new root passphrase opens the root SSD"; else echo "   new root passphrase does NOT open the root SSD"; ok=0; fi
  fi
  [ "$ok" = 1 ] || { echo "   verification FAILED; nothing committed, old age key kept in $T until you exit"; read -rp "   press Enter to finish "; exit 1; }
  git -C "$REPO" add -- .sops.yaml secrets/secrets.yaml
  git -C "$REPO" commit -q -m "feat(secrets): roll every key ($DATE)" -- .sops.yaml secrets/secrets.yaml && echo "   committed .sops.yaml and secrets.yaml (push when GitHub is signed in)"

  # Every copy of the repo has to carry the new age recipient. The one on this machine
  # is not the copy a rebuild-from-backup reaches for; the drives are. Push first, then
  # fast-forward each checkout. A drive that is not mounted is reported, not fatal: the
  # credentials are already rotated and a later `git pull --ff-only` finishes the job.
  # SYNC_TARGETS is newline-separated, not space-separated, because a removable drive's
  # mount point can contain spaces (/run/media/<user>/T7 Shield/...).
  head_local=$(git -C "$REPO" rev-parse HEAD)
  branch=$(git -C "$REPO" rev-parse --abbrev-ref HEAD)
  if [ "$branch" = HEAD ]; then
    echo "   $REPO is on a detached HEAD; not pushing and not syncing the backup checkouts"
  else
    if git -C "$REPO" push -q; then echo "   pushed"; else echo "   PUSH FAILED; the checkouts below cannot get the new secrets"; fi
    while IFS= read -r t; do
      [ -n "$t" ] || continue
      if [ ! -d "$t/.git" ]; then echo "   skipped $t (not a checkout; drive not mounted?)"; continue; fi
      if git -C "$t" fetch -q origin "$branch" && git -C "$t" merge -q --ff-only "origin/$branch"; then
        # A merge can succeed and still leave the checkout behind, when the push failed
        # or someone else moved the branch. Report the commit, never a bare "synced".
        if [ "$(git -C "$t" rev-parse HEAD)" = "$head_local" ]; then
          echo "   synced $t"
        else
          echo "   $t is at $(git -C "$t" rev-parse --short HEAD), NOT at $(git -C "$REPO" rev-parse --short HEAD); it does not have the new secrets"
        fi
      else
        echo "   COULD NOT sync $t; run: git -C '$t' pull --ff-only"
      fi
    done <<<"${SYNC_TARGETS:-}"
  fi
fi

say "done"
# Aborted starts on the same day appended stale blocks; keep the LAST block per label.
python3 - "$REC" <<'PY'
import os, sys
p = sys.argv[1]; blocks = {}; order = []; cur = None; buf = []
def flush():
    if cur is not None:
        if cur not in blocks: order.append(cur)
        blocks[cur] = "".join(buf)
for line in open(p).read().splitlines(keepends=True):
    if line.startswith("#### "): continue
    if line.startswith("## "):
        flush(); cur = line[3:].split("  [set ")[0].strip(); buf = [line]
    elif cur is not None: buf.append(line)
flush()
tmp = p + ".tmp"; fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, "".join(blocks[k] for k in order).encode()); os.close(fd); os.replace(tmp, p); os.chmod(p, 0o600)
PY
echo "recorded in $REC (one block per label, each stamped with the moment it was set):"; grep '^## ' "$REC" | sed 's/^## /   /'
others=$(find "$HOME" -maxdepth 1 -name 'rotation-*.txt' ! -name "$(basename "$REC")" -printf '%f ' 2>/dev/null || true)
[ -z "$others" ] || echo "   also in your home from earlier runs (stale unless this run resumed partway): $others"
cat <<MSG

   1. Open $REC in nano or Text Editor only. Paste it into the Bitwarden NixOS-secrets note.
   2. On the vault passphrase entry, replace the header attachment with the newest
      luks-header-${LABEL}_*.img in your home; delete the old attachment. Then
      shred -u that .img too: Bitwarden is its only home.
   3. Same for the root SSD: its passphrase into "nixos root LUKS passphrase", the newest
      luks-header-${ROOT_LABEL:-root-ssd}_*.img attached there, the old attachment deleted,
      the .img shredded. Do this BEFORE any reboot: the record is inside the disk that
      passphrase unlocks. Then reboot once to prove it at the LUKS prompt.
   4. shred -u $REC
   5. rm -f ~/.cache/cliphist/db   (clipboard history; the last place an old key ever sat)
MSG
