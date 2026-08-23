// sc-nixos-manager: the system-composition indicator, and the bar face of the NixOS
// Manager app (subsystems/nixos-management/2026-08-17_nixos-manager-plan.md). Same
// division of labour as the security-manager plugin: the CLI owns every fact, this singleton only
// holds the last reading, and BarWidget.qml draws it as one capsule icon.
//
// EVERYTHING COMES FROM ONE BINARY. `nixos-manager barstate` emits a single
// tab-separated line and this file does no reduction of its own. That is not tidiness: a
// bar plugin runs inside noctalia-shell, a systemd user service, and
// privacy-indicator.nix writes down why that PATH may not be assumed to hold anything
// beyond /run/current-system/sw/bin. An earlier cut piped `overview --json` into its own
// jq here and so quietly depended on jq being reachable from the bar. Now the only name
// this plugin needs to resolve is `nixos-manager`, which is a system package precisely so
// that it does.
//
// TWO CADENCES over that one subcommand, because its two halves cost differently:
//
//   - the full line runs the overview (~0.4s: nvd, a git log and a df) and its numbers
//     move only when the system is rebuilt or rebooted, so it is asked every ten minutes.
//     A rebuild can sit up to ten minutes stale on the bar; the app is one click away
//     when the exact figure matters.
//   - `--live-only` answers just whether the app window is up (~30ms), asked every ten
//     seconds. This is the visibility half: the app is a separate quickshell process with
//     no taskbar presence, so without it nothing on screen says it is open.
//
// A ten-minute timer is a long time to be wrong, so a failed full read schedules a retry
// in thirty seconds rather than waiting out the interval. The last good numbers are kept
// across a failure: for a value that changes twice a day, stale beats blank.
import QtQuick
import Quickshell.Io

Item {
  id: root
  property var pluginApi: null

  // Last good reading. `probed` stays false until one full line has parsed, so a cold bar
  // reads unknown rather than a confident zero.
  property bool probed: false
  property int total: 0 // generations on the system
  property int current: 0 // the generation /run/current-system points at
  property int booted: 0 // the generation actually running
  property int missing: 0 // generations whose store path is gone
  property int prunable: 0 // what `nixos-manager gc` would remove at the declared floor
  property int freePct: -1 // percent free on the filesystem holding /nix
  property bool appRunning: false

  // Guarded separately from rebootPending so the tooltip can say "unknown" instead of
  // asserting the two match. A booted number of 0 means the CLI could not identify the
  // running generation, which is not the same fact as it being the current one.
  readonly property bool bootedKnown: probed && booted > 0

  // The one genuinely actionable thing here: a rebuild has landed and the kernel/initrd
  // half of it is not live until a reboot.
  readonly property bool rebootPending: bootedKnown && current > 0 && current !== booted

  // Worst state wins. Two things earn error red and nothing else does: a generation whose
  // store path has been collected out from under it (the rollback target is not there),
  // and a /nix that is nearly full (the next build fails, and the prune is the fix this
  // app exists to run). Prunable COUNT deliberately raises nothing on its own: it is 77 on
  // this machine on a quiet day, so as an alarm it would be on permanently, which is the
  // same as being off. It is a number in the tooltip instead.
  readonly property string severity: {
    if (!probed)
      return "unknown";
    if (missing > 0 || (freePct >= 0 && freePct < 10))
      return "attention";
    if (rebootPending)
      return "reboot";
    return "ok";
  }

  function plural(n, word) {
    return n + " " + word + (n === 1 ? "" : "s");
  }

  // Bar tooltip: the numbers behind the glyph, plus what a click will do.
  function summary() {
    if (!probed)
      return "reading system state\nclick to open NixOS Manager";
    var lines = [];
    lines.push("generation " + current + "  ·  " + total + " on the system");
    if (!bootedKnown)
      lines.push("booted generation unknown");
    else if (rebootPending)
      lines.push("booted " + booted + "  ·  reboot pending");
    else
      lines.push("booted generation is the current one");
    if (missing > 0)
      lines.push(plural(missing, "generation") + " missing from the store");
    var disk = [];
    if (freePct >= 0)
      disk.push("/nix " + freePct + "% free");
    if (prunable > 0)
      disk.push(prunable + " prunable");
    if (disk.length > 0)
      lines.push(disk.join("  ·  "));
    lines.push(appRunning ? "window open  ·  click to raise" : "click to open NixOS Manager");
    return lines.join("\n");
  }

  // running total current booted missing prunable freePct. The liveness bit is first
  // because it is the only field that survives a failed overview, so a short line still
  // tells us whether the window is open.
  Process {
    id: stateProbe
    running: false
    command: ["nixos-manager", "barstate"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = this.text.replace(/\n$/, "").split("\t");
        if (parts.length >= 1 && (parts[0] === "0" || parts[0] === "1"))
          root.appRunning = parts[0] === "1";
        if (parts.length !== 7) {
          // Keep the last good numbers and come back sooner than the slow timer would.
          retryTimer.restart();
          return;
        }
        root.total = parseInt(parts[1]);
        root.current = parseInt(parts[2]);
        root.booted = parseInt(parts[3]);
        root.missing = parseInt(parts[4]);
        root.prunable = parseInt(parts[5]);
        root.freePct = parseInt(parts[6]);
        root.probed = true;
      }
    }
  }

  Process {
    id: liveProbe
    running: false
    command: ["nixos-manager", "barstate", "--live-only"]
    stdout: StdioCollector {
      onStreamFinished: {
        var t = this.text.trim();
        if (t === "0" || t === "1")
          root.appRunning = t === "1";
      }
    }
  }

  function refreshState() {
    if (!stateProbe.running)
      stateProbe.running = true;
  }

  function refreshLive() {
    if (!liveProbe.running)
      liveProbe.running = true;
  }

  Timer {
    interval: 10 * 60 * 1000
    repeat: true
    running: true
    onTriggered: root.refreshState()
  }

  Timer {
    interval: 10 * 1000
    repeat: true
    running: true
    onTriggered: root.refreshLive()
  }

  // Failure backoff, not a second poll: only ever started by a short read.
  Timer {
    id: retryTimer
    interval: 30 * 1000
    repeat: false
    onTriggered: root.refreshState()
  }

  Component.onCompleted: {
    refreshState();
    refreshLive();
  }
}
