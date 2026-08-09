# Out-of-memory brake, always on. Stock Linux handles memory exhaustion by thrashing
# the desktop into a multi-minute freeze before the kernel OOM killer acts; earlyoom
# watches free memory and kills the single worst offender first, so the session stays
# responsive. Thresholds are deliberately conservative (act only in the true
# death-spiral zone): the user-level ram-alert notifier (monitoring/ram-alert.nix)
# warns at 10% so a human can intervene long before this fires. zram (base/zram.nix)
# pushes the danger zone further out. Merges into modules.nixos.base.
{
  flake.modules.nixos.base =
    { config, ... }:
    {
      services.earlyoom = {
        enable = true;

        # Act only when BOTH memory and swap are nearly gone (percent free). Above
        # these the machine is the user's problem, below them it is unrecoverable by
        # hand because the UI can no longer deliver clicks.
        freeMemThreshold = 4;
        freeSwapThreshold = 10;

        # Desktop notification naming the killed process, delivered via the system bus
        # (systembus-notify), so a kill is never silent. Gated on the graphical role:
        # a headless host has no session to notify and skips the systembus-notify dep
        # (matching its user-level partner, monitoring/ram-alert.nix).
        enableNotifications = config.my.roles.graphical;

        extraArgs = [
          # Sacrifice the usual memory hogs first (browsers, build/tool processes)...
          "--prefer"
          "(^|/)(chrome|chromium|firefox|electron|node|nix|rustc|cargo|clang|gcc)"
          # ...and never the session, the terminal, or running VMs, whose loss costs
          # real state. earlyoom matches /proc/<pid>/comm (15 bytes), and the Noctalia
          # shell's actual process is the wrapped quickshell binary (comm
          # ".quickshell-wra"), so match that; "noctalia" stays only for a future
          # native binary name. ghostty likewise runs as ".ghostty-wrapped" (comm
          # truncated to ".ghostty-wrappe"), hence the optional leading dot. Written
          # as the bracket expression [.] rather than a backslash escape: the earlyoom
          # module passes these through Environment= in the unit, where systemd's
          # quoting eats one backslash level and \. degraded to bare "." (verified in
          # the earlyoom startup log).
          "--avoid"
          "(^|/)(niri|noctalia|[.]?quickshell|Xwayland|greetd|qemu|[.]?ghostty)"
        ];
      };
    };
}
