# Memory pressure over D-Bus, so the browser can shed memory before the machine is in
# trouble. Merges into modules.nixos.base, and is the rung of the memory ladder above the
# two that were already there: this makes the browser release memory,
# monitoring/ram-alert.nix warns the human at 10%, base/earlyoom.nix kills at 4%.
#
# The consumer is Brave (browsers/brave.nix), which subscribes with
# --enable-features=LinuxLowMemoryMonitor:critical_level/100. It was Chrome until
# 2026-08-25; Chrome was uninstalled that day and every finding transferred unchanged,
# because Brave is the same Chromium build.
#
# Why it has to exist. Chromium ships a tab discarder that runs on memory pressure and it
# is enabled by default, but on desktop Linux it never fires, because every path that could
# tell it there is pressure is compiled out: TotalMemoryLimitMb is Windows and Mac,
# DiscardOnCommitLimit and SustainedPMUrgentDiscarding and
# InfiniteTabsFreezingOnMemoryPressure are all #if BUILDFLAG(IS_WIN), and
# SystemMemoryPressureEvaluator::CreateDefaultSystemEvaluator returns nullptr for Linux.
# What is left is this D-Bus hook. Nothing on this machine published that interface, so
# this does. The alternative was packaging freedesktop's low-memory-monitor, which is not
# in nixpkgs.
#
# WHAT IT ACTUALLY DELIVERS, measured 2026-08-25 under a real 105-tab session and not
# before -- it had been running for two days without once crossing its own threshold, so
# every claim about it prior to that date was theory. On the day:
#
#   - It fired: level 0 -> 100 at 14.7% MemAvailable, then oscillated 100<->50 around the
#     15% mark for the rest of the session, seventeen transitions in half an hour.
#   - Brave shed 5 GiB (27.8 -> 22.7 GiB RSS) with RENDERER COUNT FLAT. Memory came back
#     without a single tab dying, which makes it a cache purge and rules out discarding.
#   - PSI some-avg10 went 14.6 -> 0.0 at unchanged availability. That is the result worth
#     keeping: the machine went from genuinely stalling on allocation to not stalling,
#     which is what the human actually feels.
#   - Nothing was killed. No earlyoom action, no kernel OOM, no lost tabs, at a peak of
#     30 GiB browser RSS on a 30 GiB machine.
#
# It does NOT discard tabs, and that is Chromium's doing rather than a fault here:
# UrgentPageDiscardingPolicy::OnReleaseMemory is gated behind a MemoryConsumer limit that
# nothing on Linux drives from system pressure. The discarder is stranded mid-migration.
# When Chromium finishes it, discarding starts working through this same wiring with no
# change on this side, which is a second reason to keep it.
#
# Without this the only automatic reclaim left on Linux is Memory Saver's idle timer, whose
# floor is two hours: a compile-time switch on the aggressiveness enum (6h/4h/2h), not a
# setting. Two hours is a long time to hold a hundred-odd renderers on a 30 GiB machine, and
# the timer fires the same way whether 25 GiB are free or 500 MiB.
#
# Cost, so it is not a surprise: the daemon re-emits the signal every --interval seconds
# while above threshold, so a session that parks at 14% keeps Brave under a continuous
# CRITICAL notification and its caches repeatedly purged. Measured PSI stayed at 0.0, so
# this is not showing up as stalling, but it is ongoing re-fetch and re-decode work.
{
  flake.modules.nixos.base =
    { config, lib, pkgs, ... }:
    let
      # writePython3Bin compiles the source and runs flake8 AT BUILD TIME, so a syntax error
      # or an undefined name is a failed rebuild rather than a service that fails to start
      # after activation -- which for this daemon would be silent in the way that matters,
      # since nothing else on the machine publishes the interface and the browser simply
      # carries on believing there is no pressure. It also stamps the shebang with the interpreter
      # from this flake's locked nixpkgs. E501 is ignored because flake8 wants 79 columns
      # and this repo formats to nixfmt's 100. Same pattern as the niri daemons.
      daemon = pkgs.writers.writePython3Bin "low-memory-monitor" {
        flakeIgnore = [ "E501" ];
        libraries = with pkgs.python3Packages; [
          dbus-python # the system bus connection, name ownership and signal
          pygobject3 # GLib main loop, which dbus-python needs to dispatch
        ];
      } (builtins.readFile ./low-memory-monitor.py);

      # Owning a well-known name on the system bus needs a policy granting it. Sending to
      # us is allowed so the name is introspectable; the signal itself is a broadcast that
      # any session can receive, which is what the browser does.
      dbusPolicy = pkgs.writeTextFile {
        name = "low-memory-monitor-dbus-policy";
        destination = "/share/dbus-1/system.d/org.freedesktop.LowMemoryMonitor.conf";
        text = ''
          <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
           "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
          <busconfig>
            <policy user="low-memory-monitor">
              <allow own="org.freedesktop.LowMemoryMonitor"/>
            </policy>
            <policy context="default">
              <allow send_destination="org.freedesktop.LowMemoryMonitor"/>
              <allow receive_sender="org.freedesktop.LowMemoryMonitor"/>
            </policy>
          </busconfig>
        '';
      };
    in
    {
      # Gated on the graphical role: the only consumer is a browser, and a headless host
      # would run the daemon for nobody. Same gate as browsers/brave.nix.
      config = lib.mkIf config.my.roles.graphical {
        services.dbus.packages = [ dbusPolicy ];

        # A real user rather than DynamicUser. D-Bus resolves the user= in a policy to a
        # uid when it loads its config, so a name that only exists while the unit is
        # running would resolve to nothing and the own= rule would be silently dropped.
        users.users.low-memory-monitor = {
          isSystemUser = true;
          group = "low-memory-monitor";
          description = "org.freedesktop.LowMemoryMonitor publisher";
        };
        users.groups.low-memory-monitor = { };

        systemd.services.low-memory-monitor = {
          description = "Publish memory pressure on org.freedesktop.LowMemoryMonitor";
          wantedBy = [ "multi-user.target" ];
          after = [ "dbus.service" ];

          serviceConfig = {
            # Type=dbus makes systemd hold the unit as activating until the name is
            # actually on the bus, so a policy mistake surfaces as a failed unit rather
            # than as a daemon that runs and is never heard.
            Type = "dbus";
            BusName = "org.freedesktop.LowMemoryMonitor";
            User = "low-memory-monitor";
            Group = "low-memory-monitor";

            # The ladder. Percentages are of MemTotal, measured as MemAvailable, which is
            # the kernel's own estimate of what an allocation could get without swapping.
            # 25% is a moderate hint; 15% is where the browser is told CRITICAL and
            # purges caches, deliberately ahead of ram-alert's 10% so memory is released
            # before the human is told anything is wrong; 8% is the last word before
            # earlyoom's 4%.
            #
            # Which of these the browser treats as critical is set on the browser side:
            # critical_level/100 in brave.nix maps this daemon's "low" rung and everything
            # above it to CRITICAL, because Chromium only acts meaningfully on critical and
            # merely trims on moderate. 15% is the rung that fired on 2026-08-25 and did
            # the 5 GiB of work recorded in the header.
            ExecStart = lib.concatStringsSep " " [
              "${daemon}/bin/low-memory-monitor"
              "--interval 5"
              "--moderate-percent 25"
              "--critical-percent 15"
              "--emergency-percent 8"
              "--psi-low 15"
              "--psi-critical 30"
            ];

            Restart = "on-failure";
            RestartSec = 5;

            # Exit 1 is the daemon refusing to start on purpose: either the bus name is
            # already owned or the policy denies owning it. Neither improves by trying
            # again, and retrying does active harm -- it spins at RestartSec forever, and
            # it races any instance started by hand to debug thresholds, taking the name
            # back the moment that one exits. Found the hard way at a restart counter of
            # 20, having quietly stolen the name from a manual run mid-test.
            RestartPreventExitStatus = 1;

            # Hardening. It reads two files in /proc and talks to one socket, so it can
            # give up nearly everything. ProcSubset is deliberately NOT set to pid, which
            # would hide /proc/meminfo, and MemoryDenyWriteExecute is deliberately absent
            # because PyGObject's libffi closures need writable-executable pages.
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateNetwork = true;
            RestrictAddressFamilies = [ "AF_UNIX" ];
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictNamespaces = true;
            RestrictSUIDSGID = true;
            LockPersonality = true;
            SystemCallArchitectures = "native";
          };
        };
      };
    };
}
