// Security section data store: the single owner of the security suite snapshot. The
// section is a face, not a brain: everything here is either a read of
// `security-manager overview/events --json` or a spawn of the same commands the
// terminal user would run, with every gate enforced by the CLI in the terminal it
// opens.
//
// LAZY START, the monolith contract: nothing runs until the shell calls start() on
// first navigation into the section. Every follower process and every repeating timer
// gates on `started`, so an open System Settings window that never visits Security
// spawns none of these collectors. start() is idempotent and fires the initial
// refresh chain.
//
// Refresh model. A flat 30s poll makes the mic/camera state visibly lag reality.
// Three tiers, because a security surface that polls hard is not free: every
// collector process is an execve record in the LAUREL flight recorder this same
// section displays, and the naive version was one of the top noise sources on the
// machine, at 437 execs per snapshot.
//
//   EVENT-DRIVEN  privacy, via a persistent pw-mon; a capture stream starting IS a
//                 PipeWire graph change, so the mic reacts within the debounce plus
//                 one privacy-status run. Same fast path the bar dot uses.
//   EVENT-DRIVEN  everything else worth watching, via a persistent journalctl follow
//                 on the security units: a USB insert, an OpenSnitch decision, a
//                 persistence alert or a tripwire failure all log, so the log IS the
//                 change notification. No polling needed to feel instant.
//   POLLED        a cheap fast tier at 5s intervals for services, USB and audit
//                 liveness, the belt-and-braces for state that can change without
//                 logging, and the full snapshot every 45s for the slow surfaces:
//                 pipeline clocks, persistence report, integrity, backups.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  // Lazy-start contract shared by every section store: nothing runs until the shell
  // calls start() on first navigation. Idempotent, so callers never have to check.
  property bool started: false

  function start() {
    if (started)
      return;
    started = true;
    // The initial refresh chain: the full snapshot, generations, events and privacy
    // all at once, so the first paint of any page in the section has data behind it.
    // The gated timers below take over from here.
    refresh();
  }

  // The merged snapshot. Partial refreshes MERGE into this (the CLI omits sections it
  // was not asked for), so a fast tick never blanks the slow pages.
  property var overview: ({})
  property var events: []
  property double lastRefresh: 0
  property double lastFullRefresh: 0
  property string lastError: ""
  readonly property bool refreshing: fullProc.running || fastProc.running || eventsProc.running

  // Sections the fast tier asks for: state that can change without logging anything
  // and is cheap to collect (~39 execs, measured). Privacy is deliberately NOT here —
  // it has its own paths below, because privacy-status alone costs a third as much
  // again and the mic never waits for a tick. Audit is deliberately not here either:
  // its collector greps the LAUREL rotations on disk, which is a real disk scan, not
  // a status read — on the 8s belt it ran back-to-back and pinned a core. Audit
  // freshness rides the 45s full refresh, which is honest for a forensic surface.
  readonly property string fastSections: "services,usb,network"

  function mergeSnapshot(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      lastError = "could not parse security-manager output";
      return;
    }
    if (!j || typeof j !== "object") {
      lastError = "empty snapshot from security-manager";
      return;
    }
    // Reassign a NEW object: mutating in place would not re-evaluate bindings.
    var merged = {};
    for (var k in overview)
      merged[k] = overview[k];
    for (var n in j)
      merged[n] = j[n];
    overview = merged;
    lastRefresh = Date.now();
    lastError = "";
  }

  Process {
    id: fullProc
    command: ["security-manager", "overview", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.mergeSnapshot(this.text);
        root.lastFullRefresh = Date.now();
      }
    }
    onExited: (code, status) => {
      if (code !== 0)
        root.lastError = "security-manager overview exited " + code;
    }
  }

  Process {
    id: fastProc
    command: ["security-manager", "overview", "--json", "--only", root.fastSections]
    stdout: StdioCollector {
      onStreamFinished: root.mergeSnapshot(this.text)
    }
  }

  Process {
    id: eventsProc
    command: ["security-manager", "events", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.events = JSON.parse(this.text);
        } catch (e) {}
      }
    }
  }

  // System generations: the recovery surface. Slow-moving (one entry per switch), so
  // it rides the full refresh rather than a tick of its own.
  property var generations: []

  Process {
    id: gensProc
    command: ["security-manager", "generations", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.generations = (JSON.parse(this.text) || {}).generations || [];
        } catch (e) {}
      }
    }
  }

  // privacy-status directly, not through `security-manager overview`: this runs on every
  // PipeWire graph change and must stay as small as possible.
  Process {
    id: privacyProc
    command: ["privacy-status"]
    stdout: StdioCollector {
      onStreamFinished: {
        var j;
        try {
          j = JSON.parse(this.text);
        } catch (e) {
          return;
        }
        var merged = {};
        for (var k in root.overview)
          merged[k] = root.overview[k];
        // Carry the indicator forward. This path runs privacy-status alone, which
        // answers who is capturing and knows nothing about the dot, so replacing the
        // whole privacy object wiped the indicator on every audio graph change: the
        // card read "not watching" from the moment you picked up the microphone, which
        // is the one moment it needs to be right. The full overview refreshes the real
        // value; between those the last known one is honest, since a plugin does not
        // get enabled or disabled while you hold a key down.
        var carried = (root.overview.privacy || {}).indicator;
        if (j.indicator === undefined && carried !== undefined)
          j.indicator = carried;
        merged.privacy = j;
        root.overview = merged;
      }
    }
  }

  function refreshPrivacy() {
    if (!privacyProc.running)
      privacyProc.running = true;
  }

  function refreshFast() {
    if (!fastProc.running)
      fastProc.running = true;
  }

  function refreshEvents() {
    if (!eventsProc.running)
      eventsProc.running = true;
  }

  // Full refresh: everything, including the slow collectors. Also what Ctrl+R and
  // every post-action refresh call.
  function refresh() {
    if (!started)
      return; // same lazy-start contract as the sibling stores: nothing spawns pre-visit
    if (!fullProc.running)
      fullProc.running = true;
    if (!gensProc.running)
      gensProc.running = true;
    refreshEvents();
    refreshPrivacy();
  }

  // ---- event-driven triggers ---------------------------------------------------------

  // PipeWire graph changes: the mic fast path. stdbuf keeps pw-mon line-buffered
  // through the pipe; the debounce collapses bursts into a single poll. Gated on
  // started: the follower exists only once the section has been visited.
  Process {
    id: pwMonitor
    running: root.started
    command: ["sh", "-c", "exec stdbuf -oL pw-mon"]
    stdout: SplitParser {
      onRead: () => privacyPoke.restart()
    }
  }

  Timer {
    id: privacyPoke
    interval: 150
    repeat: false
    onTriggered: root.refreshPrivacy()
  }

  // The security journal as a change notification. -n0 so it starts at "now" and does
  // not replay history; every line means one of these surfaces just did something, so
  // the events feed and the cheap tier both refresh. Debounced hard (1.2s) because a
  // burst of USB or connection records must cost one refresh, not twenty.
  Process {
    id: journalMonitor
    running: root.started
    command: ["sh", "-c", "exec journalctl -f -n0 -o cat --no-pager -u usbguard -u opensnitchd -u auditd -u nix-store-verify 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => journalPoke.restart()
    }
  }

  Timer {
    id: journalPoke
    interval: 1200
    repeat: false
    onTriggered: {
      root.refreshEvents();
      root.refreshFast();
    }
  }

  // The user-scope counterpart: persistence alerts and the dotfile tripwire are user
  // units, invisible to the system journal follow above.
  Process {
    id: userJournalMonitor
    running: root.started
    command: ["sh", "-c", "exec journalctl --user -f -n0 -o cat --no-pager -u persist-autostart.service -u persist-local-bin.service -u dotfile-drift-check.service 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => userJournalPoke.restart()
    }
  }

  Timer {
    id: userJournalPoke
    interval: 1200
    repeat: false
    onTriggered: {
      root.refreshEvents();
      // A persistence alert changes the declared/undeclared split, which only the
      // full snapshot carries.
      root.refresh();
    }
  }

  // The safety net, not the mechanism: the event paths above carry anything that
  // announces itself, so this only has to catch silent state (a daemon dying, the USB
  // table drifting, a camera opening). 8s keeps its cost near the noise floor of the
  // audit log it reports on. Also revives followers that died with journald or
  // PipeWire (a dead process breaks its `running` binding, so the revive is
  // imperative). triggeredOnStart makes this the first fast tick the moment start()
  // flips the gate.
  Timer {
    interval: 8000
    repeat: true
    running: root.started
    triggeredOnStart: true
    onTriggered: {
      if (!pwMonitor.running)
        pwMonitor.running = true;
      if (!journalMonitor.running)
        journalMonitor.running = true;
      if (!userJournalMonitor.running)
        userJournalMonitor.running = true;
      root.refreshFast();
      // Watchdog: a collector wedged on a hung daemon (usbguard IPC, a stuck
      // persistence walk) would otherwise freeze the section silently, because every
      // refresh path guards on `running`.
      if (root.lastFullRefresh > 0 && Date.now() - root.lastFullRefresh > 180000)
        // Elapsed count: each tick is a new string so the error bar re-raises
        // after a dismissal while the wedge persists.
        root.lastError = "no full snapshot in " + Math.round((Date.now() - root.lastFullRefresh) / 1000) + "s (a collector may be stuck)";
    }
  }

  // Camera fallback. A direct /dev/video* open never touches the PipeWire graph, so
  // pw-mon cannot see it and only a poll will. Slow on purpose: the always-on alarm
  // for this is the bar's privacy dot (2s, and it is the thing you notice), while
  // this section is where you go for the detail. The mic is instant either way.
  Timer {
    interval: 20000
    repeat: true
    running: root.started
    onTriggered: root.refreshPrivacy()
  }

  Timer {
    interval: 45000
    repeat: true
    running: root.started
    onTriggered: root.refresh()
  }

  // ---- actions ---------------------------------------------------------------------

  // Gated commands open in ghostty (the house terminal): apply's rescan delta and
  // typed confirmations, config set's diff + sudo switch, all need a real tty. The
  // trailing read keeps the outcome on screen instead of dying with the window.
  function term(cmd) {
    Quickshell.execDetached(["ghostty", "-e", "sh", "-c", cmd + "; ec=$?; echo; printf 'security-manager exited %s, press enter to close' \"$ec\"; read -r _"]);
    postAction.restart();
  }

  function detach(argv) {
    Quickshell.execDetached(argv);
    postAction.restart();
  }

  // The weekly pull's systemd unit, not a raw child: Nice=19 + idle IO, survives the
  // window closing (same reasoning as the bar widget).
  function runPull() {
    Quickshell.execDetached(["systemctl", "--user", "start", "security-manager-pull.service"]);
    postAction.restart();
  }

  // An action's effect lands after the terminal finishes, not when it launches; this
  // catches the common quick ones without the user reaching for Refresh.
  Timer {
    id: postAction
    interval: 4000
    repeat: false
    onTriggered: root.refresh()
  }

  // ---- health rollup ---------------------------------------------------------------

  // Per-surface health drives the tiles and card dots: "ok" | "warn" | "bad" | "off".
  // Kept conservative: warn means "posture not final or signal degraded", bad means
  // "something is failing or a tripwire fired". "off" means the surface has no data
  // yet or the feature is scaffolded off — never a false green.
  function health(key) {
    var o = overview || {};
    switch (key) {
    case "updates": {
      if (!o.pipeline)
        return "off";
      var s = o.pipeline.state || "idle";
      if (s === "attention")
        return "bad";
      if (s === "expedite" || s === "ready")
        return "warn";
      return "ok";
    }
    case "network": {
      if (!o.network)
        return "off";
      if (o.network.daemon !== "active")
        return "bad";
      // The inbound half rides the same surface, but arrives on the slow tier: an absent
      // section means "not polled yet" and must not read as "this host has no firewall".
      var fw = o.firewall;
      if (fw && (!fw.enabled || fw.daemon !== "active"))
        return "bad";
      return "ok";
    }
    case "usb": {
      if (!o.usb)
        return "off";
      if ((o.usb.blocked || []).length > 0)
        return "warn";
      if (o.usb.mode === "observe")
        return "warn";
      return "ok";
    }
    case "audit": {
      var a = o.audit;
      if (!a)
        return "off";
      if (!a.enabled)
        return "off";
      if (a.daemon !== "active")
        return "bad";
      if (!a.readable)
        return "warn";
      // A flight recorder that stopped recording is a failure.
      if (a.log_mtime && (Date.now() / 1000 - a.log_mtime) > 3600)
        return "warn";
      // Retention so short the feed cannot answer a question asked an hour later.
      if (a.retention_min !== undefined && a.retention_min > 0 && a.retention_min < 60)
        return "warn";
      return "ok";
    }
    case "persistence": {
      var p = o.persistence;
      if (!p || p.undeclared === null || p.undeclared === undefined)
        return "off";
      return p.undeclared > 0 ? "warn" : "ok";
    }
    case "integrity": {
      var i = o.integrity;
      if (!i)
        return "off";
      if ((i.store_verify || {}).result === "exit-code" || (i.dotfile_drift || {}).result === "exit-code")
        return "bad";
      if ((i.cmdline_missing || []).length > 0)
        return "warn";
      return "ok";
    }
    case "privacy": {
      var pr = o.privacy;
      if (!pr || pr.unavailable)
        return "off";
      return ((pr.mic || {}).active || (pr.cam || {}).active) ? "warn" : "ok";
    }
    case "vault": {
      var se = o.secrets;
      if (!se)
        return "off";
      if (!se.age_key_present || !se.secrets_mounted)
        return "bad";
      var restic = ((o.backups || {}).restic || []);
      var live = restic.some(t => (t.load || "") !== "not-found");
      return live ? "ok" : "warn";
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

  // systemd prints these as human strings, or empty for a unit that never ran.
  function fmtWhen(v) {
    return (!v || v === "n/a") ? "never" : v;
  }

  readonly property var surfaces: ["updates", "network", "usb", "audit", "persistence", "integrity", "privacy", "vault"]

  function worst() {
    var rank = {
      bad: 3,
      warn: 2,
      ok: 1,
      off: 0
    };
    var w = "ok";
    for (var i = 0; i < surfaces.length; i++) {
      var h = health(surfaces[i]);
      if (rank[h] > rank[w])
        w = h;
    }
    return w;
  }
}
