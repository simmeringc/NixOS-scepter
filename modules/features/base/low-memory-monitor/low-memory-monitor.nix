# Memory pressure over D-Bus, so Chrome can shed tabs before the machine is in trouble.
# Merges into modules.nixos.base, and is the rung of the memory ladder above the two that
# were already there: this sheds browser tabs, monitoring/ram-alert.nix warns the human at
# 10%, base/earlyoom.nix kills at 4%.
#
# Why it has to exist. Chrome ships a tab discarder that runs on memory pressure and it is
# enabled by default, but on desktop Linux it never fires, because every path that could
# tell it there is pressure is compiled out: TotalMemoryLimitMb is Windows and Mac,
# DiscardOnCommitLimit and SustainedPMUrgentDiscarding and
# InfiniteTabsFreezingOnMemoryPressure are all #if BUILDFLAG(IS_WIN), and
# SystemMemoryPressureEvaluator::CreateDefaultSystemEvaluator returns nullptr for Linux.
# What is left is a D-Bus hook, org.freedesktop.LowMemoryMonitor, which Chrome subscribes
# to when started with --enable-features=LinuxLowMemoryMonitor (set in browsers/chrome.nix).
# Nothing on this machine published that interface, so this does. The alternative was
# packaging freedesktop's low-memory-monitor, which is not in nixpkgs.
#
# Without this the only automatic discard left on Linux is Memory Saver's idle timer, whose
# floor is two hours: a compile-time switch on the aggressiveness enum (6h/4h/2h), not a
# setting. Two hours is a long time to hold a hundred-odd renderers on a 30 GiB machine, and
# the timer fires the same way whether 25 GiB are free or 500 MiB.
{
  flake.modules.nixos.base =
    { config, lib, pkgs, ... }:
    let
      # writePython3Bin compiles the source and runs flake8 AT BUILD TIME, so a syntax error
      # or an undefined name is a failed rebuild rather than a service that fails to start
      # after activation -- which for this daemon would be silent in the way that matters,
      # since nothing else on the machine publishes the interface and Chrome simply carries
      # on believing there is no pressure. It also stamps the shebang with the interpreter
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
      # any session can receive, which is what Chrome does.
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
      # would run the daemon for nobody. Same gate as browsers/chrome.nix.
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
            # 25% asks Chrome to drop caches; 15% is where it starts discarding tabs,
            # deliberately ahead of ram-alert's 10% so tabs are shed before the human is
            # told anything is wrong; 8% is the last word before earlyoom's 4%.
            #
            # Which of these Chrome treats as critical is set on the browser side:
            # critical_level/100 in chrome.nix maps our "low" and everything above it to
            # critical, because Chrome only discards on critical and merely trims caches
            # on moderate.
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
