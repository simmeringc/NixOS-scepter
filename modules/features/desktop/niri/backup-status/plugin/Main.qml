// backup-status: ambient health for the backup layer (subsystems/backups/2026-08-08_backup-encryption-plan.md).
// A 60s systemd poll answers three questions: is the rclone media mount up (user unit),
// when did each restic job (system units home/documents) last finish, and did it succeed.
// Everything is read via `systemctl show`, so the plugin needs no privileges and no state;
// while the backup features are still scaffolded-disabled it reports them as "off"/"absent"
// rather than as errors. The bar capsule (BarWidget.qml) is a single cloud icon whose glyph
// and color carry the worst state; the tooltip spells out all three signals, and clicking
// opens Backrest, the restic dashboard, which is where the real detail lives.
// Deliberately NO trigger-a-backup-now click action: the restic jobs are SYSTEM units, and
// starting one from an unprivileged user session goes through polkit (a prompt at best, a
// silent denial at worst), which is not bar-widget material. Backrest is one click away and
// can run operations with proper feedback.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root
  property var pluginApi: null

  // Parsed probe results. mountState is `systemctl is-active` vocabulary
  // ("active"/"inactive"/"failed"/...); job states are absent (unit not on the
  // system, i.e. feature disabled), never (loaded, no run yet), running, ok, failed.
  // Ages are seconds since the job's last exit, -1 when unknown.
  property string mountState: "inactive"
  property string homeState: "absent"
  property int homeAge: -1
  property string docsState: "absent"
  property int docsAge: -1

  readonly property bool configured: homeState !== "absent" || docsState !== "absent"
  readonly property bool mountOn: mountState === "active"
  readonly property bool anyFailed: homeState === "failed" || docsState === "failed" || mountState === "failed"
  readonly property bool anyRunning: homeState === "running" || docsState === "running"

  // Severity for the bar icon, worst state wins: failed > running > off > partial > ok.
  // "partial" is any half-configured mix (mount up without backups, or backups without
  // the mount) with nothing failing: rendered neutral, not alarming.
  readonly property string severity: {
    if (anyFailed)
      return "failed";
    if (anyRunning)
      return "running";
    if (!configured && !mountOn)
      return "off";
    if (configured && (homeState === "ok" || docsState === "ok") && mountOn)
      return "ok";
    return "partial";
  }

  // Tabler glyph per severity (IconsTabler.qml has the full cloud-* state family).
  readonly property string glyph: {
    if (severity === "failed")
      return "cloud-x";
    if (severity === "running")
      return "cloud-up";
    if (severity === "off")
      return "cloud-off";
    if (severity === "ok")
      return "cloud-check";
    return "cloud";
  }

  // Tooltip line: all three signals spelled out.
  readonly property string detail: "media " + (mountOn ? "mounted" : mountState)
                                   + " · home " + jobText(homeState, homeAge)
                                   + " · docs " + jobText(docsState, docsAge)
                                   + "\nclick for Backrest (localhost:9898)"

  function jobText(state, age) {
    if (state === "absent")
      return "not configured";
    if (state === "never")
      return "no run yet";
    if (state === "running")
      return "running";
    var t = age >= 0 ? ageText(age) + " ago" : "";
    return state === "ok" ? ("ok " + t) : ("FAILED " + t);
  }

  function ageText(s) {
    if (s < 90 * 60)
      return Math.max(1, Math.round(s / 60)) + "m";
    if (s < 36 * 3600)
      return Math.round(s / 3600) + "h";
    return Math.round(s / 86400) + "d";
  }

  // One probe, one line out: mount|homeState|homeAge|docsState|docsAge. The age math
  // happens in the shell (GNU date parses systemd's ExecMainExitTimestamp format);
  // QML only splits. `is-active` on a nonexistent user unit prints "inactive", which
  // is exactly the off-not-error reading wanted while features are disabled.
  readonly property string probeScript: `
m=$(systemctl --user is-active rclone-media.service 2>/dev/null); [ -n "$m" ] || m=inactive
out="$m"
for j in home documents; do
  u="restic-backups-$j.service"
  load=$(systemctl show "$u" -p LoadState --value 2>/dev/null)
  if [ "$load" != "loaded" ]; then out="$out|absent|-1"; continue; fi
  act=$(systemctl is-active "$u" 2>/dev/null)
  ts=$(systemctl show "$u" -p ExecMainExitTimestamp --value 2>/dev/null)
  st=$(systemctl show "$u" -p ExecMainStatus --value 2>/dev/null)
  age=-1
  if [ -n "$ts" ] && [ "$ts" != "n/a" ]; then
    prev=$(date -d "$ts" +%s 2>/dev/null) && age=$(( $(date +%s) - prev ))
  fi
  if [ "$act" = "active" ] || [ "$act" = "activating" ]; then state=running
  elif [ "$age" -lt 0 ]; then state=never
  elif [ "$st" = "0" ]; then state=ok
  else state=failed
  fi
  out="$out|$state|$age"
done
printf '%s' "$out"
`

  Process {
    id: probe
    running: false
    command: ["sh", "-c", root.probeScript]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = this.text.trim().split("|");
        if (parts.length !== 5)
          return;
        root.mountState = parts[0];
        root.homeState = parts[1];
        root.homeAge = parseInt(parts[2]);
        root.docsState = parts[3];
        root.docsAge = parseInt(parts[4]);
      }
    }
  }

  Timer {
    interval: 60000
    repeat: true
    running: true
    onTriggered: probe.running = true
  }

  Component.onCompleted: probe.running = true

  // Click-through to the dashboard. A plain detached process keeps this inside the
  // Process API already proven by the other plugins.
  Process {
    id: opener
    running: false
    command: ["xdg-open", "http://localhost:9898"]
  }

  function openDashboard() {
    opener.running = true;
  }
}
