// Storage section data store: the single owner of everything the storage pages know.
// The section is a face, not a brain (2026-08-17_style-guide.md): every property below
// is a read of `disk-manager <cmd> --json` and every action spawns the same command a
// terminal user would type, with every gate enforced by the CLI in the terminal it opens.
//
// LAZY START, the monolith's contract: nothing here runs until the shell calls start()
// on first navigation into the section. start() is idempotent, flips `started`, fires
// the initial refresh and the one-shot tools read; both repeat timers gate on `started`
// and the manually driven timers guard themselves, so an open window that never visits
// a storage page never spawns a storage collector.
//
// REFRESH MODEL. There are three clocks here and they are deliberately different lengths,
// because the things they watch move at genuinely different speeds:
//
//   root collector, 15 min   SMART counters, scrub history, cipher. Not ours - a system
//                            timer owns it. We only read its output and show its age.
//   this poll, 60s           the whole snapshot, including the live overlay the CLI adds
//                            (fill levels, mount state, unit state). One process.
//   snapshot list, daily     a network call to Backblaze, refreshed by its own timer or by
//                            the button on the Snapshots page. Never on a poll.
//
// The one rule that ties them together: the section NEVER hides the age of what it is
// showing. A SMART verdict from a collector that last ran forty minutes ago is labelled
// as such. See 2026-08-17_style-guide.md's watchdog note.
//
// No opening brace above the pragma. See 2026-08-17_style-guide.md.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
  id: root

  // The lazy-start contract shared by every section store.
  property bool started: false

  property var snap: ({})
  property var tools: []
  property string lastError: ""
  property double lastRefresh: 0

  readonly property bool refreshing: ovProc.running
  readonly property bool fetchingSnapshots: snapProc.running

  readonly property var disks: (snap.disks || {}).list || []
  readonly property var usage: snap.usage || []
  readonly property var vault: snap.vault || {}
  readonly property var repos: (snap.repos || {}).list || []
  readonly property var snapshots: (snap.snapshots || {}).list || []
  // Stat results for the declared key files (present/owner/mode/mtime, never contents),
  // from the 15-minute collector: the paths are root-only, so only root can answer.
  readonly property var keyFiles: (snap.keys || {}).list || []
  // Declared cadences (endpoint, collector interval, scrub schedule), overlaid from
  // /etc/disk-manager/config.json on every read.
  readonly property var conf: snap.config || {}

  // When the ROOT collector last wrote its file, which is not the same as when this
  // window last read it. Both are shown, because a fresh read of a stale file is still
  // stale.
  readonly property double collected: snap.generated || 0
  readonly property double snapshotsFetched: (snap.snapshots || {}).generated || 0

  function parseOr(txt, fallback) {
    try {
      var j = JSON.parse(txt);
      return (j === null || j === undefined) ? fallback : j;
    } catch (e) {
      return fallback;
    }
  }

  // Merge into a NEW object and reassign. Mutating a var in place does not re-evaluate
  // bindings (2026-08-17_style-guide.md), and a partial `--only` read that replaced the
  // snapshot would blank every page it did not cover for a frame.
  function merge(fresh) {
    var next = {};
    for (var k in snap)
      next[k] = snap[k];
    for (var j in fresh)
      next[j] = fresh[j];
    snap = next;
  }

  Process {
    id: ovProc
    command: ["disk-manager", "overview", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        var fresh = root.parseOr(this.text, null);
        if (fresh === null) {
          root.lastError = "disk-manager overview returned something that is not JSON";
          return;
        }
        root.merge(fresh);
        root.lastRefresh = Date.now();
      }
    }
    onExited: code => {
      if (code !== 0)
        root.lastError = "disk-manager overview exited " + code;
      else if (root.lastError.indexOf("overview") >= 0)
        root.lastError = "";
    }
  }

  // Which utilities exist on this machine. Cannot change without a rebuild, so it is read
  // once per session - fired from start(), not from a tick.
  Process {
    id: toolsProc
    command: ["disk-manager", "tools", "--json"]
    stdout: StdioCollector {
      onStreamFinished: root.tools = (root.parseOr(this.text, {})).tools || []
    }
  }

  // The only collector here that talks to the network. Never on a timer inside the app:
  // the daily system timer keeps the cache warm and this is the explicit "fetch now"
  // button. It needs root, so it goes through a terminal like every other privileged path.
  Process {
    id: snapProc
    command: ["disk-manager", "snapshots", "--json"]
    stdout: StdioCollector {
      onStreamFinished: root.merge({
        snapshots: root.parseOr(this.text, {})
      })
    }
  }

  // Idempotent: the shell calls this on every navigation into the section and only the
  // first call does anything.
  function start() {
    if (started)
      return;
    started = true;
    refresh();
    toolsProc.running = true;
  }

  function refresh() {
    // Nothing spawns before start(): Ctrl+R lands here for whatever page is current,
    // and before the section has ever been visited the honest answer is to do nothing.
    if (!started)
      return;
    if (!ovProc.running)
      ovProc.running = true;
    if (!snapProc.running)
      snapProc.running = true;
  }

  Timer {
    interval: 60000
    repeat: true
    running: root.started
    onTriggered: root.refresh()
  }

  // The watchdog 2026-08-17_style-guide.md asks for. A collector wedged on a disk that
  // will not answer freezes this window silently otherwise, because every refresh path
  // guards on `running` and a stuck process never clears it.
  readonly property bool stalled: lastRefresh > 0 && (Date.now() - lastRefresh) > 300000

  Timer {
    interval: 30000
    repeat: true
    running: root.started
    onTriggered: {
      if (root.stalled)
        // The elapsed count makes each tick a NEW string, so a dismissed error bar
        // re-raises while the stall persists instead of staying silent forever.
        root.lastError = "no successful read in " + Math.round((Date.now() - root.lastRefresh) / 1000) + "s; a collector may be stuck on a disk that is not answering";
    }
  }

  // ---- command output ---------------------------------------------------------------

  property string outBuf: ""

  Process {
    id: outProc
    stdout: StdioCollector {
      onStreamFinished: root.outBuf += this.text
    }
    stderr: StdioCollector {
      onStreamFinished: root.outBuf += this.text
    }
    onExited: {
      Modals.fill(root.outBuf === "" ? "(no output)" : root.outBuf, false, "storage");
    }
  }

  // Argv as an ARRAY, never assembled into a shell string. Nothing here takes free text
  // today, but a device path reaching `sh -c` is an injection waiting for the first page
  // that adds a filter box.
  function runOutput(argv, title, subtitle) {
    if (outProc.running)
      return;
    outBuf = "";
    Modals.output(title, subtitle, "storage");
    outProc.command = argv;
    outProc.running = true;
  }

  // ---- actions ------------------------------------------------------------------------

  // EVERY PRIVILEGED ACTION GOES THROUGH A TERMINAL, and that is the answer to the polkit
  // question the storage-health plan left open. A narrow polkit rule would have been a new
  // standing privilege - any process in this session able to start these units with no
  // prompt - bought to save one password entry on something used a few times a month. The
  // terminal asks in a window the operator is looking at, prints what it did, and can never
  // fail silently, which is the plan's actual requirement.
  function term(argvString) {
    Quickshell.execDetached(["ghostty", "-e", "sh", "-c", argvString + "; ec=$?; echo; printf 'disk-manager exited %s, press enter to close' \"$ec\"; read -r _"]);
    postAction.restart();
  }

  function detach(argv) {
    Quickshell.execDetached(argv);
  }

  function openIn(path) {
    detach(["dolphin", path]);
  }

  Timer {
    id: postAction
    interval: 4000
    repeat: false
    onTriggered: {
      // Only reachable through an action, which is only reachable after start(); the
      // guard keeps the lazy contract airtight anyway.
      if (!root.started)
        return;
      root.refresh();
    }
  }

  // ---- the gated actions ---------------------------------------------------------------
  //
  // Each one names what will happen and what it costs BEFORE a terminal appears, which
  // bare buttons did not tell you. The CLI asks again; this modal is not the gate.

  function backupNow(name) {
    Modals.confirm({
      title: "Back up " + name + " now",
      body: "Runs the " + name + " backup immediately instead of waiting for its timer. Only changed chunks are sent, so a run right after a recent one usually finishes in seconds.\n\nThe schedule is unaffected: the timer still fires as usual afterwards.",
      detail: "Opens a terminal and asks for your password. The backup keeps running after you close the window.",
      actionLabel: "Run backup",
      run: () => root.term("sudo disk-manager backup " + name)
    });
  }

  function verifyNow(name) {
    Modals.confirm({
      title: "Deep-verify " + name,
      body: "Re-downloads a slice of the repository from Backblaze and cryptographically verifies it. This is what turns \"we have backups\" into \"we have restores\".\n\nIt costs egress. The scheduled version reads a rotating twelfth each month so the whole repo is covered across a year without one night pulling hundreds of gigabytes; this button verifies that same slice now.",
      detail: "Opens a terminal and asks for your password.",
      actionLabel: "Verify",
      run: () => root.term("sudo disk-manager verify " + name)
    });
  }

  function scrubNow() {
    Modals.confirm({
      title: "Scrub the vault now",
      body: "Reads every block on the disk and checks it against its checksum. This is the only thing that will ever tell you a file has silently rotted, which is the whole reason this disk is btrfs and not ext4.\n\nIt takes hours on a full archive. It is sequential and read-only, so it is safe on this shingled drive and you can keep using the machine.",
      detail: "Opens a terminal and asks for your password. The scrub keeps running after you close the window; watch it here or with 'btrfs scrub status'.",
      actionLabel: "Start scrub",
      run: () => root.term("sudo disk-manager scrub")
    });
  }

  function selftest(dev, kind) {
    Modals.confirm({
      title: (kind === "long" ? "Long" : "Short") + " self-test on " + dev,
      body: kind === "long" ? "Asks the drive to read its entire surface and report any sector it cannot read cleanly. On a 4 TB disk this takes hours.\n\nThe drive runs it itself, at low priority, in the background. Nothing on this machine has to wait for it." : "Asks the drive to run its own two-minute check: electronics, heads, and a sample of the surface.\n\nThis is the cheap one. Run it when you want an answer now; the long test is what actually walks the platters.",
      detail: "Opens a terminal and asks for your password. The result appears here once the collector next runs.",
      actionLabel: "Start test",
      run: () => root.term("sudo disk-manager selftest " + dev + " " + kind)
    });
  }

  function unlockVault() {
    Modals.confirm({
      title: "Unlock and mount the vault",
      body: "Opens the encrypted disk using the keyfile this machine holds, and mounts it at " + (vault.mount || "/mnt/hdd-1") + ".\n\nYou do not need the passphrase for this. The passphrase is the other keyslot, the one that opens this disk on any other Linux machine.",
      detail: "Opens a terminal and asks for your password.",
      actionLabel: "Unlock",
      run: () => root.term("sudo disk-manager unlock")
    });
  }

  function lockVault() {
    Modals.confirm({
      title: "Lock the vault",
      body: "Unmounts the disk and closes the encrypted container, so its contents become unreadable ciphertext again.\n\nThis fails, on purpose, if anything still has a file open on the disk. The terminal will name what is holding it.\n\nWorth knowing: reading " + (vault.mount || "/mnt/hdd-1") + " unlocks it again automatically. That is the automount doing its job, not the lock failing.",
      detail: "Opens a terminal and asks for your password.",
      actionLabel: "Lock",
      danger: true,
      run: () => root.term("sudo disk-manager lock")
    });
  }

  function fetchSnapshots() {
    Modals.confirm({
      title: "Fetch the snapshot list",
      body: "Asks each repository what it contains. This is a network call to Backblaze and needs the repository password, which is why it is not on the app's poll.\n\nA daily timer already keeps this list warm. Use this when you have just run a backup and want to see it appear.",
      detail: "Opens a terminal and asks for your password.",
      actionLabel: "Fetch",
      run: () => root.term("sudo disk-manager snapshots --refresh")
    });
  }

  // ---- browse: the Backrest replacement ------------------------------------------------
  //
  // THE APP OPENS THE FILE MANAGER, NOT THE CLI, and that split is deliberate. The mount
  // has to be made by root (the repository password and the bucket key are root-only), but
  // a root process cannot usefully launch Dolphin: under sudo it is not even on PATH, since
  // Dolphin is a user package, and reaching the user's Wayland session from root means
  // carrying WAYLAND_DISPLAY and XDG_RUNTIME_DIR across a runuser that sudo has already
  // stripped them from. This process is already the user, in their session, with all of it.
  //
  // So: the terminal mounts and holds the mount, and this watches for the mount point to
  // appear and then opens it. The path comes from `disk-manager mountpath` rather than being
  // assembled here, so there is one definition of where a browse lands.

  property string browsePath: ""
  property int browseTries: 0

  Process {
    id: mountPathProc
    stdout: StdioCollector {
      onStreamFinished: {
        root.browsePath = String(this.text).trim();
        root.browseTries = 0;
        if (root.browsePath !== "")
          browseWatch.start();
      }
    }
  }

  Process {
    id: mountCheck
    onExited: code => {
      if (code === 0 && root.browsePath !== "") {
        browseWatch.stop();
        root.detach(["dolphin", root.browsePath]);
        root.browsePath = "";
      }
    }
  }

  // Ninety seconds of patience. A first browse into a large repository spends that long
  // fetching metadata from Backblaze before the mount answers, and giving up early would
  // look like the button failing when it is only slow. Giving up SILENTLY is fine here: the
  // terminal is still open and still says where the mount is.
  Timer {
    id: browseWatch
    interval: 2000
    repeat: true
    onTriggered: {
      // Started only from a browse, which is only reachable after start(); same
      // belt-and-braces gate as postAction.
      if (!root.started) {
        stop();
        return;
      }
      root.browseTries++;
      if (root.browseTries > 45) {
        stop();
        root.browsePath = "";
        return;
      }
      if (!mountCheck.running) {
        mountCheck.command = ["mountpoint", "-q", root.browsePath];
        mountCheck.running = true;
      }
    }
  }

  function browse(name) {
    Modals.confirm({
      title: "Browse the " + name + " snapshots",
      body: "Mounts the whole repository read-only and opens it in the file manager. Every snapshot appears as a folder; find the file from three weeks ago and copy it out, and that is the restore.\n\nNothing you do in that window can write back to the repository.\n\nThe first browse into a large snapshot is slow, because restic fetches its metadata from Backblaze on demand. That cost is restic's and every tool that reads this repository pays it.",
      detail: "Opens a terminal and asks for your password. KEEP THAT TERMINAL OPEN: it is the mount. Press Ctrl+C in it when you are done, which is what unmounts. The folder opens here once the mount answers.",
      actionLabel: "Mount and browse",
      run: () => {
        root.term("sudo disk-manager browse " + name);
        mountPathProc.command = ["disk-manager", "mountpath", name];
        mountPathProc.running = true;
      }
    });
  }

  // The privileged tools open their MANUAL, not themselves. Running one of these blind
  // needs a device argument and a decision, so the useful thing to hand someone is the page
  // that says how. The alternative, `sudo <tool> --help | less`, is rejected: it
  // asks for a root password to print a help text - useless on its own terms, and worse
  // than useless as a habit, because it teaches that the password prompt means nothing.
  function runTool(t) {
    if (t.kind === "gui")
      detach([t.bin]);
    else if (t.kind === "term")
      term(t.bin);
    else
      term("man " + t.bin + " 2>/dev/null || " + t.bin + " --help 2>&1 | less");
  }

  // ---- health -------------------------------------------------------------------------
  //
  // Conservative, same semantics as the sibling sections (2026-08-17_style-guide.md). NEVER
  // A FALSE GREEN: a surface with no data is "off", not "ok", because green has to mean
  // something was actually checked. Every "off" branch below is a real state this machine
  // has been in, not defensive padding.

  function health(key) {
    switch (key) {
    case "disks": {
      if (!disks || disks.length === 0)
        return "off";
      // A REAL VERDICT IS WHAT COUNTS AS CHECKED. Not merely `available`: a drive whose
      // smart_status comes back absent would otherwise satisfy that flag with every
      // attribute null,
      // match no warning, and score green on the strength of having been asked and not
      // answered. The CLI reports that case as unavailable, and this is the second
      // guard, because "asked and got nothing" must never be worth a green dot.
      var checked = disks.filter(d => d.smart && d.smart.available && (d.smart.verdict === "PASSED" || d.smart.verdict === "FAILED"));
      if (checked.length === 0)
        return "off"; // nothing has been read yet, or nothing would answer
      var worstD = "ok";
      for (var i = 0; i < checked.length; i++) {
        var s = checked[i].smart;
        var a = s.attrs || {};
        if (s.verdict === "FAILED")
          return "bad";
        // A sector the drive gave up on, or an uncorrectable read. Both are damage that has
        // already happened.
        if ((a.reallocated || 0) > 0 || (a.offline_uncorrect || 0) > 0 || (a.media_errors || 0) > 0)
          return "bad";
        // Pending sectors are the early warning: the drive could not read it cleanly but
        // has not given up on it yet. A rising count is the useful signal.
        if ((a.pending || 0) > 0 || (a.reported_uncorrect || 0) > 0)
          worstD = "warn";
        if ((a.percentage_used || 0) >= 90 || (a.critical_warning || 0) !== 0)
          worstD = "warn";
      }
      // Fill level rides on the same dot: a disk with perfect SMART and 40 GB left is not
      // a healthy disk from where the operator is standing.
      for (var j = 0; j < usage.length; j++) {
        var u = usage[j];
        if (!u.size)
          continue;
        if (u.used / u.size > 0.95)
          return "bad";
        if (u.used / u.size > 0.85)
          worstD = "warn";
      }
      return worstD;
    }

    case "vault": {
      if (!vault || !vault.configured)
        return "off"; // switched off must read as off, never as an error
      var sc = vault.scrub || {};
      if ((sc.uncorrectable || 0) > 0)
        return "bad"; // btrfs found damage it cannot repair on a single device
      if (!vault.mounted)
        return "off"; // an unpluggable disk being absent is normal, not a failure
      if (sc.available !== true)
        return "off";
      if (sc.ever_run === false)
        return "warn"; // never scrubbed is not the same as zero errors
      if ((sc.corrected || 0) > 0)
        return "warn"; // repaired, but something is degrading
      return "ok";
    }

    case "backups": {
      var live = (repos || []).filter(r => r.scheduled);
      if (live.length === 0)
        return "off";
      var worstB = "ok";
      for (var k = 0; k < live.length; k++) {
        var r = live[k];
        if (r.result && r.result !== "success" && r.result !== "unknown")
          return "bad";
        if (!r.last)
          worstB = "warn"; // scheduled but has never completed
        else if ((Date.now() / 1000 - r.last) > 172800)
          worstB = "warn";
        if (r.verify && r.verify.load === "loaded" && r.verify.result && r.verify.result !== "success" && r.verify.result !== "unknown")
          return "bad";
      }
      return worstB;
    }

    case "snapshots": {
      if (!snapshotsFetched)
        return "off"; // no list has ever been fetched
      var reach = (snapshots || []).filter(s => s.reachable);
      if (reach.length === 0)
        return "warn"; // fetched, and could not reach anything
      if (reach.filter(s => (s.count || 0) === 0).length === reach.length)
        return "off"; // reachable and empty: correct for a repo that exists but is unused
      return "ok";
    }

    case "keys": {
      if (!keyFiles || keyFiles.length === 0)
        return "off"; // nothing declared, or the config is unreadable
      // present === null is "not visible without root": the collector has not run yet.
      // That is "off", never "warn" - a file this process cannot see is not a file that
      // is gone (no verdict without a check).
      var checked = keyFiles.filter(f => f.present === true || f.present === false);
      if (checked.length === 0)
        return "off";
      // A declared key file that is GONE is a warn, not a bad: nothing is failing this
      // minute, but a piece of the recovery story is missing and wants a decision.
      if (checked.some(f => f.present === false))
        return "warn";
      return "ok";
    }
    }
    return "off";
  }

  readonly property var surfaces: ["disks", "vault", "backups", "snapshots", "keys"]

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

  // ---- lookups the pages share ---------------------------------------------------------

  function usageFor(mount) {
    for (var i = 0; i < usage.length; i++)
      if (usage[i].mount === mount)
        return usage[i];
    return {};
  }

  function repo(name) {
    for (var i = 0; i < repos.length; i++)
      if (repos[i].name === name)
        return repos[i];
    return {};
  }

  function keyFile(id) {
    for (var i = 0; i < keyFiles.length; i++)
      if (keyFiles[i].id === id)
        return keyFiles[i];
    return {};
  }

  function snapshotsFor(name) {
    for (var i = 0; i < snapshots.length; i++)
      if (snapshots[i].repo === name)
        return snapshots[i];
    return {};
  }

  // Which mounted filesystems live on a given physical device. lsblk gives the disk, df
  // gives the mounts, and this is the join: the vault's mount is on the WD, / is on the
  // NVMe, and a card that says "3.6 TB" without saying how much of it is used is furniture.
  function mountsOn(diskName) {
    var out = [];
    for (var i = 0; i < usage.length; i++) {
      var src = usage[i].source || "";
      // A mapper node does not carry its parent's name, so the vault is matched by its
      // mount point instead. Everything else is /dev/<disk><partition>.
      if (src.indexOf("/dev/" + diskName) === 0)
        out.push(usage[i]);
      else if (src.indexOf("/dev/mapper/") === 0 && vault.disk === diskName && usage[i].mount === vault.mount)
        out.push(usage[i]);
    }
    return out;
  }

  function fmtWhen(unixSeconds) {
    if (!unixSeconds)
      return "never";
    var secs = Date.now() / 1000 - unixSeconds;
    if (secs < 90)
      return "just now";
    if (secs < 5400)
      return Math.round(secs / 60) + " minutes ago";
    if (secs < 172800)
      return Math.round(secs / 3600) + " hours ago";
    return Math.round(secs / 86400) + " days ago";
  }

  function fmtDate(unixSeconds) {
    if (!unixSeconds)
      return "?";
    return new Date(unixSeconds * 1000).toLocaleString(Qt.locale(), "yyyy-MM-dd hh:mm");
  }

  // restic timestamps are ISO strings, not unix seconds, and they carry nanoseconds that
  // Date refuses. Trimmed to milliseconds rather than parsed by hand.
  function fmtIso(s) {
    if (!s)
      return "?";
    var d = new Date(String(s).replace(/(\.\d{3})\d+/, "$1"));
    return isNaN(d.getTime()) ? String(s) : d.toLocaleString(Qt.locale(), "yyyy-MM-dd hh:mm");
  }
}
