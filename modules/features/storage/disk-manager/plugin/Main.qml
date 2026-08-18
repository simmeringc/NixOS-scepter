// disk-manager: the drive-health indicator. This singleton polls `disk-manager barstate`
// (the CLI owns the grading; this is a face, not a brain) and exposes one state to the bar
// capsule, which shows it as a single icon with the per-drive and per-repository lines as a
// hover tooltip and opens the app on click.
//
// WHY `barstate` AND NOT `overview`. The overview is several kilobytes of JSON describing
// every drive, every filesystem and every snapshot. The capsule renders one icon. Shipping
// the whole snapshot here would mean parsing all of it in this process every tick to decide
// between four glyphs, and the grading would then exist in two places and drift. The CLI
// grades; this reads the verdict.
//
// SLOW POLL, ON PURPOSE. The thing underneath is a root timer that rewrites its file every
// fifteen minutes, so polling faster than that cannot learn anything new about a drive. Five
// minutes is a compromise in the other direction: the mount and unit state inside `barstate`
// IS live, so a backup that starts or a vault that unlocks shows up within a few minutes
// without the bar becoming a busy process.
import QtQuick
import Quickshell.Io
import qs.Commons

Item {
  id: root
  property var pluginApi: null

  // ok | warn | bad | off, graded by the CLI. `off` means nothing has been checked yet,
  // which is a real state on a machine that has just booted and is deliberately not shown
  // as either healthy or broken.
  property string state_: "off"
  property var lines: []
  property string vault: ""
  property int disks: 0
  property var failing: []
  property double generated: 0

  readonly property string phase: state_

  function parseState(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      return;
    }
    if (!j || !j.state)
      return;
    state_ = j.state;
    lines = j.lines || [];
    vault = j.vault || "";
    disks = j.disks || 0;
    failing = j.failing || [];
    generated = j.generated || 0;
  }

  // Bar tooltip: one line per drive, one per backup job, then the vault and the click hint.
  function summary() {
    var out = [];
    if (state_ === "off" && generated === 0)
      out.push("no drive has been checked yet");
    for (var i = 0; i < lines.length; i++)
      out.push(lines[i]);
    if (vault !== "")
      out.push("vault: " + vault);
    if (failing.length > 0)
      out.push("FAILING: " + failing.join(", "));
    out.push("click to open the Disk Manager");
    return out.join("\n");
  }

  Process {
    id: poller
    command: ["disk-manager", "barstate"]
    stdout: StdioCollector {
      onStreamFinished: root.parseState(this.text)
    }
  }

  function refresh() {
    if (!poller.running)
      poller.running = true;
  }

  Timer {
    interval: 5 * 60 * 1000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  // A cold bar starts before the collector's first run, so the first probe legitimately
  // finds nothing. Retry once a minute until something answers, rather than showing "not
  // checked" for five minutes on every login.
  //
  // BOUNDED, because the unbounded version was a slow leak. `running: generated === 0` with
  // no cap means a machine whose collector never writes - a failed unit, a masked timer,
  // smart.enable off - retries every sixty seconds for as long as the session lives, and
  // every one of those is an execve record. The collector fires two minutes after boot and
  // then quarter-hourly, so fifteen tries is already generous; past that it is not late, it
  // is broken, and the five-minute poll will pick it up whenever it starts working.
  property int coldTries: 0

  Timer {
    interval: 60 * 1000
    repeat: true
    running: root.generated === 0 && root.coldTries < 15
    onTriggered: {
      root.coldTries++;
      root.refresh();
    }
  }

  Component.onCompleted: refresh()
}
