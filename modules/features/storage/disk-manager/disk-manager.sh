# Disk Manager: collectors and actions. The brain behind the app
# (subsystems/app-design/quickshell/2026-08-17_style-guide.md: the CLI owns everything, the GUI is
# a face). Composed by disk-manager.nix with main.sh (usage + dispatch) appended last, so
# every cmd_* below is defined by the time its case runs.
#
# The question this tool exists to answer is "is my data okay?", which
# subsystems/storage/2026-08-16_storage-health-plan.md opens by observing that nothing on
# this machine answered it and most of the inputs did not exist. The five inputs it names
# are a backup running, the cloud copy not rotting, a file rotting on the archive disk, the
# spinning disk failing, and the vault being unlocked. All five are collected here.
#
# ROOT IS THE WHOLE DESIGN CONSTRAINT. smartctl needs it, `btrfs scrub status` needs it,
# and every restic repo needs a password file and a B2 key that are deliberately root-only
# (restic.nix). The app runs as the user. The obvious shape - have the page shell out per
# poll - is wrong here for a reason suite.sh already documents at length: this machine runs
# an execve flight recorder, every spawned process is an audit record, and Security Manager's own
# collectors were once a top continuous noise source. So:
#
#   disk-manager-collect.timer (root, 15 min)
#     └─ disk-manager collect          smartctl, btrfs scrub, cryptsetup, systemctl, df
#          └─ /run/disk-manager/health.json      world-readable, no secrets
#               └─ disk-manager overview --json  (user; reads the file, then overlays the
#                    │                              live half - see overlay_live)
#                    └─ Store.qml, then the pages
#
# One periodic process instead of one process per poll per signal, no privilege in the UI,
# no polkit. Nothing in that file is sensitive: device model, health verdict, a few
# counters, a scrub timestamp and an error count. Serials are already visible to any local
# user via lsblk.
#
# THE PATH IS A DIRECTORY, NOT THE SINGLE FILE THE PLAN SKETCHED. The storage-health plan
# drew this as /run/storage-health.json. There are two files now - health.json and the
# snapshot cache - so they live in one RuntimeDirectory that systemd creates and cleans,
# instead of two loose names at the root of /run.
#
# COST. The root collector spawns one lsblk, one smartctl PER PHYSICAL DISK (five on this
# machine), one cryptsetup, one lsblk for the vault's parent, one btrfs scrub status, one df
# and ONE systemctl show covering every restic unit at once - plus a jq per assembly step,
# and one stat plus two jq per declared key file (six today; collect_keys).
# It runs once every fifteen minutes. That per-unit systemctl call is the one worth guarding:
# the naive shape is two forks per repo per tick and it is what the plan measured Security Manager's
# collectors at 437 execs per snapshot doing.
#
# The read path, which is what actually runs on a poll, was measured at the overlay_live
# comment below: 15 execve warm, 43 cold, AS OF 2026-08-17. The config overlay added one
# cat to the warm path and collect_keys added ~18 to the cold one (counted, not re-measured;
# see each site). The collect path is not separately measured here because it needs root;
# its shape is the list above.
#
# Read-only except the actions at the bottom, every one of which is a systemd unit start or
# a cryptsetup call routed through a terminal that asks for a password. See cmd_scrub.

DM_RUN=/run/disk-manager
HEALTH="$DM_RUN/health.json"
SNAPS="$DM_RUN/snapshots.json"
CONFIG=/etc/disk-manager/config.json

# THE ONE THING HERE THAT OUTLIVES A REBOOT, and it exists because everything else does not.
# A scrub is the only check on this machine that can find bit rot, it runs monthly, and until
# 2026-08-22 its result had nowhere durable to live: btrfs keeps only the LAST run in a
# root-only status file, the health snapshot above is in /run, and this machine's journal
# holds barely a day (a 3.9G cap against audit volume). So the answer to "has a scrub ever
# reported an error?" decayed to unanswerable within about a day of each run, twelve times a
# year. The collector appends one line per completed scrub here instead.
DM_STATE=/var/lib/disk-manager
SCRUB_LOG="$DM_STATE/scrub-history.jsonl"

die() {
  echo "disk-manager: $*" >&2
  exit 1
}

have() { command -v "$1" >/dev/null 2>&1; }

# Presence AS THE USER SEES IT, which is not what `have` answers. writeShellApplication
# prepends runtimeInputs to PATH, so inside this script `have smartctl` is true while the
# same command in the terminal this tool points people at is "command not found". The Tools
# page asked the wrong question and confidently answered it: it showed smartctl and restic
# with a green dot and a live button, neither of which the operator could run.
#
# Checking the profile directories directly is what makes the answer match the question.
# These three are where a NixOS user's commands actually come from; a tool in none of them
# is not runnable by hand no matter what this process can see.
user_has() {
  local t="$1" d who
  who="${SUDO_USER:-${USER:-$(id -un 2>/dev/null || echo "")}}"
  for d in /run/current-system/sw/bin \
           "/etc/profiles/per-user/$who/bin" \
           "${HOME:-/home/$who}/.nix-profile/bin"; do
    [ -n "$d" ] && [ -x "$d/$t" ] && return 0
  done
  return 1
}

# Declared config, rendered from the nix options by disk-manager.nix so the tool and the
# configuration cannot disagree. Same shape as /etc/security-manager/config.json. Absent config is
# not fatal: every reader below falls back to something correct for this machine, so the
# tool stays usable from a rescue shell where /etc is a different generation's.
cfg() {
  local key="$1" fallback="$2" v=""
  if [ -r "$CONFIG" ]; then
    v="$(jq -r --arg k "$key" '.[$k] // empty' "$CONFIG" 2>/dev/null || true)"
  fi
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$fallback"
}

# A raw JSON sub-object out of the config (the repo list). Emits `[]`/`{}` rather than
# nothing when absent, so every caller can pipe it into jq without a guard.
cfg_raw() {
  local key="$1" fallback="$2" v=""
  if [ -r "$CONFIG" ]; then
    v="$(jq -c --arg k "$key" '.[$k] // empty' "$CONFIG" 2>/dev/null || true)"
  fi
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$fallback"
}

is_root() { [ "$(id -u)" -eq 0 ]; }

# ----------------------------------------------------------------- collectors ---------
#
# Each collector below is INDEPENDENTLY FAILSAFE (2026-08-17_style-guide.md). It can never emit
# invalid JSON, because one empty collector would take the whole snapshot down with it, and
# it degrades into a field that says exactly what is missing rather than into a plausible
# default. A missing SMART section must read as "not collected", never as "this disk is
# fine".

# Every physical block device with its geometry, plus SMART where the kernel and the drive
# will give it. One lsblk for the tree and one smartctl per REAL disk (five on this machine
# after the pseudo-device filter below), so this is six processes rather than the
# per-attribute shape that would be twenty.
#
# ATA and NVMe report SMART completely differently and both are handled: an ATA drive has
# the numbered attribute table (5/187/197/198, the four the plan names), an NVMe drive has
# nvme_smart_health_information_log with media_errors and percentage_used instead. Asking
# an NVMe for attribute 197 returns nothing, which would render as a reassuring zero if the
# two were not separated.
collect_disks() {
  local tree disks='[]' dev json row errf

  tree="$(lsblk -J -b -d -o NAME,PATH,TYPE,SIZE,MODEL,SERIAL,ROTA,TRAN 2>/dev/null || true)"
  if [ -z "$tree" ]; then
    printf '{"available":false,"reason":"lsblk returned nothing","list":[]}'
    return 0
  fi

  errf="$(mktemp)"

  # `-d` drops partitions. It does NOT drop the pseudo-devices, and this loop's filter is
  # what does: lsblk reports zram0 with TYPE=disk like any other, so without the name test
  # below a RAM compression device appears on the Disks page as a 15 GB drive of unknown
  # model that will never have health. Same for loop, md, dm- and optical.
  while IFS= read -r dev; do
    [ -n "$dev" ] || continue
    json='{"available":false,"reason":"smartctl not installed"}'
    if have smartctl && is_root; then
      # The exit status is a BITMASK, not a success flag: bit 0 is a parse error but bits
      # 3-7 are "the drive is failing", which is exactly the case we want reported rather
      # than swallowed. So never gate on it; read the JSON and let the verdict speak.
      # -n standby is why this does not spin a sleeping disk up. The vault's whole mount
      # design (noauto + x-systemd.automount + noatime) exists to let the archive drive
      # sleep until something reads it, and a SMART poll every fifteen minutes would have
      # woken it 96 times a day and quietly cancelled that. With this flag smartctl reports
      # the power mode and exits instead, which the parser below turns into an honest
      # "asleep, not checked" rather than into data or into an error.
      json="$(smartctl --json=c -n standby -i -H -A -l selftest "$dev" 2>/dev/null || true)"
      [ -n "$json" ] || json='{"available":false,"reason":"smartctl produced no output"}'
    elif have smartctl; then
      json='{"available":false,"reason":"needs root; run disk-manager collect as root"}'
    fi

    # --json=c is SUPPOSED to make this unconditional, and on 2026-08-22 it did not: the
    # vault's WD Blue, the one disk on this machine whose health actually matters, was
    # absent from health.json entirely - no row, no reason, no error. `--argjson` rejects
    # anything that is not JSON, jq exits non-zero, and the `|| printf` below restored the
    # accumulator MINUS that device. A parse failure therefore read as "this disk does not
    # exist", which is the exact false green this collector exists to prevent, applied to
    # the exact disk it matters most for.
    #
    # So: never hand `--argjson` something unvalidated, and turn whatever came back into a
    # reason the operator can act on instead of a disappearance.
    if ! printf '%s' "$json" | jq -e . >/dev/null 2>&1; then
      json="$(jq -n --arg raw "$(printf '%s' "$json" | tr -d '\000' | head -c 200)" \
        '{available: false,
          reason: ("smartctl did not return usable JSON for this device"
                   + (if $raw == "" then "" else ": " + $raw end))}')"
    fi

    row="$(printf '%s' "$disks" |
      jq -c --arg dev "$dev" --argjson tree "$tree" --argjson s "$json" '
        ($tree.blockdevices // [] | map(select(.path == $dev)) | .[0] // {}) as $b
        | . + [{
            name: ($b.name // ($dev | split("/") | last)),
            path: $dev,
            model: ($b.model // "unknown"),
            serial: ($b.serial // ""),
            size: ($b.size // 0),
            rotational: ($b.rota // null),
            bus: ($b.tran // ""),
            smart: (
              if ($s.available == false) then $s
              elif ($s.smart_support?.available == false) then
                {available: false, reason: "the drive does not report SMART"}
              # A drive asleep behind -n standby. Deliberately NOT an error and NOT data:
              # the honest answer is that nothing was checked, because checking would have
              # cost the spin-up the flag exists to avoid.
              #
              # `tostring` is the whole fix for the bug that hid the vault disk for days.
              # This read `$s.power_mode? // "" | ascii_downcase`, and `//` only substitutes
              # for null and false - so a power_mode that is PRESENT but not a string passes
              # straight through to ascii_downcase, which throws "explode input must be a
              # string", which failed the whole row. smartctl emits no power_mode for NVMe,
              # so the three NVMe drives never reached this line and the one SATA drive in
              # the machine - the 4 TB archive - was the only one that did, and the only one
              # that vanished. A guard that fires on exactly one disk is a guard that gets
              # tested in production.
              #
              # tostring cannot throw on any JSON value, and an object still matches on its
              # rendered text, so a STANDBY in any shape smartctl chooses is still caught.
              elif ((($s.power_mode? // "") | tostring | ascii_downcase) | test("standby|sleep")) then
                {available: false, asleep: true,
                 reason: "the drive is asleep; it was not woken to check it"}
              # NO smart_status AT ALL is the case that must never grade green. It happens on a
              # USB bridge without SAT, on a permission failure, and on anything smartctl
              # cannot identify: every attribute comes back null, nothing matches a warning,
              # and the disk scored "ok" on the strength of having been asked and not
              # answered. That is the false green the style guide exists to forbid, so it is now "off"
              # and it says which of those went wrong.
              elif ($s.smart_status == null) then
                {available: false,
                 reason: (("smartctl could not read this device: "
                           + (($s.smartctl?.messages? // []) | map(.string) | join("; ")))
                          | if endswith(": ") then . + "no reason given" else . end)}
              else {
                available: true,
                enabled: ($s.smart_support?.enabled // true),
                # PASSED / FAILED, and the late warning rather than the early one.
                verdict: (if $s.smart_status?.passed == true then "PASSED"
                          elif $s.smart_status?.passed == false then "FAILED"
                          else "unknown" end),
                temperature: ($s.temperature?.current // null),
                power_on_hours: ($s.power_on_time?.hours // null),
                power_cycles: ($s.power_cycle_count // null),
                kind: (if $s.nvme_smart_health_information_log then "nvme" else "ata" end),
                # The four attributes the storage-health plan names. A RISING pending count
                # is the useful early warning; the verdict flipping to FAILED is the late one.
                attrs: (
                  if $s.nvme_smart_health_information_log then
                    ($s.nvme_smart_health_information_log | {
                      media_errors: .media_errors,
                      percentage_used: .percentage_used,
                      available_spare: .available_spare,
                      critical_warning: .critical_warning,
                      unsafe_shutdowns: .unsafe_shutdowns
                    })
                  else
                    (($s.ata_smart_attributes?.table // []) | {
                      reallocated: (map(select(.id == 5)) | .[0].raw?.value),
                      reported_uncorrect: (map(select(.id == 187)) | .[0].raw?.value),
                      pending: (map(select(.id == 197)) | .[0].raw?.value),
                      offline_uncorrect: (map(select(.id == 198)) | .[0].raw?.value)
                    })
                  end
                ),
                selftest: {
                  # Present only after a self-test has ever run. Absent is "never tested",
                  # which is a real and different state from "tested and passed".
                  status: ($s.ata_smart_data?.self_test?.status?.string
                           // $s.nvme_self_test_log?.current_self_test_operation?.string
                           // null),
                  passed: ($s.ata_smart_data?.self_test?.status?.passed // null),
                  last_hours: (($s.ata_smart_self_test_log?.standard?.table // []) | .[0].lifetime_hours?)
                }
              } end
            )
          }]' 2>"$errf")"

    # A DISK IS NEVER DROPPED. If the assembly above still failed for any reason the
    # validation did not anticipate, emit the row from lsblk alone - which is why $tree is
    # read once up front and not per device - and carry jq's own complaint as the reason.
    # An operator seeing "could not assemble a row" goes and looks; an operator seeing three
    # disks where the machine has four counts them and does not.
    if [ -n "$row" ]; then
      disks="$row"
    else
      disks="$(printf '%s' "$disks" |
        jq -c --arg dev "$dev" --argjson tree "$tree" \
              --arg err "$(tr -d '\000' <"$errf" | head -c 200)" '
          ($tree.blockdevices // [] | map(select(.path == $dev)) | .[0] // {}) as $b
          | . + [{
              name: ($b.name // ($dev | split("/") | last)),
              path: $dev,
              model: ($b.model // "unknown"),
              serial: ($b.serial // ""),
              size: ($b.size // 0),
              rotational: ($b.rota // null),
              bus: ($b.tran // ""),
              smart: {available: false,
                      reason: ("this collector could not assemble a row for this device"
                               + (if $err == "" then "" else ": " + $err end))}
            }]' 2>/dev/null || printf '%s' "$disks")"
    fi
  done <<EOF
$(printf '%s' "$tree" | jq -r '.blockdevices // [] | .[]
     | select(.type == "disk")
     | select(.name | test("^(zram|loop|ram|md|dm-|sr|fd)[0-9]*$") | not)
     | .path' 2>/dev/null || true)
EOF

  rm -f "$errf"
  printf '{"available":true,"list":%s}' "$disks"
}

# Every mounted filesystem worth showing, with its fill level. No root needed, so this is
# the one section that is also correct when the collector has never run.
#
# findmnt EMITS JSON, WHICH IS THE ENTIRE REASON IT IS USED HERE INSTEAD OF df. The first
# version of this parsed `df --output=` positionally in awk, which works right up until a
# mount point contains a space - and then the fields shift, the hand-built JSON is
# malformed, and jq drops not that one row but the WHOLE list. A removable drive labelled
# "My Passport" mounts at /run/media/simmeringc/My Passport and does exactly that. Asking a
# tool that already speaks JSON removes the failure mode rather than guarding it.
#
# -l is list mode: the default is a tree, which nests every mount under its parent and would
# hide /boot and the vault inside "/" instead of listing them. --real drops the pseudo
# filesystems, and the source test drops bind mounts of the store and anything not backed by
# a block device.
collect_usage() {
  local out
  out="$(findmnt -J -l -b --real -o SOURCE,TARGET,FSTYPE,SIZE,USED,AVAIL 2>/dev/null |
    jq -c '[(.filesystems // [])[]
            | select(.source // "" | startswith("/dev/"))
            | select(.size != null)
            # findmnt marks a subtree mount by suffixing the device with the path inside it:
            # /dev/nvme0n1p2[/nix/store]. Stripping that gives the DEVICE, which is what the
            # dedupe below needs and what the Disks page joins against.
            | {source: (.source | sub("\\[.*\\]$"; "")), mount: .target, fstype: .fstype,
               size: .size, used: .used, avail: .avail}]
           # ONE ROW PER DEVICE, keeping the shortest mount point. /nix/store is a bind of a
           # directory on the root filesystem, so it reports the same device with the same
           # size, used and free as "/" - two rows, identical numbers, one disk. Listing both
           # makes the machine look like it has more filesystems than it does and double
           # counts the space. The vault survives this because its subvolume is the only
           # mount of /dev/mapper/hdd1, which is exactly the distinction: a second mount of
           # an already-listed device is a view, a sole mount is a filesystem.
           | group_by(.source) | map(min_by(.mount | length)) | sort_by(.mount)' 2>/dev/null || true)"
  [ -n "$out" ] || out='[]'
  printf '%s' "$out"
}

# The vault: is it unlocked, is it mounted, and did the last scrub find anything. Three
# different questions with three different answers, and the plan's rule applies to all of
# them - a feature that is switched off must read as "off", never as an error. The vault is
# meant to be unpluggable, so absent is a normal state and not a failure.
collect_vault() {
  local enabled mount mapper luks status unlocked=false mounted=false cipher='' keysize=null
  local scrub='{"available":false,"reason":"not collected"}' host=''

  enabled="$(cfg vaultEnabled false)"
  mount="$(cfg vaultMount /mnt/hdd-1)"
  mapper="$(cfg vaultMapper hdd1)"
  luks="$(cfg vaultLuksUuid '')"

  if [ "$enabled" != "true" ]; then
    printf '{"configured":false,"reason":"my.services.mediaVault.enable is off"}'
    return 0
  fi

  [ -e "/dev/mapper/$mapper" ] && unlocked=true
  mountpoint -q "$mount" 2>/dev/null && mounted=true

  # Which physical disk carries the container, so the Disks page can show this mount under
  # the drive it actually lives on. A mapper node does not carry its parent's name, so
  # without this the vault's 3.6 TB appears under no disk at all. Resolved from the LUKS
  # UUID rather than from /dev/sdX, for the reason media-vault.nix states at its header:
  # kernel letters are enumeration order and this disk is meant to move.
  if [ -n "$luks" ]; then
    host="$(lsblk -no PKNAME "/dev/disk/by-uuid/$luks" 2>/dev/null | head -1 | tr -d '[:space:]' || true)"
  fi

  if [ "$unlocked" = true ] && have cryptsetup && is_root; then
    # Exit 4 means "not active", which is a normal answer and not an error.
    status="$(cryptsetup status "$mapper" 2>/dev/null || true)"
    cipher="$(printf '%s' "$status" | awk '/^[[:space:]]*cipher:/ {print $2; exit}')"
    keysize="$(printf '%s' "$status" | awk '/^[[:space:]]*keysize:/ {print $2; exit}')"
    [ -n "$keysize" ] || keysize=null
  fi

  # `btrfs scrub status` has no JSON output in any btrfs-progs this machine has carried, so
  # this parses the text. -R gives the raw counters instead of the rounded summary.
  # "no stats available" is what a filesystem that has never been scrubbed says, and it is
  # reported as such rather than as zero errors, because zero errors from a scrub that never
  # ran is exactly the false green the style guide forbids.
  # No is_root gate, but not because root is unnecessary - it IS. This said `btrfs scrub
  # status` answers fine as an ordinary user, "verified on this machine"; re-checked
  # 2026-08-22 and it does not: /var/lib/btrfs/scrub.status.<uuid> is 0600 root, and an
  # unprivileged call prints "failed to open status file: Permission denied" to stderr and
  # nothing to stdout. The gate is still absent on purpose - the collector runs as root and
  # is the only caller that matters - but the empty-output branch below is what an ordinary
  # user actually hits, so it must not claim the filesystem was never scrubbed.
  if [ "$mounted" = true ] && have btrfs; then
    local raw state started duration corrected uncorrectable unverified
    raw="$(btrfs scrub status -R "$mount" 2>/dev/null || true)"
    if [ -z "$raw" ]; then
      if is_root; then
        scrub='{"available":false,"reason":"btrfs scrub status returned nothing"}'
      else
        scrub='{"available":false,"reason":"the scrub status file is root-only; this is the collector'"'"'s job"}'
      fi
    elif printf '%s' "$raw" | grep -q 'no stats available'; then
      scrub='{"available":true,"ever_run":false,"reason":"this filesystem has never been scrubbed"}'
    else
      state="$(printf '%s' "$raw" | awk -F': *' '/^Status:/ {print $2; exit}')"
      # NOT -F': *'. Both of these values CONTAIN colons - "Sat Aug 22 22:04:09 2026" and
      # "2:26:38" - so splitting on the separator truncates them at the first one, and the
      # field parser silently recorded "Sat Aug 22 22" and "2". Harmless while the scrub
      # panel only showed a relative age; not harmless once those values became the durable
      # scrub history, which is where it was caught. Strip the label instead of splitting.
      started="$(printf '%s' "$raw" | awk '/^Scrub (started|resumed):/ {sub(/^[^:]*: */, ""); print; exit}')"
      duration="$(printf '%s' "$raw" | awk '/^Duration:/ {sub(/^[^:]*: */, ""); print; exit}')"
      corrected="$(printf '%s' "$raw" | awk -F': *' '/corrected_errors:/ {print $2+0; exit}')"
      uncorrectable="$(printf '%s' "$raw" | awk -F': *' '/uncorrectable_errors:/ {print $2+0; exit}')"
      unverified="$(printf '%s' "$raw" | awk -F': *' '/unverified_errors:/ {print $2+0; exit}')"
      scrub="$(jq -n -c \
        --arg state "${state:-unknown}" \
        --arg started "${started:-}" \
        --arg duration "${duration:-}" \
        --argjson corrected "${corrected:-0}" \
        --argjson uncorrectable "${uncorrectable:-0}" \
        --argjson unverified "${unverified:-0}" \
        '{available:true, ever_run:true, state:$state, started:$started, duration:$duration,
          corrected:$corrected, uncorrectable:$uncorrectable, unverified:$unverified,
          errors:($corrected + $uncorrectable + $unverified)}' 2>/dev/null ||
        printf '{"available":false,"reason":"could not parse scrub status"}')"
    fi
  elif [ "$mounted" != true ]; then
    scrub='{"available":false,"reason":"the vault is not mounted, so there is nothing to scrub"}'
  else
    scrub='{"available":false,"reason":"btrfs-progs is not available to read the scrub log"}'
  fi

  jq -n -c \
    --arg mount "$mount" --arg mapper "$mapper" --arg luks "$luks" \
    --arg cipher "$cipher" --arg host "$host" \
    --argjson keysize "${keysize:-null}" \
    --argjson unlocked "$unlocked" --argjson mounted "$mounted" \
    --argjson scrub "$scrub" \
    '{configured:true, mount:$mount, mapper:$mapper, luks_uuid:$luks, disk:$host,
      unlocked:$unlocked, mounted:$mounted, cipher:$cipher, keysize:$keysize,
      scrub:$scrub}' 2>/dev/null ||
    printf '{"configured":true,"reason":"could not assemble vault status"}'
}

# Backup jobs, read from systemd rather than from restic. This is the cheap half - unit
# state, last run, next run, result - and it needs no network and no repo password, so it
# is correct on every tick. What the repository actually CONTAINS is the expensive half and
# lives in the snapshot cache below.
#
# ONE systemctl show for every unit at once. The per-unit shape is two forks per repo per
# tick, which is the pattern the plan measured at 437 execs per snapshot.
collect_repos() {
  local repos units props out
  repos="$(cfg_raw repos '[]')"
  [ "$repos" != "[]" ] || {
    printf '{"available":true,"list":[],"reason":"no restic jobs are declared"}'
    return 0
  }

  units="$(printf '%s' "$repos" |
    jq -r '.[] | (.unit + ".service"), (.unit + ".timer"), (.verifyUnit + ".service")' 2>/dev/null || true)"
  [ -n "$units" ] || {
    printf '{"available":false,"reason":"could not read the declared job list"}'
    return 0
  }

  # --timestamp=unix is what makes every time field an exact `@<epoch>` instead of a
  # localised string like "Mon 2026-08-17 22:09:45 MDT". That matters more than it looks:
  # jq's strptime/mktime pair silently IGNORES the zone and treats the parsed time as UTC,
  # so parsing the pretty form put every timestamp six hours into the future and made "last
  # run" read as a time that has not happened yet. Found by comparing against date(1).
  #
  # There is deliberately no --value here. `--value` is a bare switch; `--value=false` is
  # rejected outright with "option '--value' doesn't allow an argument", which made the
  # whole call fail and every field below come back null.
  # ExecMainStatus and ExecMainStartTimestamp are here because Result ALONE LIES, in two
  # directions, and both lies were live on this machine on 2026-08-22.
  #
  # `Result` is cleared back to "success" by `systemctl reset-failed`, which
  # `nixos-rebuild switch` runs. restic-verify-hdd1 genuinely failed that morning - it fired
  # into the initial upload's exclusive repo lock and exited 11 - and the rebuild five hours
  # later turned the record of that green. `Result` is also "success" on a unit that has
  # NEVER RUN, because that is systemd's initial value, so restic-verify-ssd1 reported a
  # passing monthly verify it had never once performed.
  #
  # ExecMainStatus survives reset-failed and is 0 on a unit that never ran, so the two
  # together separate the three states cleanly:
  #   never ran   ExecMainStartTimestamp empty
  #   failed      ExecMainStatus non-zero, or Result says something worse than exit-code
  #   succeeded   started, exited zero
  # shellcheck disable=SC2086
  props="$(systemctl show $units \
    --property=Id,LoadState,ActiveState,SubState,Result,ExecMainStatus,ExecMainStartTimestamp,InactiveEnterTimestamp,ActiveEnterTimestamp,NextElapseUSecRealtime,LastTriggerUSec \
    --timestamp=unix 2>/dev/null || true)"
  [ -n "$props" ] || {
    printf '{"available":false,"reason":"systemctl show returned nothing"}'
    return 0
  }

  # systemctl emits blank-line-separated stanzas in the order asked. Turn them into one
  # object per unit id, then join each repo to its three units.
  out="$(printf '%s' "$props" |
    jq -R -s -c '
      split("\n\n") | map(
        split("\n") | map(select(length > 0) | split("=") | {key: .[0], value: (.[1:] | join("="))})
        | from_entries
      ) | map(select(.Id != null)) | INDEX(.Id)' 2>/dev/null || true)"
  [ -n "$out" ] || {
    printf '{"available":false,"reason":"could not parse systemctl output"}'
    return 0
  }

  printf '%s' "$repos" | jq -c --argjson u "$out" '
    # systemd emits "@<epoch>" under --timestamp=unix, and an EMPTY value for a unit that
    # has never reached that state. Empty is null rather than zero: "never run" and "ran at
    # the epoch" are different facts and only one of them is true.
    def when(s): if (s // "") == "" or s == "n/a" then null
                 else (try (s | ltrimstr("@") | tonumber) catch null) end;

    # The honest verdict for one unit. See the property list above for why Result alone is
    # not it. Order matters: "never-run" is checked FIRST, because a unit that has not run
    # has a Result and an ExecMainStatus that both read as success and mean nothing.
    #
    # A non-success Result is trusted as-is rather than flattened to "failed": timeout,
    # signal, core-dump and start-limit-hit are all real outcomes that leave ExecMainStatus
    # at zero, and saying which one it was is the difference between a fixable report and a
    # shrug.
    def outcome(u):
      if (u.ExecMainStartTimestamp // "") == "" then "never-run"
      elif (u.Result // "success") != "success" then u.Result
      elif ((u.ExecMainStatus // "0") | tonumber? // 0) != 0 then "failed"
      else "success" end;
    def exit_status(u):
      if (u.ExecMainStartTimestamp // "") == "" then null
      else ((u.ExecMainStatus // "0") | tonumber? // null) end;

    {available: true, list: map(
      . as $r
      | ($u[$r.unit + ".service"] // {}) as $svc
      | ($u[$r.unit + ".timer"] // {}) as $tmr
      | ($u[$r.verifyUnit + ".service"] // {}) as $vfy
      | {
          name: $r.name,
          bucket: $r.bucket,
          unit: $r.unit,
          paths: ($r.paths // []),
          pruned: ($r.pruned // true),
          # Declared cadence and policy, carried through for the Pipeline page. Facts from
          # the nix config, not from systemd, so they are present even for a job whose unit
          # does not exist yet.
          schedule: ($r.schedule // ""),
          prune_opts: ($r.prune // []),
          verify_schedule: ($r.verifySchedule // ""),
          verify_subset: ($r.verifySubset // null),
          # A job that does not exist yet is "off", never an error. hdd1 is declared and
          # unscheduled until the vault has something in it, and that is the resting state.
          scheduled: ($svc.LoadState == "loaded"),
          load: ($svc.LoadState // "not-found"),
          active: ($svc.ActiveState // "inactive"),
          running: ($svc.ActiveState == "activating" or $svc.SubState == "running"),
          result: outcome($svc),
          exit_status: exit_status($svc),
          last: when($svc.InactiveEnterTimestamp),
          next: when($tmr.NextElapseUSecRealtime),
          verify: {
            unit: $r.verifyUnit,
            load: ($vfy.LoadState // "not-found"),
            result: outcome($vfy),
            exit_status: exit_status($vfy),
            last: when($vfy.InactiveEnterTimestamp)
          }
        })}' 2>/dev/null ||
    printf '{"available":false,"reason":"could not assemble repo status"}'
}

# Key MATERIAL: does each declared key file still exist. STAT ONLY, never a read - the
# collector reports presence, owner, mode and mtime, and nothing that could carry a byte of
# the key itself into a world-readable file. The list of paths comes from config.json
# (declared by disk-manager.nix from the sops config), and what each key IS - what it
# protects, where its off-machine copy lives, what a roll takes - is the app's copy
# (KeysPage.qml), not data.
#
# Most of these paths live under /run/secrets, which an ordinary user cannot even traverse.
# So without root the honest answer is "not checked", never "absent": a file this process
# cannot see is not a file that is gone. Root (the timer) can see everything, so for root
# the two states separate cleanly.
#
# stat -L on purpose: /run/secrets/* are symlinks into the current generation's secrets
# directory, and the fact that matters is the target's.
collect_keys() {
  local keys out='[]' id file entry
  keys="$(cfg_raw keys '[]')"
  [ "$keys" != "[]" ] || {
    printf '{"available":true,"list":[]}'
    return 0
  }

  while IFS='|' read -r id file; do
    [ -n "$id" ] || continue
    if [ -e "$file" ]; then
      # One stat carrying all three fields, not three: this runs per key on the root tick
      # and once unprivileged on the cold fallback, and the exec budget is a stated design
      # constraint here.
      local statline mtime='' owner='' mode=''
      statline="$(stat -L -c '%Y|%U|%a' "$file" 2>/dev/null || true)"
      IFS='|' read -r mtime owner mode <<<"$statline"
      entry="$(jq -n -c --arg id "$id" --arg file "$file" \
        --arg owner "${owner:-?}" --arg mode "${mode:-?}" --argjson mtime "${mtime:-null}" \
        '{id:$id, file:$file, present:true, owner:$owner, mode:$mode, mtime:$mtime}')"
    elif is_root; then
      entry="$(jq -n -c --arg id "$id" --arg file "$file" \
        '{id:$id, file:$file, present:false, reason:"the file is not there"}')"
    else
      entry="$(jq -n -c --arg id "$id" --arg file "$file" \
        '{id:$id, file:$file, present:null, reason:"not visible without root; the collector checks every 15 minutes"}')"
    fi
    out="$(printf '%s' "$out" | jq -c --argjson e "$entry" '. + [$e]' 2>/dev/null || printf '%s' "$out")"
  done <<EOF
$(printf '%s' "$keys" | jq -r '.[] | .id + "|" + (.file // "")' 2>/dev/null || true)
EOF

  printf '{"available":true,"list":%s}' "$out"
}

# ----------------------------------------------------------------- collect ------------

# The root timer's entry point. Writes the whole snapshot atomically so a reader never sees
# half a file, and never leaves the previous one truncated if a collector wedges.
# One line per COMPLETED scrub, appended to $SCRUB_LOG. Deliberately driven from the
# collector rather than from the scrub unit: touching that unit would mean a rebuild could
# restart a scrub that is hours into reading a terabyte, and the collector already reads the
# status every tick. It also means a scrub started any way at all - the monthly timer,
# `disk-manager scrub`, or btrfs by hand - lands in the same record.
#
# Keyed on the scrub's own start time, so a run is recorded once no matter how many ticks
# observe it, and a re-scrub is a new line rather than an overwrite. Running scrubs are
# skipped: a partial error count is not a result, and writing one would make the last line
# of this file mean two different things.
record_scrub() {
  local vault_json="$1" s state started
  is_root || return 0
  s="$(printf '%s' "$vault_json" | jq -c '.scrub // {}' 2>/dev/null)" || return 0
  [ "$(printf '%s' "$s" | jq -r '.ever_run // false' 2>/dev/null)" = true ] || return 0

  state="$(printf '%s' "$s" | jq -r '.state // ""' 2>/dev/null)"
  case "$state" in
    finished | aborted | interrupted) ;;
    *) return 0 ;;
  esac

  started="$(printf '%s' "$s" | jq -r '.started // ""' 2>/dev/null)"
  [ -n "$started" ] || return 0

  mkdir -p "$DM_STATE"
  if [ -f "$SCRUB_LOG" ] &&
     tail -1 "$SCRUB_LOG" | jq -e --arg st "$started" '.started == $st' >/dev/null 2>&1; then
    return 0
  fi

  printf '%s' "$s" |
    jq -c --arg mount "$(printf '%s' "$vault_json" | jq -r '.mount // ""')" \
      '{recorded: (now | floor), mount: $mount} + .' >>"$SCRUB_LOG" 2>/dev/null || true
  chmod 0644 "$SCRUB_LOG" 2>/dev/null || true
}

# The history, newest last, for the app and for anyone asking whether an error has ever been
# seen. World-readable by design: it carries counters and dates, never a path or a filename.
scrub_history() {
  if [ -r "$SCRUB_LOG" ]; then
    jq -s -c '{available: true, list: .}' "$SCRUB_LOG" 2>/dev/null ||
      printf '{"available":false,"reason":"could not parse the scrub history"}'
  else
    printf '{"available":true,"list":[],"reason":"no scrub has completed since this record was started"}'
  fi
}

cmd_scrubs() { scrub_history | jq -c '{scrubs: ., generated: now | floor}'; echo; }

cmd_collect() {
  is_root || die "collect needs root (smartctl, btrfs scrub status and cryptsetup all do). It runs on a timer; you should not need to."

  local disks usage vault repos keyfiles tmp
  disks="$(collect_disks)"
  usage="$(collect_usage)"
  vault="$(collect_vault)"
  record_scrub "$vault"
  repos="$(collect_repos)"
  keyfiles="$(collect_keys)"

  mkdir -p "$DM_RUN"
  tmp="$(mktemp "$DM_RUN/health.json.XXXXXX")"
  if jq -n \
    --argjson disks "$disks" --argjson usage "$usage" \
    --argjson vault "$vault" --argjson repos "$repos" \
    --argjson keys "$keyfiles" --argjson scrubs "$(scrub_history)" \
    --argjson restore_tests "$(restore_test_history)" \
    '{generated: now | floor, disks: $disks, usage: $usage, vault: $vault, repos: $repos,
      keys: $keys, scrubs: $scrubs, restore_tests: $restore_tests}' \
    > "$tmp" 2>/dev/null; then
    chmod 0644 "$tmp"
    mv "$tmp" "$HEALTH"
  else
    rm -f "$tmp"
    die "could not assemble the health snapshot"
  fi
  [ "${1:-}" = "--quiet" ] || echo "disk-manager: wrote $HEALTH"
}

# What every user-side read starts from. A collector that has never run is an honest,
# explicit state and not an error: `generated` is null and the app says so rather than
# showing a blank window or a green dot.
#
# THE FALLBACK RUNS THE COLLECTORS ANYWAY, unprivileged. Every one of them degrades on its
# own rather than vanishing, so without root this still yields the drive list with each
# drive's health reading "needs root", and the vault reading configured-and-mounted with
# its scrub history missing. The earlier version of this returned a hardcoded stub with
# `configured: false`, which made the Vault page announce that no encrypted disk existed
# during the two minutes between boot and the first collection. That is not a degraded
# answer, it is a wrong one, and it is exactly the failure mode 2026-08-17_style-guide.md is about:
# a missing section must say what is missing and never render as a plausible default.
#
# Costs a handful of forks, and only on the path where no file exists yet.
health_json() {
  if [ -r "$HEALTH" ]; then
    cat "$HEALTH"
    return 0
  fi
  jq -n -c \
    --argjson disks "$(collect_disks)" \
    --argjson usage "$(collect_usage)" \
    --argjson vault "$(collect_vault)" \
    --argjson repos "$(collect_repos)" \
    --argjson keys "$(collect_keys)" \
    '{generated: null, stale: true,
      reason: "no drive has been checked yet; the collector runs 2 minutes after boot and then every 15 minutes, or: sudo disk-manager collect",
      disks: $disks, usage: $usage, vault: $vault, repos: $repos, keys: $keys}' 2>/dev/null ||
    printf '{"generated":null,"stale":true,"reason":"the collector has not run and the fallback could not assemble a snapshot","disks":{"available":false,"list":[]},"usage":[],"vault":{"configured":false,"reason":"not collected"},"repos":{"available":false,"list":[]},"keys":{"available":false,"list":[]}}'
}

# ----------------------------------------------------------------- reads ---------------

# The three facts that must never be stale, recomputed on every read. WHAT DECIDES WHETHER
# SOMETHING LIVES HERE OR IN THE 15-MINUTE FILE IS NOT COST, IT IS WHETHER AN ACTION IN THE
# APP CHANGES IT. Unlock the vault and the collected `unlocked: false` is wrong for up to
# fifteen minutes, which would make the button look broken and send the operator to a
# terminal to check. So:
#
#   live here     df fill levels, vault unlocked/mounted, restic unit state
#                 none of the three needs root, and all three move when a button is pressed
#   from the file SMART, cipher and keysize, scrub history
#                 all root-only, and none of them moves in under a month
#
# MEASURED on this machine 2026-08-17 with strace -f -e trace=execve -c:
#   overview, collector file present (the steady state)   15 execve
#   overview, no collector file yet (the cold fallback)   43 execve, because every collector
#                                                         runs unprivileged instead
# Since then, counted rather than re-measured: the config overlay below adds one cat to the
# steady state (16), and collect_keys adds a stat plus two jq per key file to the cold
# fallback only (~61 with six keys). The cold number lasts until the first timer tick, two
# minutes after boot. Security Manager's collectors were once measured at 437 per snapshot, which is
# the shape being avoided.
overlay_live() {
  local json="$1" mapper mount unlocked=false mounted=false conf='{}'

  mapper="$(cfg vaultMapper hdd1)"
  mount="$(cfg vaultMount /mnt/hdd-1)"
  [ -e "/dev/mapper/$mapper" ] && unlocked=true
  mountpoint -q "$mount" 2>/dev/null && mounted=true
  # The declared cadences, for the Pipeline page. One cat instead of one cfg (= one jq
  # fork) per field, because this runs on every poll and the exec budget is measured.
  [ -r "$CONFIG" ] && conf="$(cat "$CONFIG")"

  printf '%s' "$json" | jq -c \
    --argjson usage "$(collect_usage)" \
    --argjson repos "$(collect_repos)" \
    --argjson snaps "$(snapshots_cache)" \
    --argjson unlocked "$unlocked" --argjson mounted "$mounted" \
    --argjson conf "$conf" \
    '.usage = $usage
     | .repos = $repos
     | .snapshots = $snaps
     | .config = {endpoint: ($conf.s3Endpoint // ""),
                  collect_interval: ($conf.collectInterval // "15min"),
                  snapshots_schedule: ($conf.snapshotsSchedule // "daily"),
                  scrub_schedule: ($conf.scrubSchedule // "")}
     | (if .vault.configured then .vault.unlocked = $unlocked | .vault.mounted = $mounted else . end)' \
    2>/dev/null || printf '%s' "$json"
}

cmd_overview() {
  local only='' json
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) ;;
      --only) shift; only="${1:-}" ;;
      *) die "unknown argument to overview: $1" ;;
    esac
    shift
  done

  json="$(overlay_live "$(health_json)")"

  # Partial refresh (2026-08-17_style-guide.md): the app merges what comes back rather than
  # replacing its snapshot, so emitting a subset here is what lets a fast tick avoid paying
  # for the slow sections.
  if [ -n "$only" ]; then
    printf '%s' "$json" | jq -c --arg only "$only" \
      '. as $all | ($only | split(",")) | map({key: ., value: ($all[.] // null)}) | from_entries' 2>/dev/null ||
      printf '%s' "$json"
  else
    printf '%s' "$json"
  fi
  echo
}

cmd_disks() { overlay_live "$(health_json)" | jq -c '{disks: .disks, usage: .usage, generated: .generated}'; echo; }
cmd_vault() { overlay_live "$(health_json)" | jq -c '{vault: .vault, scrubs: .scrubs, generated: .generated}'; echo; }
cmd_repos() { collect_repos | jq -c '{repos: ., generated: now | floor}'; echo; }
# Presence of the declared key files, from the collector's file (the paths are root-only,
# so a live unprivileged check could only answer "not visible"). Stat results, never
# contents; see collect_keys.
cmd_keys() { health_json | jq -c '{keys: .keys, generated: .generated}'; echo; }

# Which of the disk utilities this machine actually has, so the Tools page offers what
# exists and says plainly what does not. Security Manager does the same for usbguard and osquery:
# a tool that is absent renders as absent rather than as a button that fails on click.
cmd_tools() {
  local tools out='[]' name bin desc kind
  # name | binary | kind | one line
  while IFS='|' read -r name bin kind desc; do
    [ -n "$name" ] || continue
    out="$(printf '%s' "$out" | jq -c \
      --arg name "$name" --arg bin "$bin" --arg kind "$kind" --arg desc "$desc" \
      --argjson present "$(user_has "$bin" && echo true || echo false)" \
      '. + [{name:$name, bin:$bin, kind:$kind, desc:$desc, present:$present}]' 2>/dev/null || printf '%s' "$out")"
  done <<'EOF'
Filelight|filelight|gui|Sunburst map of what is eating a disk. Click a ring to descend, delete from inside.
Dolphin|dolphin|gui|The file manager. Also how you browse a mounted snapshot.
gdu|gdu|term|The same question as Filelight, in a terminal, over ssh.
btop|btop|term|Live IO and fill levels beside CPU and memory.
smartctl|smartctl|root|The drive's own health record. This app reads it for you every 15 minutes.
btrfs|btrfs|root|Scrub, filesystem usage, and what a scrub found.
cryptsetup|cryptsetup|root|LUKS: header backup, key slots, and opening the vault by passphrase.
lsblk|lsblk|term|The block device tree: what is attached and where it is mounted.
udisksctl|udisksctl|term|Mount, unmount and eject removable media the way the desktop does.
restic|restic|root|The backup tool itself. Everything on the Snapshots page is a face on this.
EOF
  tools="$out"
  printf '{"tools":%s}\n' "$tools"
}

# ----------------------------------------------------------------- snapshots -----------
#
# THE BACKREST REPLACEMENT (storage-health plan S3). Backrest is gone
# because it was the only reason a B2 credential and the repo password had to be readable
# by the user account, and because it structurally could not report on the disks: btrfs
# checksums, SMART attributes and dm-crypt state are all outside restic's model. What it
# was genuinely good at was browsing snapshots and restoring from them, and that is what
# this section is.
#
# It costs a network round trip and the repo password, so unlike everything above it is
# NOT on the 15 minute tick. The cache is refreshed daily by its own timer and on demand by
# a button, and the app renders the cache with its age stated. A snapshot list four hours
# old is not misleading; a per-poll `restic snapshots` against B2 would be both slow and a
# standing egress bill.

snapshots_cache() {
  if [ -r "$SNAPS" ]; then
    cat "$SNAPS"
  else
    printf '{"generated":null,"available":false,"reason":"no snapshot list has been fetched yet","list":[]}'
  fi
}

# Environment for one repo, from the declared config. The SECRETS THEMSELVES NEVER APPEAR
# HERE - only the paths to the root-owned files restic.nix already created, which is why
# every function below this line needs root and says so.
repo_env() {
  local name="$1" repos bucket endpoint envfile pwfile
  repos="$(cfg_raw repos '[]')"
  bucket="$(printf '%s' "$repos" | jq -r --arg n "$name" '.[] | select(.name == $n) | .bucket // empty' 2>/dev/null || true)"
  [ -n "$bucket" ] || die "unknown repository: $name (declared: $(printf '%s' "$repos" | jq -r 'map(.name) | join(", ")' 2>/dev/null || echo none))"
  envfile="$(printf '%s' "$repos" | jq -r --arg n "$name" '.[] | select(.name == $n) | .envFile // empty' 2>/dev/null || true)"
  endpoint="$(cfg s3Endpoint '')"
  pwfile="$(cfg resticPasswordFile /run/secrets/restic/password)"

  [ -r "$pwfile" ] || die "cannot read $pwfile (needs root)"
  [ -r "$envfile" ] || die "cannot read $envfile (needs root)"

  # The B2 credentials arrive as an EnvironmentFile of AWS_* names; restic reads S3
  # credentials under those names whatever the provider is. Sourced rather than exported by
  # hand so this stays correct if restic.nix ever adds a variable.
  set -a
  # shellcheck disable=SC1090
  . "$envfile"
  set +a
  export RESTIC_REPOSITORY="s3:$endpoint/$bucket"
  export RESTIC_PASSWORD_FILE="$pwfile"
  export RESTIC_CACHE_DIR="/var/cache/disk-manager-restic"
}

cmd_snapshots() {
  local refresh=false
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) ;;
      --refresh) refresh=true ;;
      *) die "unknown argument to snapshots: $1" ;;
    esac
    shift
  done

  if [ "$refresh" != true ]; then
    snapshots_cache
    echo
    return 0
  fi

  is_root || die "--refresh needs root: the repo password and the B2 key are root-only by design (restic.nix). Try: sudo disk-manager snapshots --refresh"
  have restic || die "restic is not installed"

  local repos out='[]' name listing stats tmp
  repos="$(cfg_raw repos '[]')"
  mkdir -p "$DM_RUN" /var/cache/disk-manager-restic

  while IFS= read -r name; do
    [ -n "$name" ] || continue
    # A subshell per repo so one repo's exported credentials cannot leak into the next.
    listing="$(
      (
        repo_env "$name" >/dev/null 2>&1 || exit 1
        restic snapshots --json 2>/dev/null || exit 1
      ) || true
    )"
    stats="$(
      (
        repo_env "$name" >/dev/null 2>&1 || exit 1
        restic stats --mode raw-data --json latest 2>/dev/null || exit 1
      ) || true
    )"
    [ -n "$listing" ] || listing='null'
    [ -n "$stats" ] || stats='null'
    out="$(printf '%s' "$out" | jq -c \
      --arg name "$name" --argjson snaps "$listing" --argjson stats "$stats" '
      . + [{
        repo: $name,
        reachable: ($snaps != null),
        reason: (if $snaps == null then "could not reach the repository (network, credentials, or it does not exist yet)" else null end),
        count: (($snaps // []) | length),
        latest: (($snaps // []) | sort_by(.time) | last | .time),
        bytes: ($stats.total_size // null),
        blobs: ($stats.total_blob_count // null),
        list: (($snaps // []) | sort_by(.time) | reverse | .[0:60] | map({
          id: .id, short_id: .short_id, time: .time, hostname: .hostname,
          paths: .paths, tags: (.tags // [])
        }))
      }]' 2>/dev/null || printf '%s' "$out")"
  done <<EOF
$(printf '%s' "$repos" | jq -r '.[].name' 2>/dev/null || true)
EOF

  tmp="$(mktemp "$DM_RUN/snapshots.json.XXXXXX")"
  if jq -n --argjson list "$out" '{generated: now | floor, available: true, list: $list}' > "$tmp" 2>/dev/null; then
    chmod 0644 "$tmp"
    mv "$tmp" "$SNAPS"
    cat "$SNAPS"
    echo
  else
    rm -f "$tmp"
    die "could not assemble the snapshot list"
  fi
}

# List what is inside one snapshot, without mounting anything. The middle ground between
# the summary this app shows and the full browse: enough to confirm a file is in there
# before deciding to mount 4 TB of metadata.
cmd_ls() {
  local name="${1:-}" snap="${2:-latest}"
  [ -n "$name" ] || die "usage: disk-manager ls <repo> [snapshot]"
  is_root || die "ls needs root: the repo password and the B2 key are root-only by design (restic.nix). Try: sudo disk-manager ls $name $snap"
  have restic || die "restic is not installed"
  repo_env "$name"
  restic ls --long "$snap"
}

# Where a browse mount lands. Defined once and readable without root, because the app has to
# know the path in order to open it and must not have to guess or duplicate the rule.
mount_path() { printf '%s/mnt/%s' "$DM_RUN" "${1:?repo name required}"; }

# The app calls this to learn where to point the file manager. Deliberately does not check
# whether anything is mounted there: it answers "where would it be", and the caller waits
# for it to appear.
cmd_mountpath() {
  local name="${1:-}"
  [ -n "$name" ] || die "usage: disk-manager mountpath <repo>"
  mount_path "$name"
  echo
}

# Mount a repository read-only, for the file manager to open. This is the whole restore
# story the plan chose over rebuilding Backrest's browser: "restic mount exposes every
# snapshot as a read-only filesystem. Browse it in Dolphin, find the file from three weeks
# ago, copy it out. A file manager the operator already knows beats any restore UI that
# would get written here."
#
# Two costs, stated because the plan states them: a B2-backed repo fetches metadata on
# demand, so the first browse into a large snapshot is slow, and the mount needs the repo
# password and the bucket credentials in its environment. That slowness is restic's, not
# this tool's - Backrest paid it too.
#
# Foreground on purpose. restic mount holds the FUSE mount for as long as it runs, so the
# terminal this opens in IS the mount's lifetime, and closing it is how you unmount. A
# backgrounded mount that outlives its window is a mount nobody remembers to clean up.
#
# THIS DOES NOT LAUNCH THE FILE MANAGER, and that is a correction rather than an omission.
# The obvious shape is for this process to open Dolphin on the mount once it is ready, and
# it does not work: this runs under sudo, so Dolphin is not even on PATH (it is a user
# package at /etc/profiles/per-user/...), and reaching the user's Wayland session from a
# root process means carrying WAYLAND_DISPLAY and XDG_RUNTIME_DIR across a runuser that
# sudo has already stripped them from. A root-owned Dolphin would also write its config
# into /root and come up with the wrong bookmarks.
#
# So the window opens the file manager instead, because the app already runs as the user
# with a working session, and this prints the path in a form a person can copy when there
# is no window. `mount_path` below is the contract between the two.
cmd_browse() {
  local name="${1:-}"
  [ -n "$name" ] || die "usage: disk-manager browse <repo>"
  is_root || die "browse needs root: the repo password and the B2 key are root-only by design (restic.nix). Try: sudo disk-manager browse $name"
  have restic || die "restic is not installed"

  local mnt
  mnt="$(mount_path "$name")"
  mkdir -p "$mnt"

  cat <<EOF

Mounting the $name repository read-only at:

    $mnt

Every snapshot appears as a folder. Find the file, copy it out, and it is restored.
Nothing here can write back to the repository.

The FIRST browse into a large snapshot is slow: restic fetches metadata from Backblaze on
demand. That is restic's cost, not this tool's.

If you started this from the Disk Manager, it opens that folder for you in a moment. From a
terminal, open the path above in another window.

Press Ctrl+C in THIS WINDOW when you are done. That is what unmounts it.

EOF

  repo_env "$name"

  # --allow-other so the desktop session (running as the user) can read a mount this root
  # process owns. Requires programs.fuse.userAllowOther, which disk-manager.nix sets and
  # documents as the reason it is on. Without it the mount is visible only to root and the
  # whole point is lost.
  restic mount --allow-other "$mnt" &
  local pid=$!

  # Unmount on the way out however we leave, so a Ctrl+C does not strand a FUSE mount that
  # then blocks the next browse with "transport endpoint is not connected".
  # shellcheck disable=SC2064
  trap "kill $pid 2>/dev/null || true; sleep 1; fusermount -u '$mnt' 2>/dev/null || umount '$mnt' 2>/dev/null || true; rmdir '$mnt' 2>/dev/null || true" EXIT INT TERM
  wait $pid || true
}

# Pull one path out of a snapshot without mounting anything. The scriptable half of the
# same job: `browse` is for finding a file, this is for when you already know its path.
cmd_restore() {
  local name="${1:-}" snap="${2:-latest}" path="${3:-}" target="${4:-}"
  [ -n "$name" ] && [ -n "$path" ] && [ -n "$target" ] ||
    die "usage: disk-manager restore <repo> <snapshot|latest> <path-in-snapshot> <target-dir>"
  is_root || die "restore needs root: the repo password and the B2 key are root-only by design. Try: sudo disk-manager restore $*"
  have restic || die "restic is not installed"

  cat <<EOF

Restoring from the $name repository
    snapshot: $snap
    path:     $path
    into:     $target

Nothing already in the target is overwritten unless it is the same path.

EOF
  printf 'Type RESTORE to continue: '
  local answer=""
  read -r answer
  [ "$answer" = "RESTORE" ] || die "cancelled"

  mkdir -p "$target"
  repo_env "$name"

  # --include IS A GLOB, and the path handed to this command is a literal. Every `[`, `]`,
  # `*` and `?` in a real filename is therefore read as pattern syntax: `[Gmail].sbd`
  # becomes a character class matching one of G,m,a,i,l and matches nothing at all. That is
  # not a corner case on this machine - the archive is full of `[B08F6D4ZPV]` product ids
  # and `[All Episodes]` folders, and every Thunderbird IMAP tree has a `[Gmail].sbd`.
  # Found on 2026-08-22 when three sampled files "did not come back" from a restore test and
  # all three turned out to be bracketed. The data was never missing; the pattern was.
  #
  # Escape the metacharacters so the literal path matches itself. Backslash goes first or it
  # would escape the escapes.
  local pattern
  pattern="$(printf '%s' "$path" |
    sed -e 's/\\/\\\\/g' -e 's/\[/\\[/g' -e 's/\]/\\]/g' -e 's/\*/\\*/g' -e 's/?/\\?/g')"

  restic restore "$snap" --include "$pattern" --target "$target"

  # RESTIC EXITS 0 HAVING RESTORED NOTHING when the pattern matches no file: it prints
  # "Summary: Restored 0 files/dirs (0 B)" and returns success. On a restore path that is
  # the worst available outcome - the operator reads "Restored into ...", finds an empty
  # directory much later, and by then has drawn a conclusion about the backup rather than
  # about the command. Assert the file is actually there.
  if [ ! -e "$target$path" ]; then
    die "restic exited cleanly but nothing arrived at $target$path.
The snapshot may not contain that path - check with:  disk-manager ls $name $snap"
  fi

  echo
  echo "Restored into $target. Verify it before deleting anything."
}

# ----------------------------------------------------------------- actions -------------
#
# THE POLKIT QUESTION, ANSWERED. The storage-health plan left it open: "Decide at S1 whether
# to add a narrow polkit rule for exactly these units, or to route them through the
# privileged path Security Manager already uses for apply. Do not add buttons that silently fail; a
# button that does nothing is worse than no button."
#
# Answered the second way. Every action below is invoked from the app through
# a terminal (a 2026-08-17_style-guide.md action shape), so it asks for a password in a window the operator
# is looking at, prints what it did, and can never fail silently. A polkit rule would have
# been a new standing privilege on this machine - one that lets any process in the session
# start a system unit without a prompt - bought to save one password entry on something used
# a few times a month. The terminal is also the only shape that works over ssh, which is
# when you most need to start a backup by hand.

start_unit() {
  local unit="$1" what="$2"
  echo "Starting $unit ..."
  systemctl start "$unit" || die "could not start $unit"
  echo
  echo "$what is running. It continues after this window closes."
  echo "Follow it with:  journalctl -fu $unit"
}

cmd_scrub() {
  local mount mounted=false
  mount="$(cfg vaultMount /mnt/hdd-1)"
  mountpoint -q "$mount" 2>/dev/null && mounted=true
  [ "$mounted" = true ] || die "$mount is not mounted, so there is nothing to scrub"
  is_root || die "scrub needs root. Try: sudo disk-manager scrub"

  # The systemd unit rather than `btrfs scrub start`, so a scrub started by hand and one
  # started by the monthly timer are the same thing and land in the same journal.
  local unit
  unit="btrfs-scrub-$(systemd-escape -p "$mount").service"
  echo "A scrub reads every block on $mount and verifies its checksum."
  echo "It is sequential and read-only, so it is safe on this SMR disk, and it is the only"
  echo "thing that will ever tell you a file has rotted. It takes hours on a full archive."
  echo
  start_unit "$unit" "The scrub"
}

cmd_backup() {
  local name="${1:-}"
  [ -n "$name" ] || die "usage: disk-manager backup <repo>"
  is_root || die "backup needs root. Try: sudo disk-manager backup $name"
  local unit="restic-backups-$name.service"
  echo "Running the $name backup now. This does not change the schedule; the timer still"
  echo "fires as usual afterwards."
  echo
  start_unit "$unit" "The backup"
}

cmd_verify() {
  local name="${1:-}"
  [ -n "$name" ] || die "usage: disk-manager verify <repo>"
  is_root || die "verify needs root. Try: sudo disk-manager verify $name"
  echo "A deep verify re-downloads a slice of the $name repository and cryptographically"
  echo "checks it. This costs egress, which is why it normally runs monthly on a rotating"
  echo "twelfth rather than over the whole repo at once."
  echo
  start_unit "restic-verify-$name.service" "The verify"
}

cmd_selftest() {
  local dev="${1:-}" kind="${2:-short}"
  [ -n "$dev" ] || die "usage: disk-manager selftest <device> [short|long]"
  case "$kind" in
    short | long) ;;
    *) die "self-test kind must be short or long, not $kind" ;;
  esac
  is_root || die "selftest needs root. Try: sudo disk-manager selftest $dev $kind"
  have smartctl || die "smartctl is not installed"

  echo "Asking $dev to run a $kind self-test."
  echo "The drive runs this itself, in the background, at low priority. You can keep using"
  echo "the machine. A short test takes about two minutes; a long test reads the whole"
  echo "surface and can take hours on a 4 TB disk."
  echo
  smartctl -t "$kind" "$dev" || die "the drive refused the self-test"
  echo
  echo "Started. The result appears in this app once the collector next runs, or now with:"
  echo "  sudo smartctl -l selftest $dev"
}

cmd_unlock() {
  local mapper mount
  mapper="$(cfg vaultMapper hdd1)"
  mount="$(cfg vaultMount /mnt/hdd-1)"
  is_root || die "unlock needs root. Try: sudo disk-manager unlock"
  if [ -e "/dev/mapper/$mapper" ]; then
    echo "Already unlocked."
  else
    echo "Unlocking $mapper from the sops keyfile ..."
    systemctl start "systemd-cryptsetup@$mapper.service" || die "could not unlock; the keyfile may be missing from the header (see the vault plan, slot 1)"
  fi
  echo "Mounting $mount ..."
  systemctl start "$(systemd-escape -p --suffix=mount "$mount")" || die "could not mount $mount"
  echo "Done. $mount is open."
}

# Locking is the interesting direction, because it fails for a good reason: anything with a
# file open on the disk holds the mount. Say so rather than reporting a bare exit code.
cmd_lock() {
  local mapper mount
  mapper="$(cfg vaultMapper hdd1)"
  mount="$(cfg vaultMount /mnt/hdd-1)"
  is_root || die "lock needs root. Try: sudo disk-manager lock"

  echo "Unmounting $mount ..."
  if ! systemctl stop "$(systemd-escape -p --suffix=mount "$mount")" 2>/dev/null; then
    echo
    echo "Could not unmount. Something still has a file open on the disk:"
    echo
    lsof "$mount" 2>/dev/null | head -20 || fuser -vm "$mount" 2>&1 | head -20 || true
    echo
    die "close those, then try again"
  fi
  # The automount unit re-arms the path, so the next access to $mount unlocks the disk
  # again. Stopping it is what makes "locked" actually stick until someone asks for it.
  systemctl stop "$(systemd-escape -p --suffix=automount "$mount")" 2>/dev/null || true
  systemctl stop "systemd-cryptsetup@$mapper.service" 2>/dev/null || true
  echo "Locked. The disk is ciphertext again until something reads $mount."
  echo "(Reading that path unlocks it automatically; that is the automount doing its job.)"
}

# The drive's unabridged record. Exists as a subcommand so the Disks page can offer it
# without assembling a shell string around a device path, which is the rule Store.qml states
# and the page was quietly breaking.
cmd_smart() {
  local dev="${1:-}"
  [ -n "$dev" ] || die "usage: disk-manager smart <device>"
  have smartctl || die "smartmontools is not installed"
  is_root || die "reading the full record needs root. Try: sudo disk-manager smart $dev"
  # -x is everything the drive will say. No -n here on purpose: this is an explicit request
  # from a human who is looking at the screen, so waking the disk is what was asked for.
  smartctl -x "$dev"
}

# ----------------------------------------------------------------- bar -----------------

# One small object for the Noctalia capsule: the worst state across every disk and job,
# plus the few lines its hover tooltip shows. Separate from `overview` because the bar polls
# on its own schedule and has no use for the full snapshot; shipping it the whole thing
# would mean parsing several kilobytes of JSON in the shell process every tick to render one
# icon.
#
# The grading follows 2026-08-17_style-guide.md's health semantics and is deliberately conservative. NEVER A FALSE GREEN: a
# collector that has never run is "off", not "ok", and a filesystem that has never been
# scrubbed reports as unscrubbed rather than as zero errors. Green here has to mean
# something was actually checked.
cmd_barstate() {
  # READS THE FILE DIRECTLY AND STOPS THERE WHEN IT IS ABSENT. It deliberately does NOT go
  # through health_json, whose fallback runs every collector unprivileged - measured at 43
  # execve. The bar polls this on a timer and retries while nothing has answered, so routing
  # the cold case through that fallback meant a machine whose collector was broken paid tens
  # of thousands of execve a day, forever, into the flight recorder, while showing nothing
  # but a dim icon. The bar needs one glyph; "off" is the whole answer and costs two forks.
  if [ ! -r "$HEALTH" ]; then
    printf '{"state":"off","generated":null,"disks":0,"failing":[],"vault":"","lines":[],"reason":"no drive has been checked yet"}\n'
    return 0
  fi
  cat "$HEALTH" | jq -c '
    def pct(u; s): if (s // 0) > 0 then (u / s * 100) else 0 end;

    (.generated) as $gen
    | ((.disks.list // []) | map(select(.smart.available == true))) as $smart
    | ((.usage // []) | map(select(.fstype != "vfat"))) as $fs
    | ((.repos.list // []) | map(select(.scheduled))) as $jobs
    | (.vault // {}) as $v
    # Bound HERE, while . is still the root: past the first `add as`, . is the bad-array
    # and a bare .keys there indexes an array and kills the whole program. Everything
    # after the bindings must use $vars only.
    | ((.keys.list // []) | map(select(.present == false)) | length) as $missing_keys

    # bad: something is failing right now.
    | [
        ($smart | map(select(.smart.verdict == "FAILED")) | length),
        ($smart | map(select((.smart.attrs.reallocated // 0) > 0 or (.smart.attrs.offline_uncorrect // 0) > 0)) | length),
        ($jobs  | map(select(.result != "success" and .result != "unknown")) | length),
        (if ($v.scrub.uncorrectable // 0) > 0 then 1 else 0 end),
        ($fs | map(select(pct(.used; .size) > 95)) | length)
      ] | add as $bad

    | [
        # A rising pending count is the useful EARLY warning; the verdict flipping is the
        # late one. It is a warn rather than a bad because a pending sector can still be
        # reallocated cleanly on the next write.
        ($smart | map(select((.smart.attrs.pending // 0) > 0 or (.smart.attrs.reported_uncorrect // 0) > 0)) | length),
        ($fs | map(select(pct(.used; .size) > 85)) | length),
        # A job that exists and has never succeeded, or whose last run is over two days old
        # on an hourly/daily schedule.
        ($jobs | map(select(.last == null or (.last < (now - 172800)))) | length),
        (if ($v.configured == true and $v.mounted == true and ($v.scrub.ever_run == false)) then 1 else 0 end),
        (if ($v.scrub.corrected // 0) > 0 then 1 else 0 end),
        # A declared key file that is GONE. Only an explicit false counts: the collector
        # writes null for a file it could not see, and null must never grade. Same rule
        # and same severity as Store.health("keys"), so the bar and the wordmark dot
        # cannot disagree about the same file.
        $missing_keys
      ] | add as $warn

    | {
        state: (if $gen == null then "off"
                elif $bad > 0 then "bad"
                elif $warn > 0 then "warn"
                elif ($smart | length) == 0 and ($jobs | length) == 0 then "off"
                else "ok" end),
        generated: $gen,
        disks: ($smart | length),
        failing: ($smart | map(select(.smart.verdict == "FAILED")) | map(.name)),
        vault: (if ($v.configured // false) | not then "not configured"
                elif ($v.mounted // false) then "unlocked and mounted"
                elif ($v.unlocked // false) then "unlocked, not mounted"
                else "locked" end),
        lines: (
          ($smart | map(
            .name + "  ·  " + (.smart.verdict // "?")
            + (if .smart.temperature then "  ·  " + (.smart.temperature | tostring) + "°C" else "" end)
            + (if (.smart.attrs.pending // 0) > 0 then "  ·  " + (.smart.attrs.pending | tostring) + " pending" else "" end)))
          + ($jobs | map(
            .name + "  ·  " + (if .last == null then "never run"
                               else ((now - .last) as $age
                                     | if $age < 5400 then "backed up " + (($age / 60) | round | tostring) + "m ago"
                                       elif $age < 172800 then "backed up " + (($age / 3600) | round | tostring) + "h ago"
                                       else "backed up " + (($age / 86400) | round | tostring) + "d ago" end) end)
            + (if .result == "success" then "" else "  ·  " + .result end)))
        )
      }' 2>/dev/null || printf '{"state":"off","reason":"could not read the collector output","lines":[]}'
  echo
}

cmd_gui() {
  command -v qs >/dev/null 2>&1 ||
    die "quickshell (qs) not on PATH; is my.storage.diskManager.enable wired and switched?"
  if qs -c disk-manager list 2>/dev/null | grep -q 'Process ID:'; then
    local id=""
    if command -v niri >/dev/null 2>&1; then
      id="$(niri msg --json windows 2>/dev/null |
        jq -r 'first(.[] | select(.app_id == "org.quickshell" and .title == "Disk Manager") | .id) // empty' 2>/dev/null || true)"
    fi
    if [ -n "$id" ]; then
      niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
      return 0
    fi
    echo "disk-manager: already running." >&2
    return 0
  fi
  qs -c disk-manager -d
}
