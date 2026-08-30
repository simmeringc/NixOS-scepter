// NixOS section store: the single owner of everything the section knows. The window is
// a face, not a brain, per subsystems/app-design/quickshell/2026-08-17_style-guide.md:
// every property below is a read of `nixos-manager <cmd> --json` and every action
// spawns the same command a terminal user would type, with every gate enforced by the
// CLI in the terminal it opens.
//
// Lazy start, the suite contract: nothing runs until the shell calls start() on first
// navigation into this section, so an open window costs nothing for a section never
// visited. start() is idempotent and fires the four cheap reads.
//
// Refresh model, and why it is boring compared to the security section: nothing on
// these pages changes without the user having caused it. A generation appears when you
// switch, the store shrinks when you prune, an input moves when Security Manager
// applies a candidate. So there is no event-driven tier and no fast tier, just a 60s
// poll and an explicit refresh. The expensive collector is opt-in.
//
// Cost, measured 2026-08-17 with 333 generations:
//   overview + generations + store + flake      well under a second
//   generations --sizes                         3.1s, so it is fired ONCE, on demand,
//                                               after the cheap list is already on screen
//
// No opening brace above the pragma. See 2026-08-17_style-guide.md.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
  id: root

  // Lazy-start contract shared by every section store. Idempotent, so callers never
  // have to check.
  property bool started: false

  property var overview: ({})
  property var generations: []
  property var store: ({})
  property var flake: ({})
  property string lastError: ""
  property double lastRefresh: 0

  // Closure sizes are loaded once per app session rather than per refresh. They move
  // only when a new generation is built, and paying 3.1s on every 60s tick to keep a
  // number nobody is watching current is exactly the kind of thing suite.sh got wrong once.
  property bool sizesLoaded: false
  readonly property bool refreshing: ovProc.running || genProc.running || storeProc.running || flakeProc.running
  readonly property bool sizesLoading: sizesProc.running

  function start() {
    if (started)
      return;
    started = true;
    refresh();
  }

  function parseOr(txt, fallback) {
    try {
      var j = JSON.parse(txt);
      return (j === null || j === undefined) ? fallback : j;
    } catch (e) {
      return fallback;
    }
  }

  Process {
    id: ovProc
    command: ["nixos-manager", "overview", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.overview = root.parseOr(this.text, {});
        root.lastRefresh = Date.now();
      }
    }
    onExited: (code, status) => {
      if (code !== 0)
        root.lastError = "nixos-manager overview exited " + code;
      else
        root.lastError = "";
    }
  }

  // The cheap list. Sizes carried forward from a previous --sizes run so a refresh does not
  // blank a column the user is looking at.
  Process {
    id: genProc
    command: ["nixos-manager", "generations", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        var fresh = (root.parseOr(this.text, {})).generations || [];
        if (root.sizesLoaded) {
          var known = {};
          for (var i = 0; i < root.generations.length; i++)
            if (root.generations[i].size)
              known[root.generations[i].number] = root.generations[i].size;
          for (var j = 0; j < fresh.length; j++)
            if (!fresh[j].size && known[fresh[j].number])
              fresh[j].size = known[fresh[j].number];
        }
        root.generations = fresh;
      }
    }
  }

  Process {
    id: sizesProc
    command: ["nixos-manager", "generations", "--json", "--sizes"]
    stdout: StdioCollector {
      onStreamFinished: {
        var withSizes = (root.parseOr(this.text, {})).generations || [];
        if (withSizes.length === 0)
          return;
        root.generations = withSizes;
        root.sizesLoaded = true;
      }
    }
  }

  Process {
    id: storeProc
    command: ["nixos-manager", "store", "--json"]
    stdout: StdioCollector {
      onStreamFinished: root.store = root.parseOr(this.text, {})
    }
  }

  Process {
    id: flakeProc
    command: ["nixos-manager", "flake", "--json"]
    stdout: StdioCollector {
      onStreamFinished: root.flake = root.parseOr(this.text, {})
    }
  }

  function refresh() {
    if (!ovProc.running)
      ovProc.running = true;
    if (!genProc.running)
      genProc.running = true;
    if (!storeProc.running)
      storeProc.running = true;
    if (!flakeProc.running)
      flakeProc.running = true;
  }

  function loadSizes() {
    if (sizesProc.running || sizesLoaded)
      return;
    sizesProc.running = true;
  }

  // Gated on started, so a window that never visits this section never polls it.
  Timer {
    interval: 60000
    repeat: true
    running: root.started
    onTriggered: root.refresh()
  }

  // ---- command output ---------------------------------------------------------------

  // One process for anything whose result is text to read: an nvd diff, a why-depends
  // chain, a search. Argv is passed as an ARRAY, never assembled into a shell string,
  // because the search box is user input and `sh -c` with a user string in it is an
  // injection waiting to happen even on a single-user machine.
  property string outBuf: ""

  Process {
    id: outProc
    stdout: StdioCollector {
      onStreamFinished: root.outBuf += this.text
    }
    stderr: StdioCollector {
      onStreamFinished: root.outBuf += this.text
    }
    onExited: (code, status) => {
      Modals.fill(root.outBuf === "" ? "(no output)" : root.outBuf, false, "nixos");
    }
  }

  function runOutput(argv, title, subtitle) {
    if (outProc.running)
      return;
    outBuf = "";
    Modals.output(title, subtitle, "nixos");
    outProc.command = argv;
    outProc.running = true;
  }

  // ---- actions ------------------------------------------------------------------------

  // Gated commands open in ghostty (the house terminal). rollback, set-boot and gc all need
  // a real tty: each asks for a typed confirmation and then for a sudo password. The
  // trailing read keeps the outcome on screen instead of dying with the window.
  function term(argvString) {
    Quickshell.execDetached(["ghostty", "-e", "sh", "-c", argvString + "; ec=$?; echo; printf 'nixos-manager exited %s, press enter to close' \"$ec\"; read -r _"]);
    postAction.restart();
  }

  // For things that own their own window and want no terminal wrapped around them.
  function detach(argv) {
    Quickshell.execDetached(argv);
  }

  function diff(from, to) {
    runOutput(["nixos-manager", "diff", String(from), String(to)], "Generation " + to + " compared to " + from, "nvd, package version changes");
  }

  function rollback(n) {
    Modals.confirm({
      title: "Roll back to generation " + n,
      body: "Activates generation " + n + " now and makes it the boot default. Services restart. Anything the newer generations added disappears until you switch forward again.",
      detail: "Opens a terminal. It asks you to type the generation number, then for your password.",
      actionLabel: "Roll back",
      danger: true,
      run: () => root.term("nixos-manager rollback " + n)
    });
  }

  function setBoot(n) {
    Modals.confirm({
      title: "Boot generation " + n + " next time",
      body: "Makes generation " + n + " the boot default without changing the running system. Nothing happens until you reboot, which makes this the safer of the two.",
      detail: "Opens a terminal. It asks you to type the generation number, then for your password.",
      actionLabel: "Set boot default",
      run: () => root.term("nixos-manager set-boot " + n)
    });
  }

  // NOT named gc(): QML reserves that name for the engine's own garbage collector and
  // rejects the whole file with "Illegal method name", which then cascades into every
  // singleton that imports this one and looks like five unrelated failures.
  function prune(count) {
    Modals.confirm({
      title: "Remove " + count + " generations",
      body: "Deletes " + count + " old generations and the store paths only they referenced. The current generation, anything among the newest kept, and anything recent all survive.\n\nThis is not reversible. A deleted generation cannot be booted or rolled back to.",
      detail: "Opens a terminal. It lists what it will remove, then asks you to type REMOVE.",
      actionLabel: "Prune",
      danger: true,
      run: () => root.term("nixos-manager gc")
    });
  }

  function tree() {
    term("nixos-manager tree");
  }

  Timer {
    id: postAction
    interval: 4000
    repeat: false
    onTriggered: {
      root.sizesLoaded = false; // a prune changes every closure size
      root.refresh();
    }
  }

  // ---- health -------------------------------------------------------------------------

  // Conservative, same semantics as the suite (2026-08-17_style-guide.md): warn means the
  // surface wants a decision eventually, bad means something is failing now, off means no
  // data yet. Never a false green.
  function health(key) {
    switch (key) {
    case "generations": {
      if (!generations || generations.length === 0)
        return "off";
      var missing = generations.filter(g => g.exists === false).length;
      return missing > 0 ? "warn" : "ok";
    }
    case "store": {
      var disks = (store || {}).disks || [];
      if (disks.length === 0)
        return "off";
      var worst = "ok";
      for (var i = 0; i < disks.length; i++) {
        var d = disks[i];
        if (!d || !d.size)
          continue;
        var used = d.used / d.size;
        if (used > 0.95)
          return "bad";
        if (used > 0.85)
          worst = "warn";
      }
      return worst;
    }
    case "flake": {
      var inputs = (flake || {}).inputs || [];
      if (inputs.length === 0)
        return "off";
      // Informational only. This section does not update anything, so a stale input is a
      // fact to notice and carry to the security section, never a failure of this tool.
      var oldest = Math.max.apply(null, inputs.map(i => i.age_days || 0));
      return oldest > 60 ? "warn" : "ok";
    }
    }
    return "off";
  }

  readonly property var surfaces: ["generations", "store", "flake"]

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

  function current() {
    for (var i = 0; i < (generations || []).length; i++)
      if (generations[i].current)
        return generations[i];
    return null;
  }

  function disk(path) {
    var disks = (store || {}).disks || [];
    for (var i = 0; i < disks.length; i++)
      if (disks[i] && disks[i].path === path)
        return disks[i];
    return {};
  }

  function fmtDate(unixSeconds) {
    if (!unixSeconds)
      return "?";
    return new Date(unixSeconds * 1000).toLocaleString(Qt.locale(), "yyyy-MM-dd hh:mm");
  }
}
