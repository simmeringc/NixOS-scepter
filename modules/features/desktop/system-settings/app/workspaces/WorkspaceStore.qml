// All workspaces-section state. Every read goes through `wslayout show --json` and
// every write through the wslayout CLI or the workspaces plugin's IPC (the CLI's own
// routing), so the window has no model of its own to drift out of sync: what it draws
// is exactly what `wslayout show` prints in a terminal.
//
// Refresh is event-driven with a slow safety net. `niri msg event-stream` emits on
// every layout change, so a window moving redraws this within the debounce; the 10s
// timer exists for the case where the stream died and nobody noticed, and the
// watchdog says so out loud when even that stops landing.
//
// LAZY START, the monolith contract: nothing runs — no event stream, no polls —
// until start() is called. The workspaces sidebar rows call it on load, so this
// store starts with the window; that is deliberate and accepted, because the rows
// are drop targets and must be live whenever they are visible.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
  id: root

  // Nothing below spawns a process until this flips. start() is idempotent.
  property bool started: false

  function start() {
    if (started)
      return;
    started = true;
    // The gated timers fire on start (triggeredOnStart), doing the first refresh
    // and presets read and raising the event stream; nothing else to kick here.
  }

  // The live model, shape per `wslayout show --json`.
  property var model: ({})
  property var presets: []
  property bool ready: false
  // Last CLI action's one-line outcome, shown in the header. Cleared on the next action.
  property string notice: ""
  property bool busy: false
  // The error bar: refusals, watchdog verdicts, load failures. Sticky until the
  // next successful action or an explicit dismiss, because an error that clears
  // itself on the next refresh was never seen.
  property string lastError: ""

  // Freshness bookkeeping for the watchdog and the health dot.
  property double lastRefreshAt: 0
  property double lastEventAt: 0
  property bool niriAnswering: false
  property bool presetsRead: false

  // While a drag is in flight the model is frozen: a Repeater rebuild mid-drag
  // destroys the delegate under the pointer. The newest text queues and applies on
  // drop.
  property bool frozen: false
  property string queuedModelText: ""
  property string lastModelText: ""

  readonly property var desktops: (model && model.desktops) ? model.desktops : []
  readonly property var loose: (model && model.loose) ? model.loose : []
  // Per-display workspace sets, primary first, and the recovery area — the model's
  // multi-display dimension (wslayout.sh MODEL_JQ). `desktops` above stays the
  // primary set, which is also sets[0].desktops.
  readonly property var sets: (model && model.sets) ? model.sets : []
  readonly property var recovery: (model && model.recovery) ? model.recovery : []
  readonly property string focusedSet: (model && model.focusedSet) ? String(model.focusedSet) : ""

  function setOf(key) {
    for (var i = 0; i < sets.length; i++) {
      if (String(sets[i].key) === String(key))
        return sets[i];
    }
    return null;
  }

  // The qualified positional form the plugin's verbs read: "2" primary, "2@DP-2"
  // another display's set.
  function qualPos(position, setKey) {
    return String(position) + (setKey !== undefined && setKey !== null && String(setKey) !== "" ? "@" + String(setKey) : "");
  }
  readonly property var stats: (model && model.stats) ? model.stats : ({
      desktops: 0,
      lanes: 0,
      windows: 0,
      parked: 0
    })

  // How many strips the page will draw. Used to divide the available height between
  // them, so the map fills the window instead of sitting in a band at the top.
  readonly property int laneCount: {
    var n = loose.length;
    for (var i = 0; i < desktops.length; i++)
      n += (desktops[i].lanes || []).length;
    return n;
  }

  // ---- health (suite semantics: never a false green) ----

  function health(key) {
    if (key === "niri")
      return !ready ? "off" : (niriAnswering ? "ok" : "bad");
    if (key === "stream") {
      if (!ready)
        return "off";
      // The 10s poll keeps the window at most one interval stale, so a dead
      // stream degrades rather than fails.
      return (Date.now() - lastEventAt) < 30000 ? "ok" : "warn";
    }
    if (key === "presets")
      return presetsRead ? "ok" : "off";
    return "off";
  }

  function worstOf(a, b) {
    const rank = {
      "bad": 3,
      "warn": 2,
      "off": 1,
      "ok": 0
    };
    return rank[a] >= rank[b] ? a : b;
  }

  function worst() {
    return worstOf(health("niri"), worstOf(health("stream"), health("presets")));
  }

  // ---- reads ----

  // A refresh asked for while the reader runs must not be dropped: the tail of an
  // event burst is exactly the state worth showing, and dropping it left the map
  // stale until the safety poll. One pending flag reruns the reader on exit.
  property bool refreshPending: false
  property bool listPending: false

  function refresh() {
    if (reader.running)
      refreshPending = true;
    else
      reader.running = true;
  }

  function refreshPresets() {
    if (lister.running)
      listPending = true;
    else
      lister.running = true;
  }

  function applyModelText(text) {
    // Identical JSON is not reassigned: reassignment rebuilds every delegate, and
    // idle event bursts (focus flicker, title changes that do not move layout)
    // would otherwise churn the whole map.
    if (text === lastModelText) {
      lastRefreshAt = Date.now();
      return;
    }
    try {
      const parsed = JSON.parse(text);
      lastModelText = text;
      model = parsed;
      ready = true;
      niriAnswering = true;
      lastRefreshAt = Date.now();
    } catch (e) {
      // A half-written read is not worth blanking the window over; keep the last
      // good model and try again on the next tick.
    }
  }

  Process {
    id: reader
    command: ["wslayout", "show", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (root.frozen)
          root.queuedModelText = this.text;
        else
          root.applyModelText(this.text);
      }
    }
    onExited: (code, status) => {
      if (code !== 0) {
        root.niriAnswering = false;
        if (root.ready)
          root.lastError = "wslayout show exited " + code + " — is niri answering IPC?";
      }
      if (root.refreshPending) {
        root.refreshPending = false;
        reader.running = true;
      }
    }
  }

  Process {
    id: lister
    command: ["wslayout", "list", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.presets = JSON.parse(this.text);
          root.presetsRead = true;
        } catch (e) {}
      }
    }
    onExited: {
      if (root.listPending) {
        root.listPending = false;
        lister.running = true;
      }
    }
  }

  function setFrozen(on) {
    frozen = on;
    if (!on && queuedModelText !== "") {
      applyModelText(queuedModelText);
      queuedModelText = "";
    }
  }

  // ---- actions ----
  //
  // Two shapes. `run` is the plain CLI action (capture/restore/delete): stdout is
  // the notice, exit refreshes. `verb` is a desktops-plugin mutation through the
  // wslayout wrappers: the one-line answer is ok/busy/refused, busy retries twice
  // (a switch settles in ~250ms), refused lands in the error bar verbatim.

  Process {
    id: runner
    running: false
    stdout: StdioCollector {
      onStreamFinished: root.notice = this.text.trim()
    }
    stderr: StdioCollector {
      onStreamFinished: {
        const t = this.text.trim();
        if (t !== "")
          root.lastError = t;
      }
    }
    onExited: {
      root.busy = false;
      root.refresh();
      root.refreshPresets();
    }
  }

  function run(args) {
    if (busy)
      return;
    busy = true;
    notice = "";
    lastError = "";
    runner.command = ["wslayout"].concat(args);
    runner.running = true;
  }

  property var verbQueue: null
  property int verbTriesLeft: 0
  property string verbLabel: ""
  property string verbDoneMsg: ""

  Process {
    id: verbProc
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        const line = this.text.trim();
        if (line === "ok") {
          // A real sentence, composed by the caller who knows the names involved.
          // "move lane: done" told nobody anything.
          root.notice = root.verbDoneMsg;
          root.verbQueue = null;
        } else if (line === "busy" && root.verbTriesLeft > 0) {
          root.verbTriesLeft--;
          verbRetry.restart();
        } else {
          root.lastError = root.verbLabel + " — " + (line === "" ? "no answer from the niri-desktops plugin" : line);
          root.verbQueue = null;
          root.selectNewestOver = -1; // a refused create must not hijack selection later
        }
      }
    }
    onExited: {
      root.busy = false;
      // Two refreshes: one now, one after the plugin's settle window, so the map
      // shows the arrival, not the mid-flight state.
      root.refresh();
      settleRefresh.restart();
    }
  }

  Timer {
    id: verbRetry
    interval: 300
    repeat: false
    onTriggered: {
      if (root.verbQueue !== null) {
        root.busy = true;
        verbProc.command = root.verbQueue;
        verbProc.running = true;
      }
    }
  }

  Timer {
    id: settleRefresh
    interval: 700
    repeat: false
    onTriggered: root.refresh()
  }

  function verb(args, label, doneMsg) {
    verbCmd(["wslayout"].concat(args), label, doneMsg);
  }

  // The same ok/busy/refused machinery on an arbitrary command, for the one verb
  // that goes to the plugin directly instead of through wslayout.
  function verbCmd(cmd, label, doneMsg) {
    if (busy)
      return;
    busy = true;
    notice = "";
    lastError = "";
    verbLabel = label;
    verbDoneMsg = doneMsg || (label + " done");
    verbQueue = cmd;
    verbTriesLeft = 2;
    verbProc.command = verbQueue;
    verbProc.running = true;
  }

  // ---- the mutation surface the map uses ----
  // Callers pass the success sentence; they are the ones holding the names.

  function moveDesktop(from, to, setKey) {
    var a = ["desktop", "move", String(from), String(to)];
    if (setKey !== undefined && setKey !== null && String(setKey) !== "")
      a = a.concat(["--display", String(setKey)]);
    verb(a, "reorder workspaces", "Workspaces reordered — position " + from + " is now position " + to);
  }

  // The cross-display move: the workspace lands at the END of the target display's
  // strip (the plugin's moveDesktopTo explains why). Straight to the plugin — it
  // answers the same ok/busy/refused contract the wslayout verbs speak. "primary"
  // because the IPC transport cannot carry an empty argument.
  function moveDesktopTo(position, setKey, display, doneMsg) {
    verbCmd(["noctalia-shell", "ipc", "call", "plugin:sc-niri-desktops", "moveDesktopTo", qualPos(position, setKey), String(display) === "" ? "primary" : String(display)], "move workspace", doneMsg || "Workspace moved — it landed at the end of its new display's list");
  }

  function reorderLanes(desktop, names, setKey) {
    var a = ["lane", "order"];
    if (setKey !== undefined && setKey !== null && String(setKey) !== "")
      a = a.concat(["--display", String(setKey)]);
    a = a.concat([String(desktop)]).concat(names.map(n => String(n)));
    verb(a, "reorder lanes", "Lanes reordered");
  }

  function moveLane(name, desktop, position, doneMsg, setKey) {
    var a = ["lane", "move", String(name), String(desktop)];
    if (position !== undefined && position !== null && position > 0)
      a = a.concat(["--position", String(position)]);
    if (setKey !== undefined && setKey !== null && String(setKey) !== "")
      a = a.concat(["--display", String(setKey)]);
    verb(a, "move lane", doneMsg || "Lane moved");
  }

  function sendWindow(id, desktop, doneMsg, setKey) {
    var a = ["window", "send", String(id), String(desktop)];
    if (setKey !== undefined && setKey !== null && String(setKey) !== "")
      a = a.concat(["--display", String(setKey)]);
    verb(a, "move window", doneMsg || "Window sent");
  }

  function newLaneFor(id, doneMsg) {
    verb(["window", "newlane", String(id)], "new lane", doneMsg || "New lane made");
  }

  // Background workspace creation ("+ New workspace", empty or seeded by a drop). The
  // section's nav selects the newborn page once the model shows MORE workspaces than
  // there were at dispatch — selecting on the first refresh would pick the old last one.
  property int selectNewestOver: -1

  function createDesktop(kind, ref, doneMsg, setKey) {
    const secondary = setKey !== undefined && setKey !== null && String(setKey) !== "";
    // Newborn-page selection is keyed to the primary count; a secondary create
    // refreshes into its own section without hijacking the shown page.
    selectNewestOver = secondary ? -1 : desktops.length;
    var a = ["desktop", "new"].concat(kind === "window" ? ["--for-window", String(ref)] : (kind === "lane" ? ["--with-workspace", String(ref)] : []));
    if (secondary)
      a = a.concat(["--display", String(setKey)]);
    verb(a, "new workspace", doneMsg || "Workspace created");
  }

  // ---- the recovery area (retired sets of offline displays) ----

  function recoverRestoreAll(recKey, toOutput, doneMsg) {
    var a = ["recover", "restore", String(recKey)];
    if (toOutput !== undefined && toOutput !== null && String(toOutput) !== "")
      a = a.concat(["--to", String(toOutput)]);
    verb(a, "restore workspaces", doneMsg || "Workspaces restored");
  }

  function recoverWorkspace(recKey, label, toDisplay, doneMsg) {
    var a = ["recover", "workspace", String(recKey), String(label)];
    if (toDisplay !== undefined && toDisplay !== null && String(toDisplay) !== "")
      a = a.concat(["--to", String(toDisplay)]);
    verb(a, "recover workspace", doneMsg || "Workspace recovered");
  }

  function closeWorkspaceByName(name, doneMsg) {
    verb(["lane", "close", String(name)], "close lane", doneMsg || "Lane closed");
  }

  // The desktop-close cascade is gesture-grade plugin machinery (asks windows to
  // close, switches off the active one, removes when empty) and answers nothing;
  // the live map is the progress display.
  function closeDesktop(position, doneMsg, setKey) {
    Quickshell.execDetached(["noctalia-shell", "ipc", "call", "plugin:sc-niri-desktops", "closeDesktop", qualPos(position, setKey)]);
    notice = doneMsg || "Asked the workspace's windows to close";
    settleRefresh.restart();
  }

  function captureDesktop(name, label) {
    run(["capture", name, "--desktop", String(label)]);
  }

  // Bookkeeping-free move: an existing NAMED lane is a stable niri reference, so
  // this goes straight to niri exactly as a keybind would. Unnamed lanes are
  // transient (the plugin names occupied ones within a pass) and are refused here
  // rather than addressed by an index that resolves on the wrong monitor.
  Process {
    id: rawMover
    running: false
    onExited: {
      root.refresh();
      settleRefresh.restart();
    }
  }

  function moveWindowToLane(id, laneName) {
    if (!laneName || laneName === "") {
      lastError = "move window — that lane is still settling, try again in a second";
      return;
    }
    rawMover.command = ["niri", "msg", "action", "move-window-to-workspace", "--window-id", String(id), "--focus", "false", String(laneName)];
    rawMover.running = true;
  }

  // ---- presets ----

  function capture(name, scope) {
    // scope: "" for the active workspace, "all", or a workspace label.
    var a = ["capture", name];
    if (scope === "all")
      a.push("--all");
    else if (scope && scope !== "")
      a = a.concat(["--desktop", scope]);
    run(a);
  }

  function restore(name) {
    run(["restore", name]);
  }

  function restorePlace(name) {
    run(["restore", name, "--no-spawn"]);
  }

  function remove(name) {
    run(["delete", name]);
  }

  // The preview: `restore --plan` JSON into the plan modal. Its own process so a
  // slow plan read never blocks an action.
  property string planName: ""

  Process {
    id: planner
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          Modals.plan(root.planName, JSON.parse(this.text));
        } catch (e) {
          root.lastError = "preview — could not read the plan";
        }
      }
    }
  }

  function plan(name) {
    planName = name;
    planner.command = ["wslayout", "restore", name, "--plan"];
    planner.running = true;
  }

  // ---- one-shot conveniences ----

  Process {
    id: focuser
    running: false
  }

  function focusWindow(id) {
    focuser.command = ["niri", "msg", "action", "focus-window", "--id", String(id)];
    focuser.running = true;
  }

  Process {
    id: focusWs
    running: false
  }

  function focusLane(ref) {
    focusWs.command = ["niri", "msg", "action", "focus-workspace", String(ref)];
    focusWs.running = true;
  }

  // Switching workspaces is the plugin's own verb (void, keybind-shaped); detached
  // fire-and-forget plus a settle refresh.
  function switchToDesktop(position, setKey) {
    Quickshell.execDetached(["noctalia-shell", "ipc", "call", "plugin:sc-niri-desktops", "switchTo", qualPos(position, setKey)]);
    settleRefresh.restart();
  }

  // Renaming a WORKSPACE goes through the workspaces plugin, never `niri msg`: workspace
  // names are that plugin's own state, not a compositor property, and it owns the
  // bookkeeping. `position` is the 1-based index the plugin's IPC expects, carried
  // in the model so nothing here guesses it. The name is URI-encoded because the
  // ipc transport splits an argument on spaces; the plugin decodes.
  Process {
    id: renamer
    running: false
    onExited: root.refresh()
  }

  function renameDesktop(position, name, setKey) {
    if (position === null || position === undefined)
      return;
    renamer.command = ["noctalia-shell", "ipc", "call", "plugin:sc-niri-desktops", "renameDesktop", qualPos(position, setKey), encodeURIComponent(String(name))];
    renamer.running = true;
  }

  // ---- refresh triggers (all gated on started: nothing runs before start()) ----

  Timer {
    id: debounce
    interval: 150
    repeat: false
    onTriggered: root.refresh()
  }

  // Layout events arrive in bursts (every move fires several), so collapse them.
  // Raised by the safety timer's first tick after start(), never before.
  Process {
    id: events
    running: false
    command: ["sh", "-c", "exec niri msg event-stream"]
    stdout: SplitParser {
      onRead: () => {
        root.lastEventAt = Date.now();
        debounce.restart();
      }
    }
  }

  // The safety net: niri kicks slow event-stream readers, and a kicked stream
  // otherwise leaves the map frozen at its last burst. Also the watchdog: when
  // even polled refreshes stop landing, say so instead of showing a stale map
  // with a green dot. triggeredOnStart makes the first tick after start() the
  // initial load and the stream raiser.
  Timer {
    interval: 10000
    repeat: true
    running: root.started
    triggeredOnStart: true
    onTriggered: {
      if (!events.running)
        events.running = true;
      root.refresh();
      if (root.ready && root.lastRefreshAt > 0 && (Date.now() - root.lastRefreshAt) > 30000)
        root.lastError = "the layout has not refreshed in " + Math.round((Date.now() - root.lastRefreshAt) / 1000) + "s — niri may not be answering";
    }
  }

  // Presets change rarely and only through this window or the CLI; a slow tick
  // catches edits made in a terminal.
  Timer {
    interval: 30000
    repeat: true
    running: root.started
    triggeredOnStart: true
    onTriggered: root.refreshPresets()
  }
}
