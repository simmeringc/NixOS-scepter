# Boot-console evidence capture. The boot record
# (subsystems/typography/2026-08-18_boot-menu-readability.md) works from journal excerpts of
# the kernel console's geometry, and journal retention on this machine is under a day,
# so that evidence keeps expiring before anyone reads it: three diagnoses in five days
# each began with the journal already vacuumed. This unit writes the current boot's
# console-geometry lines and the live sysfs/tty state to /var/lib/boot-console at every
# boot, newest twenty kept, so reconciling a boot against the record never races
# retention. Nothing reads these files automatically; they exist to be quoted.
#
# The script gates on fb0 leaving simpledrm (the driver takeover is the event whose
# geometry matters) rather than on unit ordering, and Type=exec keeps that wait out of
# the boot's critical path: nothing is ordered after this unit.
{
  flake.modules.nixos.base =
    { lib, pkgs, ... }:
    let
      capture = pkgs.writeShellApplication {
        name = "boot-console-evidence";
        runtimeInputs = with pkgs; [
          coreutils
          gnugrep
          findutils
          systemd
        ];
        text = ''
          dir=/var/lib/boot-console

          # Wait out the simpledrm phase; a boot that never leaves it is itself a
          # finding, so on timeout capture anyway.
          for _ in $(seq 60); do
            name=$(cat /sys/class/graphics/fb0/name 2>/dev/null || true)
            if [ -n "$name" ] && [ "$name" != "simpledrmdrmfb" ]; then break; fi
            sleep 1
          done

          out="$dir/$(date +%F)_console-$(date +%H%M%S).log"
          {
            echo "captured: $(date '+%F %T')"
            echo "cmdline: $(cat /proc/cmdline)"
            echo "fb0: name=$(cat /sys/class/graphics/fb0/name 2>/dev/null || echo none) virtual_size=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null || echo none)"
            echo "tty1: $(stty -F /dev/tty1 size 2>/dev/null || echo unreadable)"
            for c in /sys/class/drm/card*-*; do
              [ -e "$c/status" ] || continue
              printf '%s status=%s enabled=%s first-mode=%s\n' "''${c##*/}" \
                "$(cat "$c/status")" "$(cat "$c/enabled")" "$(head -n1 "$c/modes" 2>/dev/null || echo -)"
            done
            echo "-- kernel journal, this boot --"
            journalctl -kb --no-pager 2>/dev/null \
              | grep -E 'Console: switching|simpledrm|simple-framebuffer|fbcon|frame buffer device|nvidia-drm|User-defined mode' \
              || echo "(no matching lines)"
          } > "$out"

          # Keep the newest twenty captures.
          find "$dir" -maxdepth 1 -type f -name '*_console-*.log' -printf '%T@ %p\n' \
            | sort -rn | tail -n +21 | cut -d' ' -f2- | xargs -r rm -f
        '';
      };
    in
    {
      systemd.services.boot-console-evidence = {
        description = "Capture boot console geometry for the boot record";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "exec";
          ExecStart = lib.getExe capture;
          StateDirectory = "boot-console";
        };
      };
    };
}
