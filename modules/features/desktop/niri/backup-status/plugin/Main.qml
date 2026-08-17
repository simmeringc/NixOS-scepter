// backup-status: ambient health for the backup layer (subsystems/backups/2026-08-08_backup-encryption-plan.md).
// A 60s systemd poll asks the same two questions of each restic job (system units
// home/documents/library): when did it last finish, and did it succeed. Everything is read
// via `systemctl show`, so the plugin needs no privileges and no state; while the backup
// feature is still scaffolded-disabled it reports the jobs as "absent" rather than as
// errors. The bar capsule (BarWidget.qml) is a single cloud icon whose glyph and color
// carry the worst state; the tooltip spells out each job, and clicking opens Backrest, the
// restic dashboard, which is where the real detail lives.
//
// Three homogeneous jobs, no special cases. This used to poll an rclone media mount as a
// fourth, differently-shaped signal; rclone was removed when the media vault made the
// library local, so the media tier is now just another restic repo.
//
// `library` is absent until the vault exists (M2 of the vault plan sets libraryPath), and
// absent-alongside-configured is a NORMAL reading, not a half-broken one. That is why
// severity keys off "every job that exists is ok" rather than "all three are ok".
//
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

  // Parsed probe results. Job states are absent (unit not on the system, i.e. feature
  // disabled or repo not configured), never (loaded, no run yet), running, ok, failed.
  // Ages are seconds since the job's last exit, -1 when unknown.
  property string homeState: "absent"
  property int homeAge: -1
  property string docsState: "absent"
  property int docsAge: -1
  property string libState: "absent"
  property int libAge: -1

  readonly property var states: [homeState, docsState, libState]

  readonly property bool configured: states.some(s => s !== "absent")
  readonly property bool anyFailed: states.some(s => s === "failed")
  readonly property bool anyRunning: states.some(s => s === "running")
  // Every job that is actually on the system has completed successfully. An absent job
  // does not spoil this, so a machine without the vault yet still reads "ok".
  readonly property bool allOk: configured && states.every(s => s === "absent" || s === "ok")

  // Severity for the bar icon, worst state wins: failed > running > off > partial > ok.
  // "partial" is configured-but-not-yet-proven (a job loaded that has never run), which
  // is rendered neutral rather than alarming.
  readonly property string severity: {
    if (anyFailed)
      return "failed";
    if (anyRunning)
      return "running";
    if (!configured)
      return "off";
    if (allOk)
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

  // Tooltip line: every job spelled out.
  readonly property string detail: "home " + jobText(homeState, homeAge)
                                   + " · docs " + jobText(docsState, docsAge)
                                   + " · library " + jobText(libState, libAge)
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

  // One probe, one line out: state|age per job, in the order looped below. The age math
  // happens in the shell (GNU date parses systemd's ExecMainExitTimestamp format); QML
  // only splits. A unit that is not on the system reports LoadState != loaded, which is
  // the off-not-error reading wanted while the feature is disabled.
  readonly property string probeScript: `
out=""
for j in home documents library; do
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
printf '%s' "\${out#|}"
`

  Process {
    id: probe
    running: false
    command: ["sh", "-c", root.probeScript]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = this.text.trim().split("|");
        if (parts.length !== 6)
          return;
        root.homeState = parts[0];
        root.homeAge = parseInt(parts[1]);
        root.docsState = parts[2];
        root.docsAge = parseInt(parts[3]);
        root.libState = parts[4];
        root.libAge = parseInt(parts[5]);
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
