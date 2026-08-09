// Airlock console data store: the single owner of the suite snapshot. The console is
// a face, not a brain (the standing rule from the plans): everything here is either a
// read of `airlock overview/events --json` or a spawn of the same commands the
// terminal user would run, with every gate (quarantine, confirmations, sudo) enforced
// by the CLI in the terminal it opens.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  property var overview: ({})
  property var events: []
  property double lastRefresh: 0
  readonly property bool refreshing: overviewProc.running || eventsProc.running

  function refresh() {
    if (!overviewProc.running)
      overviewProc.running = true;
    if (!eventsProc.running)
      eventsProc.running = true;
  }

  Process {
    id: overviewProc
    command: ["airlock", "overview", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.overview = JSON.parse(this.text);
          root.lastRefresh = Date.now();
        } catch (e) {}
      }
    }
  }

  Process {
    id: eventsProc
    command: ["airlock", "events", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.events = JSON.parse(this.text);
        } catch (e) {}
      }
    }
  }

  // The pipeline's own refresh cadence is slow (clocks move in days); 30s keeps the
  // live surfaces (privacy, services, USB) honest without measurable cost.
  Timer {
    interval: 30 * 1000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Component.onCompleted: refresh()

  // ---- actions ---------------------------------------------------------------------

  // Gated commands open in ghostty (the house terminal): apply's rescan delta and
  // typed confirmations, config set's diff + sudo switch, all need a real tty. The
  // trailing read keeps the outcome on screen instead of dying with the window.
  function term(cmd) {
    Quickshell.execDetached(["ghostty", "-e", "sh", "-c", cmd + "; ec=$?; echo; printf 'airlock exited %s, press enter to close' \"$ec\"; read -r _"]);
  }

  function detach(argv) {
    Quickshell.execDetached(argv);
  }

  // The weekly pull's systemd unit, not a raw child: Nice=19 + idle IO, survives a
  // console close (same reasoning as the bar widget, 08-09).
  function runPull() {
    Quickshell.execDetached(["systemctl", "--user", "start", "airlock-pull.service"]);
  }

  // ---- health rollup ---------------------------------------------------------------

  // Per-surface health drives the sidebar dots and the banner: "ok" | "warn" | "bad"
  // | "off". Kept conservative: warn means "posture not final or signal degraded",
  // bad means "something is failing or a tripwire fired".
  function health(key) {
    var o = overview || {};
    switch (key) {
    case "updates": {
      var s = (o.pipeline || {}).state || "idle";
      if (s === "attention")
        return "bad";
      if (s === "expedite" || s === "ready")
        return "warn";
      return "ok";
    }
    case "network": {
      var n = o.network || {};
      if (n.daemon !== "active")
        return "bad";
      return "ok";
    }
    case "usb": {
      var u = o.usb || {};
      if ((u.blocked || []).length > 0)
        return "warn";
      if (u.mode === "observe")
        return "warn";
      return "ok";
    }
    case "audit": {
      var a = o.audit || {};
      if (a.enabled && !a.readable)
        return "warn";
      if (!a.enabled)
        return "off";
      // A flight recorder that stopped recording is a failure: stale > 1h while
      // auditd claims active.
      if (a.log_mtime && (Date.now() / 1000 - a.log_mtime) > 3600)
        return "warn";
      return "ok";
    }
    case "persistence": {
      var p = o.persistence || {};
      if (p.undeclared === null || p.undeclared === undefined)
        return "off";
      return p.undeclared > 0 ? "warn" : "ok";
    }
    case "integrity": {
      var i = o.integrity || {};
      if ((i.cmdline_missing || []).length > 0)
        return "warn";
      if ((i.store_verify || {}).active === "failed" || (i.dotfile_drift || {}).active === "failed")
        return "bad";
      return "ok";
    }
    case "privacy": {
      var pr = o.privacy || {};
      if (pr.unavailable)
        return "off";
      return ((pr.mic || {}).active || (pr.cam || {}).active) ? "warn" : "ok";
    }
    case "vault": {
      var se = o.secrets || {};
      var b = o.backups || {};
      if (!se.age_key_present || !se.secrets_mounted)
        return "bad";
      var restic = (b.restic || []);
      var scaffolded = restic.length === 0 || restic.every(t => (t.active || "") === "" || t.last === "" );
      return scaffolded ? "warn" : "ok";
    }
    }
    return "off";
  }

  // ---- lookups the pages share ----------------------------------------------------

  function timerInfo(unit) {
    var ts = (overview || {}).timers || [];
    for (var i = 0; i < ts.length; i++)
      if (ts[i].unit === unit)
        return ts[i];
    return {};
  }

  function svc(unit) {
    var ss = (overview || {}).services || [];
    for (var i = 0; i < ss.length; i++)
      if (ss[i].unit === unit)
        return ss[i];
    return {};
  }

  function evFiltered(src, max) {
    var out = (events || []).filter(e => e.source === src);
    return out.slice(0, max || 20);
  }

  function fmtTs(ts) {
    if (!ts)
      return "?";
    return new Date(ts * 1000).toLocaleString(Qt.locale(), "MM-dd hh:mm");
  }

  // Ordered worst-first so the sidebar and banner agree on what matters most.
  readonly property var surfaces: ["updates", "network", "usb", "audit", "persistence", "integrity", "privacy", "vault"]

  function worst() {
    var rank = { bad: 3, warn: 2, ok: 1, off: 0 };
    var w = "ok", wk = "";
    for (var i = 0; i < surfaces.length; i++) {
      var h = health(surfaces[i]);
      if (rank[h] > rank[w]) {
        w = h;
        wk = surfaces[i];
      }
    }
    return { state: w, key: wk };
  }
}
