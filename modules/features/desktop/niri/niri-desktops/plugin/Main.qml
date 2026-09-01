// niri-desktops: macOS-Spaces-style workspaces for niri with HARD isolation. niri's
// overview, Mod+Page_Up/Down, and the lane strip are all strictly per-output, so
// hiding is real: the physical monitor only ever holds the ACTIVE workspace's lanes, and
// every other workspace's lanes are parked on the invisible parking output ("DP-1", an
// unused connector on the render GPU forced connected by niri-desktops.nix, positioned
// out of pointer reach in config.kdl).
//
// Model:
// - An anchor is a lane named "desk:<label>", created at runtime and never declared
//   in config.kdl (a declared one resurrects on every config reload, which makes removing
//   a workspace impossible). Anchors are pure markers and the single source of truth for
//   which workspaces exist: they live permanently on the parking output. Labels are kept
//   exactly "1".."N" in strip order — position IS the label, because the digit chords
//   address workspaces positionally while the pills paint the label — so a removal renames
//   every anchor and lane above the gap down by one (removeDesktop), a create always
//   appends at the end (addDesktop), and a reorder rotates the labels between the two
//   positions through the temp label "mv" (moveDesktop, driven by the Workspace Layout
//   window over IPC).
// - Workspaces and their lanes are REBUILT EMPTY at every niri start
//   (restoreForFreshSession): a restart cannot bring a window back, but it can bring back
//   the shape those windows lived in, which is the scaffolding to refill. Nothing inside a
//   workspace is restored and nothing is respawned. A lane put back this way is marked
//   scaffold and is exempt from the empty-lane culls until it first holds a window.
// - A lane holds content (it is what niri itself calls a workspace). Lanes of the
//   active workspace sit on the real output
//   unnamed-or-named as the user left them; when parked they are named "desk:<label>·k"
//   so they can be referenced across outputs by name (index references only resolve on
//   the focused monitor). Foreign-named lanes (e.g. "thunderbird") keep their name and
//   their workspace membership is remembered in plugin settings.
// - Switching = bring the target workspace's parked lanes over, focus its last-focused
//   lane, then park the current workspace's lanes. All moves reference lanes by name,
//   so focus never has to visit the parking output.
//
// A reconciler runs on every lane change: it parks stray anchors (session start),
// names unnamed occupied lanes into the active workspace, pulls focus back if it ever
// lands on the parking output (niri can move focus there on output hotplug), and
// persists active workspace / per-workspace focus memory in plugin settings so a Noctalia
// restart loses nothing. If the parking output is missing (connector not forced),
// everything degrades to soft mode: all lanes visible, switching just focuses the anchor.
//
// EVERY ONLINE REAL DISPLAY carries its own workspace set. The primary set keeps the
// bare names and top-level settings above; another display's set namespaces its
// anchors "desk:<label>@<connector>" and records itself under settings.displays. All
// sets share the one parking output. The Mod+Alt chords act on the set of the display
// holding the keyboard; a display offline past a grace window retires its set to the
// RECOVERY AREA (names rewritten to "desk:<label>@<key>~<gen>", records moved to
// settings.recovery), restored manually by restoreSet / recoverWorkspace. A set with
// zero windows never retires — it stays parked and reattaches on reconnect. Contract:
// the offline-sets block above the shelf section.
//
// A LOST-MONITOR SHELF rides the overview strip as a second pill row: lanes of a
// disconnected external monitor that belong to NO set are adopted the pass they
// evacuate — named "lost:<output>·k", parked, recorded in settings.lostFrom. Click
// restores a group to its returned monitor; dragging it onto a workspace pill merges its
// lanes into that workspace. Contract and reasoning: the shelf block above reconcile().
//
// Two surfaces ride the niri overview (CompositorService.overviewActive): the WORKSPACE
// strip, a clickable pill row under the top bar, and the LANE labels, an "<index> -
// <name>" pill above each lane niri draws. The labels are placed with a transcription
// of niri's own overview layout math — see the overviewZoom block for the formula and
// what a niri bump can break. IPC (config.kdl keybinds): plugin:sc-niri-desktops
// switchTo/next/prev/moveWindowTo.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Niri
import qs.Commons
import qs.Services.Compositor
import qs.Services.UI
import qs.Widgets

Item {
  id: root
  property var pluginApi: null

  // Must match my.desktop.niri.parkingOutput (niri.nix) and DesktopWindowsProvider.qml.
  readonly property string parkOutput: "DP-1"
  // The Sunshine streamed output (config.kdl, sunshine.nix): the dummy plug behind the
  // DP-to-HDMI adapter on DP-2 (the 5080's HDMI port belongs to the TV). Never the
  // "real" output: readModel() picks realName from the focused lane, and a
  // Moonlight session focusing the stream output must not flip the plugin's notion of
  // where the session lives, or the healing passes would start migrating lanes onto
  // the invisible stream display. Lanes on the stream output belong to neither
  // strip; the healing and workspace machinery ignore them - the quick switcher is the
  // exception, walking them as an output page (its map draws on that screen too, and
  // its grab follows the focused output there).
  readonly property string streamOutput: "DP-2"
  // The session display, pinned by exact name like the two outputs above (the
  // house rule: exact-name matching, never heuristics, for anything an invisible
  // or secondary output could fool). readModel used to pick the session strip by
  // FOLLOWING FOCUS, so a click on the TV made every healing pass treat the TV as
  // the session strip and mint desk:* plumbing there — the cross-output stray
  // faucet the reconciler now mops up after. Must match the primary monitor
  // config.kdl pins at 0,0.
  readonly property string sessionOutput: "DP-3"
  // The screen holding the user's session, for single-instance surfaces that must
  // sit where the keyboard is: an exclusive-grab layer only receives keys on the
  // focused output, and "first screen that is not the parking output" started
  // answering the stream output once the TV brought the machine to four outputs — the rename
  // capture then holds its grab on the headless stream display and typing goes
  // nowhere. Tracked from readModel's realName by reconcile; the
  // fallback keeps park and stream out until the first model lands.
  property string realOutputName: ""
  readonly property var sessionScreen: Quickshell.screens.find(s => s.name === realOutputName)
      ?? (Quickshell.screens.filter(s => s.name !== parkOutput && s.name !== streamOutput)[0] ?? null)

  readonly property string anchorPrefix: "desk:"
  readonly property string laneSep: "·" // middot, separates label and lane number

  // Pills, recomputed by reconcile(): [{label, name, count, urgent}]. These are the
  // PRIMARY set's pills — the legacy mirrors the bar capsule and strip were built on.
  property var desktops: []
  property int activeIndex: -1
  // Every managed set's row, primary first: [{key, output, title, online, pills,
  // activeIndex, activeLabel, activePillText}]. deskRows[0] mirrors the legacy
  // properties above; the other entries are the additional displays' sets.
  property var deskRows: []
  // The set owning the display that holds keyboard focus ("" = primary). The ladder
  // keeps the invisible outputs out: focus on the parking output or on the parked
  // stream output resolves to the primary set.
  property string focusedSetKey: ""
  // The active workspace, in the three forms its surfaces need: the name alone for the
  // rename editor's seed and for prose, the anchor label because the bar capsule paints
  // the index outside the editable part, and the composed pill text the capsule shows at
  // rest. Composed here rather than in BarWidget so the bar and the overview strip
  // cannot drift into two spellings of the same workspace.
  property string activeName: ""
  property string activeDeskLabel: ""
  property string activePillText: ""

  // The vacant resting tone, shared by every capsule surface that speaks the tone map
  // (the bar's WorkspacePill reads it through the plugin instance, the overview strip
  // and lane labels read it here). Qt.lighter of mOutline rather than mOutline itself:
  // plain mOutline sat too close to the occupied capsuleColor to tell apart at a
  // glance, and the next scheme step up (mTertiary) is light enough to need dark
  // text. At 1.15 the fill measures 4.7:1 under the shared mOnSurface white text.
  readonly property color vacantTone: Qt.lighter(Color.mOutline, 1.15)

  // Linear RGBA blend, the same interpolation ColorAnimation performs, exposed as a
  // function so a painted color can depend on two SEPARATELY animated inputs without a
  // Behavior of its own. A Behavior on the painted color would re-couple them: whichever
  // input moved, the whole result would ease at that one Behavior's duration, which is
  // exactly the coupling the lane pill's hover wash was stuck in. Callers pass a 0..1
  // mix factor; the ends are short-circuited so a resting surface returns its own tone
  // object untouched rather than a reconstructed copy of it.
  function blendTone(a, b, t) {
    if (t <= 0)
      return a;
    if (t >= 1)
      return b;
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
  }


  // Desktop-switch toast: a transient OSD-style pill with the target workspace's name.
  // The swap itself is instant (a full-screen fade was tried first and felt heavy).
  // Suppressed while the overview is open: the switcher strip already shows the move.
  // Switch names ONLY: the quit-chord confirmation deliberately does NOT ride this
  // pill; it goes to real notifications (see quitNotify) — no toasts for quit
  // operations.
  property string toastName: ""
  // Which set the toast's switch happened on, so the toast can show on that set's
  // screen instead of every screen.
  property string toastSetKey: ""

  Timer {
    id: toastTimer
    interval: 950
    repeat: false
  }

  // Middle-click close in progress: workspace label whose windows were asked to close.
  property string pendingClose: ""

  // True while a switch's action batch is in flight; the reconciler stays out of the
  // way until the settle timer clears it (our model snapshots lag behind niri).
  property bool switching: false

  // Where the last accepted switch request is taking each set, in flight or queued,
  // and absent once the reconciler confirms arrival. Two things depend on it.
  //
  // A switch asked for while one is already in flight must never be dropped: the
  // settle window is ~400ms, so each dropped request makes Tab cycling go deaf for most
  // of a second per hop — the whole "switching workspaces lags" complaint. It is queued
  // now and applied the moment the runner settles.
  //
  // And step() counts from HERE rather than the row's activeIndex, because that only
  // moves when the debounced reconciler catches up: counting from it made every Tab in
  // a burst compute the same neighbour, so three presses moved one workspace.
  property var setIntents: ({})
  property var queuedSwitch: null // {key, index} | null — one queued hop, like the old single slot

  function intentOf(key) {
    return Object.prototype.hasOwnProperty.call(setIntents, key) ? setIntents[key] : -1;
  }

  function setIntent(key, i) {
    setIntents[key] = i;
  }

  function clearIntent(key) {
    delete setIntents[key];
  }

  function rowOf(key) {
    for (var i = 0; i < deskRows.length; i++) {
      if (deskRows[i].key === key)
        return deskRows[i];
    }
    return null;
  }

  function drainPendingSwitch() {
    if (queuedSwitch === null)
      return;
    const q = queuedSwitch;
    queuedSwitch = null;
    // A set that vanished (its display retired) while the hop was queued drops it.
    const qRow = rowOf(q.key);
    if (qRow === null)
      return;
    switchToIndex(q.index, q.key);
  }

  // Serial action runner. Niri.dispatch fires each action over its own IPC connection
  // and niri may process concurrent connections out of order (observed live: parked
  // lanes arriving interleaved, a focus action racing ahead of the parks and dragging
  // focus onto the hidden output). Every multi-step operation therefore executes as ONE
  // shell chain: strictly sequential, each action applied before the next is sent. A
  // failed action does not stop the chain (the reconciler heals partial application),
  // but it fails the batch and says which action niri rejected, with niri's own error.
  // The exit status and child stderr must both be read, and rc alone is not enough:
  // niri answers rc 0 for an action whose reference does not resolve, which is how a
  // recreate loop can run identical no-op batches several times a second with nothing
  // to see. Exit status catches the loud failures; the repeat guard below catches
  // that silent class.
  property bool runnerBusy: false

  // Two independent stuck signals, either of which pauses the runner. Both reset when
  // a lane event arrives: the model moved, so the next attempt starts from fresh
  // evidence, and the liveness poll below guarantees that is at most one interval away.
  //
  // failStreak counts batches whose shell exited nonzero — a malformed action (rc 2),
  // niri unreachable, the socket gone. But an action whose --reference does not resolve
  // is rc 0 and prints NOTHING (verified against niri live: bad reference, bad index —
  // silent no-ops), so exit status alone can never catch the observed runaway.
  //
  // repeatStreak is what catches it: the SAME batch issued back-to-back with no model
  // movement in between. A batch that worked changes the model, which fires an event,
  // which resets the streak — so identical-batch repetition without events IS the
  // definition of acting on a model the compositor no longer feeds (the desk:2 recreate
  // loop: one identical no-op batch at ~8Hz for 22 minutes, 4381 in the day).
  property int runnerFailStreak: 0
  readonly property int runnerFailLimit: 4
  property string runnerLastBatch: ""
  property int runnerRepeatStreak: 0
  // Healthy operation reaches real repeat streaks: the post-switch heal was measured
  // at 5 identical batches while the model lagged a multi-move burst. 10 keeps margin
  // over that while still pausing a genuine runaway inside ~1.5s.
  readonly property int runnerRepeatLimit: 10
  readonly property bool runnerPaused: runnerFailStreak >= runnerFailLimit || runnerRepeatStreak >= runnerRepeatLimit

  onRunnerPausedChanged: {
    if (runnerPaused) {
      Logger.w("NiriDesktops", "runner paused (fail streak " + runnerFailStreak + ", repeat streak " + runnerRepeatStreak + ")");
      ToastService.showWarning("niri commands not landing (niri-desktops)",
                               "Pausing until the workspace model moves. If the chip stays up, restart the shell: systemctl --user restart noctalia-shell.",
                               8000);
    } else {
      Logger.i("NiriDesktops", "runner resumed");
    }
  }

  Process {
    id: actionRunner
    running: false
    stdout: SplitParser {
      onRead: line => Logger.w("NiriDesktops", String(line).trim())
    }
    onExited: (exitCode, exitStatus) => {
      root.runnerBusy = false;
      if (exitCode === 0)
        root.runnerFailStreak = 0;
      else {
        root.runnerFailStreak++;
        Logger.w("NiriDesktops", "batch failed rc " + exitCode + ", streak " + root.runnerFailStreak);
      }
      // A relabel chain that lost an action may have left the temp label or a
      // half-rotated strip behind, and the reconciler cannot repair names it does
      // not mint — so this one failure class is announced instead of only logged.
      if (root.relabelInFlight) {
        root.relabelInFlight = false;
        // "change", not "reorder": moveDesktopTo runs relabel chains too.
        if (exitCode !== 0)
          ToastService.showWarning("Workspace change incomplete",
                                   "niri rejected part of the rename chain, compare the pills against niri msg -j workspaces.",
                                   8000);
      }
      // A batch just changed reality, so ask for the model instead of waiting for the
      // event stream: heavy batches are exactly what gets that stream KICKED (niri
      // drops slow readers - observed at 21:48:31 on the very batch that parked five
      // lanes), and a reconcile against the pre-batch model right after a mutation is
      // where every resurrection race lives.
      Niri.refreshWorkspaces();
      Niri.refreshWindows();
      if (root.switching)
        settleTimer.restart();
      else
        root.drainPendingSwitch();
      root.reconcileSoon();
    }
  }

  function shq(s) {
    return "'" + String(s).replace(/'/g, "'\\''") + "'";
  }

  function runSerial(cmds) {
    if (cmds.length === 0 || runnerBusy)
      return false;
    if (runnerPaused)
      return false;
    const batchStr = cmds.map(c => c.join(" ")).join(" | ");
    if (batchStr === runnerLastBatch)
      runnerRepeatStreak++;
    else {
      runnerLastBatch = batchStr;
      runnerRepeatStreak = 1;
    }
    runnerBusy = true;
    Logger.i("NiriDesktops", "batch: " + batchStr);
    // Per action: niri's stdout is noise (discarded), its stderr is the evidence -
    // captured and re-emitted as one stdout line the SplitParser above hands to the
    // logger. `2>&1 >/dev/null` inside $() keeps stderr and drops stdout.
    const script = "rc=0\n" + cmds.map(c => {
      const cmd = "niri msg action " + c.map(a => root.shq(a)).join(" ");
      return "out=$(" + cmd + " 2>&1 >/dev/null) || { echo " + root.shq("rejected: " + c.join(" ") + " ::") + " \"$out\" ; rc=1 ; }";
    }).join("\n") + "\nexit $rc";
    actionRunner.command = ["sh", "-c", script];
    actionRunner.running = true;
    return true;
  }

  // Guards the reconciler's WRITE side at startup: Noctalia populates the lane
  // model asynchronously after the plugin loads, and dispatching fixes against a
  // half-built model can misclassify lanes (observed once: an empty lane culled and
  // focus shifted right after a shell restart). Pills render immediately; compositor
  // fixes wait out the grace period.
  property bool startupGraceOver: false

  Timer {
    id: startupGraceTimer
    interval: 2500
    repeat: false
    running: true
    onTriggered: {
      root.startupGraceOver = true;
      root.reconcileSoon();
    }
  }

  Component.onCompleted: reconcileSoon()

  // Model liveness poll. niri disconnects an event-stream client that reads too slowly
  // (observed live under TV-hotplug load) and the C++ Niri module never
  // reconnects, so CompositorService freezes for the rest of the shell's life: stuck
  // bar highlight, and a reconciler acting on a dead model (the desk:2 recreate loop).
  // The stream cannot be revived from QML, but the refresh methods query niri over
  // fresh one-shot connections and feed the SAME central model every consumer reads,
  // so this keeps the whole shell at most one interval stale. With a healthy stream
  // it is an idempotent no-op refresh.
  Timer {
    interval: 10000
    repeat: true
    running: true
    onTriggered: {
      Niri.refreshWorkspaces();
      Niri.refreshWindows();
    }
  }

  Connections {
    target: CompositorService
    function onWorkspaceChanged() {
      // Undebounced on purpose: the overview labels ride niri's own switch animation,
      // and the reconciler's 120ms settle would show as the labels lagging the lanes.
      root.refreshLaneStrip();
      // The model moved: whatever the stuck batches were fighting, the next attempt
      // starts from fresh evidence, so both stuck signals reset here.
      root.runnerFailStreak = 0;
      root.runnerRepeatStreak = 0;
      root.runnerLastBatch = "";
      root.reconcileSoon();
    }
    function onOverviewActiveChanged() {
      if (CompositorService.overviewActive)
        root.refreshLaneStrip();
    }
  }

  // Debounce: lane events arrive in bursts (every move fires one).
  Timer {
    id: reconcileTimer
    interval: 120
    repeat: false
    onTriggered: root.reconcile()
  }

  function reconcileSoon() {
    reconcileTimer.restart();
  }

  // Quiet window after a batch: the runner exits once niri has ACCEPTED every action, but
  // CompositorService's model trails by an event round trip, and reconciling against the
  // stale half would fight the switch that just landed. This is dead time on the critical
  // path - `switching` also gates the NEXT switch, so it is paid per step when cycling
  // workspaces, not once. Measured end to end: a switch dispatches at ~80ms, niri's last
  // layout event lands ~100ms later, so the model is current well inside 150ms. At 400ms
  // repeated switching ran at ~500ms/step; at 150 it runs at ~250.
  Timer {
    id: settleTimer
    interval: 150
    repeat: false
    onTriggered: {
      root.switching = false;
      root.reconcile();
      // A hidden window chosen in the switcher: its workspace is on-screen now, so the
      // deferred focus can land where a pre-switch focus could not.
      if (root.pendingFocusWindowId !== -1) {
        Niri.dispatch(["focus-window", "--id", String(root.pendingFocusWindowId)]);
        root.pendingFocusWindowId = -1;
      }
      root.drainPendingSwitch();
    }
  }

  // Persisted state (settings.json survives shell restarts AND niri restarts): which
  // workspace is active, last-focused lane name per workspace, foreign lane membership,
  // per-workspace lane order, and the scaffold set (lanes rebuilt empty at session start).
  // Saved debounced; these are tiny. The whole of it is what restoreForFreshSession
  // rebuilds a session's shape from, so nothing here is session-scoped any more.
  Timer {
    id: saveTimer
    interval: 800
    repeat: false
    onTriggered: {
      if (root.pluginApi)
        root.pluginApi.saveSettings();
    }
  }

  function cfg() {
    return pluginApi ? pluginApi.pluginSettings : ({});
  }

  function persist(key, value) {
    if (!pluginApi)
      return;
    pluginApi.pluginSettings[key] = value;
    saveTimer.restart();
  }

  // ---------- name helpers ----------

  // The desk-name codec. One namespace, four shapes:
  //   desk:2            anchor, primary set
  //   desk:2·3          lane 3 of primary workspace 2
  //   desk:2@DP-2       anchor, workspace 2 of the DP-2 display's own set
  //   desk:2@DP-2~1·3   the same lane RETIRED to recovery generation 1
  // parseDesk returns {label, key, gen, k} or null: key "" = the primary set, gen
  // null = live (non-null marks a retired recovery set), k null = anchor. User names
  // can never collide with the namespace: both rename doors refuse any name starting
  // with the desk: prefix, so everything after it is ours to parse. Connector names
  // contain none of the three separators.
  function parseDesk(name) {
    if (!name || !name.startsWith(anchorPrefix))
      return null;
    const body = name.slice(anchorPrefix.length);
    const sep = body.indexOf(laneSep);
    const head = sep === -1 ? body : body.slice(0, sep);
    const k = sep === -1 ? null : body.slice(sep + 1);
    const at = head.indexOf("@");
    var key = "";
    var gen = null;
    if (at !== -1) {
      const keyPart = head.slice(at + 1);
      const tilde = keyPart.indexOf("~");
      key = tilde === -1 ? keyPart : keyPart.slice(0, tilde);
      if (tilde !== -1)
        gen = keyPart.slice(tilde + 1);
    }
    return {
      "label": at === -1 ? head : head.slice(0, at),
      "key": key,
      "gen": gen,
      "k": k
    };
  }

  function composeDesk(label, key, gen, k) {
    var head = label;
    if (key !== undefined && key !== "")
      head += "@" + key + (gen !== undefined && gen !== null ? "~" + gen : "");
    return anchorPrefix + head + (k === undefined || k === null ? "" : laneSep + k);
  }

  // The IPC/settings addressing form: "2" for the primary set, "2@DP-2" otherwise.
  function qualLabel(label, key) {
    return (key === undefined || key === "") ? label : label + "@" + key;
  }

  function parseQual(str) {
    const at = (str || "").indexOf("@");
    return at === -1 ? {
      "label": str || "",
      "key": ""
    } : {
      "label": str.slice(0, at),
      "key": str.slice(at + 1)
    };
  }

  // Namespace-wide predicates, for guards that mean "is this plugin plumbing at all"
  // — every set and retired generation included. The label-returning helpers below
  // stay deliberately primary-only, so a primary path that was never audited for
  // sets ignores other sets' plumbing instead of misreading a composite label from it.
  function isDeskName(name) {
    return parseDesk(name) !== null;
  }

  function isDeskAnchor(name) {
    const d = parseDesk(name);
    return d !== null && d.k === null;
  }

  function isDeskLane(name) {
    const d = parseDesk(name);
    return d !== null && d.k !== null;
  }

  // "desk:2" -> anchor of PRIMARY workspace "2"; "desk:2·3" -> lane of primary "2";
  // any other set's name, or a retired one, -> null, like any foreign name.
  function anchorLabel(name) {
    const d = parseDesk(name);
    return (d !== null && d.k === null && d.key === "" && d.gen === null) ? d.label : null;
  }

  function laneLabel(name) {
    const d = parseDesk(name);
    return (d !== null && d.k !== null && d.key === "" && d.gen === null) ? d.label : null;
  }

  // Set-scoped twins: the label only when the name belongs to set `key` and is live.
  function anchorLabelIn(name, key) {
    const d = parseDesk(name);
    return (d !== null && d.k === null && d.key === key && d.gen === null) ? d.label : null;
  }

  function laneLabelIn(name, key) {
    const d = parseDesk(name);
    return (d !== null && d.k !== null && d.key === key && d.gen === null) ? d.label : null;
  }

  // What a lane pill in the stock Lane widget should show as its name. Every desk:*
  // shape (any set, retired included) is this plugin's plumbing, never something the
  // user typed, so they map to "" and the pill falls back to its bare index; anything
  // else is a user name. Read by the patched WorkspacePill (noctalia-lane-rename/).
  function laneDisplayName(wsName) {
    if (!wsName)
      return "";
    if (isDeskName(wsName))
      return "";
    return wsName;
  }

  // A lane's pill text, "index - name", with the bare index standing alone while the
  // lane is unnamed (a lane has no default name the way a workspace has "Workspace").
  // The overview delegate and the quit prompts both read this, so a notification names
  // a lane in exactly the characters its pill is showing. Takes the RESOLVED display
  // name, so callers holding a raw niri name pass it through laneDisplayName first.
  function laneLabelText(idx, display) {
    return display === "" ? String(idx) : String(idx) + " - " + display;
  }

  // Names allocated in the current batch but not yet visible in the model.
  property var pendingNames: []

  // Collision-proof lane naming: derive the next number from the names that actually
  // exist (both outputs plus in-flight allocations), so nothing depends on persisted
  // counters and a settings loss can never mint a duplicate (niri rejects duplicates).
  // The key argument scopes the mint to one set; omitted = primary. Retired lanes
  // never collide with live mints — the ~gen is part of the name.
  function freshLaneName(m, label, key) {
    const kk = key === undefined ? "" : key;
    var maxK = 0;
    // Every output, not just real+park: a lane of this label stranded elsewhere
    // still owns its k, and minting that k again makes niri reject the rename
    // mid-batch with the rest of the chain still running.
    const scan = m.all;
    for (var i = 0; i < scan.length; i++) {
      if (laneLabelIn(scan[i].name, kk) === label) {
        const k = parseInt(parseDesk(scan[i].name).k, 10);
        if (!isNaN(k) && k > maxK)
          maxK = k;
      }
    }
    for (var p = 0; p < pendingNames.length; p++) {
      if (laneLabelIn(pendingNames[p], kk) === label) {
        const kp = parseInt(parseDesk(pendingNames[p]).k, 10);
        if (!isNaN(kp) && kp > maxK)
          maxK = kp;
      }
    }
    const name = composeDesk(label, kk, null, maxK + 1);
    pendingNames.push(name);
    return name;
  }

  // ---------- model snapshot ----------

  // Snapshot of CompositorService.workspaces split into the real and parking strips,
  // each sorted by idx. realName is the output holding the user's session.
  function readModel() {
    const model = CompositorService.workspaces;
    var all = [];
    for (var i = 0; i < model.count; i++) {
      const ws = model.get(i);
      all.push({
                 "id": ws.id,
                 "idx": ws.idx,
                 "name": ws.name || "",
                 "output": ws.output,
                 "isFocused": ws.isFocused,
                 // Active on its own output, which is what niri's overview scrolls to;
                 // isFocused is global and only agrees while that output has focus.
                 "isActive": ws.isActive,
                 "isUrgent": ws.isUrgent,
                 "isOccupied": ws.isOccupied
               });
    }
    var realName = null;
    // The pinned session display wins whenever it has workspaces at all; the
    // focus-following and first-real fallbacks only exist for the day it is
    // unplugged. See the sessionOutput property for what focus-following cost.
    for (var q = 0; q < all.length; q++) {
      if (all[q].output === sessionOutput) {
        realName = sessionOutput;
        break;
      }
    }
    if (realName === null) {
      for (var r = 0; r < all.length; r++) {
        if (all[r].output !== parkOutput && all[r].output !== streamOutput && all[r].isFocused) {
          realName = all[r].output;
          break;
        }
      }
    }
    if (realName === null) {
      for (var s = 0; s < all.length; s++) {
        if (all[s].output !== parkOutput && all[s].output !== streamOutput) {
          realName = all[s].output;
          break;
        }
      }
    }
    var real = all.filter(w => w.output === realName);
    var park = all.filter(w => w.output === parkOutput);
    real.sort((a, b) => a.idx - b.idx);
    park.sort((a, b) => a.idx - b.idx);
    var focused = null;
    for (var f = 0; f < all.length; f++) {
      if (all[f].isFocused)
        focused = all[f];
    }
    // The managed-display map. Every present output is a candidate for its own
    // workspace set except the parking output (never a display) and the stream
    // output while it sits parked out of the visible plane (no viewer = offline).
    // The primary set keeps the internal key "" so its names and settings stay
    // exactly what they always were; every other key IS the connector name.
    var outputsPresent = ({});
    for (var op = 0; op < all.length; op++)
      outputsPresent[all[op].output] = true;
    var managedKeys = [""];
    var strips = ({});
    strips[""] = real;
    var otherKeys = [];
    for (var ok in outputsPresent) {
      if (!Object.prototype.hasOwnProperty.call(outputsPresent, ok))
        continue;
      if (ok === realName || ok === parkOutput)
        continue;
      if (ok === streamOutput && streamParked)
        continue;
      otherKeys.push(ok);
    }
    otherKeys.sort();
    for (var om = 0; om < otherKeys.length; om++) {
      managedKeys.push(otherKeys[om]);
      strips[otherKeys[om]] = all.filter(w => w.output === otherKeys[om]).sort((a, b) => a.idx - b.idx);
    }
    return {
      "real": real,
      "park": park,
      // Every lane on every output, for the paths that must not be blind to
      // strays: relabel chains, lane-name minting, and removal sweeps all reference
      // by name, and a name they cannot see is a collision or an orphan.
      "all": all,
      "realName": realName,
      "parkExists": park.length > 0,
      "focused": focused,
      "outputsPresent": outputsPresent,
      "managedKeys": managedKeys,
      "strips": strips
    };
  }

  // All workspace labels: anchors found on either output (transiently both during session
  // start), sorted numeric-aware so desk:2 < desk:10.
  function allLabels(m) {
    var labels = [];
    const scan = m.real.concat(m.park);
    for (var i = 0; i < scan.length; i++) {
      const a = anchorLabel(scan[i].name);
      if (a !== null && labels.indexOf(a) === -1)
        labels.push(a);
    }
    labels.sort((x, y) => x.localeCompare(y, undefined, {numeric: true}));
    return labels;
  }

  // Every workspace that must exist, whether or not its anchor currently does: recorded
  // workspaces, plus labels inferred from lane names on either output, the membership of
  // foreign-named lanes that ARE STILL PRESENT, and the persisted active workspace. This
  // is what anchor recreation and the no-anchor bootstrap work from.
  function inferredLabels(m) {
    return inferredFor(m, deskSet(""));
  }

  function inferredFor(m, ds) {
    var inferred = (ds.get("dynamicDesktops") || []).slice();
    const scanAll = ds.strip(m).concat(m.park);
    for (var i = 0; i < scanAll.length; i++) {
      const l = laneLabelIn(scanAll[i].name, ds.key);
      if (l !== null && inferred.indexOf(l) === -1)
        inferred.push(l);
    }
    // Foreign membership counts as evidence only while the lane it names is still there.
    // The mapping deliberately outlives the lane (it is what routes the mail row back to
    // its home workspace when it reappears), so reading the map itself as proof made a
    // removed workspace immortal: unset the anchor and the next pass re-adopted the label
    // from a mapping whose lane had been gone for days, then rebuilt the anchor.
    //
    // Indexed through hasOwnProperty because the key is a lane NAME and names are
    // whatever the user typed: plain `fm["toString"]` walks the prototype and hands back
    // a function, which would then be pushed as a workspace label and persisted. The
    // for-in loop this replaced never saw inherited keys, so the hazard is new here.
    const fm = ds.get("foreignMembers") || ({});
    for (var j = 0; j < scanAll.length; j++) {
      const fn = scanAll[j].name;
      if (!Object.prototype.hasOwnProperty.call(fm, fn))
        continue;
      const fl = fm[fn];
      if (inferred.indexOf(fl) === -1)
        inferred.push(fl);
    }
    const ad = ds.get("activeDesktop");
    if (ad !== undefined && ad !== "" && inferred.indexOf(ad) === -1)
      inferred.push(ad);
    return inferred.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, qualLabel(l, ds.key)));
  }

  // Where a desk-named lane (parsed) belongs right now: its set's own display when
  // it names the set's on-screen workspace and that display is online; the parking
  // output for everything else (anchors, hidden labels, offline sets, retired
  // recovery generations).
  function deskNameHome(m, d, setInfos) {
    if (d.k === null || d.gen !== null)
      return parkOutput;
    for (var i = 0; i < setInfos.length; i++) {
      if (setInfos[i].ds.key === d.key)
        return (d.label === setInfos[i].active && setInfos[i].ds.online(m)) ? setInfos[i].ds.output(m) : parkOutput;
    }
    return parkOutput;
  }

  function activeLabel(m, labels) {
    // Heal from ground truth first: lanes named desk:X·k sitting on the real output mean
    // workspace X is what the user is looking at, whatever settings claim.
    for (var i = 0; i < m.real.length; i++) {
      const l = laneLabel(m.real[i].name);
      if (l !== null && labels.indexOf(l) !== -1)
        return l;
    }
    const saved = cfg().activeDesktop;
    if (saved !== undefined && labels.indexOf(saved) !== -1)
      return saved;
    return labels.length > 0 ? labels[0] : null;
  }

  // The trailing empty unnamed lane niri keeps at the bottom of every output.
  function isSpare(strip, ws) {
    return ws.name === "" && !ws.isOccupied && strip.length > 0 && strip[strip.length - 1].id === ws.id;
  }

  // Parked lanes belonging to a workspace, in park-strip order: named lanes by label plus
  // foreign-named lanes mapped to it in settings.
  function parkedLanesOf(m, label) {
    const foreign = cfg().foreignMembers || ({});
    var lanes = [];
    for (var i = 0; i < m.park.length; i++) {
      const ws = m.park[i];
      if (ws.name === "")
        continue;
      if (laneLabel(ws.name) === label || foreign[ws.name] === label)
        lanes.push(ws);
    }
    return lanes;
  }

  // ---------- per-set contexts ----------

  // Settings routing: the primary set lives in the top-level keys it always had
  // (zero migration of live state); every other set lives under displays.<key>.
  function dsGet(key, name) {
    if (key === "")
      return cfg()[name];
    const d = (cfg().displays || ({}))[key];
    return d === undefined ? undefined : d[name];
  }

  function dsSet(key, name, value) {
    if (key === "") {
      persist(name, value);
      return;
    }
    var all = cfg().displays || ({});
    var rec = Object.prototype.hasOwnProperty.call(all, key) ? all[key] : ({});
    rec[name] = value;
    all[key] = rec;
    persist("displays", all);
  }

  // A stateless per-set view over one model snapshot, built fresh per pass. Every
  // path that used to read the primary helpers directly goes through one of these,
  // so the primary set's behavior is the k="" case of the general one rather than
  // a separate code path that can drift.
  function deskSet(key) {
    const primary = key === "";
    return {
      "key": key,
      "primary": primary,
      "output": function (m) {
        return primary ? m.realName : key;
      },
      "online": function (m) {
        return primary ? m.realName !== null : m.strips[key] !== undefined;
      },
      "strip": function (m) {
        return primary ? m.real : (m.strips[key] || []);
      },
      "get": function (name) {
        return dsGet(key, name);
      },
      "set": function (name, value) {
        dsSet(key, name, value);
      },
      // Anchors of this set found anywhere they can legitimately sit (its own strip
      // transiently, the park permanently), numeric-aware sorted — allLabels keyed.
      "labels": function (m) {
        var labels = [];
        const scan = (primary ? m.real : (m.strips[key] || [])).concat(m.park);
        for (var i = 0; i < scan.length; i++) {
          const a = anchorLabelIn(scan[i].name, key);
          if (a !== null && labels.indexOf(a) === -1)
            labels.push(a);
        }
        labels.sort((x, y) => x.localeCompare(y, undefined, {numeric: true}));
        return labels;
      },
      // activeLabel keyed: ground truth on this set's own strip first, then the
      // persisted choice, then the first label.
      "active": function (m, labels) {
        const strip = primary ? m.real : (m.strips[key] || []);
        const fmc = dsGet(key, "foreignMembers") || ({});
        for (var i = 0; i < strip.length; i++) {
          const l = laneLabelIn(strip[i].name, key);
          if (l !== null && labels.indexOf(l) !== -1)
            return l;
          const fn = strip[i].name;
          if (fn !== "" && Object.prototype.hasOwnProperty.call(fmc, fn) && labels.indexOf(fmc[fn]) !== -1)
            return fmc[fn];
        }
        const saved = dsGet(key, "activeDesktop");
        if (saved !== undefined && labels.indexOf(saved) !== -1)
          return saved;
        return labels.length > 0 ? labels[0] : null;
      },
      // parkedLanesOf keyed: named lanes by label plus this set's foreign members.
      "parkedLanesOf": function (m, label) {
        const fmc = dsGet(key, "foreignMembers") || ({});
        var lanes = [];
        for (var i = 0; i < m.park.length; i++) {
          const ws = m.park[i];
          if (ws.name === "")
            continue;
          if (laneLabelIn(ws.name, key) === label || fmc[ws.name] === label)
            lanes.push(ws);
        }
        return lanes;
      },
      "anchorName": function (label) {
        return composeDesk(label, key, null, null);
      }
    };
  }

  // Whose set does a foreign-named lane belong to? Scans the primary map and every
  // displays.<key> map; first hit wins (a name can only be claimed once — the claim
  // passes keep it that way).
  function fmLookup(name) {
    if (!name)
      return null;
    const fm0 = cfg().foreignMembers || ({});
    if (Object.prototype.hasOwnProperty.call(fm0, name))
      return {
        "key": "",
        "label": fm0[name]
      };
    const disp = cfg().displays || ({});
    for (var k in disp) {
      if (!Object.prototype.hasOwnProperty.call(disp, k))
        continue;
      const fmk = disp[k].foreignMembers || ({});
      if (Object.prototype.hasOwnProperty.call(fmk, name))
        return {
          "key": k,
          "label": fmk[name]
        };
    }
    return null;
  }

  // Pills for one set, the shape the strip rows and the bar capsules read. The
  // primary set's pills are still built inline by reconcile (they feed the legacy
  // mirrors); this generic builder serves every other set.
  function buildPillsFor(m, ds) {
    const labels = ds.labels(m);
    const active = ds.active(m, labels);
    var pills = [];
    var act = -1;
    for (var p = 0; p < labels.length; p++) {
      const label = labels[p];
      var count = 0;
      var urgent = false;
      if (label === active && m.parkExists && ds.online(m)) {
        const strip = ds.strip(m);
        for (var c = 0; c < strip.length; c++) {
          if (!isSpare(strip, strip[c]) && !isDeskAnchor(strip[c].name))
            count++;
          urgent = urgent || strip[c].isUrgent;
        }
      } else {
        const lanes = ds.parkedLanesOf(m, label);
        count = lanes.length;
        for (var u = 0; u < lanes.length; u++)
          urgent = urgent || lanes[u].isUrgent;
        for (var q = 0; q < m.park.length; q++) {
          if (anchorLabelIn(m.park[q].name, ds.key) === label && m.park[q].isOccupied) {
            count++;
            urgent = urgent || m.park[q].isUrgent;
          }
        }
      }
      if (label === active)
        act = p;
      pills.push({
                   "label": label,
                   "name": displayNameFor(ds, label),
                   "count": count,
                   "urgent": urgent
                 });
    }
    return {
      "pills": pills,
      "act": act,
      "active": active,
      "labels": labels
    };
  }

  // Map an explicit "@<connector>" qualifier to the internal set key: the primary
  // display's own connector aliases to "" (its set predates the keys and its names
  // and settings carry none).
  function normalizeSetKey(key) {
    if (key === "" || key === "primary")
      return "";
    if (deskRows.length > 0 && deskRows[0].output === key)
      return "";
    return key;
  }

  // A qualified positional reference ("2", "2@DP-2") against the last-built rows.
  // Bare references resolve on the FOCUSED display when focusRelative (the keybind
  // verbs — chords act where the keyboard is), on the primary set otherwise (the
  // manager verbs — programs address sets explicitly or get the old behavior).
  function resolvePosition(str, focusRelative) {
    const q = parseQual(str);
    var key = normalizeSetKey(q.key);
    if (q.key === "" && focusRelative === true)
      key = resolveFocusedSetKey(readModel());
    const row = rowOf(key);
    if (row === null)
      return null;
    const i = parseInt(q.label, 10) - 1;
    if (isNaN(i) || i < 0 || i >= row.pills.length)
      return null;
    return {
      "key": key,
      "index": i,
      "label": row.pills[i].label
    };
  }

  // Which set the keyboard is in: park and the parked stream output resolve to the
  // primary set (both are invisible), a managed display resolves to its own set,
  // anything else (a transitioning output) falls back to primary.
  function resolveFocusedSetKey(m) {
    if (m.focused === null)
      return "";
    const out = m.focused.output;
    if (out === m.realName || out === parkOutput)
      return "";
    if (out === streamOutput && streamParked)
      return "";
    return m.managedKeys.indexOf(out) !== -1 ? out : "";
  }

  // The row a per-screen surface (bar capsule) should show: the set living on that
  // screen, the primary row for every screen that is not a set's display.
  function setForScreen(screenName) {
    for (var i = 0; i < deskRows.length; i++) {
      if (deskRows[i].output === screenName)
        return deskRows[i];
    }
    return deskRows.length > 0 ? deskRows[0] : null;
  }

  // Where a window lives, for surfaces that label search results and switcher cards:
  // {setKey, setTitle, deskLabel, deskName, hidden} or null when the workspace
  // resolves to no set (transition states).
  function windowPlace(workspaceId) {
    const m = readModel();
    var ws = null;
    for (var i = 0; i < m.all.length; i++) {
      if (m.all[i].id === workspaceId) {
        ws = m.all[i];
        break;
      }
    }
    if (ws === null)
      return null;
    var key = null;
    var label = null;
    const d = parseDesk(ws.name);
    if (d !== null && d.gen === null) {
      key = d.key;
      label = d.label;
    } else if (d === null) {
      const fm = fmLookup(ws.name);
      if (fm !== null) {
        key = fm.key;
        label = fm.label;
      } else if (ws.output === m.realName) {
        key = "";
      } else if (m.managedKeys.indexOf(ws.output) !== -1) {
        key = ws.output;
      }
    }
    if (key === null)
      return null;
    const ds = deskSet(key);
    if (label === null)
      label = ds.active(m, ds.labels(m));
    return {
      "setKey": key,
      "setTitle": key === "" ? (m.realName !== null ? monitorTitle(m.realName) : "") : monitorTitle(key),
      "deskLabel": label,
      "deskName": label !== null ? displayNameFor(ds, label) : "",
      "hidden": ws.output === parkOutput
    };
  }

  // ---------- reconciler ----------

  // Session recovery, scaffolding only. A niri restart takes every window with it and
  // Wayland offers no way to bring one back (subsystems/recovery/), but the SHAPE the
  // windows lived in is recorded here already — which workspaces exist, what they are
  // called, which lanes each holds and in what order — so a restart can put the shape
  // back and hand you somewhere to work from. Workspaces and lanes return EMPTY. Nothing is
  // respawned, no command is re-run, and no geometry is reapplied: those are exactly the
  // parts of the old wslayout session snapshot that came back wrong, and none of them is
  // needed to have the layout you left.
  //
  // The opposite rule, one fresh workspace per session on the grounds that workspaces
  // should die with the lanes they group, is rejected: that is true of their
  // CONTENTS and not of their shape.
  //
  // A niri restart is distinguishable from a NOCTALIA restart without a marker file:
  // anchors live permanently in the compositor, so a shell restart always finds desk:*
  // names already there and a fresh niri never does.
  //
  // Everything is rebuilt in ONE serial batch, which is what makes the index arithmetic
  // safe: naming the trailing spare makes niri append a fresh spare one index below it
  // (the same invariant addDesktop rides), so consecutive names land on consecutive
  // indices as long as nothing else touches the strip in between. All the naming happens
  // first, while indices are predictable, and only then the parking, which renumbers them
  // and is therefore done by name.
  property bool sessionChecked: false

  function restoreForFreshSession(m) {
    if (sessionChecked)
      return;
    // Same guard the reconciler's write side uses. A half-built model has no focused
    // lane, and mistaking one for a fresh session would rebuild a live session's
    // workspaces on top of themselves.
    //
    // pluginApi is in the guard rather than left to persist()'s own null check: this runs
    // exactly once, so latching the check while persist() was still a no-op would skip
    // the restore for the whole session.
    if (!pluginApi || !startupGraceOver || m.focused === null || m.real.length === 0)
      return;
    const scan = m.real.concat(m.park);
    for (var i = 0; i < scan.length; i++) {
      if (isDeskName(scan[i].name)) {
        sessionChecked = true;
        return;
      }
    }
    // Not latched before here: without a free spare or with the runner busy there is
    // nothing to build on yet, and latching would skip the restore for the whole session.
    // The reconciler runs again on the next lane event and on every runner exit.
    const spare = m.real[m.real.length - 1];
    if (runnerBusy || !isSpare(m.real, spare))
      return;
    sessionChecked = true;

    var labels = (cfg().dynamicDesktops || []).slice().sort((x, y) => x.localeCompare(y, undefined, {
                                                                                        numeric: true
                                                                                      }));
    if (labels.length === 0) {
      // First login after this plugin landed, or after the last workspace was removed:
      // nothing recorded to rebuild, so let the bootstrap seed the usual single workspace.
      persist("activeDesktop", "1");
      return;
    }

    // Contiguity backstop: relabel the recorded set to exactly 1..N before rebuilding.
    // Normally the identity map (removeDesktop renumbers on every removal); after a
    // crash mid-renumber, or settings written before labels were kept contiguous, this
    // is the one safe point to close the gaps — a fresh niri, nothing built yet, every
    // name about to be written anyway. Non-numeric labels (nothing mints them) keep
    // their names.
    var relabel = ({});
    for (var rn = 0; rn < labels.length; rn++) {
      if (/^\d+$/.test(labels[rn]) && labels[rn] !== String(rn + 1))
        relabel[labels[rn]] = String(rn + 1);
    }
    migrateLabels(relabel);
    labels = labels.map(l => relabel[l] !== undefined ? relabel[l] : l);

    const lo = cfg().laneOrder || ({});
    var active = cfg().activeDesktop;
    if (labels.indexOf(active) === -1)
      active = labels[0];

    var cmds = [];
    var idx = spare.idx;
    var laneCount = 0;
    var toPark = []; // anchors, plus every lane of a desktop that is not the active one
    var activeLanes = []; // lanes that stay on the real output, in their recorded order
    var marks = ({}); // the scaffold set this restore creates
    var taken = ({}); // niri rejects a duplicate name and the whole batch would skew

    for (var d = 0; d < labels.length; d++) {
      const label = labels[d];
      const anchor = anchorPrefix + label;
      if (Object.prototype.hasOwnProperty.call(taken, anchor))
        continue;
      taken[anchor] = true;
      cmds.push(["set-workspace-name", anchor, "--workspace", String(idx++)]);
      toPark.push(anchor);

      const lanes = lo[label] || [];
      for (var k = 0; k < lanes.length; k++) {
        const nm = lanes[k];
        // An anchor name recorded as a lane would mint a second workspace; a blank one
        // cannot be referenced at all.
        if (nm === "" || isDeskAnchor(nm) || Object.prototype.hasOwnProperty.call(taken, nm))
          continue;
        taken[nm] = true;
        cmds.push(["set-workspace-name", nm, "--workspace", String(idx++)]);
        laneCount++;
        // Only lanes WE name are ever culled for being empty, so only those need the
        // exemption. A lane the user named ("thunderbird") already survives empty.
        if (isDeskLane(nm))
          marks[nm] = true;
        if (label === active)
          activeLanes.push(nm);
        else
          toPark.push(nm);
      }
    }

    // Secondary sets rebuild the same way, fully parked: their per-set contiguity
    // heals first, then anchors and recorded lanes name down the same spare ladder
    // and everything joins toPark — the per-set unpark pass reattaches each set's
    // on-screen workspace when (and only when) its display is online. Recovery
    // records are deliberately NOT rebuilt: their value was windows, and a niri
    // restart took those; the hygiene cull retires them once their lanes are
    // confirmed absent.
    var secCount = 0;
    {
      const dispR = cfg().displays || ({});
      var dispKeys = [];
      for (var dk2 in dispR) {
        if (Object.prototype.hasOwnProperty.call(dispR, dk2))
          dispKeys.push(dk2);
      }
      dispKeys.sort();
      for (var dki = 0; dki < dispKeys.length; dki++) {
        const dKey = dispKeys[dki];
        const dds = deskSet(dKey);
        var dLabels = (dds.get("dynamicDesktops") || []).slice().sort((x, y) => x.localeCompare(y, undefined, {
                                                                                                 numeric: true
                                                                                               }));
        if (dLabels.length === 0)
          continue;
        var dRelabel = ({});
        for (var dr = 0; dr < dLabels.length; dr++) {
          if (/^\d+$/.test(dLabels[dr]) && dLabels[dr] !== String(dr + 1))
            dRelabel[dLabels[dr]] = String(dr + 1);
        }
        migrateLabels(dRelabel, dKey);
        dLabels = dLabels.map(l => dRelabel[l] !== undefined ? dRelabel[l] : l);
        const dLo = dds.get("laneOrder") || ({});
        for (var dd = 0; dd < dLabels.length; dd++) {
          const dLabel = dLabels[dd];
          const dAnchor = dds.anchorName(dLabel);
          if (Object.prototype.hasOwnProperty.call(taken, dAnchor))
            continue;
          taken[dAnchor] = true;
          cmds.push(["set-workspace-name", dAnchor, "--workspace", String(idx++)]);
          toPark.push(dAnchor);
          secCount++;
          const dLanes = dLo[dLabel] || [];
          for (var dl2 = 0; dl2 < dLanes.length; dl2++) {
            const dnm = dLanes[dl2];
            if (dnm === "" || isDeskAnchor(dnm) || Object.prototype.hasOwnProperty.call(taken, dnm))
              continue;
            taken[dnm] = true;
            cmds.push(["set-workspace-name", dnm, "--workspace", String(idx++)]);
            laneCount++;
            if (isDeskLane(dnm))
              marks[dnm] = true;
            toPark.push(dnm);
          }
        }
      }
    }

    // Land focus before anything parks: parking drags focus onto the invisible output and
    // niri warps the pointer to a monitor's centre on monitor-focus changes. idx is the
    // fresh spare below everything just named.
    const lf = cfg().lastFocused || ({});
    var focusRef = null;
    if (lf[active] !== undefined && activeLanes.indexOf(lf[active]) !== -1)
      focusRef = lf[active];
    else if (activeLanes.length > 0)
      focusRef = activeLanes[0];
    cmds.push(focusRef !== null ? ["focus-workspace", focusRef] : ["focus-workspace", String(idx)]);

    // Soft mode (no parking output) leaves every lane on the one strip, same as the rest
    // of the plugin: the shape is still restored, it just is not hidden.
    if (m.parkExists) {
      for (var p = 0; p < toPark.length; p++)
        cmds.push(["move-workspace-to-monitor", "--reference", toPark[p], parkOutput]);
    }
    // The parks renumber the real strip around the lanes that stayed; put them back in
    // their recorded order.
    for (var o = 0; o < activeLanes.length; o++)
      cmds.push(["move-workspace-to-index", "--reference", activeLanes[o], String(o + 1)]);

    persist("activeDesktop", active);
    persist("scaffold", marks);
    switching = true;
    if (!runSerial(cmds)) {
      switching = false;
      return;
    }
    // Say what came back, in the same voice as the parking-output verdicts above. Only
    // when there was a shape worth rebuilding: the everyday single empty workspace would
    // make this a login chime.
    if (labels.length + secCount > 1 || laneCount > 0)
      ToastService.showNotice("Workspaces restored",
                              "The shape is back, empty: "
                              + (labels.length + secCount) + (labels.length + secCount === 1 ? " workspace, " : " workspaces, ")
                              + laneCount + (laneCount === 1 ? " lane." : " lanes."));
  }

  // A lane rebuilt empty by the restore above, still never used. The four places that
  // unname an empty lane to let niri collect it all skip these: an evaporating scaffold
  // is no scaffold at all — the shape would be gone by the second workspace switch, before
  // there was any chance to refill it.
  function isScaffold(name) {
    const sc = cfg().scaffold || ({});
    return name !== "" && Object.prototype.hasOwnProperty.call(sc, name);
  }

  // Marked lanes absent from the last pass's model: the strike list behind the two-pass
  // drop in the scaffold sweep (reconcile). In-memory on purpose — the marks themselves
  // persist, this only paces how fast a mark may follow a vanished lane out.
  property var scaffoldMissed: ({})

  // Labels whose anchor this session just removed. The reconcile right after the
  // removal can run against a model that still shows the anchor (the unset's event
  // round trip, or a kicked event stream), and the adopt pass would read that as a
  // hand-named workspace and write the label straight back into dynamicDesktops — the
  // resurrection failure: remove a workspace, stale-adopt its label, recreate it
  // seconds later. A tombstoned label is not evidence. The
  // tombstone clears the moment a model arrives without the anchor, or when
  // addDesktop legitimately re-mints the label.
  property var removalTombstones: ({})

  // One reconcile pass of cull silence after any batch that RENAMES lanes. The
  // settle-time pass can read a model the event stream has not caught up with: the
  // old names are still visible, their scaffold marks have already migrated with the
  // rename, and the empty-lane culls would unset-workspace-name an old name that by
  // now belongs to an occupied renamed lane — an unnamed occupied park lane no
  // pass ever rescues. Set at every relabel dispatch; cleared after one completed
  // fixes pass, by which point a fresh model has been requested twice.
  property bool cullHoldoff: false

  // ---------- offline sets: retirement to the recovery area ----------
  //
  // A display that stays offline keeps its workspace set, RETIRED: every lane of the
  // set renames from @key into the @key~gen recovery generation (anchors, being pure
  // markers, are simply unset — the recovery record in settings is the structure),
  // everything parks, and the set's records move from displays.<key> to
  // recovery.<key~gen>. The overview's recovery area lists the retired workspaces BY
  // NAME, grouped by the device they came from; restore is manual (restoreSet brings
  // a whole set back to a display, recoverWorkspace lifts one workspace into a live
  // set), because the moment anything moves automatically a reconnect can shuffle
  // windows under the user. Two escapes keep the common cases seamless: a display
  // offline for under offlineGraceMs comes back untouched (stream blips, quick
  // Moonlight reconnects — the set was never retired), and a set holding ZERO windows
  // is never retired at all (it stays a live parked set and reattaches through the
  // ordinary unpark pass, shape intact).
  property var offlineSinceMs: ({})
  property var offlineMissed: ({})
  property var recoveryMissed: ({})
  property var recoveryGroups: []
  readonly property int offlineGraceMs: 60000

  // The pass that decides a retirement, armed when the offline clock starts (see the
  // note where it is set). A second past the grace, so the pass it wakes reads a clock
  // that has definitely expired rather than racing the boundary by a millisecond.
  Timer {
    id: offlineWakeTimer
    interval: root.offlineGraceMs + 1000
    repeat: false
    onTriggered: root.reconcileSoon()
  }

  // Next free recovery generation for a display key: live retired names and existing
  // recovery records both hold their generation, so a fresh settings file can never
  // mint a duplicate.
  function freshGen(m, key) {
    var maxG = 0;
    for (var i = 0; i < m.all.length; i++) {
      const d = parseDesk(m.all[i].name);
      if (d !== null && d.key === key && d.gen !== null) {
        const g = parseInt(d.gen, 10);
        if (!isNaN(g) && g > maxG)
          maxG = g;
      }
    }
    const rec = cfg().recovery || ({});
    for (var rk in rec) {
      if (!Object.prototype.hasOwnProperty.call(rec, rk))
        continue;
      const tilde = rk.indexOf("~");
      if (tilde !== -1 && rk.slice(0, tilde) === key) {
        const g2 = parseInt(rk.slice(tilde + 1), 10);
        if (!isNaN(g2) && g2 > maxG)
          maxG = g2;
      }
    }
    return String(maxG + 1);
  }

  // Windows held by a set's lanes (plugin-named of that key, plus its foreign
  // members), counted across every output — the zero-window exemption's evidence.
  function setWindowCount(m, key) {
    const fm = dsGet(key, "foreignMembers") || ({});
    var wsIds = [];
    for (var i = 0; i < m.all.length; i++) {
      const w = m.all[i];
      if (w.name === "")
        continue;
      const d = parseDesk(w.name);
      if ((d !== null && d.key === key && d.gen === null) || (d === null && Object.prototype.hasOwnProperty.call(fm, w.name)))
        wsIds.push(w.id);
    }
    var n = 0;
    const wins = CompositorService.windows;
    for (var wj = 0; wj < wins.count; wj++) {
      if (wsIds.indexOf(wins.get(wj).workspaceId) !== -1)
        n++;
    }
    return n;
  }

  // ---------- lost-monitor shelf ----------
  //
  // External monitors (the TV, the Moonlight stream display) hold plain lanes
  // that belong to no workspace, deliberately. Losing such a monitor used to lose the
  // windows two different ways: a real disconnect (TV power-off drops hotplug) makes
  // niri evacuate the dead output's lanes onto its PRIMARY monitor — whichever
  // output was added first at session start, typically the invisible parking output —
  // where nothing ever surfaced them; a Moonlight drop leaves the stream output
  // connected but slid to its parking coordinates, windows alive on a display nobody
  // can see. The shelf makes both recoverable. Evacuees are adopted the pass their
  // monitor vanishes: named "lost:<output>·k", parked, recorded in settings.lostFrom
  // (the name alone re-derives the group after a settings wipe). Stream-parked lanes
  // are listed in place and moved nowhere — reconnecting the stream simply shows them
  // again. Restoration is MANUAL by design: the moment the plugin moves an evacuee,
  // niri rewrites its original_output and the compositor's own return-on-reconnect is
  // forfeit, and the user asked for the windows to wait until asked for. Evacuees that
  // already belong to a workspace (desk:* lanes, foreignMembers names) are NOT shelved:
  // the stray passes already route those home.
  readonly property string lostPrefix: "lost:"

  // Parking the stream output moves no lane, so no workspace event fires and no
  // reconcile pass runs — the one state change the reconciler cannot see (the 10s
  // poll only refreshes the model; an unchanged model emits nothing). This binding
  // watches the screen's own geometry, which Quickshell notifies on, and the change
  // handler forces the pass that rebuilds the shelf.
  readonly property bool streamParked: {
    const scr = Quickshell.screens.find(sc0 => sc0.name === streamOutput) ?? null;
    return scr !== null && scr.x >= 10000;
  }
  onStreamParkedChanged: reconcileSoon()

  // Last known output per lane id, refreshed by detectLost every pass; an
  // evacuee is recognized because its recorded output no longer exists in the model
  // while the lane lives on. pendingLostWs holds detections until the adoption
  // batch dispatches (detection is one pass; adoption may wait out a busy runner).
  property var wsOutputMap: ({})
  property var pendingLostWs: ({})
  // Two-strike prune for lostFrom entries whose lane stopped existing — same
  // pattern, same reason as scaffoldMissed.
  property var lostMissed: ({})
  // Shelf model, rebuilt with the pills:
  // [{key, title, count, urgent, present, live, lanes: [{name, id, idx, output}]}].
  property var lostGroups: []

  // Shelf pills carry the DEVICE's name ("LG HDR 4K", "E550i-B2"), never the
  // connector or an invented alias. A lost monitor's screen object is gone by the
  // time the shelf needs the name, so names are captured into settings while the
  // screen is present (captureMonitorNames, every pass) and read back through this
  // chain: recorded name, then the live screen, then the bare connector.
  function monitorTitle(out) {
    const rec = (cfg().monitorNames || ({}))[out];
    if (rec !== undefined && rec !== "")
      return rec;
    const scr = Quickshell.screens.find(sc1 => sc1.name === out) ?? null;
    if (scr !== null) {
      const live = (scr.model || "").trim() || (scr.manufacturer || "").trim();
      if (live !== "")
        return live;
    }
    return out;
  }

  function captureMonitorNames() {
    var mn = cfg().monitorNames || ({});
    var dirtyMn = false;
    for (var i = 0; i < Quickshell.screens.length; i++) {
      const scr = Quickshell.screens[i];
      if (scr.name === parkOutput)
        continue;
      const dev = (scr.model || "").trim() || (scr.manufacturer || "").trim();
      if (dev !== "" && mn[scr.name] !== dev) {
        mn[scr.name] = dev;
        dirtyMn = true;
      }
    }
    if (dirtyMn)
      persist("monitorNames", mn);
  }

  // Collision-proof shelf naming, freshLaneName's exact shape on the lost: prefix.
  function freshLostName(m, out) {
    var maxK = 0;
    const want = lostPrefix + out + laneSep;
    for (var i = 0; i < m.all.length; i++) {
      if (m.all[i].name.startsWith(want)) {
        const k = parseInt(m.all[i].name.slice(want.length), 10);
        if (!isNaN(k) && k > maxK)
          maxK = k;
      }
    }
    for (var p = 0; p < pendingNames.length; p++) {
      if (pendingNames[p].startsWith(want)) {
        const kp = parseInt(pendingNames[p].slice(want.length), 10);
        if (!isNaN(kp) && kp > maxK)
          maxK = kp;
      }
    }
    const name = lostPrefix + out + laneSep + (maxK + 1);
    pendingNames.push(name);
    return name;
  }

  // Detection, at the top of every pass. Marks newly stranded lanes, then
  // refreshes the map — except for pending entries, which keep their pre-loss output
  // so a second reshuffle before the adoption batch cannot erase where they lived.
  function detectLost(m) {
    var present = ({});
    for (var i = 0; i < m.all.length; i++)
      present[m.all[i].output] = true;
    for (var j = 0; j < m.all.length; j++) {
      const ws = m.all[j];
      const prev = wsOutputMap[ws.id];
      if (prev === undefined || prev === ws.output)
        continue;
      if (present[prev])
        continue; // moved between live outputs: a user action, not a loss
      // No skip for the strips' own outputs: a live prev is already skipped above,
      // and evacuees that belong to a workspace (desk:* lanes, foreignMembers names)
      // are filtered by the adoption pass itself. Skipping by realName here also
      // mis-skipped the TV whenever it had recently held focus — realName follows
      // the focused output, external monitors included.
      if (pendingLostWs[ws.id] === undefined)
        pendingLostWs[ws.id] = prev;
    }
    var nm = ({});
    for (var k = 0; k < m.all.length; k++)
      nm[m.all[k].id] = pendingLostWs[m.all[k].id] !== undefined ? pendingLostWs[m.all[k].id] : m.all[k].output;
    wsOutputMap = nm;
  }

  function reconcile() {
    if (switching)
      return;
    const m = readModel();
    detectLost(m);
    captureMonitorNames();
    if (m.realName !== null && realOutputName !== m.realName)
      realOutputName = m.realName;
    restoreForFreshSession(m);
    if (switching)
      return; // the restore batch is in flight; the settle timer runs the next pass
    // Latch for the soft-mode notice: parking is up, hard isolation is live. Raises
    // a toast (ToastService, the shell's own OSD) so the boot's verdict is explicit
    // either way; the failure half lives in the grace timer below. Gated on
    // startupGraceOver: a healthy shell restart latches inside the grace window and
    // stays silent. If the grace already expired the session was told it was running
    // soft, so clear that and say so rather than leaving the warning uncontradicted.
    if (m.parkExists && !parkArrived) {
      parkArrived = true;
      if (parkFailed) {
        parkFailed = false;
        ToastService.showNotice("Hidden workspaces up", "Parking output arrived late; isolation is live after all.");
      } else if (startupGraceOver) {
        ToastService.showNotice("Hidden workspaces up", "Parking output arrived; isolation is live.");
      }
    }
    const labels = allLabels(m);
    // A model without the anchor is the removal confirmed: the tombstone has done its
    // job and the label may be adopted again if it ever legitimately reappears.
    // Tombstone keys are qualified labels ("5", "mv", "5@DP-2"), each checked against
    // its own set's anchors.
    Object.keys(removalTombstones).forEach(tq => {
      const tp = parseQual(tq);
      const tLabels = tp.key === "" ? labels : deskSet(tp.key).labels(m);
      if (tLabels.indexOf(tp.label) === -1)
        delete removalTombstones[tq];
    });
    const active = activeLabel(m, labels);

    if (active === null) {
      desktops = [];
      activeIndex = -1;
      // Bootstrap: no anchors exist at all (fresh login before recreation, or a
      // config reload culled formerly-declared ones with lanes still parked). Infer
      // which workspaces must exist and recreate one anchor per pass; the normal path
      // takes over the moment the first anchor lands. Deliberately NOT gated on the
      // parking output: when the forced connector is absent,
      // anchors go on the real strip so soft mode has something to switch between;
      // the stray-anchor pass parks them if the output appears.
      if (!runnerBusy && startupGraceOver && m.focused !== null && m.real.length > 0) {
        const missing = inferredLabels(m);
        const bootSpare = m.real[m.real.length - 1];
        if (missing.length > 0 && isSpare(m.real, bootSpare))
          runSerial([["set-workspace-name", anchorPrefix + missing[0], "--workspace", String(bootSpare.idx)]]);
      }
      return;
    }
    if (cfg().activeDesktop !== active)
      persist("activeDesktop", active);

    // Every workspace is runtime-managed: record anything inferred but not yet in
    // settings (migration from the config-declared era, a hand-named desk:* lane, or
    // an anchor lost to a reload), so all workspaces are removable and all of them get
    // recreated by the loop below.
    var adopt = cfg().dynamicDesktops || [];
    var adopted = false;
    const seen = inferredLabels(m);
    for (var ax = 0; ax < seen.length; ax++) {
      if (adopt.indexOf(seen[ax]) === -1) {
        adopt.push(seen[ax]);
        adopted = true;
      }
    }
    for (var ay = 0; ay < labels.length; ay++) {
      // Tombstone-filtered like inferredLabels: a stale post-removal model still
      // shows the unset anchor, and adopting it here wrote the removed label straight
      // back into dynamicDesktops for the recreation loop to rebuild — the
      // resurrection the tombstones exist to stop, through the one unfiltered door.
      if (Object.prototype.hasOwnProperty.call(removalTombstones, labels[ay]))
        continue;
      if (adopt.indexOf(labels[ay]) === -1) {
        adopt.push(labels[ay]);
        adopted = true;
      }
    }
    if (adopted)
      persist("dynamicDesktops", adopt);

    // Per-set snapshots for the generalized passes below: context, anchors, active
    // label. The primary entry reuses what was just computed; every other managed
    // set adopts its inferred labels into its own records the same way the primary
    // block above just did, and persists its active label.
    var setInfos = [];
    for (var si = 0; si < m.managedKeys.length; si++) {
      const sk = m.managedKeys[si];
      if (sk === "") {
        setInfos.push({
                        "ds": deskSet(""),
                        "labels": labels,
                        "active": active
                      });
        continue;
      }
      const sds = deskSet(sk);
      const sLabels = sds.labels(m);
      var sAdopt = (sds.get("dynamicDesktops") || []).slice();
      var sAdopted = false;
      const sSeen = inferredFor(m, sds);
      for (var sx = 0; sx < sSeen.length; sx++) {
        if (sAdopt.indexOf(sSeen[sx]) === -1) {
          sAdopt.push(sSeen[sx]);
          sAdopted = true;
        }
      }
      for (var sy = 0; sy < sLabels.length; sy++) {
        if (Object.prototype.hasOwnProperty.call(removalTombstones, qualLabel(sLabels[sy], sk)))
          continue;
        if (sAdopt.indexOf(sLabels[sy]) === -1) {
          sAdopt.push(sLabels[sy]);
          sAdopted = true;
        }
      }
      if (sAdopted)
        sds.set("dynamicDesktops", sAdopt);
      const sActive = sds.active(m, sLabels);
      if (sActive !== null && sds.get("activeDesktop") !== sActive)
        sds.set("activeDesktop", sActive);
      setInfos.push({
                      "ds": sds,
                      "labels": sLabels,
                      "active": sActive
                    });
    }

    // Offline-set clock: a recorded display absent from the managed map accrues
    // offline time; presence clears it. In-memory — a shell restart restarts the
    // grace window, which only ever delays a retirement.
    {
      const dispClock = cfg().displays || ({});
      for (var ck in dispClock) {
        if (!Object.prototype.hasOwnProperty.call(dispClock, ck))
          continue;
        if (m.managedKeys.indexOf(ck) !== -1) {
          delete offlineSinceMs[ck];
          delete offlineMissed[ck];
        } else if (offlineSinceMs[ck] === undefined) {
          offlineSinceMs[ck] = Date.now();
          // Retirement is decided inside a reconcile pass, and nothing schedules one:
          // parking the stream plug moves no lane, so no workspace event fires, and the
          // 10s poll only refreshes an unchanged model, which emits nothing. Left alone,
          // a display could go offline in front of an idle desktop and never retire at
          // all — the pass that would have retired it only arrived when the user next
          // touched something. This is that pass, armed the moment the clock starts.
          offlineWakeTimer.restart();
        }
      }
    }

    // Scaffold bookkeeping. A rebuilt lane stops being scaffolding the moment it holds a
    // window: from then on it evaporates when emptied, exactly like a lane you opened by
    // hand, so the exemption cannot turn into "empty lanes are forever". Marks for lanes
    // that no longer exist go too — you closed the lane, which is the deliberate way to
    // say you did not want it.
    //
    // A missing lane needs TWO consecutive passes to lose its mark. The pass right after
    // the restore batch settles can read a model the event stream has not fully caught
    // up with, and dropping the mark on that snapshot hands the lane to the culls the
    // moment it does appear — the restore silently undone 150ms after it ran. One
    // in-memory strike tells a lane that is really gone (closed by hand while still
    // empty) from one that is merely not visible yet; a shell restart clears the
    // strikes, which only ever delays a drop by a pass.
    var sc = cfg().scaffold || ({});
    const marked = Object.keys(sc);
    var scDirty = false;
    if (marked.length > 0) {
      // Every output: a mark on another display's strip (a restored secondary set)
      // is held there, not missing.
      const allWs = m.all;
      for (var sk = 0; sk < marked.length; sk++) {
        var held = null;
        for (var sw = 0; sw < allWs.length; sw++) {
          if (allWs[sw].name === marked[sk])
            held = allWs[sw];
        }
        if (held !== null && held.isOccupied) {
          delete sc[marked[sk]];
          delete scaffoldMissed[marked[sk]];
          scDirty = true;
        } else if (held === null) {
          if (scaffoldMissed[marked[sk]]) {
            delete sc[marked[sk]];
            delete scaffoldMissed[marked[sk]];
            scDirty = true;
          } else {
            scaffoldMissed[marked[sk]] = true;
          }
        } else {
          delete scaffoldMissed[marked[sk]];
        }
      }
    }
    if (scDirty)
      persist("scaffold", sc);

    // lostFrom hygiene, scaffold's two-strike shape: one absent model (event stream
    // catching up) must not drop the record of where a shelf lane came from.
    var lfAll = cfg().lostFrom || ({});
    const lfNames = Object.keys(lfAll);
    if (lfNames.length > 0) {
      var lfPruneDirty = false;
      for (var lnp = 0; lnp < lfNames.length; lnp++) {
        var lheld = false;
        for (var lwp = 0; lwp < m.all.length; lwp++) {
          if (m.all[lwp].name === lfNames[lnp])
            lheld = true;
        }
        if (lheld) {
          delete lostMissed[lfNames[lnp]];
        } else if (lostMissed[lfNames[lnp]]) {
          delete lostMissed[lfNames[lnp]];
          delete lfAll[lfNames[lnp]];
          lfPruneDirty = true;
        } else {
          lostMissed[lfNames[lnp]] = true;
        }
      }
      if (lfPruneDirty)
        persist("lostFrom", lfAll);
    }

    if (m.parkExists) {
      // Compositor fixes run as one ordered batch; skipped while a batch is in flight
      // (the runner's exit schedules another pass, so nothing is lost). A full model
      // always has exactly one focused lane; anything else means it is still
      // loading, and we must not act on it.
      if (!runnerBusy && startupGraceOver && m.focused !== null && m.real.length > 0) {
        pendingNames = [];
        var fixes = [];

        // Focus watchdog: niri can land focus on the parking output (observed on output
        // hotplug and when a focused lane gets parked), and the stream prep's undo can
        // slide DP-2 out of the plane with focus still on it — no lane moves, so no
        // workspace event fires, and the keyboard is on an invisible display.
        // focus-monitor needs no referencable lane on the real output, so it always
        // works.
        //
        // NOT while a jump this shell started is in flight (2026-08-25). A cross-desktop
        // jump is two steps - switch, then focus - and between them the keyboard is
        // legitimately on the parking output. Evacuating there cancels the jump halfway
        // and lands you on whatever lane the switch happened to restore, which is what
        // "the right desktop, the wrong window" was. pendingFocusWindowId marks exactly
        // that span; the staleness bound is settleTimer's, so a jump that never settles
        // still gets evacuated a moment later.
        const jumping = pendingFocusWindowId !== -1 && (Date.now() - pendingFocusAtMs) < 2000;
        if (!jumping && m.focused && m.realName !== null && (m.focused.output === parkOutput || (m.focused.output === streamOutput && streamParked)))
          fixes.push(["focus-monitor", m.realName]);

        // Adopt evacuees of a lost monitor before any other pass can claim them (the
        // absorb pass below would otherwise name them into the active workspace). The
        // rename must reference by index and indices resolve on the ACTIVE monitor,
        // so the batch pins focus to the holding output first and returns it right
        // after — the runner executes the chain serially and keeps going past a
        // failed command, so focus always comes home. Evacuees with a workspace of
        // their own (desk:* lanes, foreignMembers names) are left to the stray
        // passes, which already route them home.
        var lostAdoptedIds = [];
        {
          var lfMap = cfg().lostFrom || ({});
          const fmA = cfg().foreignMembers || ({});
          var lfDirty = false;
          var byOut = ({});
          const plIds = Object.keys(pendingLostWs);
          for (var pl = 0; pl < plIds.length; pl++) {
            const pid = plIds[pl];
            var pws = null;
            for (var pw = 0; pw < m.all.length; pw++) {
              if (String(m.all[pw].id) === String(pid))
                pws = m.all[pw];
            }
            if (pws === null || !pws.isOccupied) {
              // Gone, or empty: nothing to save — niri collects empty unnamed
              // lanes on its own.
              delete pendingLostWs[pid];
              continue;
            }
            if (pws.name !== "" && (isDeskName(pws.name) || Object.prototype.hasOwnProperty.call(fmA, pws.name))) {
              delete pendingLostWs[pid];
              continue;
            }
            if (byOut[pws.output] === undefined)
              byOut[pws.output] = [];
            byOut[pws.output].push({
                                     "ws": pws,
                                     "from": pendingLostWs[pid]
                                   });
          }
          const holds = Object.keys(byOut);
          for (var ho = 0; ho < holds.length; ho++) {
            const holding = holds[ho];
            const needPin = holding !== m.realName;
            if (needPin)
              fixes.push(["focus-monitor", holding]);
            for (var bw = 0; bw < byOut[holding].length; bw++) {
              const ews = byOut[holding][bw].ws;
              var lname = ews.name;
              if (lname === "") {
                lname = freshLostName(m, byOut[holding][bw].from);
                fixes.push(["set-workspace-name", lname, "--workspace", String(ews.idx)]);
              }
              if (ews.output !== parkOutput)
                fixes.push(["move-workspace-to-monitor", "--reference", lname, parkOutput]);
              lfMap[lname] = byOut[holding][bw].from;
              lfDirty = true;
              lostAdoptedIds.push(ews.id);
            }
            if (needPin)
              fixes.push(["focus-monitor", m.realName]);
          }
          if (lfDirty)
            persist("lostFrom", lfMap);
        }

        // Retire a sustained-offline display's set to the recovery area (contract at
        // the offline-sets block above). One set per pass; requires the grace window
        // spent AND a second consecutive offline pass (the event stream can serve a
        // model mid-hotplug), and never retires a zero-window set — that one stays a
        // live parked set and simply reattaches when its display returns. Renames are
        // built here; the settings move applies only after the batch dispatches.
        var retire = null;
        {
          const dispRet = cfg().displays || ({});
          for (var rk2 in dispRet) {
            if (!Object.prototype.hasOwnProperty.call(dispRet, rk2))
              continue;
            if (m.managedKeys.indexOf(rk2) !== -1)
              continue;
            if (offlineSinceMs[rk2] === undefined || Date.now() - offlineSinceMs[rk2] < offlineGraceMs)
              continue;
            if (!offlineMissed[rk2]) {
              offlineMissed[rk2] = true;
              // The second strike needs a second pass, and on an idle desktop nothing
              // else would bring one — the same starvation the offline clock's wake
              // timer fixes, one step further along. Exactly one extra pass follows:
              // this branch cannot re-arm, because the strike it just set is what the
              // next pass tests. The strikes are meant to be consecutive, not a minute
              // apart, so this is the debounce and not another grace window.
              reconcileSoon();
              continue;
            }
            if (setWindowCount(m, rk2) === 0)
              continue;
            const gen = freshGen(m, rk2);
            var renamed = ({});
            for (var rl2 = 0; rl2 < m.all.length; rl2++) {
              const rw2 = m.all[rl2];
              const rd2 = parseDesk(rw2.name);
              if (rd2 === null || rd2.key !== rk2 || rd2.gen !== null)
                continue;
              if (rd2.k === null) {
                // Anchors are pure markers; the recovery record is the structure.
                fixes.push(["unset-workspace-name", rw2.name]);
                continue;
              }
              const rn2 = composeDesk(rd2.label, rk2, gen, rd2.k);
              fixes.push(["set-workspace-name", rn2, "--workspace", rw2.name]);
              renamed[rw2.name] = rn2;
              if (rw2.output !== parkOutput)
                fixes.push(["move-workspace-to-monitor", "--reference", rn2, parkOutput]);
            }
            // Foreign members keep their names; park the strays.
            const fmRet = dispRet[rk2].foreignMembers || ({});
            for (var fl2 = 0; fl2 < m.all.length; fl2++) {
              const fw2 = m.all[fl2];
              if (fw2.name !== "" && Object.prototype.hasOwnProperty.call(fmRet, fw2.name) && fw2.output !== parkOutput)
                fixes.push(["move-workspace-to-monitor", "--reference", fw2.name, parkOutput]);
            }
            retire = {
              "key": rk2,
              "gen": gen,
              "renamed": renamed
            };
            break;
          }
        }

        // Bootstrap a managed display that has no set yet: seed its record and mint
        // its first anchor on ITS OWN spare (index references resolve on the focused
        // monitor, so the mint brackets focus when the keyboard is elsewhere). One
        // set per pass, like anchor recreation: the next pass finds the anchor live
        // and the ordinary machinery takes over. The absorb pass below then adopts
        // any raw occupied lanes already on that display — renames only, nothing
        // moves, invisible to a viewer on that screen.
        var bootstrappedKey = null;
        for (var bs = 1; bs < setInfos.length; bs++) {
          const bsi = setInfos[bs];
          if (bsi.labels.length > 0 || (bsi.ds.get("dynamicDesktops") || []).length > 0)
            continue;
          const bStrip = bsi.ds.strip(m);
          if (bStrip.length === 0 || !isSpare(bStrip, bStrip[bStrip.length - 1]))
            continue;
          const bOut = bsi.ds.output(m);
          const bAnchor = bsi.ds.anchorName("1");
          const bPin = m.focused.output !== bOut;
          if (bPin)
            fixes.push(["focus-monitor", bOut]);
          fixes.push(["set-workspace-name", bAnchor, "--workspace", String(bStrip[bStrip.length - 1].idx)]);
          fixes.push(["move-workspace-to-monitor", "--reference", bAnchor, parkOutput]);
          if (bPin)
            fixes.push(["focus-monitor", m.focused.output]);
          bsi.ds.set("device", monitorTitle(bOut));
          bsi.ds.set("activeDesktop", "1");
          bsi.ds.set("dynamicDesktops", ["1"]);
          bootstrappedKey = bsi.ds.key;
          break;
        }

        // Route every managed strip's strays (session start: anchors are born on the
        // real output; interrupted switches strand hidden lanes; a lane can sit on
        // the wrong display's strip). Desk-named plumbing goes where deskNameHome
        // says; a foreign-named lane parks when its own set's workspace is hidden,
        // and one found on ANOTHER set's strip was moved there deliberately, so the
        // membership follows the lane rather than the lane being yanked back.
        // Convergent: each pass finds less to do.
        for (var rs = 0; rs < setInfos.length; rs++) {
          const rsi = setInfos[rs];
          if (!rsi.ds.online(m))
            continue;
          const rStrip = rsi.ds.strip(m);
          for (var i = 0; i < rStrip.length; i++) {
            const ws = rStrip[i];
            if (ws.name === "")
              continue;
            const wd = parseDesk(ws.name);
            if (wd !== null) {
              const home = deskNameHome(m, wd, setInfos);
              if (home !== null && home !== ws.output)
                fixes.push(["move-workspace-to-monitor", "--reference", ws.name, home]);
              continue;
            }
            if (rsi.active === null)
              continue;
            const fmemb = fmLookup(ws.name);
            if (fmemb === null)
              continue; // the stickiness pass below claims it into this set
            if (fmemb.key === rsi.ds.key) {
              if (fmemb.label !== rsi.active)
                fixes.push(["move-workspace-to-monitor", "--reference", ws.name, parkOutput]);
            } else {
              const oldDs = deskSet(fmemb.key);
              var oldFm = oldDs.get("foreignMembers") || ({});
              delete oldFm[ws.name];
              oldDs.set("foreignMembers", oldFm);
              var newFm = rsi.ds.get("foreignMembers") || ({});
              newFm[ws.name] = rsi.active;
              rsi.ds.set("foreignMembers", newFm);
            }
          }
        }

        // Symmetric recovery: each online set's on-screen workspace lanes stranded on
        // the parking output (interrupted switch, or lost settings defaulting active
        // back to the first workspace) come home to that set's own display. This is
        // also the path that reattaches a returning display's live parked set.
        for (var us = 0; us < setInfos.length; us++) {
          const usi = setInfos[us];
          if (!usi.ds.online(m) || usi.active === null)
            continue;
          const uFm = usi.ds.get("foreignMembers") || ({});
          const uOut = usi.ds.output(m);
          for (var h = 0; h < m.park.length; h++) {
            const pw = m.park[h];
            if (pw.name !== "" && (laneLabelIn(pw.name, usi.ds.key) === usi.active || uFm[pw.name] === usi.active))
              fixes.push(["move-workspace-to-monitor", "--reference", pw.name, uOut]);
          }
        }

        // Strays on outputs that are no set's display (the parked stream output, a
        // display mid-transition; observed live in the one-set era: desk:1·2 empty
        // on the TV made the manager's reorder sets unmatchable). Desk-named
        // plumbing routes through the same rule the strips use. Foreign-NAMED lanes
        // are deliberately left alone — a user can move their own lane to another
        // monitor on purpose, and yanking it back would fight them.
        for (var xo = 0; xo < m.all.length; xo++) {
          const xw = m.all[xo];
          if (xw.output === parkOutput || xw.name === "" || xw.output === m.realName || m.managedKeys.indexOf(xw.output) !== -1)
            continue;
          const xd = parseDesk(xw.name);
          if (xd === null)
            continue;
          const xHome = deskNameHome(m, xd, setInfos);
          if (xHome !== xw.output)
            fixes.push(["move-workspace-to-monitor", "--reference", xw.name, xHome]);
        }

        // Cull parked lanes that ended up empty (last window closed while hidden, or an
        // occupancy snapshot went stale during a switch): unnaming an empty non-focused
        // lane makes niri remove it. Anchors and foreign names are never touched, and
        // each set's ON-SCREEN workspace keeps its lanes even parked — an offline
        // set's whole shape sits here, active label included. Retired recovery lanes
        // are the recovery machinery's to cull, not this pass's. Held off for one
        // pass after a relabel batch (cullHoldoff above).
        if (!cullHoldoff) {
          for (var e = 0; e < m.park.length; e++) {
            const ew = m.park[e];
            const ed = parseDesk(ew.name);
            if (ed !== null && ed.k !== null && ed.gen === null && !ew.isOccupied && !isScaffold(ew.name)) {
              var edActive = dsGet(ed.key, "activeDesktop");
              for (var ea = 0; ea < setInfos.length; ea++) {
                if (setInfos[ea].ds.key === ed.key)
                  edActive = setInfos[ea].active;
              }
              if (ed.label !== edActive)
                fixes.push(["unset-workspace-name", ew.name]);
            }
            // A retired lane that emptied has nothing left to recover: scaffold-
            // marked shape survives while its record lives, an orphan of a dropped
            // record goes regardless.
            if (ed !== null && ed.k !== null && ed.gen !== null && !ew.isOccupied) {
              const edRec = (cfg().recovery || ({}))[ed.key + "~" + ed.gen];
              if (edRec === undefined || !isScaffold(ew.name))
                fixes.push(["unset-workspace-name", ew.name]);
            }
            // An emptied shelf lane has nothing left to recover: unnaming hands it
            // back to niri to collect, and the lostFrom prune drops the record.
            if (ew.name.startsWith(lostPrefix) && !ew.isOccupied)
              fixes.push(["unset-workspace-name", ew.name]);
          }
        }

        // Middle-click close in progress: ask every not-yet-asked window on that
        // workspace to close. Runs here (not at click time) so it retries whenever an
        // earlier batch kept the runner busy.
        if (pendingClose !== "") {
          const pcr = parseQual(pendingClose);
          var pcrActive = null;
          for (var pca = 0; pca < setInfos.length; pca++) {
            if (setInfos[pca].ds.key === pcr.key)
              pcrActive = setInfos[pca].active;
          }
          const closeIds = desktopWindowIds(m, pcr.key, pcr.label, pcr.label === pcrActive);
          var sc = sentCloseIds;
          for (var ci = 0; ci < closeIds.length; ci++) {
            if (!sc[closeIds[ci]]) {
              sc[closeIds[ci]] = true;
              fixes.push(["close-window", "--id", String(closeIds[ci])]);
            }
          }
          sentCloseIds = sc;
        }

        // Middle-click close of a single LANE. Same contract as the workspace close: only
        // a request is recorded at click time, the commands are issued here, and each
        // window is asked exactly once. Keyed on lane id rather than index because
        // indices renumber the instant any lane is removed. Nothing here removes
        // the lane: once the last window goes it is empty, and the sweep above takes it
        // the moment focus moves off.
        if (pendingCloseLaneId !== -1) {
          var tgt = null;
          var tgtStrip = null;
          for (var sst = 0; sst < setInfos.length; sst++) {
            const sStrip = setInfos[sst].ds.strip(m);
            for (var lz = 0; lz < sStrip.length; lz++) {
              if (sStrip[lz].id === pendingCloseLaneId) {
                tgt = sStrip[lz];
                tgtStrip = sStrip;
              }
            }
          }
          if (tgt === null) {
            pendingCloseLaneId = -1;
          } else if (!tgt.isOccupied) {
            // The windows are gone, so the lane is now empty. The sweep below spares the
            // lane you are STANDING on, deliberately - an empty active lane is scratch
            // space - but that rule is for lanes that emptied on their own. Asking for
            // one to close is not passive, and leaving the emptied lane under you is
            // exactly what reads as "it closed the programs and then did nothing".
            //
            // So step off it and unname it in the same batch, in that order: the sweep
            // below reads this pass's model, where the lane is still active, and would
            // not take it for another pass. Fixes run as a serial chain, so by the time
            // the unname lands focus has already moved and niri collects the lane.
            // Prefer the lane above so focus lands adjacent, falling back to the one
            // below (the spare). With nowhere to step - a single-lane strip - the lane
            // stays, because you have to be standing somewhere.
            if (tgt.isActive) {
              var ti = -1;
              for (var tj = 0; tj < tgtStrip.length; tj++) {
                if (tgtStrip[tj].id === tgt.id)
                  ti = tj;
              }
              const away = ti > 0 ? tgtStrip[ti - 1] : (ti >= 0 && ti + 1 < tgtStrip.length ? tgtStrip[ti + 1] : null);
              if (away !== null) {
                fixes.push(["focus-workspace", String(away.idx)]);
                // Any name it carries, plugin-assigned or one you typed: you closed the
                // lane, so the name goes with it. Anchors are never on the real strip,
                // but the guard costs nothing and says so.
                if (tgt.name !== "" && !isDeskAnchor(tgt.name))
                  fixes.push(["unset-workspace-name", tgt.name]);
              }
            }
            pendingCloseLaneId = -1;
          } else {
            var slc = sentCloseLaneIds;
            const lwins = CompositorService.windows;
            for (var lw = 0; lw < lwins.count; lw++) {
              const lwin = lwins.get(lw);
              if (lwin.workspaceId === tgt.id && !slc[lwin.id]) {
                slc[lwin.id] = true;
                fixes.push(["close-window", "--id", String(lwin.id)]);
              }
            }
            sentCloseLaneIds = slc;
          }
        }

        // Cull emptied lanes of the ACTIVE workspace as soon as focus leaves them, which
        // is stock niri's own rule: the empty lane you are standing on stays (it is
        // your scratch space), the one you walked away from goes. Naming is what took
        // that away — niri only garbage-collects UNNAMED lanes, and this plugin
        // names every occupied lane so it can be referenced once parked — so unnaming an
        // empty lane simply hands it back to niri to remove. Before this, emptied lanes
        // sat on the strip until you switched workspaces and the park cull above caught
        // them.
        //
        // Guarded on isActive, not isFocused: isFocused is global and goes false the
        // moment a layer surface takes the keyboard, and this plugin's own overview grab
        // does exactly that. Sweeping on isFocused would delete the lane under you every
        // time you opened the overview.
        if (!cullHoldoff) {
          for (var rc = 0; rc < setInfos.length; rc++) {
            const rci = setInfos[rc];
            if (!rci.ds.online(m) || rci.active === null)
              continue;
            const cStrip = rci.ds.strip(m);
            for (var pv = 0; pv < cStrip.length; pv++) {
              const rl = cStrip[pv];
              if (laneLabelIn(rl.name, rci.ds.key) === rci.active && !rl.isOccupied && !rl.isActive && !isScaffold(rl.name))
                fixes.push(["unset-workspace-name", rl.name]);
            }
          }
        }

        // Recreate runtime-added workspaces' anchors after a niri restart (they are
        // never declared in config.kdl). One per pass ACROSS ALL SETS: each mint
        // consumes a spare and niri spawns the next, so this converges over a few
        // passes. A set's anchor is minted on its own display's spare when that
        // display is online (bracketing focus for the index reference), on the
        // primary spare otherwise — the routing pass parks it either way.
        var minted = false;
        for (var y1 = 0; y1 < setInfos.length && !minted; y1++) {
          const ri = setInfos[y1];
          // The bootstrap above already put this set's first mint in THIS batch;
          // recreating from the records it just seeded would mint the same anchor
          // twice in one chain.
          if (ri.ds.key === bootstrappedKey)
            continue;
          const rDyn = ri.ds.get("dynamicDesktops") || [];
          for (var y = 0; y < rDyn.length; y++) {
            if (ri.labels.indexOf(rDyn[y]) !== -1)
              continue;
            const mintStrip = ri.ds.online(m) ? ri.ds.strip(m) : m.real;
            const mintOut = ri.ds.online(m) ? ri.ds.output(m) : m.realName;
            if (mintStrip.length === 0 || !isSpare(mintStrip, mintStrip[mintStrip.length - 1]))
              break;
            const mintPin = m.focused.output !== mintOut;
            if (mintPin)
              fixes.push(["focus-monitor", mintOut]);
            fixes.push(["set-workspace-name", ri.ds.anchorName(rDyn[y]), "--workspace", String(mintStrip[mintStrip.length - 1].idx)]);
            if (mintPin)
              fixes.push(["focus-monitor", m.focused.output]);
            minted = true;
            break;
          }
        }

        // Name unnamed occupied lanes into their display's on-screen workspace so
        // they stay referencable (and parkable) by name. The bottom spare stays
        // unnamed: it is niri's own. Index references resolve on the focused
        // monitor, so another display's absorb brackets focus — this is also what
        // adopts a display's pre-existing raw lanes when its set is first minted.
        for (var ab = 0; ab < setInfos.length; ab++) {
          const abi = setInfos[ab];
          if (!abi.ds.online(m) || abi.active === null)
            continue;
          const aStrip = abi.ds.strip(m);
          const aOut = abi.ds.output(m);
          const aPin = m.focused.output !== aOut;
          var aPinned = false;
          for (var n = 0; n < aStrip.length; n++) {
            const lane = aStrip[n];
            if (lane.name === "" && lane.isOccupied && !isSpare(aStrip, lane) && pendingLostWs[lane.id] === undefined) {
              if (aPin && !aPinned) {
                fixes.push(["focus-monitor", aOut]);
                aPinned = true;
              }
              fixes.push(["set-workspace-name", freshLaneName(m, abi.active, abi.ds.key), "--workspace", String(lane.idx)]);
            }
          }
          if (aPinned)
            fixes.push(["focus-monitor", m.focused.output]);
        }

        // With the strips stable (nothing to fix), record each on-screen workspace's
        // lane arrangement. Cross-output moves do not preserve order (arrivals
        // interleave, observed live), so this stored order is what a later switch
        // restores.
        if (fixes.length === 0) {
          for (var lo1 = 0; lo1 < setInfos.length; lo1++) {
            const oi = setInfos[lo1];
            if (!oi.ds.online(m) || oi.active === null)
              continue;
            const oStrip = oi.ds.strip(m);
            var order = [];
            for (var d = 0; d < oStrip.length; d++) {
              if (oStrip[d].name !== "" && !isDeskAnchor(oStrip[d].name))
                order.push(oStrip[d].name);
            }
            var lo = oi.ds.get("laneOrder") || ({});
            if (JSON.stringify(lo[oi.active]) !== JSON.stringify(order)) {
              lo[oi.active] = order;
              oi.ds.set("laneOrder", lo);
            }
          }
        }

        // The holdoff protected exactly this pass; the next one culls normally.
        cullHoldoff = false;
        const dispatched = runSerial(fixes);
        if (dispatched && retire !== null) {
          // The renames are in flight: move the set's records into the recovery
          // generation, lane names rewritten, and drop every transient aimed at it.
          const rKey2 = retire.key;
          const recKey = rKey2 + "~" + retire.gen;
          const renOf = n => Object.prototype.hasOwnProperty.call(retire.renamed, n) ? retire.renamed[n] : n;
          var dispAfter = cfg().displays || ({});
          const src = dispAfter[rKey2] || ({});
          var loR = ({});
          const loS = src.laneOrder || ({});
          for (var lk in loS) {
            if (Object.prototype.hasOwnProperty.call(loS, lk))
              loR[lk] = (loS[lk] || []).map(n2 => renOf(String(n2)));
          }
          var lfRR = ({});
          const lfS = src.lastFocused || ({});
          for (var lk2 in lfS) {
            if (Object.prototype.hasOwnProperty.call(lfS, lk2))
              lfRR[lk2] = renOf(String(lfS[lk2]));
          }
          var recAll = cfg().recovery || ({});
          recAll[recKey] = {
            "fromKey": rKey2,
            "device": src.device || monitorTitle(rKey2),
            "at": new Date().toISOString(),
            "activeDesktop": src.activeDesktop,
            "dynamicDesktops": (src.dynamicDesktops || []).slice(),
            "displayNames": src.displayNames || ({}),
            "laneOrder": loR,
            "lastFocused": lfRR,
            "foreignMembers": src.foreignMembers || ({})
          };
          persist("recovery", recAll);
          delete dispAfter[rKey2];
          persist("displays", dispAfter);
          var sc6 = cfg().scaffold || ({});
          var sc6Dirty = false;
          for (var sn in retire.renamed) {
            if (Object.prototype.hasOwnProperty.call(retire.renamed, sn) && Object.prototype.hasOwnProperty.call(sc6, sn)) {
              delete sc6[sn];
              sc6[retire.renamed[sn]] = true;
              sc6Dirty = true;
            }
          }
          if (sc6Dirty)
            persist("scaffold", sc6);
          delete offlineSinceMs[rKey2];
          delete offlineMissed[rKey2];
          clearIntent(rKey2);
          if (queuedSwitch !== null && queuedSwitch.key === rKey2)
            queuedSwitch = null;
          if (pendingClose !== "" && parseQual(pendingClose).key === rKey2)
            pendingClose = "";
          cullHoldoff = true;
          ToastService.showNotice("Display offline", (recAll[recKey].device || rKey2) + "'s workspaces moved to the recovery area, Mod+D to restore.");
        }
        if (dispatched && lostAdoptedIds.length > 0) {
          // The adoption batch RENAMED lanes: relabel rule, one pass of cull
          // silence, or stale occupancy unnames a fresh shelf lane into the
          // unnamed-occupied-on-park state no pass rescues.
          cullHoldoff = true;
          for (var la = 0; la < lostAdoptedIds.length; la++)
            delete pendingLostWs[lostAdoptedIds[la]];
          ToastService.showNotice("Monitor disconnected", lostAdoptedIds.length + (lostAdoptedIds.length === 1 ? " lane" : " lanes") + " kept on the recovery shelf, Mod+D to recover.");
        }
      }

      // Track membership of foreign-named lanes (e.g. "thunderbird"). Sticky on purpose:
      // at login every window is born on the real output whatever workspace is active, and
      // the sticky mapping is what routes the mail row back to its home workspace (the
      // stray-parking pass above moves it there).
      const lfG = cfg().lostFrom || ({});
      for (var g1 = 0; g1 < setInfos.length; g1++) {
        const gi = setInfos[g1];
        if (!gi.ds.online(m) || gi.active === null)
          continue;
        var gFm = gi.ds.get("foreignMembers") || ({});
        const gStrip = gi.ds.strip(m);
        var gDirty = false;
        for (var g = 0; g < gStrip.length; g++) {
          const wsg = gStrip[g];
          if (wsg.name !== "" && !isDeskName(wsg.name) && fmLookup(wsg.name) === null && !wsg.name.startsWith(lostPrefix) && !Object.prototype.hasOwnProperty.call(lfG, wsg.name)) {
            gFm[wsg.name] = gi.active;
            gDirty = true;
          }
        }
        if (gDirty)
          gi.ds.set("foreignMembers", gFm);
      }

      for (var lfs = 0; lfs < setInfos.length; lfs++) {
        const li = setInfos[lfs];
        if (!li.ds.online(m) || li.active === null)
          continue;
        if (m.focused && m.focused.output === li.ds.output(m) && m.focused.name !== "") {
          var lf = li.ds.get("lastFocused") || ({});
          if (lf[li.active] !== m.focused.name) {
            lf[li.active] = m.focused.name;
            li.ds.set("lastFocused", lf);
          }
        }
      }
    } else if (!runnerBusy && startupGraceOver && m.focused !== null && m.real.length > 0) {
      // Soft mode: the parking output is missing, so none of the parking fixes above
      // can run. Still recreate recorded workspaces' anchors on the real strip, one per
      // pass (same convergence as the parked variant), so the switcher, bar widget,
      // and keybinds keep working with every lane visible.
      const softDyn = cfg().dynamicDesktops || [];
      for (var sd = 0; sd < softDyn.length; sd++) {
        if (labels.indexOf(softDyn[sd]) === -1 && isSpare(m.real, m.real[m.real.length - 1])) {
          runSerial([["set-workspace-name", anchorPrefix + softDyn[sd], "--workspace", String(m.real[m.real.length - 1].idx)]]);
          break;
        }
      }
    }

    // Pills.
    var pills = [];
    var act = -1;
    for (var p = 0; p < labels.length; p++) {
      const label = labels[p];
      var count = 0;
      var urgent = false;
      if (label === active && m.parkExists) {
        for (var c = 0; c < m.real.length; c++) {
          if (!isSpare(m.real, m.real[c]) && !isDeskAnchor(m.real[c].name))
            count++;
          urgent = urgent || m.real[c].isUrgent;
        }
      } else {
        const lanes = parkedLanesOf(m, label);
        count = lanes.length;
        for (var u = 0; u < lanes.length; u++)
          urgent = urgent || lanes[u].isUrgent;
        // A column seeded onto the anchor of an empty workspace counts as a lane.
        for (var q = 0; q < m.park.length; q++) {
          if (anchorLabel(m.park[q].name) === label && m.park[q].isOccupied) {
            count++;
            urgent = urgent || m.park[q].isUrgent;
          }
        }
      }
      if (label === active)
        act = p;
      pills.push({
                   "label": label,
                   "name": displayName(label),
                   "count": count,
                   "urgent": urgent
                 });
    }
    desktops = pills;
    activeIndex = act;

    // Per-set rows: the primary row reuses the pills just built (one computation, no
    // drift with the legacy mirrors), every other managed key builds its own. A set
    // with no anchors yet renders an empty row and stays out of the strip until the
    // bootstrap pass mints its first anchor.
    var rows = [];
    for (var mk = 0; mk < m.managedKeys.length; mk++) {
      const rk = m.managedKeys[mk];
      const rds = deskSet(rk);
      var rPills = pills;
      var rAct = act;
      if (rk !== "") {
        const built = buildPillsFor(m, rds);
        rPills = built.pills;
        rAct = built.act;
      }
      const rOut = rds.output(m);
      rows.push({
                  "key": rk,
                  "output": rOut,
                  "title": rOut !== null ? monitorTitle(rOut) : "",
                  "online": rds.online(m),
                  "pills": rPills,
                  "activeIndex": rAct,
                  "activeLabel": rAct >= 0 ? rPills[rAct].label : "",
                  "activePillText": rAct >= 0 ? displayLabelFor(rds, rPills[rAct]) : ""
                });
    }
    deskRows = rows;
    focusedSetKey = resolveFocusedSetKey(m);

    // Recovery shelf model. Adopted evacuees group by the monitor they came from
    // (settings first, the name's own encoding as the settings-wipe fallback); the
    // stream output contributes its occupied lanes in place while it sits
    // parked — position is the only signal a viewer exists, streaming slides it into
    // the desk plane and the prep undo slides it back out.
    var lostBuckets = ({});
    const lfShelf = cfg().lostFrom || ({});
    for (var lb = 0; lb < m.all.length; lb++) {
      const lws = m.all[lb];
      if (lws.name === "")
        continue;
      var lsrc = null;
      if (Object.prototype.hasOwnProperty.call(lfShelf, lws.name))
        lsrc = lfShelf[lws.name];
      else if (lws.name.startsWith(lostPrefix)) {
        const lsep = lws.name.lastIndexOf(laneSep);
        if (lsep > lostPrefix.length)
          lsrc = lws.name.slice(lostPrefix.length, lsep);
      }
      if (lsrc === null)
        continue;
      if (lostBuckets[lsrc] === undefined)
        lostBuckets[lsrc] = [];
      lostBuckets[lsrc].push(lws);
    }
    // (The stream output's in-place bucket is gone: DP-2 is a managed set now, and
    // its offline story is the retirement/recovery machinery, not the shelf.)
    var presentOut = ({});
    for (var pu = 0; pu < m.all.length; pu++)
      presentOut[m.all[pu].output] = true;
    var shelf = [];
    const shelfKeys = Object.keys(lostBuckets).sort();
    for (var sk2 = 0; sk2 < shelfKeys.length; sk2++) {
      const skey = shelfKeys[sk2];
      var urgentG = false;
      var laneRefs = [];
      for (var gl = 0; gl < lostBuckets[skey].length; gl++) {
        const gws = lostBuckets[skey][gl];
        urgentG = urgentG || gws.isUrgent;
        laneRefs.push({
                        "name": gws.name,
                        "id": gws.id,
                        "idx": gws.idx,
                        "output": gws.output
                      });
      }
      // live: the lanes still sit on the stream output waiting for a viewer;
      // restore is a no-op there, so the pill offers only the merge affordance.
      var liveG = skey === streamOutput;
      for (var lv = 0; lv < laneRefs.length; lv++)
        liveG = liveG && laneRefs[lv].output === streamOutput;
      shelf.push({
                   "key": skey,
                   "title": monitorTitle(skey),
                   "count": laneRefs.length,
                   "urgent": urgentG,
                   "present": presentOut[skey] === true,
                   "live": liveG,
                   "lanes": laneRefs
                 });
    }
    lostGroups = shelf;

    // Recovery-area model: retired sets, grouped by the device they came from, each
    // workspace listed by name with its live lanes. The record is the structure; the
    // lanes hold the windows. A record whose lanes hold zero windows in two
    // consecutive passes has nothing left to recover (its windows closed while
    // retired, or a niri restart took them) — its remaining lanes unname on a later
    // fixes pass and the record goes.
    {
      const recModel = cfg().recovery || ({});
      var rGroups = [];
      var recDirty = false;
      // Two kinds of group, one shape and one look. RETIRED records
      // (recovery.<key~gen>) are the settled ones: lanes renamed into ~gen and parked,
      // the record is the structure. PENDING ones are a LIVE display record
      // (displays.<key>) whose display is not in managedKeys right now — the set is
      // still whole, its lanes still carry their live names, and the display can come
      // back inside the grace and simply reattach.
      //
      // Pending groups exist because the gap between the two was a hole you could lose
      // work in: parking the stream plug drops its set out of every surface INSTANTLY
      // (managedKeys is computed from streamParked), while retirement waits out a 60s
      // grace AND a second offline pass, so in between the workspace was nowhere at
      // all — no row, no entry, nothing to click or drag. Reported live as "when I
      // closed Moonlight all the way that lane disappears completely". Listing the set
      // from its first offline pass keeps it in reach the whole time, and the entry
      // does not change under the user when the retirement behind it lands.
      //
      // The key tells them apart everywhere, no flag needed at the boundary: a retired
      // key always carries "~gen", a pending key is the bare connector. liftWorkspace
      // reads the same distinction.
      var recSources = [];
      for (var rmk0 in recModel) {
        if (!Object.prototype.hasOwnProperty.call(recModel, rmk0))
          continue;
        const rTilde0 = rmk0.indexOf("~");
        recSources.push({
                          "key": rmk0,
                          "from": rTilde0 !== -1 ? rmk0.slice(0, rTilde0) : rmk0,
                          "gen": rTilde0 !== -1 ? rmk0.slice(rTilde0 + 1) : null,
                          "rec": recModel[rmk0],
                          "pending": false
                        });
      }
      const dispSrc = cfg().displays || ({});
      for (var dmk0 in dispSrc) {
        if (!Object.prototype.hasOwnProperty.call(dispSrc, dmk0))
          continue;
        if (m.managedKeys.indexOf(dmk0) !== -1)
          continue;
        recSources.push({
                          "key": dmk0,
                          "from": dmk0,
                          "gen": null,
                          "rec": dispSrc[dmk0],
                          "pending": true
                        });
      }
      for (var rsn = 0; rsn < recSources.length; rsn++) {
        const rsrc = recSources[rsn];
        const rmk = rsrc.key;
        const rrec = rsrc.rec;
        const rFrom = rsrc.from;
        const rGen = rsrc.gen;
        const rFm = rrec.foreignMembers || ({});
        var byLabel = ({});
        var totalWins = 0;
        const winsM = CompositorService.windows;
        for (var rl3 = 0; rl3 < m.all.length; rl3++) {
          const rw3 = m.all[rl3];
          if (rw3.name === "")
            continue;
          var rLbl = null;
          const rd3 = parseDesk(rw3.name);
          if (rd3 !== null && rd3.key === rFrom && rd3.gen === rGen && rd3.k !== null)
            rLbl = rd3.label;
          else if (rd3 === null && Object.prototype.hasOwnProperty.call(rFm, rw3.name))
            rLbl = rFm[rw3.name];
          if (rLbl === null)
            continue;
          if (byLabel[rLbl] === undefined)
            byLabel[rLbl] = [];
          var wCount = 0;
          for (var rw4 = 0; rw4 < winsM.count; rw4++) {
            if (winsM.get(rw4).workspaceId === rw3.id)
              wCount++;
          }
          totalWins += wCount;
          byLabel[rLbl].push({
                               "name": rw3.name,
                               "id": rw3.id,
                               "idx": rw3.idx,
                               "output": rw3.output,
                               "wins": wCount,
                               "urgent": rw3.isUrgent
                             });
        }
        if (rsrc.pending) {
          // A live set holding no windows is ordinary, not an empty husk, so the
          // two-pass prune below must not touch it. Retirement will not take it either
          // — a zero-window set never retires, it waits parked and reattaches when its
          // display comes back, which is what makes a stream blip seamless.
          delete recoveryMissed[rmk];
        } else if (totalWins === 0) {
          if (recoveryMissed[rmk]) {
            // Second quiet pass: retire the record. Its leftover empty lanes go
            // through the ordinary retired-lane cull below.
            delete recModel[rmk];
            delete recoveryMissed[rmk];
            recDirty = true;
            continue;
          }
          recoveryMissed[rmk] = true;
        } else {
          delete recoveryMissed[rmk];
        }
        var rWorkspaces = [];
        const rDyn = rrec.dynamicDesktops || [];
        const rNames = rrec.displayNames || ({});
        for (var rd4 = 0; rd4 < rDyn.length; rd4++) {
          const rLbl2 = String(rDyn[rd4]);
          const rLanes = byLabel[rLbl2] || [];
          var rWins = 0;
          var rUrgent = false;
          for (var rl4 = 0; rl4 < rLanes.length; rl4++) {
            rWins += rLanes[rl4].wins;
            rUrgent = rUrgent || rLanes[rl4].urgent;
          }
          rWorkspaces.push({
                             "label": rLbl2,
                             "name": rNames[rLbl2] !== undefined ? String(rNames[rLbl2]) : (/^\d+$/.test(rLbl2) ? defaultDeskName + " " + rLbl2 : rLbl2),
                             "laneCount": rLanes.length,
                             "winCount": rWins,
                             "urgent": rUrgent,
                             "lanes": rLanes
                           });
        }
        // A PENDING group is offline by construction — if its display were back it
        // would be in managedKeys and there would be no group. Never asked of the
        // connector, deliberately: the stream plug's connector stays "present" while
        // parked, so asking would offer a restore-all that means nothing.
        var rPresent = false;
        if (!rsrc.pending) {
          rPresent = Object.prototype.hasOwnProperty.call(m.outputsPresent, rFrom);
          if (!rPresent) {
            for (var rp = 0; rp < m.managedKeys.length; rp++) {
              const rOut2 = m.managedKeys[rp] === "" ? m.realName : m.managedKeys[rp];
              if (rOut2 !== null && monitorTitle(rOut2) === rrec.device)
                rPresent = true;
            }
          }
        }
        rGroups.push({
                       "recKey": rmk,
                       "fromKey": rFrom,
                       "device": rrec.device || rFrom,
                       "at": rrec.at || "",
                       "present": rPresent,
                       "pending": rsrc.pending,
                       "winCount": totalWins,
                       "workspaces": rWorkspaces
                     });
      }
      if (recDirty)
        persist("recovery", recModel);
      rGroups.sort((a, b) => a.device.localeCompare(b.device));
      recoveryGroups = rGroups;
    }
    // Nothing is in flight here (reconcile bails while switching), so unless a switch is
    // still queued behind this one we have arrived: step() goes back to counting from
    // where we actually are. That also drops a stale intent if something outside the
    // plugin moved the active workspace, which would otherwise send the next Tab somewhere
    // the user never asked for.
    if (queuedSwitch === null)
      setIntents = ({});
    activeName = act >= 0 ? pills[act].name : "";
    activeDeskLabel = act >= 0 ? pills[act].label : "";
    activePillText = act >= 0 ? displayLabel(pills[act]) : "";
    // Close an edit whose subject disappeared underneath it. The two edit kinds are
    // keyed differently and the check has to follow: a workspace edit by label, a lane
    // edit by lane id. Without the editSource split the workspace test also ran for
    // lane edits, where editLabel is "" and no pill can ever match it, so EVERY
    // reconcile pass closed the editor - meaning any lane event landing mid-rename
    // (a window opening, focus moving, a lane filling) silently cancelled what the user
    // was typing. Reconcile runs on every lane change, so that was often.
    if (editOpen && editSource !== "lane") {
      const eRow = rowOf(editSetKey);
      if (eRow === null || !eRow.pills.some(p => p.label === editLabel))
        editOpen = false;
    }
    // Checked against the COMPOSITOR model, not the (primary-only) overview label
    // strip: a lane edit on another display's strip is just as alive.
    if (editOpen && editSource === "lane" && !m.all.some(l => l.id === laneEditWsId))
      editOpen = false;

    // Finish a middle-click close: once the closed workspace is empty it is removed.
    // Closing the workspace you are standing on switches away first (macOS removes the
    // current Space the same way); the last remaining workspace is kept, just emptied.
    if (pendingClose !== "") {
      const pcq = parseQual(pendingClose);
      const pcRow = rowOf(pcq.key);
      const pcPills = pcRow !== null ? pcRow.pills : [];
      var pc = -1;
      for (var pj = 0; pj < pcPills.length; pj++) {
        if (pcPills[pj].label === pcq.label)
          pc = pj;
      }
      if (pcRow === null || pc === -1) {
        pendingClose = "";
        // Keyed on WINDOWS, not on the pill's count, which is a count of lanes. Every
        // window can be gone while the count sits at 1, because the lane you are standing
        // on survives the sweep by design (an empty active lane is scratch space). So the
        // close would stall here forever: the workspace was emptied, never emptied ENOUGH
        // to finish, and the pill stayed on the strip with the view still on it. Windows
        // are also what the gesture is actually about - "close this workspace" means close
        // what is running on it - and the lane bookkeeping settles on its own once the
        // switch below parks the strip.
      } else if (desktopWindowIds(m, pcq.key, pcq.label, pcq.label === pcRow.activeLabel).length === 0) {
        if (pcPills.length <= 1) {
          pendingClose = "";
        } else if (pc === pcRow.activeIndex) {
          // Land on the NEIGHBOUR, not on the first workspace: the strip reads left to
          // right, so closing one should leave you where it stood, which is the workspace
          // to its left. Closing the leftmost has no left to go to, so it falls right.
          // Indices here are still the pre-removal ones, since the removal is a pass
          // behind - pc - 1 is the pill you can see beside the one going away.
          if (!runnerBusy && !switching)
            switchToIndex(pc > 0 ? pc - 1 : 1, pcq.key);
          // Removal happens on the pass after the switch settles.
        } else if (!runnerBusy && !switching) {
          // Cleared only when the removal batch actually dispatched: a refusal (an
          // occupied lane this pass's model had not shown yet) keeps the request
          // armed so the next pass retries. Clearing first was how a refused removal
          // silently orphaned the close — every window gone, the pill still there,
          // nothing retrying and nothing reported. The close watchdog remains the
          // give-up path.
          if (removeDesktop(pcq.label, pcq.key))
            pendingClose = "";
        }
        // Otherwise the runner is busy; the next pass retries.
      }
    }

    // Finish a cross-display move that caught the workspace ON SCREEN: keep
    // switching it away until the switch lands, then run the move against the
    // parked lanes — the pendingClose shape one block up, same neighbour rule,
    // same per-pass retry. "busy" stays armed; a hard refusal reports and
    // disarms (it will not clear on its own); the watchdog covers a switch that
    // never settles.
    if (pendingMoveDesktop !== "") {
      const pmq = parseQual(pendingMoveDesktop);
      const pmRow = rowOf(pmq.key);
      const pmPills = pmRow !== null ? pmRow.pills : [];
      var pm = -1;
      for (var pk = 0; pk < pmPills.length; pk++) {
        if (pmPills[pk].label === pmq.label)
          pm = pk;
      }
      if (pmRow === null || pm === -1) {
        pendingMoveDesktop = "";
        pendingMoveTarget = "";
      } else if (pm === pmRow.activeIndex) {
        if (!runnerBusy && !switching)
          switchToIndex(pm > 0 ? pm - 1 : 1, pmq.key);
      } else if (!runnerBusy && !switching) {
        const pmVerdict = moveDesktopCore(pendingMoveDesktop, pendingMoveTarget);
        if (pmVerdict !== "busy") {
          pendingMoveDesktop = "";
          pendingMoveTarget = "";
          if (pmVerdict !== "ok")
            ToastService.showNotice("Move did not land", pmVerdict + ".");
        }
      }
    }
  }

  function firstWindowOn(strip) {
    const wins = CompositorService.windows;
    for (var i = 0; i < wins.count; i++) {
      const w = wins.get(i);
      for (var s = 0; s < strip.length; s++) {
        if (strip[s].id === w.workspaceId)
          return w.id;
      }
    }
    return null;
  }

  // ---------- switching ----------

  function switchToIndex(i, key) {
    const k = key === undefined ? "" : key;
    // A switch retires a pending quit confirmation: the pill named what was active,
    // and it should not outlive the hop it was shown before.
    confirmCloseTimer.stop();
    const row = rowOf(k);
    if (row === null || i < 0 || i >= row.pills.length)
      return;
    if (switching) {
      setIntent(k, i);
      queuedSwitch = {
        "key": k,
        "index": i
      };
      return;
    }
    if (i === row.activeIndex) {
      clearIntent(k);
      if (queuedSwitch !== null && queuedSwitch.key === k)
        queuedSwitch = null;
      return;
    }
    setIntent(k, i);
    const target = row.pills[i].label;
    const m = readModel();
    const ds = deskSet(k);
    const labels = ds.labels(m);
    const active = ds.active(m, labels);

    if (!m.parkExists) {
      if (k !== "")
        return; // soft mode is single-strip; only the primary set exists there
      // Soft mode without the parking output: everything is on one strip anyway, so
      // switching is just focusing the anchor. Persist the target as active or
      // consecutive steps (Tab cycling) would never advance their base index and the
      // pill highlight would stay put; the reconciler's heal-from-lanes still wins
      // whenever real desk:X lanes exist to contradict it.
      persist("activeDesktop", target);
      Niri.dispatch(["focus-workspace", anchorPrefix + target]);
      return;
    }
    if (!ds.online(m))
      return;

    if (runnerBusy) {
      // Someone else's batch (a reconciler fix) is in flight; queue rather than drop,
      // and the runner drains it on exit.
      queuedSwitch = {
        "key": k,
        "index": i
      };
      return;
    }
    pendingNames = [];
    var cmds = [];
    const out = ds.output(m);
    const strip = ds.strip(m);
    // Horizontal slide (niri-desktop-slide.patch): freeze this display's desktop
    // BEFORE anything moves, then let the whole batch land invisibly under the
    // frozen frame while it slides off and the live, already-swapped desktop slides
    // in on the workspace-switch spring. First in the batch on purpose: the runner
    // is serial and niri's IPC replies only after the freeze has been sampled, so
    // every later action is guaranteed to happen behind it. Direction follows pill
    // order (a higher pill enters from the right), wrap included, per the strip's
    // left-to-right geometry. The bar never moves: the patch slides only what the
    // vertical lane switch would. Degradations are safe and heal at relog — a
    // running unpatched niri ignores the unknown properties and plays its stock
    // 500ms crossfade; an unpatched niri msg CLI (shell restarted before the
    // rebuild switched) exits rc 2, which fails the batch's toast but stops
    // nothing, since the runner applies every action regardless.
    cmds.push(["do-screen-transition", "--output", out, "--slide", i > row.activeIndex ? "left" : "right"]);
    // Index references and the epilogue focus both belong on this set's display. A
    // switch driven from another screen (a strip row click) pins focus first and
    // leaves it there — clicking another display's row IS "take me there".
    if (m.focused !== null && m.focused.output !== out)
      cmds.push(["focus-monitor", out]);

    // Make every current lane referencable by name before anything moves. Empty lanes
    // WE named get unnamed instead of parked, so niri culls them once focus leaves:
    // that matches niri's native "empty lanes evaporate behind you" behavior (foreign
    // named lanes like "thunderbird" are the user's, they park even when empty, and a
    // scaffold lane parks with them until it has been used once).
    var curLanes = [];
    for (var c = 0; c < strip.length; c++) {
      var lane = strip[c];
      if (isSpare(strip, lane) || isDeskAnchor(lane.name))
        continue;
      if (lane.name === "") {
        if (!lane.isOccupied)
          continue; // transient empty lane, let niri cull it
        lane.name = freshLaneName(m, active, k);
        cmds.push(["set-workspace-name", lane.name, "--workspace", String(lane.idx)]);
      } else if (laneLabelIn(lane.name, k) !== null && !lane.isOccupied && !isScaffold(lane.name)) {
        cmds.push(["unset-workspace-name", lane.name]);
        continue;
      }
      curLanes.push(lane);
    }

    // Remember the leaving workspace's arrangement, and bring the target's lanes over in
    // ITS stored arrangement (park-strip order is meaningless, see the reconciler note).
    var lo = ds.get("laneOrder") || ({});
    lo[active] = curLanes.map(l => l.name);
    ds.set("laneOrder", lo);

    var tLanes = ds.parkedLanesOf(m, target);
    const tOrder = lo[target] || [];
    tLanes.sort((a, b) => {
                  var ia = tOrder.indexOf(a.name);
                  var ib = tOrder.indexOf(b.name);
                  if (ia === -1) ia = tOrder.length;
                  if (ib === -1) ib = tOrder.length;
                  return ia - ib;
                });
    for (var t = 0; t < tLanes.length; t++)
      cmds.push(["move-workspace-to-monitor", "--reference", tLanes[t].name, out]);

    // A column seeded onto the anchor of an empty workspace (moveWindowTo): give it a real
    // lane. The strip's spare gets named as the workspace's first lane (niri spawns a
    // fresh spare below), and the anchor's windows teleport onto it by id. The anchor
    // itself never leaves the parking output: it is a pure marker, and only
    // removeDesktop's renumber ever renames one.
    var anchorGotLane = null;
    const tAnchorName = ds.anchorName(target);
    var tAnchor = null;
    for (var a = 0; a < m.park.length; a++) {
      if (m.park[a].name === tAnchorName)
        tAnchor = m.park[a];
    }
    if (tAnchor !== null && tAnchor.isOccupied && strip.length > 0) {
      anchorGotLane = freshLaneName(m, target, k);
      const spare = strip[strip.length - 1];
      cmds.push(["set-workspace-name", anchorGotLane, "--workspace", String(spare.idx)]);
      const wins = CompositorService.windows;
      for (var w = 0; w < wins.count; w++) {
        const win = wins.get(w);
        if (win.workspaceId === tAnchor.id)
          cmds.push(["move-window-to-workspace", "--window-id", String(win.id), "--focus", "false", anchorGotLane]);
      }
    }

    // Land focus on the target before the current workspace leaves. An empty target has
    // nothing to focus yet; parking the current lanes drags focus onto the parking
    // output, and the focus-monitor epilogue lands it on the real strip's fresh spare.
    const lf = ds.get("lastFocused") || ({});
    var focusRef = null;
    if (lf[target] !== undefined) {
      for (var v = 0; v < tLanes.length; v++) {
        if (tLanes[v].name === lf[target])
          focusRef = lf[target];
      }
    }
    if (focusRef === null && tLanes.length > 0)
      focusRef = tLanes[0].name;
    if (focusRef === null && anchorGotLane !== null)
      focusRef = anchorGotLane;
    if (focusRef !== null) {
      cmds.push(["focus-workspace", focusRef]);
    } else {
      // Empty target: focus the strip's spare BEFORE parking. Focus must never
      // visit the parking output mid-switch: niri warps the pointer to a monitor's
      // center on monitor-focus changes, which read as the mouse jumping on every
      // switch (this replaces an unconditional focus-monitor epilogue that warped
      // even as a no-op; the reconciler's watchdog remains the rescue path).
      const spareWs = strip[strip.length - 1];
      if (isSpare(strip, spareWs))
        cmds.push(["focus-workspace", String(spareWs.idx)]);
    }

    for (var pk = 0; pk < curLanes.length; pk++)
      cmds.push(["move-workspace-to-monitor", "--reference", curLanes[pk].name, parkOutput]);

    // Normalize the final order to the stored park order, independent of where niri
    // chooses to insert arriving lanes.
    for (var o = 0; o < tLanes.length; o++)
      cmds.push(["move-workspace-to-index", "--reference", tLanes[o].name, String(o + 1)]);
    if (anchorGotLane !== null)
      cmds.push(["move-workspace-to-index", "--reference", anchorGotLane, String(tLanes.length + 1)]);

    switching = true;
    if (!runSerial(cmds)) {
      switching = false;
      return;
    }
    if (!CompositorService.overviewActive) {
      toastName = displayNameFor(ds, target);
      toastSetKey = k;
      toastTimer.restart();
    }
    ds.set("activeDesktop", target);
  }

  // Window ids living on a workspace's lanes (including a column seeded on its anchor).
  function desktopWindowIds(m, key, label, isActiveDesk) {
    const ds = deskSet(key);
    var wsIds = [];
    if (isActiveDesk && ds.online(m)) {
      const strip = ds.strip(m);
      for (var r = 0; r < strip.length; r++) {
        if (!isSpare(strip, strip[r]) && !isDeskAnchor(strip[r].name))
          wsIds.push(strip[r].id);
      }
    } else {
      const lanes = ds.parkedLanesOf(m, label);
      for (var l = 0; l < lanes.length; l++)
        wsIds.push(lanes[l].id);
      for (var a = 0; a < m.park.length; a++) {
        if (anchorLabelIn(m.park[a].name, key) === label && m.park[a].isOccupied)
          wsIds.push(m.park[a].id);
      }
    }
    var ids = [];
    const wins = CompositorService.windows;
    for (var w = 0; w < wins.count; w++) {
      if (wsIds.indexOf(wins.get(w).workspaceId) !== -1)
        ids.push(wins.get(w).id);
    }
    return ids;
  }

  // Middle-click on a pill: gracefully close every window on that workspace (apps with
  // unsaved state get to prompt). Only a REQUEST is recorded here; the reconciler
  // issues the close commands, so a busy runner or an in-flight switch can never
  // silently swallow the click (it retries on the next pass). Each window is asked
  // exactly once (sentCloseIds), and a runtime-added workspace is removed automatically
  // once its last lane empties out; declared ones remain, empty.
  property var sentCloseIds: ({})

  // The close gesture's acknowledgment, driven by the VERBS rather than by the pills: a
  // close asked for anywhere washes red on every surface showing that workspace or lane
  // — bar capsule, overview strip pill, bar lane pill, overview lane label. It exists
  // because a close is a REQUEST: the reconciler issues it a pass later, and an app with
  // unsaved state can sit on its prompt for as long as it likes, so a middle-click on a
  // pill that then does not visibly change reads as a click that went nowhere.
  //
  // Set INSIDE the verbs, past their guards, so a click they drop on purpose (a relabel
  // in flight) never flashes — a wash for a click that did nothing would be worse than
  // no feedback at all. One target of each kind at a time: the gesture aims at exactly
  // one pill. Desktops are held by qualified label, lanes by the stable lane id, which
  // is also what the bar's patched lane pill has to compare against.
  property string closeFlashDesk: ""
  property int closeFlashLaneId: -1
  // Long enough to read against the pills' own 150ms tone fades, short enough to be gone
  // before the close it acknowledges lands.
  readonly property int closeFlashMs: 420

  Timer {
    id: closeFlashDeskTimer
    interval: root.closeFlashMs
    onTriggered: root.closeFlashDesk = ""
  }

  Timer {
    id: closeFlashLaneTimer
    interval: root.closeFlashMs
    onTriggered: root.closeFlashLaneId = -1
  }

  function closeDesktop(label, key) {
    // Never armed mid-batch: a relabel in flight renames labels under the request,
    // and a close recorded against the old numbering closes the wrong workspace.
    // Dropping the click is fine — the strip repaints inside a second.
    if (switching)
      return;
    pendingClose = qualLabel(label, key === undefined ? "" : key);
    sentCloseIds = ({});
    closeFollowupTimer.restart();
    closeWatchDeskLast = -1;
    closeWatchTimer.restart();
    reconcileSoon();
    closeFlashDesk = pendingClose;
    closeFlashDeskTimer.restart();
  }

  // The quit CHORDS (Mod+Alt+Q, Hyper+Q) confirm before they sweep; the pointer paths
  // stay direct, because middle-click already aims at exactly one pill. The first press
  // arms this gate and shows the toast pill naming what a second press will close; the
  // same chord again while armed executes, and letting the timer lapse cancels — there
  // is no dismiss key to learn. Kind+target keep the two chords from confirming each
  // other, and the second press re-resolves what it is standing on, so an armed pill
  // can never authorize a close on anything it did not name.
  property string confirmCloseKind: ""
  property string confirmCloseTarget: ""

  Timer {
    id: confirmCloseTimer
    interval: 2500
    repeat: false
  }

  // Quit prompts and their outcomes go to the NOTIFICATION AREA, not a toast, by
  // preference. The arm prompt's expire timeout is exactly
  // confirmCloseTimer's window, so the notification is on screen for precisely as long
  // as a second press would land. notify-send -p prints the notification id and -r
  // replaces it, so rapid re-arms and the arm->canceled sequence update one
  // notification instead of stacking.
  //
  // A replace id is only good while the notification it names is still up. Quickshell's
  // server updates a notification it still tracks and DROPS the request outright for one
  // it does not - notify-send returns the id, nothing reaches the screen and nothing
  // reaches the history (measured: every quit prompt after the first in a Noctalia
  // lifetime vanishes, so the second chord you press arms a real close silently). So the id has to expire with its notification, which is what the timer
  // below does; anything after that goes out fresh. Dismissing a prompt by hand inside
  // its 2.5s window still strands the id and eats the next one - accepted, there is no
  // reason to click a prompt that outlives itself by two seconds.
  property int quitNotifyId: 0

  Timer {
    id: quitNotifyLife
    repeat: false
    onTriggered: root.quitNotifyId = 0
  }

  Process {
    id: quitNotifyProc
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        var n = parseInt(this.text.trim());
        if (!isNaN(n))
          root.quitNotifyId = n;
      }
    }
  }

  // app is the notification's source name, and the two chords do not share one:
  // "Workspaces" for Mod+Alt+Q, "Lanes" for Hyper+Q (the word the lane-ceiling toast in
  // newLaneScript already uses). It is the third place the card says which level you are
  // about to close, after the summary's kind and the pill text it quotes.
  function quitNotify(app, summary, body, ms) {
    Logger.i("NiriDesktops", "quit prompt: " + app + ": " + summary + " / " + body + " (" + ms + "ms)");
    var cmd = ["notify-send", "-p", "-a", app, "-t", String(ms), summary, body];
    if (quitNotifyId > 0)
      cmd.splice(1, 0, "-r", String(quitNotifyId));
    quitNotifyProc.command = cmd;
    quitNotifyProc.running = true;
    // Started at spawn, not when the id comes back on stdout: the count has to cover the
    // notification's whole life, and a few ms of extra caution at the tail costs nothing.
    quitNotifyLife.interval = ms;
    quitNotifyLife.restart();
  }

  // A window sent to another workspace leaves without taking the focus, which is the point
  // and also the problem: silence is indistinguishable from a chord that did not fire. So
  // the send announces itself, in the same words the lane binds use (send-to-workspace,
  // desktop/niri/niri-send-to-workspace.nix) - "Sent to <place>" over the window's own
  // title. Detached and fire-and-forget: two sends are two facts with two destinations, so
  // unlike the quit prompts above there is no -p/-r id worth keeping, and nothing here
  // needs the id back.
  function sendNotify(where, win) {
    const body = win ? (win.title || win.appId || "Window") : "Window";
    Quickshell.execDetached(["notify-send", "-a", "Windows", "-t", "3000", "Sent to " + where, body]);
  }

  function confirmedClose(kind, target) {
    if (confirmCloseTimer.running && confirmCloseKind === kind && confirmCloseTarget === target) {
      confirmCloseTimer.stop();
      return true;
    }
    confirmCloseKind = kind;
    confirmCloseTarget = target;
    confirmCloseTimer.restart();
    return false;
  }

  // Keybind entry (Mod+Alt+Q): closeDesktop aimed at the workspace you are on, behind
  // the double-press gate.
  function closeCurrent() {
    const key = resolveFocusedSetKey(readModel());
    const row = rowOf(key);
    if (row === null || row.activeIndex < 0) {
      Logger.i("NiriDesktops", "closeCurrent: no active workspace (set " + (key === "" ? "primary" : key) + ")");
      return;
    }
    const label = row.pills[row.activeIndex].label;
    if (confirmedClose("desktop", qualLabel(label, key))) {
      closeDesktop(label, key);
      return;
    }
    // The prompt names the KIND and then quotes the pill: "Close workspace: 2 - Work".
    // Both halves are needed. The kind is what separates this chord from Hyper+Q one
    // level down, and the two used to read identically ("Workspace N") whichever one
    // you pressed. The pill text is the reference you can check against the bar without
    // translating - displayName alone drops the number once a workspace is named, and
    // the label IS the number you press to reach it.
    quitNotify("Workspaces",
               "Close workspace: " + deskLabelText(deskSet(key), label),
               "Press again to quit",
               confirmCloseTimer.interval);
  }

  // The same gesture one level down: middle-click a lane and every window on it is
  // asked to close, then the lane evaporates on its own through the sweep. Takes an
  // index at the boundary and resolves it to a stable lane id immediately, the
  // same shape as startLaneRename, and refuses the trailing spare for the same reason
  // (it holds nothing, and it is niri's, not a lane).
  //
  // key names the set to resolve the index against; omitted means the focused
  // display's, which is what the keybind and the IPC verb mean. The overview labels
  // pass their OWN display's key: lane indices are per-output, so a middle-click on
  // another display's column would otherwise close that index on the display holding
  // the keyboard.
  property int pendingCloseLaneId: -1
  property var sentCloseLaneIds: ({})

  function closeLane(idxStr, key) {
    if (switching)
      return; // same rule as closeDesktop: indices are shifting under the click
    const idx = parseInt(idxStr, 10);
    if (isNaN(idx))
      return;
    const m = readModel();
    const strip = deskSet(key === undefined ? resolveFocusedSetKey(m) : key).strip(m);
    for (var i = 0; i < strip.length; i++) {
      if (strip[i].idx === idx && !isSpare(strip, strip[i])) {
        closeLaneById(strip[i].id);
        return;
      }
    }
  }

  // Keybind entry (Hyper+Q): closeLane aimed at the lane you are standing on, behind
  // the same double-press gate as closeCurrent. Keyed on isActive rather than
  // isFocused for the reason startCurrentLaneRename is. The spare is refused before
  // the gate, not just inside closeLane: it holds nothing, so quitting it could not
  // mean anything, and arming a confirmation for a no-op would show a pill a second
  // press does nothing with.
  function closeCurrentLane() {
    const m = readModel();
    const strip = deskSet(resolveFocusedSetKey(m)).strip(m);
    for (var i = 0; i < strip.length; i++) {
      if (!strip[i].isActive)
        continue;
      if (isSpare(strip, strip[i]))
        return;
      if (confirmedClose("lane", String(strip[i].id))) {
        closeLaneById(strip[i].id);
      } else {
        // The lane twin of closeCurrent's prompt: kind, then the lane's own pill text.
        // "Lane" is the word this repo and the hotkey overlay use for a niri workspace,
        // and idx is the number you press (Mod+N) to reach it.
        quitNotify("Lanes",
                   "Close lane: " + laneLabelText(strip[i].idx, laneDisplayName(strip[i].name)),
                   "Press again to quit",
                   confirmCloseTimer.interval);
      }
      return;
    }
  }

  function closeLaneById(id) {
    if (switching)
      return;
    pendingCloseLaneId = id;
    sentCloseLaneIds = ({});
    closeWatchLaneLast = -1;
    closeWatchTimer.restart();
    reconcileSoon();
    closeFlashLaneId = id;
    closeFlashLaneTimer.restart();
  }

  // "New lane" is really "go to the spare": niri keeps exactly one unnamed empty
  // lane at the end of every strip, and it becomes a real lane the moment a window
  // lands on it (the reconciler then names it into the active workspace). It earns a
  // keybind because the spare's index slides as lanes come and go, so no fixed Mod+<n>
  // can point at it. If the last lane is somehow occupied, focusing it is still the
  // closest sane answer.
  //
  // A fresh one-shot per press, the same pattern as cycleSameAppScript, and for the
  // same reason: this dispatches by INDEX, and indexes renumber under every park and
  // unpark, so a model snapshot is exactly the wrong source during and just after a
  // switch or a session restore — the stale last-index pointed at a mid-flight lane
  // (or nothing) and the key read as dead precisely when the user had just recovered
  // a session. The spare is the max index on the focused output, queried from niri at
  // the moment of the press.
  readonly property string newLaneScript: `
    ws=$(niri msg --json workspaces) || exit 0
    idx=$(jq -rn --argjson ws "$ws" '
      ($ws | map(select(.is_focused)) | first) as $fws
      | if $fws == null then empty
        else ($ws | map(select(.output == $fws.output)) | max_by(.idx) | .idx) end
    ')
    # Ten lanes per strip is the ceiling, the same ten the digit row reaches (Mod+1-9,
    # Mod+0) and the same reason the desktop ceiling exists: a lane no key can address is
    # a trap. The count includes niri's trailing spare, which is exactly one and is not a
    # lane until something lands on it, so eleven entries means ten real lanes and the
    # spare has nowhere left to graduate to. The check is HERE rather than in QML for the
    # reason the script exists at all: the model snapshot is stale precisely during the
    # switches this key gets pressed after.
    if [ -n "$idx" ] && [ "$idx" -gt 10 ]; then
      notify-send -a "Lanes" -t 3000 "Ten lanes is the ceiling" \
        "The digit row stops at Mod+0. Quit one with Hyper+Q first." || true
      exit 0
    fi
    [ -n "$idx" ] && exec niri msg action focus-workspace "$idx"
  `

  function newLane() {
    Quickshell.execDetached(["sh", "-c", newLaneScript, "new-lane"]);
  }

  // Apps prompting about unsaved state or running processes do so INVISIBLY on a
  // hidden workspace, which reads as "the workspace just will not close". If windows
  // survive the close requests, bring the user there so the prompts can be answered.
  Timer {
    id: closeFollowupTimer
    interval: 2000
    repeat: false
    onTriggered: {
      if (root.pendingClose === "")
        return;
      const fq = root.parseQual(root.pendingClose);
      const fRow = root.rowOf(fq.key);
      if (fRow === null)
        return;
      for (var i = 0; i < fRow.pills.length; i++) {
        if (fRow.pills[i].label === fq.label && fRow.pills[i].count > 0 && i !== fRow.activeIndex) {
          root.switchToIndex(i, fq.key);
          return;
        }
      }
    }
  }

  // A sweep that stops making progress gives up instead of staying armed. A pending
  // close outlives every refusal (a Cancel on an app's own dialog, above all), and
  // while it is armed the reconciler keeps closing anything that later lands on the
  // target - the "stuck in a closing loop" failure. Progress is the
  // surviving-window count falling: while prompts are being answered it keeps
  // dropping and patience resets; two quiet checks in a row mean the close was
  // refused, so retire it and say so. Retiring only stops FUTURE close requests -
  // windows already asked still close if their prompts are answered; the target just
  // no longer finishes (auto-switch, removal), and a fresh double-press starts over.
  property int closeWatchDeskLast: -1
  property int closeWatchLaneLast: -1

  Timer {
    id: closeWatchTimer
    interval: 5000
    repeat: true
    onTriggered: {
      if (root.pendingClose === "" && root.pendingCloseLaneId === -1) {
        root.closeWatchDeskLast = -1;
        root.closeWatchLaneLast = -1;
        closeWatchTimer.stop();
        return;
      }
      const m = root.readModel();
      if (root.pendingClose !== "") {
        const wq = root.parseQual(root.pendingClose);
        const wDs = root.deskSet(wq.key);
        const wActive = wDs.active(m, wDs.labels(m));
        const n = root.desktopWindowIds(m, wq.key, wq.label, wq.label === wActive).length;
        if (n > 0 && n === root.closeWatchDeskLast) {
          root.quitNotify("Workspaces",
                          "Close canceled: " + root.deskLabelText(wDs, wq.label),
                          "Workspace kept " + n + (n === 1 ? " window." : " windows."), 5000);
          root.pendingClose = "";
          root.closeWatchDeskLast = -1;
        } else {
          root.closeWatchDeskLast = n;
        }
      }
      if (root.pendingCloseLaneId !== -1) {
        var lane = null;
        for (var i = 0; i < m.real.length; i++) {
          if (m.real[i].id === root.pendingCloseLaneId)
            lane = m.real[i];
        }
        var n2 = 0;
        const wins = CompositorService.windows;
        for (var w = 0; w < wins.count; w++) {
          if (wins.get(w).workspaceId === root.pendingCloseLaneId)
            n2++;
        }
        if (lane !== null && n2 > 0 && n2 === root.closeWatchLaneLast) {
          root.quitNotify("Lanes",
                          "Close canceled: " + root.laneLabelText(lane.idx, root.laneDisplayName(lane.name)),
                          "Lane kept " + n2 + (n2 === 1 ? " window." : " windows."), 5000);
          root.pendingCloseLaneId = -1;
          root.closeWatchLaneLast = -1;
        } else {
          root.closeWatchLaneLast = n2;
        }
      }
    }
  }

  function step(delta) {
    stepIn(resolveFocusedSetKey(readModel()), delta);
  }

  function stepIn(key, delta) {
    const row = rowOf(key);
    if (row === null || row.pills.length === 0)
      return;
    const cur = intentOf(key) >= 0 ? intentOf(key) : (row.activeIndex >= 0 ? row.activeIndex : 0);
    switchToIndex(((cur + delta) % row.pills.length + row.pills.length) % row.pills.length, key);
  }

  // Send the focused window to another workspace without following it (its lanes stay
  // hidden). Lands on the workspace's last-focused lane; an empty workspace gets the window
  // seeded onto its anchor, converted into a real lane on the next switch there.
  function moveWindowToIndex(i, key) {
    const k = key === undefined ? "" : key;
    const row = rowOf(k);
    if (switching || row === null || i < 0 || i >= row.pills.length || i === row.activeIndex)
      return;
    const target = row.pills[i].label;
    const m = readModel();
    if (!m.parkExists)
      return;
    const win = CompositorService.getFocusedWindow();
    if (!win)
      return;

    const ds = deskSet(k);
    const tLanes = ds.parkedLanesOf(m, target);
    const lf = ds.get("lastFocused") || ({});
    var dest = null;
    if (lf[target] !== undefined) {
      for (var v = 0; v < tLanes.length; v++) {
        if (tLanes[v].name === lf[target])
          dest = lf[target];
      }
    }
    if (dest === null && tLanes.length > 0)
      dest = tLanes[0].name;
    if (dest === null)
      dest = ds.anchorName(target);
    runSerial([["move-window-to-workspace", "--window-id", String(win.id), "--focus", "false", dest]]);
    // Named the way the quit prompts name a workspace: "Workspace 2", or the name you typed
    // in parentheses after it, so one workspace reads the same wherever it is announced.
    const custom = customNameFor(ds, target);
    sendNotify(defaultDeskName + " " + target + (custom !== "" ? " (" + custom + ")" : ""), win);
  }

  // ---------- quick switcher: browse in page order, travel once ----------
  //
  // Alt+Tab / Alt+Shift+Tab (config.kdl). Design and revisions:
  // subsystems/window-management/2026-08-22_quick-switcher-rebuild.md. The walk is
  // PAGE ORDER, not recency: a workspace reads like a page (its lanes as rows, each
  // lane's windows left to right), and finishing a page steps onto the next
  // workspace. Recency is the other switcher - niri's own recent-windows on
  // Mod+Tab. The session is SCOPED to the screen holding the keyboard: the main
  // output walks its workspace strip, any other output walks its own windows, and
  // every screen's map draws only its own content - no display names anywhere.
  //
  // LOOK FIRST, THEN MOVE (2026-08-25). The opening press only draws the map, on the
  // window you are already on. Presses after it move the highlight, and nothing else:
  // focus does not follow, so the screen never travels while you are reading it. The
  // one focus change happens at commit - Alt release, Return, or a card click - which
  // is also what makes Escape free. The map stays up for as long as Alt is held; it
  // doubles as a windows overview without Mod+D.
  //
  // The quickGrab surface at the bottom of this file is up for exactly the
  // session's lifetime; it sees what niri binds cannot: the ALT RELEASE
  // (commit), Escape (cancel), Return (commit), arrows
  // (step). Steps arrive here as repeated verb calls - niri processes its binds
  // before the grab sees anything, and bind repeat stays ON - so autorepeat
  // bursts at the keyboard's 50Hz are collapsed to a readable scroll by the
  // burst throttle. A release that beats the grab entirely (sub-grab-latency
  // tap) leaves the map standing with no session keyboard: any unmodified
  // keypress closes it instantly (that is someone typing at their new window),
  // a click commits, and the absolute session cap is the backstop.
  //
  // MRU is tracked and gated during a session, so browsing never scrambles recency.
  // Nothing in this switcher walks it as of 2026-08-25: every hop is page order, and
  // recency belongs to niri's own `recent-windows` switcher on Mod+Tab, which keeps
  // its own order in the compositor. The ledger stays because it is one array assignment
  // per focus change and it is the only recency record on this side; the gate below
  // (qsActive, pendingFocusWindowId) is what makes it trustworthy, and that is worth
  // keeping correct rather than rebuilding the next time something wants it.
  property var mruIds: []
  property bool qsActive: false
  property bool qsMapVisible: false
  property var qsWalk: []          // frozen at session start, page order: [{id,title,appId,icon}]
  property var qsMapByOutput: ({}) // per-screen maps: {output: [{label,title,active,lanes:[{title,order,wins}]}]}
  property string qsScope: ""      // the output the session walks
  property int qsIndex: 0
  property int qsAnchorId: -1
  property var qsGrabScreen: null // the output holding the keyboard at session start
  property double qsLastCallMs: 0
  property double qsLastAppliedMs: 0

  // Tunables. qsBurstGap: verb calls closer than this are keyboard autorepeat,
  // not human taps (50Hz = 20ms apart; nobody taps at 20ms). qsBurstApply:
  // minimum spacing of APPLIED steps inside such a burst. qsSessionCap: absolute
  // backstop - a session this old commits wherever the selection sits (covers a
  // wedged grab; a ghost map with no input dies here at the latest).
  readonly property int qsBurstGap: 60
  readonly property int qsBurstApply: 140
  readonly property int qsSessionCap: 45000

  Connections {
    target: CompositorService
    function onActiveWindowChanged() {
      root.updateMru();
    }
  }

  function updateMru() {
    if (qsActive)
      return; // session flips must not scramble recency mid-browse
    // Same reason, for the other two-step focus: a jump to a window on a workspace that
    // is not on screen switches there FIRST, and that switch focuses the destination's
    // last-focused lane before the deferred focus lands on the window that was asked
    // for. That intermediate window is scaffolding, not somewhere you went, and
    // recording it put it at the head of recency - so the tap that is supposed to take
    // you back where you came from took you to a window you never visited. Measured
    // 2026-08-23: focus A, focus B a workspace away, and recency read [B, C, A].
    // pendingFocusWindowId is set for exactly the span between the two, and settleTimer
    // clears it before the real destination's focus event arrives.
    //
    // The age check is the safety, not the gate: a switch that never settles (its
    // display went offline mid-hop) would strand the id, and a permanently gated MRU
    // fails silently. A switch dispatches and settles well inside 400ms, so anything
    // older than this is stale by a wide margin.
    if (pendingFocusWindowId !== -1 && (Date.now() - pendingFocusAtMs) < 2000)
      return;
    const w = CompositorService.getFocusedWindow();
    if (!w)
      return;
    mruIds = [w.id].concat(mruIds.filter(i => i !== w.id)).slice(0, 50);
  }

  // The whole strip as pages: every occupied lane of every workspace, its windows
  // attached, and the flattened page-order walk. Lanes resolve to workspaces the
  // way focusWindowAnywhere routes a hidden choice: real-output lanes are the
  // active workspace; parked lanes resolve lane name, then foreign membership,
  // then anchor name. Hidden workspaces order their lanes by the recorded
  // laneOrder (park idx is meaningless; switch-in applies the recording),
  // unrecorded names after recorded ones. Stream-output windows belong to
  // neither strip; a window whose lane resolves to no workspace still rows up in
  // a trailing "elsewhere" page rather than becoming unreachable.
  function qsBuildModel() {
    const m = readModel();

    var laneOf = ({});
    // Each online set's on-screen occupied lanes belong to its active workspace.
    const qsRows = deskRows.filter(rr => rr.online && rr.pills.length > 0);
    for (var rs = 0; rs < qsRows.length; rs++) {
      const qRow = qsRows[rs];
      const qStrip = deskSet(qRow.key).strip(m);
      for (var r = 0; r < qStrip.length; r++) {
        const ws = qStrip[r];
        if (!ws.isOccupied || isDeskAnchor(ws.name))
          continue; // the spare and scaffold lanes hold nothing to switch to
        laneOf[ws.id] = ({ "desk": qualLabel(qRow.activeLabel, qRow.key), "order": ws.idx, "title": laneDisplayName(ws.name), "wins": [] });
      }
    }
    // Parked lanes resolve to their own set and label (qualified, so two sets'
    // "2"s stay apart). Retired recovery lanes stay out: the recovery area is
    // their surface, not the switcher.
    for (var p = 0; p < m.park.length; p++) {
      const ws = m.park[p];
      if (!ws.isOccupied)
        continue;
      var q = null;
      const pd = parseDesk(ws.name);
      if (pd !== null) {
        if (pd.gen !== null)
          continue;
        q = ({
               "key": pd.key,
               "label": pd.label
             });
      } else {
        const pf = fmLookup(ws.name);
        if (pf !== null)
          q = ({
                 "key": pf.key,
                 "label": pf.label
               });
      }
      const rec = q !== null ? ((dsGet(q.key, "laneOrder") || ({}))[q.label] || []) : [];
      const li = rec.indexOf(ws.name);
      laneOf[ws.id] = ({
                         "desk": q === null ? "" : qualLabel(q.label, q.key),
                         "order": li !== -1 ? li : 500 + ws.idx,
                         "title": laneDisplayName(ws.name),
                         "wins": []
                       });
    }
    // Lanes on outputs that are no set's display (the parked stream plug, a
    // display mid-transition): each such output keeps its own screen-scoped,
    // headerless page — those windows are still real to someone looking at that
    // screen. Only park stays ignored.
    for (var o = 0; o < m.all.length; o++) {
      const ows = m.all[o];
      if (ows.output === m.realName || ows.output === parkOutput || m.managedKeys.indexOf(ows.output) !== -1)
        continue;
      if (!ows.isOccupied)
        continue;
      laneOf[ows.id] = ({ "desk": "out:" + ows.output, "order": ows.idx, "title": laneDisplayName(ows.name), "wins": [] });
    }

    const wins = CompositorService.windows;
    for (var i = 0; i < wins.count; i++) {
      const win = wins.get(i);
      const lane = laneOf[win.workspaceId];
      if (lane === undefined)
        continue;
      var icon = win.appId;
      const appEntry = ThemeIcons.findAppEntry(win.appId);
      if (appEntry && appEntry.icon)
        icon = appEntry.icon;
      lane.wins.push({
                       "id": win.id,
                       "title": win.title || win.appId || "",
                       "appId": win.appId || "",
                       "icon": icon || "application-x-executable"
                     });
    }

    // Partition per OUTPUT: the switcher is scoped to the screen being looked
    // at, and each screen's map shows only its own content. Every online set's
    // display carries ITS OWN workspace pages (strip order, hidden workspaces
    // included - they are what that screen represents); any other occupied
    // output gets one HEADERLESS page of its own lanes, no display names
    // anywhere. The walk is the focused output's pages flattened.
    var byOutput = ({});
    var byLabel = ({});
    var primaryDesks = null;
    for (var rs2 = 0; rs2 < qsRows.length; rs2++) {
      const qRow2 = qsRows[rs2];
      const qDs = deskSet(qRow2.key);
      var pages = [];
      for (var d = 0; d < qRow2.pills.length; d++) {
        const g = ({
                     "label": qRow2.pills[d].label,
                     "title": displayLabelFor(qDs, qRow2.pills[d]),
                     "active": d === qRow2.activeIndex,
                     "lanes": []
                   });
        pages.push(g);
        byLabel[qualLabel(qRow2.pills[d].label, qRow2.key)] = g;
      }
      if (qRow2.output !== null)
        byOutput[qRow2.output] = pages;
      if (qRow2.key === "")
        primaryDesks = pages;
    }
    var stray = ({ "label": "", "title": "", "active": false, "lanes": [] });
    const laneIds = Object.keys(laneOf);
    for (var l = 0; l < laneIds.length; l++) {
      const lane = laneOf[laneIds[l]];
      if (lane.wins.length === 0)
        continue;
      lane.wins.sort((a, b) => a.id - b.id); // column position is not in the model
      if (byLabel[lane.desk] !== undefined) {
        byLabel[lane.desk].lanes.push(lane);
      } else if (lane.desk.startsWith("out:")) {
        const oname = lane.desk.slice(4);
        if (byOutput[oname] === undefined)
          byOutput[oname] = [({ "label": lane.desk, "title": "", "active": false, "lanes": [] })];
        byOutput[oname][0].lanes.push(lane);
      } else {
        stray.lanes.push(lane);
      }
    }
    if (stray.lanes.length > 0) {
      if (primaryDesks !== null)
        primaryDesks.push(stray);
      else if (m.realName !== null && byOutput[m.realName] === undefined)
        byOutput[m.realName] = [stray];
    }

    // Scope: the output holding the keyboard, falling back to the main strip.
    var scope = m.focused !== null ? m.focused.output : m.realName;
    if (scope === parkOutput || byOutput[scope] === undefined)
      scope = m.realName;
    var walk = [];
    const scopeDesks = byOutput[scope];
    for (var g2 = 0; g2 < scopeDesks.length; g2++) {
      scopeDesks[g2].lanes.sort((a, b) => a.order - b.order);
      for (var l2 = 0; l2 < scopeDesks[g2].lanes.length; l2++) {
        const laneWins = scopeDesks[g2].lanes[l2].wins;
        for (var w2 = 0; w2 < laneWins.length; w2++)
          walk.push(laneWins[w2]);
      }
    }
    // Non-scope screens still draw their own maps; sort their lanes too.
    const outs = Object.keys(byOutput);
    for (var s = 0; s < outs.length; s++) {
      if (outs[s] === scope)
        continue;
      const ds = byOutput[outs[s]];
      for (var g3 = 0; g3 < ds.length; g3++)
        ds[g3].lanes.sort((a, b) => a.order - b.order);
    }
    return ({ "walk": walk, "byOutput": byOutput, "scope": scope });
  }

  // Verb entry: the FIRST call only opens the map, on the window you are already
  // standing on. Later calls move the selection in page order, forward or backward.
  // Nothing is focused until the session commits (Alt release, Return, or a click),
  // so the screen holds still for the whole browse - see qsStep.
  function quickSwitch(dir) {
    if (CompositorService.overviewActive || root.editOpen)
      return; // those surfaces own the keyboard; contending grabs help nobody
    const now = Date.now();
    if (qsActive) {
      const burst = (now - qsLastCallMs) < qsBurstGap;
      qsLastCallMs = now;
      if (burst && (now - qsLastAppliedMs) < qsBurstApply)
        return;
      qsLastAppliedMs = now;
      qsStep(dir);
      return;
    }
    // Fresh model reads are async: they help the map's NEXT build, not this one -
    // correctness rides the event stream and its reconnect layer (recorded
    // deviation in the subsystem doc).
    Niri.refreshWorkspaces();
    Niri.refreshWindows();
    const focused = CompositorService.getFocusedWindow();
    qsAnchorId = focused ? focused.id : -1;
    const model = qsBuildModel();
    // The session opens even with one or zero windows in this display's walk: each
    // display carries its own (often small) set now, and a chord that silently does
    // nothing reads as broken from that display's side. With nothing to step to the
    // map still says what this display holds, Alt release commits as a no-op re-focus,
    // Escape cancels.
    if ((model.byOutput[model.scope] || []).length === 0)
      return; // not even a page to draw (no set on this output at all)
    qsWalk = model.walk;
    qsMapByOutput = model.byOutput;
    qsScope = model.scope;
    qsLastCallMs = now;
    qsLastAppliedMs = now;
    // The grab must sit on the SCOPE output - the one holding the keyboard - not
    // sessionScreen: an exclusive-grab layer only receives keys on the focused
    // output (the rename-capture lesson at the top of this file), and a
    // Moonlight session's focus lives on the stream output while sessionScreen
    // deliberately never does. Chosen before the surface maps.
    const grabScreen = Quickshell.screens.find(s => s.name === model.scope) ?? null;
    qsGrabScreen = grabScreen !== null ? grabScreen : root.sessionScreen;
    qsActive = true; // gates updateMru for the session
    var anchorPos = -1;
    for (var a = 0; a < model.walk.length; a++) {
      if (model.walk[a].id === qsAnchorId) {
        anchorPos = a;
        break;
      }
    }
    // The opening press SELECTS NOTHING NEW: it lands on the window you are already
    // standing on and draws the map around it (2026-08-25). It used to hop on the
    // first press - first to the most recent window, then to the spatial neighbour -
    // and both spent the press that opens the map on a move you had not chosen yet,
    // which is the wrong order: look first, then move. Recency lives on Mod+Tab now
    // (niri's own recent-windows switcher), so this chord has no reason to guess.
    //
    // anchorPos == -1 means the focused window is not in this walk at all (focus on a
    // layer surface, or on another output): index 0 is then the only honest start.
    // dir is deliberately unused here - forward and backward open identically, and the
    // direction only starts meaning something on the second press.
    qsIndex = anchorPos === -1 ? 0 : anchorPos;
    qsMapVisible = true;
    qsCapTimer.restart();
  }

  // Selection only. Focus does NOT follow a step any more (2026-08-25): stepping used
  // to dispatch focus on every applied step, which meant browsing dragged the screen
  // through every workspace on the way - the map is there so you do not have to travel
  // to look. The whole session is now one move, made once at commit.
  function qsStep(dir) {
    if (qsWalk.length === 0)
      return;
    qsIndex = (qsIndex + (dir < 0 ? qsWalk.length - 1 : 1)) % qsWalk.length;
  }

  // Arrow/Tab keys arriving at the grab: same step, with Qt's own isAutoRepeat
  // standing in for the burst heuristic.
  function qsKeyStep(dir, isRepeat) {
    const now = Date.now();
    if (isRepeat && (now - qsLastAppliedMs) < qsBurstApply)
      return;
    qsLastAppliedMs = now;
    qsStep(dir);
  }

  function qsSelectId(id) {
    for (var i = 0; i < qsWalk.length; i++) {
      if (qsWalk[i].id === id) {
        qsIndex = i;
        return;
      }
    }
  }

  // The session's ONE focus change: the selection is where you have been looking, and
  // this is the moment you travel to it. Committing onto the window you started on is
  // a no-op re-focus, which is what an opened-and-released chord should do.
  function qsCommit() {
    if (!qsActive)
      return;
    const target = qsWalk[qsIndex];
    qsClose();
    if (target !== undefined) {
      // Record the destination even when it is already focused: MRU was gated for the
      // whole session, so no focus-change event will do it for us.
      mruIds = [target.id].concat(mruIds.filter(i => i !== target.id)).slice(0, 50);
      focusWindowAnywhere(target.id);
    }
  }

  // Escape. Nothing to rewind since 2026-08-25 - focus never moved during the session,
  // so cancelling is just closing the map. Kept as its own verb because that is what
  // Escape means, and because quickCancel over IPC is how a keyboard-less session
  // (scripted verification) is ended.
  function qsCancel() {
    if (!qsActive)
      return;
    qsClose();
  }

  function qsClose() {
    qsActive = false;
    qsMapVisible = false;
    qsCapTimer.stop();
  }

  // The absolute backstop only. While Alt is held the map deliberately stays up
  // with NO idle timeout - it doubles as a windows overview - and the grab sees
  // the release whenever it arrives. This fires for a wedged grab or a ghost
  // session nobody touched, committing wherever the selection sits (a no-op
  // re-focus for the ghost, which now never moved the focus at all).
  Timer {
    id: qsCapTimer
    interval: root.qsSessionCap
    repeat: false
    onTriggered: root.qsCommit()
  }

  // macOS Cmd+` equivalent, workspace-scoped: focus the focused app's next window on the
  // focused window's own output (parked windows are never targets), in stable id
  // order, compositor-side with no UI. step is +1 forward (Mod+Grave) or -1 backward
  // (Mod+Shift+Grave), which is the same forward/backward pair macOS puts on Shift.
  //
  // Computed OUTSIDE the shell's model on purpose. niri kicks slow event-stream
  // readers and the C++ module never reconnects, leaving CompositorService's focus
  // view up to one liveness-poll interval (10s) stale - the chord then re-focused the
  // window already under the cursor, which reads as a dead key with the stream down.
  // A detached one-shot queries niri fresh at every press,
  // so the cycle stays correct with the stream dead, through shell restarts, and with
  // no model at all. Each press is its own process reading its own snapshot, so
  // rapid presses serialize by exec order instead of racing a shared view.
  //
  // Stable id order rather than MRU: this cycle has no UI to show you where you are,
  // so the order has to be one you can predict from the windows themselves. The
  // switcher menu is the visual one, because it draws the list it is walking. The
  // double modulo is for jq's C-style %, which keeps the dividend's sign on a
  // backward step off index 0.
  readonly property string cycleSameAppScript: `
    step="$1"
    ws=$(niri msg --json workspaces) || exit 0
    wins=$(niri msg --json windows) || exit 0
    id=$(jq -rn --argjson ws "$ws" --argjson wins "$wins" --argjson step "$step" '
      ($wins | map(select(.is_focused)) | first) as $f
      | ($ws | map(select($f != null and .id == $f.workspace_id)) | first) as $fws
      | ($ws | map(select($fws != null and .output == $fws.output) | .id)) as $wsids
      | ($wins
         | map(select($f != null and .app_id == $f.app_id
                      and (.workspace_id as $w | $wsids | index($w) != null)) | .id)
         | sort) as $ids
      | ($ids | length) as $n
      | (if $f == null then null else ($ids | index($f.id)) end) as $cur
      | if $cur == null or $n < 2 then empty
        else $ids[(($cur + $step) % $n + $n) % $n] end
    ')
    [ -n "$id" ] && exec niri msg action focus-window --id "$id"
  `

  function cycleSameApp(step) {
    Quickshell.execDetached(["sh", "-c", cycleSameAppScript, "cycle-same-app", String(step)]);
  }

  // Keybind surface (config.kdl spawns `noctalia-shell ipc call plugin:sc-niri-desktops ...`).
  IpcHandler {
    target: "plugin:sc-niri-desktops"

    // Keybind verbs resolve BARE positions on the focused display's set (chords act
    // where the keyboard is); an explicit "@<connector>" qualifier targets that
    // display's set from anywhere.
    function switchTo(desktop: string): void {
      const p = root.resolvePosition(desktop, true);
      if (p !== null)
        root.switchToIndex(p.index, p.key);
    }

    function next(): void {
      root.step(1);
    }

    function prev(): void {
      root.step(-1);
    }

    function moveWindowTo(desktop: string): void {
      const p = root.resolvePosition(desktop, true);
      if (p !== null)
        root.moveWindowToIndex(p.index, p.key);
    }

    // "Take me to this window", for focus-app (desktop/niri/niri-focus-app.nix), which
    // is what the mail chords and the routed workspace entries press. A plain
    // `niri msg action focus-window --id` is not enough on its own: a window on a
    // workspace that is not on screen sits on a lane parked on the invisible parking
    // output, and focusing it there hands the keyboard to a hidden output that the
    // focus watchdog immediately takes back — the chord reads as a dead key while the
    // window it was aimed at is very much running. focusWindowAnywhere switches to the
    // window's workspace first and focuses once the switch settles.
    //
    // Returns a status because the caller has to know whether to fall back, and the
    // exit status cannot tell it: `noctalia-shell ipc call` exits 0 with no shell
    // running and exits 0 again on "Function not found.", so a script reading rc would
    // conclude the focus happened and skip its own fallback every time.
    function focusWindow(window: string): string {
      const wid = parseInt(window, 10);
      if (isNaN(wid))
        return "refused: bad window id";
      return root.focusWindowAnywhere(wid) ? "ok" : "refused: no such window";
    }

    function shelfDebug(): string {
      var scrs = [];
      for (var i = 0; i < Quickshell.screens.length; i++) {
        const sc3 = Quickshell.screens[i];
        scrs.push({
                    "name": sc3.name,
                    "x": sc3.x,
                    "y": sc3.y,
                    "model": sc3.model,
                    "manufacturer": sc3.manufacturer
                  });
      }
      return JSON.stringify({
                              "screens": scrs,
                              "streamParked": root.streamParked,
                              "pendingLostWs": root.pendingLostWs,
                              "lostFrom": root.cfg().lostFrom || ({}),
                              "monitorNames": root.cfg().monitorNames || ({}),
                              "lostGroups": root.lostGroups,
                              "displays": root.cfg().displays || ({}),
                              "focusedSetKey": root.focusedSetKey
                            });
    }

    // The per-set rows, as reconcile last built them: every managed display's set
    // with its pills, plus which set holds the keyboard. The passive probe the
    // multi-display work is verified against.
    function desktopRows(): string {
      return JSON.stringify({
                              "rows": root.deskRows,
                              "focusedSetKey": root.focusedSetKey
                            });
    }

    function recoverLane(lane: string, desktop: string): string {
      return root.recoverLane(root.ipcText(lane), desktop);
    }

    function restoreLost(monitor: string): string {
      return root.restoreLost(monitor);
    }

    function recoverLostToNew(monitor: string): string {
      return root.recoverGroupToNew(monitor);
    }

    // Recovery-area verbs for RETIRED SETS (offline displays' workspaces): bring a
    // whole record back to a display, or lift one workspace of it into a live set.
    function restoreSet(recKey: string, target: string): string {
      return root.restoreSet(recKey, target);
    }

    function recoverWorkspace(recKey: string, label: string, target: string): string {
      return root.recoverWorkspace(recKey, label, target);
    }

    // Passive probe for the recovery machinery: the groups the overview draws, the
    // live display records, and the offline clocks.
    function recoveryState(): string {
      return JSON.stringify({
                              "groups": root.recoveryGroups,
                              "displays": root.cfg().displays || ({}),
                              "recovery": Object.keys(root.cfg().recovery || ({})),
                              "offlineSinceMs": root.offlineSinceMs
                            });
    }

    function addDesktop(): void {
      root.addDesktop(root.resolveFocusedSetKey(root.readModel()));
    }

    function renameDesktop(desktop: string, name: string): void {
      // ipcText: a multi-word name arrives split by the transport unless the
      // caller URI-encodes it; plain single-word callers pass through unchanged.
      const p = root.resolvePosition(desktop, false);
      if (p !== null)
        root.renameDesktop(p.label, root.ipcText(name), p.key);
    }

    function removeDesktop(desktop: string): void {
      const p = root.resolvePosition(desktop, false);
      if (p !== null)
        root.removeDesktop(p.label, p.key);
    }

    // Manager verbs (the Workspace Layout window / wslayout CLI). Unlike the
    // keybind verbs these RETURN a status string, because their caller is a
    // program that can report a refusal; see the manager-verbs section.
    function moveDesktop(from: string, to: string): string {
      return root.moveDesktop(from, to);
    }

    // The cross-display move: one workspace to another display's set, landing at
    // the end of its strip. display is a connector name ("primary" aliases like
    // createDesktopOn's).
    function moveDesktopTo(desktop: string, display: string): string {
      return root.moveDesktopTo(desktop, display);
    }

    function reorderLanes(desktop: string, order: string): string {
      return root.reorderLanes(desktop, order);
    }

    function moveLane(lane: string, desktop: string, position: string): string {
      return root.moveLane(lane, desktop, position);
    }

    function sendWindowTo(window: string, desktop: string): string {
      return root.sendWindowTo(window, desktop);
    }

    function newLaneFor(window: string): string {
      return root.newLaneFor(window);
    }

    // Background create for the manager's "+ New workspace": kind "" for empty,
    // "window" to seed with a dropped window, "lane" to adopt a dropped lane.
    function createDesktop(kind: string, ref: string): string {
      return root.createDesktop(kind, ref);
    }

    // The same create aimed at another display's set; display is a connector name
    // ("primary" or the primary connector aliases to the primary set).
    function createDesktopOn(display: string, kind: string, ref: string): string {
      return root.createDesktopIn(root.normalizeSetKey(display), kind, ref);
    }

    // Close every window on a named lane, wherever it lives; on an already
    // empty one, remove it. The manager's per-lane close.
    function closeWorkspace(name: string): string {
      return root.closeWorkspace(name);
    }

    function closeDesktop(desktop: string): void {
      const p = root.resolvePosition(desktop, false);
      if (p !== null)
        root.closeDesktop(p.label, p.key);
    }

    // Mod+Alt+Q, the opposite of Mod+Alt+N: closeDesktop aimed at the workspace you are
    // on, behind the double-press confirmation (first press arms and toasts, the same
    // chord again within the window sweeps). The close sweep already handles the
    // active case (switches to the neighbour first, keeps the last workspace standing,
    // just emptied).
    function closeCurrent(): void {
      root.closeCurrent();
    }

    // Mod+Alt+R. renameAt is the same thing aimed at a workspace you are not on.
    function renameCurrent(): void {
      root.startCurrentDesktopRename();
    }

    // Alt+Tab / Alt+Shift+Tab: the quick switcher. The first call opens the map on
    // the current window; calls while a session is alive move the selection.
    // Semantics live in the quick-switcher section.
    function quickSwitch(): void {
      root.quickSwitch(1);
    }

    function quickSwitchBack(): void {
      root.quickSwitch(-1);
    }

    // Dismiss a session from outside the grab: scripted verification, and an
    // emergency escape hatch should a session ever wedge. Same semantics as
    // Escape - close without committing, leaving focus where it already was.
    function quickCancel(): void {
      root.qsCancel();
    }

    // Passive probe for verifying the session without synthetic input (the house
    // rule): current session state and the walk's ids, JSON.
    function quickState(): string {
      return JSON.stringify({
                              "active": root.qsActive,
                              "map": root.qsMapVisible,
                              "scope": root.qsScope,
                              "anchor": root.qsAnchorId,
                              "index": root.qsIndex,
                              "walk": root.qsWalk.map(w => w.id),
                              "mru": root.mruIds.slice(0, 8)
                            });
    }

    function renameAt(desktop: string): void {
      const p = root.resolvePosition(desktop, false);
      if (p !== null)
        root.startRename(p.label, CompositorService.overviewActive ? "strip" : "bar", p.key);
    }

    // Rename a LANE (a real-strip lane) by its niri idx. Called by the patched
    // stock Lane widget's context-menu item (noctalia-lane-rename/); see the
    // lane-rename section for the validation and bookkeeping this routes through.
    function renameLane(idx: string): void {
      root.startLaneRename(idx);
    }

    // Hyper+R. The lane you are standing on, which is the only one a keybind can
    // mean; the trailing spare included, unlike the pointer path.
    function renameCurrentLane(): void {
      root.startCurrentLaneRename();
    }

    // Lane siblings of addDesktop / closeDesktop. newLane takes no argument because
    // there is only ever one place a new lane can be: the bottom of the strip.
    function newLane(): void {
      root.newLane();
    }

    function closeLane(idx: string): void {
      root.closeLane(idx);
    }

    // Hyper+Q. closeLane aimed at the lane you are standing on, the way
    // renameCurrentLane aims renameLane, behind the same double-press confirmation
    // as closeCurrent.
    function closeCurrentLane(): void {
      root.closeCurrentLane();
    }

    // Mod+Grave / Mod+Shift+Grave, the same pair as next/prev above one level down:
    // those walk workspaces, these walk the focused app's windows within one.
    function cycleSameApp(): void {
      root.cycleSameApp(1);
    }

    function cycleSameAppBack(): void {
      root.cycleSameApp(-1);
    }

    // Mod+Alt+Space / Mod+Ctrl+Space: the >win / >dwin lists as static browsable
    // menus, no release-commit.
    function windowMenu(mode: string): void {
      root.windowMenu(mode === "dwin" ? "dwin" : "win");
    }

  }

  // ---------- window menus: static browsable launcher lists ----------

  // The launcher core driving this screen's launcher, wherever it lives (SmartPanel
  // or the overlay layer).
  function launcherCore(screen) {
    if (Settings.data.appLauncher.overviewLayer)
      return PanelService.overlayLauncherCore;
    const panel = PanelService.getPanel("launcherPanel", screen);
    return panel ? panel.launcherCoreRef : null;
  }

  // Static window menus (Mod+Alt+Space every workspace, Mod+Ctrl+Space this one): the
  // >win / >dwin provider lists opened as a plain browsable menu - arrow through,
  // Enter, Escape, or type to filter, and the chord again closes it. The list leads
  // with the focused window in forward order, so Down from rest is "next window".
  // (The hold-to-cycle chord sessions that once shared these lists were retired for
  // the quick switcher above; the subsystem doc records why.)
  function windowMenu(mode) {
    // The session screen directly, NOT pluginApi.withCurrentScreen: that helper asks
    // the compositor model for the focused screen (null or stale whenever the menu
    // itself holds the keyboard, or the event stream is dead) and silently DROPS
    // calls while a previous detection is pending - observed live as lost steps and
    // the menu re-opening on another screen. Every single-instance surface of this
    // plugin is pinned to sessionScreen already.
    const screen = root.sessionScreen;
    if (screen === null)
      return;
    const match = mode === "dwin" ? ">dwin" : ">win";
    const core = launcherCore(screen);
    if (PanelService.isLauncherOpen(screen) && core !== null) {
      if (String(core.searchText).startsWith(match)) {
        // The instant path, not close(): see openWithoutAnimation.
        if (core.closeImmediately !== undefined)
          core.closeImmediately();
        else
          core.close();
      } else {
        // Launcher already holds the keyboard: niri has nothing to report, so the
        // last known anchor stands.
        PanelService.setLauncherSearchText(screen, match + " ");
      }
      return;
    }
    // Fresh model reads at open: the event stream may be dead (see the liveness
    // poll above) and the menu's list reads the central model.
    Niri.refreshWorkspaces();
    Niri.refreshWindows();
    root.withFreshAnchor(() => {
                           root.openWithoutAnimation();
                           PanelService.openLauncherWithSearch(screen, match + " ");
                         });
  }

  // The menu's fixed point. While the menu is open niri reports NO focused window
  // (the launcher holds the keyboard), so anything read from getFocusedWindow()
  // mid-menu goes null or stale - the leading-row rotation wobbled off it live
  // (observed 2026-08-19: rebuilds keyed on live focus lost the rotation).
  // Captured ONCE at menu entry and never re-read for the rest of the menu.
  //
  // Captured FRESH, not from the model: the same dead-event-stream failure that hit
  // the app cycle also fed this a stale focus (anchor 68 with 80 focused, observed
  // live), so the entry points hop through a one-shot
  // `niri msg --json focused-window` and open the menu in its continuation - ~30ms,
  // invisible next to the open itself. A probe that finds no focused window (the
  // convert branch runs with the launcher already holding the keyboard) keeps the
  // last known anchor instead of clearing it.
  property int switcherAnchorId: -1
  property var anchorContinuation: null

  Process {
    id: anchorProbe
    command: ["niri", "msg", "--json", "focused-window"]
    stdout: StdioCollector {
      onStreamFinished: {
        anchorFallbackTimer.stop();
        try {
          const w = JSON.parse(text);
          if (w && w.id !== undefined && w.id !== null)
            root.switcherAnchorId = w.id;
        } catch (e) {}
        const fn = root.anchorContinuation;
        root.anchorContinuation = null;
        if (fn)
          fn();
      }
    }
  }

  function withFreshAnchor(fn) {
    anchorContinuation = fn;
    // Restart per call: a probe wedged on a stuck niri IPC would otherwise leave
    // every future open waiting on a continuation that never runs.
    anchorProbe.running = false;
    anchorProbe.running = true;
    anchorFallbackTimer.restart();
  }

  // If the probe never answers, open anyway on the last known anchor - a slightly
  // stale wheel beats a chord that does nothing.
  Timer {
    id: anchorFallbackTimer
    interval: 300
    repeat: false
    onTriggered: {
      const fn = root.anchorContinuation;
      root.anchorContinuation = null;
      if (fn)
        fn();
    }
  }

  // The switcher has to POP: an animated open reads as input lag in a tap-commit
  // flow. SmartPanel has no per-panel animation switch (it binds the global setting,
  // readonly), so the global flag is suppressed around the open and restored on a
  // timer sized to also cover the late results resize. The CLOSE is deliberately NOT
  // covered: suppressing animations across SmartPanel's close choreography left
  // half-closed panels holding an exclusive keyboard grab (observed twice live as
  // "nothing can be focused" until a shell restart). The frequent closes - commit
  // and chord-toggle - go through closeImmediately() instead, the purpose-built
  // instant path that finalizes properly; only Escape keeps its 150ms fade.
  // In-memory only, and the restore writes back the value seen at suppression, so a
  // user who keeps animations off globally stays off.
  property bool animSuppressed: false
  property bool animPrevDisabled: false

  function openWithoutAnimation() {
    if (!animSuppressed) {
      animPrevDisabled = Settings.data.general.animationDisabled;
      animSuppressed = true;
    }
    Settings.data.general.animationDisabled = true;
    animRestoreTimer.restart();
  }

  Timer {
    id: animRestoreTimer
    interval: 700
    repeat: false
    onTriggered: {
      if (!root.animSuppressed)
        return;
      Settings.data.general.animationDisabled = root.animPrevDisabled;
      root.animSuppressed = false;
    }
  }

  // Focus a window wherever it lives. Visible lane: a plain focus. Parked
  // lane: resolve the window's workspace, switch there, and focus once the switch
  // settles - a bare focus-window on a parked window drops keyboard focus onto the
  // invisible parking output, where the focus watchdog yanks it straight back, which
  // reads as "choosing a hidden window does nothing".
  //
  // Returns whether the id named a live window, for the IPC verb below: its caller is
  // a script that has to fall back to plain niri when this shell cannot take the window.
  property int pendingFocusWindowId: -1
  property double pendingFocusAtMs: 0 // when it was set; updateMru's staleness check

  function focusWindowAnywhere(id) {
    const wins = CompositorService.windows;
    var wsId = -1;
    for (var i = 0; i < wins.count; i++) {
      if (wins.get(i).id === id)
        wsId = wins.get(i).workspaceId;
    }
    if (wsId === -1)
      return false;
    const m = readModel();
    var parked = null;
    for (var p = 0; p < m.park.length; p++) {
      if (m.park[p].id === wsId)
        parked = m.park[p];
    }
    if (parked === null) {
      Niri.dispatch(["focus-window", "--id", String(id)]);
      return true;
    }
    // Resolve the parked lane to its set and label, whichever display owns it, and
    // switch that set there; the deferred focus lands once the switch settles.
    var key = null;
    var label = null;
    const pd = parseDesk(parked.name);
    if (pd !== null && pd.gen === null) {
      key = pd.key;
      label = pd.label;
    } else if (pd === null) {
      const pf = fmLookup(parked.name);
      if (pf !== null) {
        key = pf.key;
        label = pf.label;
      }
    }
    if (key !== null && label !== null) {
      const fRow = rowOf(key);
      if (fRow !== null) {
        for (var d = 0; d < fRow.pills.length; d++) {
          if (fRow.pills[d].label === label) {
            pendingFocusWindowId = id;
            pendingFocusAtMs = Date.now();
            switchToIndex(d, key);
            return true;
          }
        }
      }
    }
    Niri.dispatch(["focus-window", "--id", String(id)]);
    return true;
  }

  // Anchors keep immutable internal labels ("1", "2", ...): niri recreates declared
  // lanes by their configured name, so renaming is purely presentational, stored
  // in plugin settings and applied everywhere the workspace is shown.
  // The name the user typed, "" when they never typed one. Separate from displayName
  // because the two callers want opposite things from an unnamed workspace: prose wants
  // the "Workspace N" stand-in, the pills and the rename editor want the empty string.
  function customName(label) {
    return customNameFor(deskSet(""), label);
  }

  function customNameFor(ds, label) {
    const names = ds.get("displayNames") || ({});
    return names[label] !== undefined ? String(names[label]) : "";
  }

  // Prose: toasts and anywhere a workspace is named in a sentence, where the index has to
  // be part of the name for it to identify anything.
  function displayName(label) {
    return displayNameFor(deskSet(""), label);
  }

  function displayNameFor(ds, label) {
    const custom = customNameFor(ds, label);
    if (custom !== "")
      return custom;
    return /^\d+$/.test(label) ? defaultDeskName + " " + label : label;
  }

  // What an unnamed workspace is called. A word, not "Workspace N": the index is
  // supplied by the pill format below and by displayName, so carrying it in the name
  // too would print it twice (the CLI mirrors the word as the "Workspace" stand-in).
  readonly property string defaultDeskName: "Workspace"

  // Pill text, on the strip and in the bar capsule alike: always "index - name",
  // with the default name standing in until you rename it ("1 - Workspace") — index
  // mode, by request 2026-08-23. The anchor label IS the workspace index, so every
  // workspace leads with the number you press to reach it, the same way the overview
  // lane pills do. No lane count: the pill is an identity, and the number of lanes
  // behind it was a second number competing with the index for what "1" meant.
  function displayLabel(desk) {
    return displayLabelFor(deskSet(""), desk);
  }

  function displayLabelFor(ds, desk) {
    return deskLabelText(ds, desk.label);
  }

  // The same text off a bare label, for callers that hold one without a desk object
  // (the quit prompts, which carry a qualified label through the confirmation).
  function deskLabelText(ds, label) {
    const custom = customNameFor(ds, label);
    return label + " - " + (custom === "" ? defaultDeskName : custom);
  }

  function renameDesktop(label, name, key) {
    const ds = deskSet(key === undefined ? "" : key);
    var names = ds.get("displayNames") || ({});
    const trimmed = String(name).trim();
    if (trimmed === "")
      delete names[label]; // back to the default "Workspace N"
    else
      names[label] = trimmed;
    ds.set("displayNames", names);
    reconcileSoon();
  }

  // Create a workspace at runtime and switch straight to it (creating silently in the
  // background reads as a no-op). One batch: the real strip's spare becomes the new
  // anchor, the current workspace's lanes get named and parked, the anchor parks too,
  // and focus lands on the fresh empty strip. Remembered in settings so the reconciler
  // recreates the anchor after a niri restart (runtime-named lanes do not survive
  // one, unlike the config.kdl-declared anchors).
  function addDesktop(key) {
    const k = key === undefined ? "" : key;
    const m = readModel();
    const ds = deskSet(k);
    if (!m.parkExists || runnerBusy || switching || !ds.online(m))
      return;
    const strip = ds.strip(m);
    if (strip.length === 0)
      return;
    const spare = strip[strip.length - 1];
    if (!isSpare(strip, spare))
      return;
    const out = ds.output(m);
    const labels = ds.labels(m);
    // A display with no set yet is the reconciler's bootstrap to seed, not addDesktop's:
    // with no active label there is nothing coherent to park.
    if (labels.length === 0)
      return;
    // Mint max+1, never lowest-free: a new workspace always lands at the END of the
    // strip. Lowest-free filled the gap a removal left, inserting the new workspace
    // mid-strip — and because it read only the model, WHICH number it minted depended
    // on how stale that snapshot was. The pool is the union of what the compositor
    // shows (minus tombstoned names on their way out) and what settings record, so
    // neither side's staleness can pick the label. With removeDesktop keeping labels
    // contiguous the two mints agree in the steady state.
    var maxL = 0;
    const pool = labels.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, qualLabel(l, k))).concat(ds.get("dynamicDesktops") || []);
    for (var mi = 0; mi < pool.length; mi++) {
      if (/^\d+$/.test(pool[mi]) && parseInt(pool[mi], 10) > maxL)
        maxL = parseInt(pool[mi], 10);
    }
    // 10-workspace-per-set ceiling: the Mod+Alt digit chords address 1-9 plus 0 for the
    // tenth, and a workspace no key can reach is a trap. The strip's + pill dims at the
    // same bound, and the lane strip carries the same ten for the same reason.
    if (maxL >= 10)
      return;
    const label = String(maxL + 1);
    const active = ds.active(m, labels);

    pendingNames = [];
    var cmds = [];
    // Index references resolve on the focused monitor; a keybind add always fires with
    // focus on this set's display, so the pin is only for programmatic callers.
    if (m.focused !== null && m.focused.output !== out)
      cmds.push(["focus-monitor", out]);
    cmds.push(["set-workspace-name", ds.anchorName(label), "--workspace", String(spare.idx)]);
    // niri spawns a fresh spare right below the newly named anchor; focus it up front
    // so focus never visits the parking output during the parks below (niri warps the
    // pointer on monitor-focus changes).
    cmds.push(["focus-workspace", String(spare.idx + 1)]);

    // Same leave-the-workspace routine as switching to an empty target: name every lane
    // first (index references stay valid while nothing moves), then park them.
    var curLanes = [];
    for (var c = 0; c < strip.length; c++) {
      var lane = strip[c];
      if (isSpare(strip, lane) || isDeskAnchor(lane.name))
        continue;
      if (lane.name === "") {
        if (!lane.isOccupied)
          continue;
        lane.name = freshLaneName(m, active, k);
        cmds.push(["set-workspace-name", lane.name, "--workspace", String(lane.idx)]);
      } else if (laneLabelIn(lane.name, k) !== null && !lane.isOccupied && !isScaffold(lane.name)) {
        cmds.push(["unset-workspace-name", lane.name]);
        continue;
      }
      curLanes.push(lane);
    }
    for (var kk = 0; kk < curLanes.length; kk++)
      cmds.push(["move-workspace-to-monitor", "--reference", curLanes[kk].name, parkOutput]);
    cmds.push(["move-workspace-to-monitor", "--reference", ds.anchorName(label), parkOutput]);

    switching = true;
    if (!runSerial(cmds)) {
      switching = false;
      return;
    }
    delete removalTombstones[qualLabel(label, k)];
    var dyn = ds.get("dynamicDesktops") || [];
    if (dyn.indexOf(label) === -1)
      dyn.push(label);
    ds.set("dynamicDesktops", dyn);
    var lo = ds.get("laneOrder") || ({});
    lo[active] = curLanes.map(l => l.name);
    ds.set("laneOrder", lo);
    ds.set("activeDesktop", label);
    if (!CompositorService.overviewActive) {
      toastName = displayNameFor(ds, label);
      toastSetKey = k;
      toastTimer.restart();
    }
  }

  // In-place rename, shared by the bar pill and the overview strip pills: the pill
  // being renamed turns into a text editor. Neither the bar (Noctalia's surface takes
  // no keyboard) nor the strip (on-demand layer focus arrives unreliably) can edit
  // directly, so the actual editing state lives in an invisible fullscreen capture
  // window (exclusive keyboard grab) and both pills render live MIRRORS of it: text,
  // caret, and selection. Enter or clicking anywhere back on the screen commits;
  // Escape cancels.
  property bool editOpen: false
  property string editSource: "bar" // which surface mirrors the editor: "bar" | "strip" | "lane"
  property string editLabel: ""
  property string editSetKey: "" // whose set the edited workspace belongs to ("" = primary)
  property string barEditText: ""
  property int barEditCursor: 0
  property int barEditSelStart: 0
  property int barEditSelEnd: 0

  // Seeded with the typed name, not the display name: on an unnamed workspace the editor
  // now opens empty, the way a lane rename does. Seeding "Workspace 2" there would make
  // committing it verbatim a real rename, and the pill would come back "2 - Workspace 2".
  function startRename(label, source, key) {
    editSetKey = key === undefined ? "" : key;
    editLabel = label;
    editSource = source;
    barEditText = customNameFor(deskSet(editSetKey), label);
    editOpen = true;
  }

  // Right-clicking the bar capsule: always the bar, because that is the surface you
  // clicked. The capsule passes its own set's key once the bar is per-screen.
  function startBarRename(key) {
    const row = rowOf(key === undefined ? "" : key);
    if (row !== null && row.activeIndex >= 0)
      startRename(row.pills[row.activeIndex].label, "bar", row.key);
  }

  // Keybind entry (Mod+Alt+R): the workspace you are on, edited in the surface you are
  // looking at - the overview strip while the overview is up, the bar capsule
  // otherwise. renameAt makes the same choice for a given index; this is its
  // argument-free sibling, because a keybind has nowhere to get one.
  function startCurrentDesktopRename() {
    const key = resolveFocusedSetKey(readModel());
    // Right after a shell restart the rows can be a beat behind the keybind;
    // falling back to the primary row keeps the chord from reading as dead.
    var row = rowOf(key);
    var rKey = key;
    if (row === null) {
      row = rowOf("");
      rKey = "";
    }
    if (row !== null && row.activeIndex >= 0)
      startRename(row.pills[row.activeIndex].label, CompositorService.overviewActive ? "strip" : "bar", rKey);
  }

  function commitBarRename() {
    if (editSource === "lane") {
      // Lanes: an empty commit is a deliberate "clear the name" (the pill reverts to
      // its number), unlike workspaces below where empty means cancel: a workspace always
      // needs a display name, a lane does not.
      commitLaneRename();
      editOpen = false;
      return;
    }
    // An empty field on commit means the user cleared it and clicked away: treat as
    // cancel rather than silently deleting the display name (renameDesktop with an
    // empty string reverts to the default, which lost a name once).
    if (editLabel !== "" && barEditText.trim() !== "")
      renameDesktop(editLabel, barEditText, editSetKey);
    editOpen = false;
  }

  function cancelBarRename() {
    editOpen = false;
  }

  // ---------- lane rename (right-click on a stock Lane pill) ----------
  //
  // Lanes are niri lanes, and lane NAMES are this plugin's key space:
  // desk:<label> anchors and desk:<label>·k lanes are plumbing, anything else is a
  // user-facing "foreign" lane name tracked in foreignMembers. So a lane rename must
  // not be a raw `niri msg` from outside: it validates here (a desk:-prefixed name
  // would reclassify the lane and the reconciler would park it on the invisible
  // output; niri rejects duplicates silently) and migrates the name-keyed bookkeeping
  // (foreignMembers, lastFocused, laneOrder) in the same step, BEFORE the niri call,
  // so the reconcile pass the rename triggers already sees a coherent world. Entry:
  // the patched stock Lane widget (noctalia-lane-rename/) calls startLaneRename
  // below on right-click-menu or double-click, reaching this instance through
  // PluginService; renameLane is the same thing over IPC, for callers outside the
  // shell, and renameCurrentLane is that verb's argument-free sibling for the keybind
  // (Hyper+R), which has no pointer to say which lane it means.
  // The editor reuses the exclusive-grab capture window; the mirror renders
  // INSIDE the patched stock pill itself, so lane rename is in-place exactly like
  // workspace rename.
  readonly property int laneNameMax: 32
  property int laneEditWsId: -1
  property string laneEditWsName: ""
  property var pendingLaneCmd: null
  property int laneCmdTries: 0

  // The trailing spare is not renameable from a pointer: it carries no gesture of its
  // own, and naming it would just stop it being the spare. key is the set to resolve
  // the index against, omitted meaning the focused display's — see closeLane.
  function startLaneRename(idxStr, key) {
    startLaneRenameOf(idxStr, false, key);
  }

  // Keybind entry (Hyper+R): the lane you are standing on, no pointer involved.
  // Keyed on isActive rather than isFocused for the reason the reconciler's cull is:
  // isFocused is global and goes false the moment a layer surface takes the keyboard,
  // which this plugin's own overview grab does, so isFocused would find nothing to
  // rename with the overview open.
  //
  // allowSpare is on here and only here. Hyper+N leaves you standing ON the spare, and
  // naming what it just gave you is the obvious next keystroke, so refusing it would
  // make the bind dead in the one place it is most wanted. Naming a spare costs
  // nothing: it becomes a real lane of the active workspace and niri mints the next spare
  // below it, exactly the transition a window landing on it causes. An empty lane with
  // a name the user typed is not swept either - the reconciler only culls desk:*·k
  // plumbing names - so a named-but-empty lane stays put, which is the point of naming
  // one before filling it.
  function startCurrentLaneRename() {
    const m = readModel();
    // The lane you are standing on lives on the FOCUSED display's strip — with
    // per-display sets that is not always the primary one.
    const strip = deskSet(resolveFocusedSetKey(m)).strip(m);
    for (var i = 0; i < strip.length; i++) {
      if (strip[i].isActive) {
        startLaneRenameOf(String(strip[i].idx), true);
        return;
      }
    }
  }

  function startLaneRenameOf(idxStr, allowSpare, setKey) {
    const idx = parseInt(idxStr, 10);
    if (isNaN(idx))
      return;
    const m = readModel();
    // Lane indices are per-output, so the caller says which set the index belongs to:
    // an overview label passes its own display's, and everything without a pointer
    // (the keybind, the IPC verb, the patched bar pill) means the focused display's.
    // editSetKey records it so the capture window grabs on THAT display and the commit
    // writes THAT set's books.
    const key = setKey === undefined ? resolveFocusedSetKey(m) : setKey;
    const strip = deskSet(key).strip(m);
    for (var i = 0; i < strip.length; i++) {
      if (strip[i].idx === idx && (allowSpare || !isSpare(strip, strip[i]))) {
        laneEditWsId = strip[i].id;
        laneEditWsName = strip[i].name;
        editLabel = "";
        editSetKey = key;
        editSource = "lane";
        // Prefill only a USER name; the desk:* plumbing shapes are not for editing.
        barEditText = !isDeskName(laneEditWsName) ? laneEditWsName : "";
        editOpen = true;
        return;
      }
    }
  }

  function commitLaneRename() {
    const m = readModel();
    // The lane was resolved on one set's strip at edit start; the commit works the
    // same strip and writes the same set's books.
    const ds = deskSet(editSetKey);
    const strip = ds.strip(m);
    var ws = null;
    for (var i = 0; i < strip.length; i++) {
      if (strip[i].id === laneEditWsId) {
        ws = strip[i];
        break;
      }
    }
    if (ws === null)
      return;
    // Capped: the pill grows to fit its name, so an accidental paste would otherwise
    // push the rest of the bar off the screen.
    const name = barEditText.trim().slice(0, laneNameMax);
    if (name.startsWith(anchorPrefix))
      return; // the plugin's namespace; a desk:* user name would park this lane
    if (name === ws.name)
      return; // unchanged (including clicked-away-empty on an unnamed lane)
    if (name !== "") {
      // Every output: niri workspace names are global, and with per-display sets a
      // collision can live on any strip.
      for (var d = 0; d < m.all.length; d++) {
        if (m.all[d].name === name && m.all[d].id !== ws.id)
          return; // duplicate: niri would reject it and runSerial swallows errors
      }
    }
    // Membership and memory migrate first: a lane on this strip belongs to its
    // set's active workspace, and the old name must stop being a key everywhere.
    const labels = ds.labels(m);
    const act = ds.active(m, labels.length > 0 ? labels : inferredFor(m, ds));
    const oldName = ws.name;
    var fm = ds.get("foreignMembers") || ({});
    if (name !== "" && act !== null)
      fm[name] = (oldName !== "" && fm[oldName] !== undefined) ? fm[oldName] : act;
    if (oldName !== "" && fm[oldName] !== undefined)
      delete fm[oldName];
    ds.set("foreignMembers", fm);
    var lf = ds.get("lastFocused") || ({});
    for (var k in lf) {
      if (oldName !== "" && lf[k] === oldName)
        lf[k] = name; // a cleared name drops focus memory; heals on the next pass
    }
    ds.set("lastFocused", lf);
    var lo = ds.get("laneOrder") || ({});
    for (var k2 in lo) {
      const ix = (lo[k2] || []).indexOf(oldName);
      if (ix !== -1) {
        if (name !== "")
          lo[k2][ix] = name;
        else
          lo[k2].splice(ix, 1);
      }
    }
    ds.set("laneOrder", lo);
    // The niri side, serialized like every other mutation. Clearing the name of an
    // EMPTY lane makes niri cull it: that is native "empty unnamed lanes evaporate"
    // behavior, not data loss. The by-index case resolves on the focused monitor, so
    // it brackets focus when the keyboard is elsewhere (the house pattern).
    var cmd;
    if (name === "")
      cmd = [["unset-workspace-name", oldName]];
    else if (oldName !== "")
      cmd = [["set-workspace-name", name, "--workspace", oldName]];
    else if (m.focused !== null && m.focused.output !== ws.output)
      cmd = [["focus-monitor", ws.output], ["set-workspace-name", name, "--workspace", String(ws.idx)], ["focus-monitor", m.focused.output]];
    else
      cmd = [["set-workspace-name", name, "--workspace", String(ws.idx)]];
    if (!runSerial(cmd)) {
      // runSerial refuses while a batch runs (no queue); retry briefly rather than
      // dropping a rename the user just typed.
      pendingLaneCmd = cmd;
      laneCmdTries = 0;
      laneCmdTimer.restart();
    }
  }

  Timer {
    id: laneCmdTimer
    interval: 200
    repeat: false
    onTriggered: {
      if (root.pendingLaneCmd === null)
        return;
      if (root.runSerial(root.pendingLaneCmd)) {
        root.pendingLaneCmd = null;
      } else if (++root.laneCmdTries < 15) {
        laneCmdTimer.restart();
      } else {
        root.pendingLaneCmd = null; // give up; the reconciler keeps state coherent
      }
    }
  }

  // A lane name under an old-label -> new-label map: "desk:3" -> "desk:2",
  // "desk:3·1" -> "desk:2·1", anything else (foreign names, other sets' names when a
  // key scopes the map) unchanged. Omitted key = primary.
  function mapWsName(map, name, key) {
    const kk = key === undefined ? "" : key;
    const d = parseDesk(name);
    if (d === null || d.key !== kk || d.gen !== null)
      return name;
    if (map[d.label] === undefined)
      return name;
    return composeDesk(map[d.label], kk, null, d.k);
  }

  // The rename chain for an ordered old-label -> new-label step list: each step
  // renames the anchor and every lane carrying that label, IN STEP ORDER, tracking
  // working names so a lane renamed by one step is found by a later one
  // (moveDesktop's temp hop renames the moved workspace's lanes twice). The scan must
  // be EVERY output: a lane stranded off the real+park strips still owns its name,
  // and a chain that misses it collides on the freed name — the rest of the chain
  // still runs, the temp lingers past its tombstone, and inferredLabels resurrects
  // it as a phantom workspace.
  function relabelCmds(steps, scan, key) {
    const kk = key === undefined ? "" : key;
    var cmds = [];
    var names = scan.map(w => w.name);
    for (var s = 0; s < steps.length; s++) {
      const from = steps[s].from;
      const to = steps[s].to;
      cmds.push(["set-workspace-name", composeDesk(to, kk, null, null), "--workspace", composeDesk(from, kk, null, null)]);
      for (var i = 0; i < names.length; i++) {
        if (laneLabelIn(names[i], kk) === from) {
          const nn = composeDesk(to, kk, null, parseDesk(names[i]).k);
          cmds.push(["set-workspace-name", nn, "--workspace", names[i]]);
          names[i] = nn;
        }
      }
    }
    return cmds;
  }

  // Rewrite every settings structure keyed or valued by workspace label or lane name
  // through an old-label -> new-label map, in one place: a structure missed here is
  // exactly how a renumber corrupts state, because a stale key resurfaces the next
  // time its label is reused. Keys are user-typed names, so every loop guards with
  // hasOwnProperty (the same prototype hazard inferredLabels documents).
  function migrateLabels(map, key) {
    if (Object.keys(map).length === 0)
      return;
    const mk = key === undefined ? "" : key;
    const ds = deskSet(mk);
    const ren = l => map[l] !== undefined ? map[l] : l;
    // Mapped in place AND re-sorted: a rotation maps 2<->3 into [1,3,2], and the
    // wslayout model read position off this array's index, so an unsorted record
    // made the manager address the wrong workspace. Order carries no meaning here
    // (every reader sorts or tests membership), so canonical is label order.
    ds.set("dynamicDesktops", (ds.get("dynamicDesktops") || []).map(ren).sort((x, y) => x.localeCompare(y, undefined, {numeric: true})));
    const dn0 = ds.get("displayNames") || ({});
    var dn = ({});
    for (var k1 in dn0) {
      if (Object.prototype.hasOwnProperty.call(dn0, k1))
        dn[ren(k1)] = dn0[k1];
    }
    ds.set("displayNames", dn);
    // Values here are lane NAMES (the workspace's last-focused lane), so both the
    // key and the value move.
    const lf0 = ds.get("lastFocused") || ({});
    var lf = ({});
    for (var k2 in lf0) {
      if (Object.prototype.hasOwnProperty.call(lf0, k2))
        lf[ren(k2)] = mapWsName(map, String(lf0[k2]), mk);
    }
    ds.set("lastFocused", lf);
    const lo0 = ds.get("laneOrder") || ({});
    var lo = ({});
    for (var k3 in lo0) {
      if (Object.prototype.hasOwnProperty.call(lo0, k3))
        lo[ren(k3)] = (lo0[k3] || []).map(n => mapWsName(map, String(n), mk));
    }
    ds.set("laneOrder", lo);
    const fm0 = ds.get("foreignMembers") || ({});
    var fm = ({});
    for (var k4 in fm0) {
      if (Object.prototype.hasOwnProperty.call(fm0, k4))
        fm[k4] = ren(String(fm0[k4]));
    }
    ds.set("foreignMembers", fm);
    // Scaffold marks are keyed by lane name (one GLOBAL map across sets); a mark left
    // on the OLD name hands the renamed lane to the empty-lane culls, silently
    // unmaking a restored shape. mapWsName's key scoping leaves other sets' marks be.
    const sc0 = cfg().scaffold || ({});
    var sc = ({});
    for (var k5 in sc0) {
      if (Object.prototype.hasOwnProperty.call(sc0, k5))
        sc[mapWsName(map, k5, mk)] = true;
    }
    persist("scaffold", sc);
    const ad = ds.get("activeDesktop");
    if (ad !== undefined && map[ad] !== undefined)
      ds.set("activeDesktop", map[ad]);
    // Label-keyed TRANSIENT state moves too: a pending close, an armed quit
    // confirmation, or an open rename editor recorded against the old numbering
    // would otherwise land on whatever workspace inherits the label. All of them
    // hold qualified labels, so only this set's entries move.
    if (pendingClose !== "") {
      const pq = parseQual(pendingClose);
      if (pq.key === mk && map[pq.label] !== undefined)
        pendingClose = qualLabel(map[pq.label], mk);
    }
    if (pendingMoveDesktop !== "") {
      const pmq2 = parseQual(pendingMoveDesktop);
      if (pmq2.key === mk && map[pmq2.label] !== undefined)
        pendingMoveDesktop = qualLabel(map[pmq2.label], mk);
    }
    if (confirmCloseKind === "desktop") {
      const cq = parseQual(confirmCloseTarget);
      if (cq.key === mk && map[cq.label] !== undefined)
        confirmCloseTarget = qualLabel(map[cq.label], mk);
    }
    if (editOpen && editSource !== "lane" && editSetKey === mk && map[editLabel] !== undefined)
      editLabel = map[editLabel];
    // The in-memory strike list is keyed by lane name too; clearing it only ever
    // delays a mark's drop by one pass.
    scaffoldMissed = ({});
  }

  // Remove a workspace. Must be empty, not active, and not the last one standing.
  //
  // "Empty" counts WINDOWS, not lanes: refusal is occupancy only — a window on a
  // lane, or seeded straight onto the anchor. Every empty lane is unnamed in the same
  // batch as the anchor, whoever named it: scaffolding (a pill count of 3 empty lanes
  // must not make a workspace unremovable), and foreign-named lanes too, because
  // removal only ever runs with zero windows on the workspace and an empty user-named
  // lane dies with it. Refusing those was a silent forever-refusal: no sweep culls an
  // empty foreign lane, so the workspace could never be removed and never said so. A
  // named lane outliving its anchor would also be an orphan the reconciler reads as
  // evidence the workspace still exists (inferredLabels), which resurrects it.
  //
  // Then the renumber: every numeric label above the removed one comes down by one —
  // anchor and lanes, in the SAME serial batch, ascending so each target name is
  // freed before it is claimed (the unset frees desk:2, then desk:3 -> desk:2 frees
  // desk:3 for desk:4, and so on). All by name reference, which resolves across
  // outputs, so parked lanes, real-strip lanes, and lanes stranded on any other
  // output rename alike (the sweep and the chain both scan every output; a missed
  // stray outlives the removal and resurrects the workspace).
  // This is what keeps labels exactly 1..N: without it a delete left a gap, the pill
  // numbers above the gap stopped matching the positional digit chords, and the next
  // create filled the gap mid-strip.
  //
  // Returns whether the removal batch was dispatched; the pending-close flow keeps
  // its request armed on false and retries next pass.
  function removeDesktop(label, key) {
    const k = key === undefined ? "" : key;
    const row = rowOf(k);
    if (runnerBusy || switching || row === null || row.pills.length <= 1)
      return false;
    for (var i = 0; i < row.pills.length; i++) {
      if (row.pills[i].label === label && i === row.activeIndex)
        return false;
    }
    const ds = deskSet(k);
    const rm = readModel();
    var cmds = [["unset-workspace-name", ds.anchorName(label)]];
    // One sweep over EVERY output: parked lanes, real-strip strays (an interrupted
    // switch the reconciler has not healed yet), and lanes stranded anywhere else
    // all follow the same rule — occupied refuses, empty goes with the anchor. A
    // lane missed here outlives the removal and resurrects the workspace through
    // inferredLabels.
    const foreignRm = ds.get("foreignMembers") || ({});
    for (var r = 0; r < rm.all.length; r++) {
      const rw = rm.all[r];
      if (rw.name === "")
        continue;
      if (anchorLabelIn(rw.name, k) === label) {
        if (rw.isOccupied)
          return false; // a column seeded straight onto the anchor
        continue; // the unset already leads the batch
      }
      if (laneLabelIn(rw.name, k) === label || (Object.prototype.hasOwnProperty.call(foreignRm, rw.name) && foreignRm[rw.name] === label)) {
        if (rw.isOccupied)
          return false;
        cmds.push(["unset-workspace-name", rw.name]);
      }
    }

    const removedN = parseInt(label, 10);
    var shifted = [];
    const allNow = ds.labels(rm);
    for (var s = 0; s < allNow.length; s++) {
      if (/^\d+$/.test(allNow[s]) && !isNaN(removedN) && parseInt(allNow[s], 10) > removedN)
        shifted.push(parseInt(allNow[s], 10));
    }
    shifted.sort((a, b) => a - b);
    var map = ({});
    var steps = [];
    for (var v = 0; v < shifted.length; v++) {
      map[String(shifted[v])] = String(shifted[v] - 1);
      steps.push({
                   "from": String(shifted[v]),
                   "to": String(shifted[v] - 1)
                 });
    }
    cmds = cmds.concat(relabelCmds(steps, rm.all, k));

    if (!runSerial(cmds))
      return false;
    cullHoldoff = true;
    // The tombstone names what actually VANISHES from the compositor. With a renumber
    // that is the pre-removal maximum (the removed label is re-occupied at once by
    // its renamed successor, and tombstoning a name that stays present would never
    // clear); only a removal of the top workspace tombstones the label itself.
    removalTombstones[qualLabel(shifted.length > 0 ? String(shifted[shifted.length - 1]) : label, k)] = true;
    // The removed label's own entries go first, THEN the shift: migrating first would
    // land a shifted entry on the removed label's stale one.
    ds.set("dynamicDesktops", (ds.get("dynamicDesktops") || []).filter(l => l !== label));
    var names = ds.get("displayNames") || ({});
    delete names[label];
    ds.set("displayNames", names);
    var lf = ds.get("lastFocused") || ({});
    delete lf[label];
    ds.set("lastFocused", lf);
    var lo = ds.get("laneOrder") || ({});
    delete lo[label];
    ds.set("laneOrder", lo);
    // Foreign-named lanes that called this workspace home. Removal only runs on an empty
    // workspace so none of them hold windows, and inferredLabels no longer reads an absent
    // one as proof the workspace exists — but leaving them would still hand the label
    // back its old tenants the next time it is reused, which is not what "remove" means.
    var fm = ds.get("foreignMembers") || ({});
    var fmDirty = false;
    for (var fk in fm) {
      if (fm[fk] === label) {
        delete fm[fk];
        fmDirty = true;
      }
    }
    if (fmDirty)
      ds.set("foreignMembers", fm);
    migrateLabels(map, k);
    return true;
  }

  // ---------- manager verbs (the Workspace Layout window / wslayout CLI) ----------
  //
  // Each returns a status string over IPC: "ok" (dispatched), "busy" (a batch or
  // switch is in flight — retry now), or "refused: <reason>" (a state that will not
  // clear on its own; the caller reports it verbatim). "ok" promises dispatch, not
  // arrival: a name reference can stop resolving between build and execution and
  // niri answers rc 0 either way, so the caller confirms against its next model
  // read. Everything derives from a fresh readModel() at call time — the pill array
  // lags by the reconcile debounce and must never authorize a mutation.

  // True while a relabel chain is the batch in flight; the runner's exit handler
  // turns a nonzero exit into a visible warning.
  property bool relabelInFlight: false

  function verbGate() {
    if (runnerPaused)
      return "refused: runner paused";
    if (runnerBusy || switching)
      return "busy";
    return "";
  }

  // Free-text IPC arguments arrive URI-encoded, because the ipc transport splits an
  // argument on spaces (measured: a two-word lane name arrives as its first word)
  // and mangles brackets. Decode with a raw fallback so a caller sending plain text
  // without percent-sequences keeps working.
  function ipcText(s) {
    try {
      return decodeURIComponent(s);
    } catch (e) {
      return s;
    }
  }

  // Reorder one workspace to a new strip position, renumbering so position stays the
  // label (the invariant the digit chords ride). The rotation is pure renames — no
  // lane changes output — chained through the temp label "mv": letter-initial
  // on purpose. A numeric temp would sort ahead of the strip for as long as it
  // exists, and a lingering one would feed removeDesktop's renumber arithmetic;
  // "mv" fails every /^\d+$/ site, sorts after the digits, and a stuck one is a
  // plain unset away.
  function moveDesktop(fromStr, toStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    if (editOpen && editSource !== "lane")
      return "refused: a workspace rename is open";
    const fq = parseQual(fromStr);
    const tq = parseQual(toStr);
    if (normalizeSetKey(fq.key) !== normalizeSetKey(tq.key))
      return "refused: positions name two different displays";
    const mdKey = normalizeSetKey(fq.key);
    const mdDs = deskSet(mdKey);
    const m = readModel();
    const labels = mdDs.labels(m);
    const n = labels.length;
    const from = parseInt(fq.label, 10);
    const to = parseInt(tq.label, 10);
    if (isNaN(from) || isNaN(to) || from < 1 || from > n || to < 1 || to > n)
      return "refused: position out of range";
    if (from === to)
      return "refused: already there";
    // The rotation arithmetic assumes the invariant it maintains. A strip that has
    // already lost 1..N contiguity (a crash artifact) must heal at the next niri
    // start first — rotating it would compound the gap.
    for (var c = 0; c < n; c++) {
      if (labels[c] !== String(c + 1))
        return "refused: labels are not contiguous 1.." + n;
    }
    var steps = [{
                   "from": String(from),
                   "to": "mv"
                 }];
    var map = ({});
    map[String(from)] = String(to);
    if (from < to) {
      for (var x = from + 1; x <= to; x++) {
        steps.push({
                     "from": String(x),
                     "to": String(x - 1)
                   });
        map[String(x)] = String(x - 1);
      }
    } else {
      for (var y = from - 1; y >= to; y--) {
        steps.push({
                     "from": String(y),
                     "to": String(y + 1)
                   });
        map[String(y)] = String(y + 1);
      }
    }
    steps.push({
                 "from": "mv",
                 "to": String(to)
               });
    switching = true;
    relabelInFlight = true;
    if (!runSerial(relabelCmds(steps, m.all, mdKey))) {
      switching = false;
      relabelInFlight = false;
      return "busy";
    }
    cullHoldoff = true;
    // The temp's one-pass shield: a stale post-batch model still showing desk:mv
    // must not be adopted. Clears the moment a model arrives without it.
    removalTombstones[qualLabel("mv", mdKey)] = true;
    migrateLabels(map, mdKey);
    return "ok";
  }

  // Move ONE workspace to another display's set, landing at the END of that strip —
  // the strip's cross-row pill drag and the manager's cross-display drops.
  // recoverWorkspace's live-to-live twin: member lanes rename into the target
  // namespace (renames resolve by name wherever a lane sits, so a hidden workspace's
  // parked lanes never move at all — the workspace materializes on the target the
  // first time that display switches to it), strays park, foreign members re-member,
  // and the target's anchor is the reconciler's to mint from the dynamicDesktops
  // record, exactly as after a recovery adopt. The source strip renumbers in the
  // SAME batch, removeDesktop's arithmetic, so labels stay 1..N on both sides.
  //
  // End-landing on purpose, recoverWorkspace's reasoning: landing at a drop position
  // means renumbering the target strip too, and the strip's own grip drag already
  // does that as a second gesture on proven code.
  //
  // The ACTIVE workspace moves too, in two acts: its lanes are on screen, and taking
  // them is a switch composed with a move — parking order and focus belong to the
  // switch machinery, not here. So the verb arms pendingMove, switches to the
  // neighbour (the close sweep's rule and choice), and the reconcile pass completes
  // the move once the lanes are parked, exactly the pendingClose shape. The
  // watchdog timer is the give-up path.
  property string pendingMoveDesktop: ""
  property string pendingMoveTarget: ""

  Timer {
    id: moveWatchTimer
    interval: 10000
    repeat: false
    onTriggered: {
      if (root.pendingMoveDesktop === "")
        return;
      // Two give-up shapes, told apart so the toast never claims what it cannot
      // know: the switch never landed (the workspace is still on screen), or the
      // switch landed and the completion stayed busy for the whole window.
      const wq = root.parseQual(root.pendingMoveDesktop);
      const wRow = root.rowOf(wq.key);
      const stillOn = wRow !== null && wRow.activeLabel === wq.label;
      root.pendingMoveDesktop = "";
      root.pendingMoveTarget = "";
      ToastService.showNotice("Move did not land", stillOn ? "the display never switched away from that workspace." : "the move never completed, the workspace stayed on its display.");
    }
  }

  function moveDesktopTo(desktopStr, displayStr) {
    if (pendingMoveDesktop !== "")
      return "refused: a move is already pending";
    return moveDesktopCore(desktopStr, displayStr);
  }

  function moveDesktopCore(desktopStr, displayStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    if (editOpen && editSource !== "lane")
      return "refused: a workspace rename is open";
    const q = parseQual(desktopStr);
    const sKey = normalizeSetKey(q.key);
    const tKey = normalizeSetKey(displayStr);
    if (sKey === tKey)
      return "refused: that is the display it is already on";
    const m = readModel();
    if (!m.parkExists)
      return "refused: no parking output (soft mode)";
    if (m.managedKeys.indexOf(sKey) === -1)
      return "refused: " + monitorTitle(sKey) + " is offline, its workspaces are in the recovery area";
    if (m.managedKeys.indexOf(tKey) === -1)
      return "refused: no display named " + displayStr + " is connected";
    const sDs = deskSet(sKey);
    const tDs = deskSet(tKey);
    const label = q.label;
    const sLabels = sDs.labels(m);
    if (sLabels.indexOf(label) === -1)
      return "refused: no such workspace";
    if (sLabels.length <= 1)
      return "refused: the last workspace stays with its display";
    // The renumber assumes the invariant it maintains, moveDesktop's rule verbatim.
    for (var c = 0; c < sLabels.length; c++) {
      if (sLabels[c] !== String(c + 1))
        return "refused: labels are not contiguous 1.." + sLabels.length;
    }
    // Mint max+1 on the target, addDesktop's pool (model minus tombstones, union
    // settings) and the same ten-workspace ceiling.
    var maxL = 0;
    const pool = tDs.labels(m).filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, qualLabel(l, tKey))).concat(tDs.get("dynamicDesktops") || []);
    for (var mi = 0; mi < pool.length; mi++) {
      if (/^\d+$/.test(pool[mi]) && parseInt(pool[mi], 10) > maxL)
        maxL = parseInt(pool[mi], 10);
    }
    if (maxL >= 10)
      return "refused: " + monitorTitle(tDs.output(m)) + " is at the ten-workspace ceiling";
    // Last of the guards ON PURPOSE: arming switches the user's screen, so every
    // refusal that can be known now must fire before it.
    if (label === sDs.active(m, sLabels)) {
      // On screen: arm the two-act flow (header note). The immediate switch is
      // for snap; the reconcile pass re-dispatches it if this one was dropped,
      // then runs the move. The arm check keeps a deferred retry that catches a
      // lagging model from restarting the watchdog forever.
      if (pendingMoveDesktop === qualLabel(label, sKey) && pendingMoveTarget === tKey)
        return "busy";
      pendingMoveDesktop = qualLabel(label, sKey);
      pendingMoveTarget = tKey;
      moveWatchTimer.restart();
      const ai = parseInt(label, 10) - 1;
      if (!runnerBusy && !switching)
        switchToIndex(ai > 0 ? ai - 1 : 1, sKey);
      reconcileSoon();
      return "ok";
    }
    const newLbl = String(maxL + 1);
    const sFm = sDs.get("foreignMembers") || ({});
    pendingNames = [];
    var cmds = [];
    var renamed = ({});
    var newNames = [];
    var fmAdopt = [];
    for (var i = 0; i < m.all.length; i++) {
      const w = m.all[i];
      if (w.name === "")
        continue;
      const d = parseDesk(w.name);
      if (d !== null && d.key === sKey && d.gen === null && d.k !== null && d.label === label) {
        const nn = freshLaneName(m, newLbl, tKey);
        cmds.push(["set-workspace-name", nn, "--workspace", w.name]);
        renamed[w.name] = nn;
        newNames.push(nn);
        if (w.output !== parkOutput)
          cmds.push(["move-workspace-to-monitor", "--reference", nn, parkOutput]);
      } else if (d !== null && d.key === sKey && d.gen === null && d.k === null && d.label === label) {
        // The anchor goes with its workspace: left behind it resurrects the
        // workspace through inferredLabels on a display it no longer belongs to.
        cmds.push(["unset-workspace-name", w.name]);
      } else if (d === null && Object.prototype.hasOwnProperty.call(sFm, w.name) && String(sFm[w.name]) === String(label)) {
        fmAdopt.push(w.name);
        newNames.push(w.name);
        if (w.output !== parkOutput)
          cmds.push(["move-workspace-to-monitor", "--reference", w.name, parkOutput]);
      }
    }
    // Anchor missing mid-heal AND nothing above to renumber leaves nothing to send;
    // an EMPTY workspace still moves (its batch is the anchor unset — the label
    // record crosses in settings and the target's anchor recreation does the rest).
    const removedN = parseInt(label, 10);
    var shifted = [];
    for (var s = 0; s < sLabels.length; s++) {
      if (parseInt(sLabels[s], 10) > removedN)
        shifted.push(parseInt(sLabels[s], 10));
    }
    shifted.sort((a, b) => a - b);
    var map = ({});
    var steps = [];
    for (var v = 0; v < shifted.length; v++) {
      map[String(shifted[v])] = String(shifted[v] - 1);
      steps.push({
                   "from": String(shifted[v]),
                   "to": String(shifted[v] - 1)
                 });
    }
    cmds = cmds.concat(relabelCmds(steps, m.all, sKey));
    if (cmds.length === 0)
      return "refused: nothing of that workspace is present to move";
    switching = true;
    relabelInFlight = true;
    if (!runSerial(cmds)) {
      switching = false;
      relabelInFlight = false;
      return "busy";
    }
    cullHoldoff = true;
    // Target set first: the label exists the moment the batch lands. A lingering
    // tombstone on the minted label (an earlier removal there) would cull it.
    var dyn = tDs.get("dynamicDesktops") || [];
    if (dyn.indexOf(newLbl) === -1)
      dyn.push(newLbl);
    tDs.set("dynamicDesktops", dyn);
    delete removalTombstones[qualLabel(newLbl, tKey)];
    const sNames = sDs.get("displayNames") || ({});
    if (sNames[label] !== undefined) {
      var tNames = tDs.get("displayNames") || ({});
      tNames[newLbl] = sNames[label];
      tDs.set("displayNames", tNames);
    }
    // Lane order crosses through the rename map, order first, unlisted members after
    // — recoverWorkspace's merge.
    var tLo = tDs.get("laneOrder") || ({});
    const sOrder = ((sDs.get("laneOrder") || ({}))[label] || []).map(n => Object.prototype.hasOwnProperty.call(renamed, n) ? renamed[n] : String(n));
    var ordered = [];
    for (var ro = 0; ro < sOrder.length; ro++) {
      if (newNames.indexOf(sOrder[ro]) !== -1)
        ordered.push(sOrder[ro]);
    }
    for (var n2 = 0; n2 < newNames.length; n2++) {
      if (ordered.indexOf(newNames[n2]) === -1)
        ordered.push(newNames[n2]);
    }
    tLo[newLbl] = ordered;
    tDs.set("laneOrder", tLo);
    const sLf = sDs.get("lastFocused") || ({});
    if (sLf[label] !== undefined) {
      const lfOld = String(sLf[label]);
      var tLf = tDs.get("lastFocused") || ({});
      tLf[newLbl] = Object.prototype.hasOwnProperty.call(renamed, lfOld) ? renamed[lfOld] : lfOld;
      tDs.set("lastFocused", tLf);
    }
    if (fmAdopt.length > 0) {
      var tFm = tDs.get("foreignMembers") || ({});
      for (var fa = 0; fa < fmAdopt.length; fa++)
        tFm[fmAdopt[fa]] = newLbl;
      tDs.set("foreignMembers", tFm);
    }
    // Scaffold marks ride the rename: one left on the old name hands the lane to
    // the empty-lane culls.
    var sc = cfg().scaffold || ({});
    var scD = false;
    for (var sn in renamed) {
      if (Object.prototype.hasOwnProperty.call(renamed, sn) && Object.prototype.hasOwnProperty.call(sc, sn)) {
        delete sc[sn];
        sc[renamed[sn]] = true;
        scD = true;
      }
    }
    if (scD)
      persist("scaffold", sc);
    // Source set: the moved label's entries go, THEN the shift map — migrating first
    // would land a shifted entry on the stale one. Tombstone what actually vanishes
    // from this set's namespace: the pre-move maximum (removeDesktop's rule).
    removalTombstones[qualLabel(shifted.length > 0 ? String(shifted[shifted.length - 1]) : label, sKey)] = true;
    sDs.set("dynamicDesktops", (sDs.get("dynamicDesktops") || []).filter(l => l !== label));
    var dn = sDs.get("displayNames") || ({});
    delete dn[label];
    sDs.set("displayNames", dn);
    var lf = sDs.get("lastFocused") || ({});
    delete lf[label];
    sDs.set("lastFocused", lf);
    var lo = sDs.get("laneOrder") || ({});
    delete lo[label];
    sDs.set("laneOrder", lo);
    var fm = sDs.get("foreignMembers") || ({});
    var fmDirty = false;
    for (var fk in fm) {
      if (Object.prototype.hasOwnProperty.call(fm, fk) && fm[fk] === label) {
        delete fm[fk];
        fmDirty = true;
      }
    }
    if (fmDirty)
      sDs.set("foreignMembers", fm);
    migrateLabels(map, sKey);
    return "ok";
  }

  // Reorder the lanes of one workspace. The active workspace's strip is reordered
  // physically — ascending assignment to final positions, because every move
  // renumbers the rest and only final-position order is self-consistent. A hidden
  // workspace's order is settings only: park order is meaningless, and the switch-in
  // applies laneOrder.
  function reorderLanes(desktopLabel, orderJson) {
    if (switching)
      return "busy";
    var order;
    try {
      order = JSON.parse(ipcText(orderJson));
    } catch (e) {
      return "refused: bad order JSON";
    }
    if (!Array.isArray(order) || order.length === 0)
      return "refused: bad order JSON";
    const rq = parseQual(desktopLabel);
    const rKey = normalizeSetKey(rq.key);
    const rDs = deskSet(rKey);
    desktopLabel = rq.label;
    const m = readModel();
    const labels = rDs.labels(m);
    if (labels.indexOf(desktopLabel) === -1)
      return "refused: no such workspace";
    const active = rDs.active(m, labels);
    const foreign = rDs.get("foreignMembers") || ({});
    const orderNames = order.map(o => String(o));
    if (desktopLabel === active && rDs.online(m)) {
      // The submitted list is the WORKSPACE's lanes (the model's view), but only
      // strip positions can be assigned physically — a member parked mid-heal or
      // stranded on another output (the desk-lane-on-the-TV class) has no strip
      // index to take. So: every workspace-member ON THE STRIP must appear in the
      // submitted order (anything less means the two views really diverged, and
      // a retry after a pass is the honest answer), submitted members elsewhere
      // are recorded but not enforced, and strip lanes belonging to OTHER
      // workspaces (pre-heal strays) are the reconciler's to move, not this
      // reorder's to shuffle.
      if (runnerBusy)
        return "busy";
      const rStrip = rDs.strip(m);
      var stripSet = ({});
      var stripCount = 0;
      for (var i = 0; i < rStrip.length; i++) {
        const ws = rStrip[i];
        if (isSpare(rStrip, ws) || isDeskAnchor(ws.name))
          continue;
        if (ws.name === "") {
          // An occupied unnamed lane has no name to reference; the reconciler
          // names it within a pass, and the caller retries.
          if (ws.isOccupied)
            return "refused: an unnamed lane is settling";
          continue;
        }
        const ll = laneLabelIn(ws.name, rKey);
        const mem = ll !== null ? ll : (Object.prototype.hasOwnProperty.call(foreign, ws.name) ? foreign[ws.name] : null);
        // An unclaimed user-named lane on the active strip is this workspace's in
        // waiting (the stickiness pass claims it next); counting it keeps the
        // check honest about what the strip will hold.
        if (mem === desktopLabel || mem === null) {
          stripSet[ws.name] = true;
          stripCount++;
        }
      }
      var onStrip = [];
      for (var k = 0; k < orderNames.length; k++) {
        if (Object.prototype.hasOwnProperty.call(stripSet, orderNames[k])) {
          onStrip.push(orderNames[k]);
          delete stripSet[orderNames[k]];
        }
      }
      if (onStrip.length !== stripCount)
        return "refused: the strip changed underneath the reorder, try again";
      var cmds = [];
      for (var c = 0; c < onStrip.length; c++)
        cmds.push(["move-workspace-to-index", "--reference", onStrip[c], String(c + 1)]);
      if (!runSerial(cmds))
        return "busy";
      // The FULL submitted order is recorded, off-strip members included, so a
      // stray coming home slots where the user put it (until the reconciler
      // re-records from the settled strip).
      var loA = rDs.get("laneOrder") || ({});
      loA[desktopLabel] = orderNames;
      rDs.set("laneOrder", loA);
    } else {
      var current = [];
      for (var j = 0; j < m.all.length; j++) {
        const wj = m.all[j];
        if (wj.name === "" || isDeskAnchor(wj.name))
          continue;
        if (laneLabelIn(wj.name, rKey) === desktopLabel || (Object.prototype.hasOwnProperty.call(foreign, wj.name) && foreign[wj.name] === desktopLabel))
          current.push(wj.name);
      }
      if (JSON.stringify(orderNames.slice().sort()) !== JSON.stringify(current.slice().sort()))
        return "refused: order does not match the workspace's lanes";
      var lo = rDs.get("laneOrder") || ({});
      lo[desktopLabel] = orderNames;
      rDs.set("laneOrder", lo);
    }
    return "ok";
  }

  // Move one lane to another workspace. Bookkeeping first — the commitLaneRename
  // ordering: membership and memory migrate before the compositor is asked, so the
  // reconcile pass the batch triggers already sees a coherent world. Plugin-named
  // lanes are renamed into the target's namespace; foreign lanes keep their name
  // and retarget foreignMembers. The lane is located on ANY output and lands on the
  // output its new workspace lives on.
  function moveLane(wsName, targetLabel, positionStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    wsName = ipcText(wsName);
    if (wsName === "")
      return "refused: the lane has no name yet";
    if (isDeskAnchor(wsName))
      return "refused: that is a workspace anchor";
    const tq = parseQual(targetLabel);
    const tKey = normalizeSetKey(tq.key);
    const tDs = deskSet(tKey);
    targetLabel = tq.label;
    const m = readModel();
    const labels = tDs.labels(m);
    if (labels.indexOf(targetLabel) === -1)
      return "refused: no such workspace";
    var ws = null;
    for (var i = 0; i < m.all.length; i++) {
      if (m.all[i].name === wsName)
        ws = m.all[i];
    }
    if (ws === null)
      return "refused: no such lane";
    const active = tDs.active(m, labels);
    // Where the lane lives now: its own name's set, its foreign membership's set, or
    // the set of the strip it sits on.
    const ld = parseDesk(wsName);
    const fmemb = fmLookup(wsName);
    var curKey = null;
    var cur = null;
    if (ld !== null && ld.gen === null) {
      curKey = ld.key;
      cur = ld.label;
    } else if (ld === null && fmemb !== null) {
      curKey = fmemb.key;
      cur = fmemb.label;
    } else if (ld === null) {
      const wsKey = ws.output === m.realName ? "" : (m.managedKeys.indexOf(ws.output) !== -1 ? ws.output : null);
      if (wsKey !== null) {
        curKey = wsKey;
        const cds = deskSet(wsKey);
        cur = cds.active(m, cds.labels(m));
      }
    }
    if (curKey === tKey && cur === targetLabel)
      return "refused: already there";
    const wantOutput = (targetLabel === active && tDs.online(m)) ? tDs.output(m) : parkOutput;
    if (!m.parkExists && wantOutput === parkOutput)
      return "refused: no parking output (soft mode)";
    // The ten-lane ceiling, on the MOVE door too: a move does not mint a lane,
    // but an eleventh lane on one workspace still breaks the digit row's
    // promise the moment that workspace is on screen. Same rule as every mint
    // door: refuse and say why.
    const tFm = tDs.get("foreignMembers") || ({});
    var targetLanes = 0;
    for (var tc = 0; tc < m.all.length; tc++) {
      const tn = m.all[tc].name;
      if (tn === "" || isDeskAnchor(tn) || m.all[tc].id === ws.id)
        continue;
      if (laneLabelIn(tn, tKey) === targetLabel || (Object.prototype.hasOwnProperty.call(tFm, tn) && tFm[tn] === targetLabel))
        targetLanes++;
    }
    if (targetLanes >= 10)
      return "refused: that workspace already holds ten lanes (the digit row stops at Mod+0)";
    const pos = parseInt(positionStr, 10);

    pendingNames = [];
    // Any plugin-named lane (retired generations included — that is what a recovery
    // drag hands over) renames into the target's namespace; a foreign lane keeps its
    // name.
    const newName = ld !== null ? freshLaneName(m, targetLabel, tKey) : wsName;
    var cmds = [];
    // Parking the lane the user is TYPING on drags focus onto the invisible
    // output. Step off first: a named neighbor by name, else pin resolution to the
    // lane's own output and take the spare by index (the spare has no name, and a
    // bare index resolves on the focused monitor — which is exactly what
    // focus-monitor pins).
    if (ws.isFocused && wantOutput === parkOutput) {
      const fStrip = ws.output === m.realName ? m.real : (m.strips[ws.output] || []);
      var stepped = false;
      for (var s2 = 0; s2 < fStrip.length; s2++) {
        const cand = fStrip[s2];
        if (cand.id !== ws.id && cand.name !== "" && !isDeskAnchor(cand.name)) {
          cmds.push(["focus-workspace", cand.name]);
          stepped = true;
          break;
        }
      }
      if (!stepped && fStrip.length > 0) {
        const spare2 = fStrip[fStrip.length - 1];
        if (isSpare(fStrip, spare2)) {
          cmds.push(["focus-monitor", ws.output]);
          cmds.push(["focus-workspace", String(spare2.idx)]);
          stepped = true;
        }
      }
      if (!stepped)
        return "refused: nowhere to move focus";
    }
    if (newName !== wsName)
      cmds.push(["set-workspace-name", newName, "--workspace", wsName]);
    if (ws.output !== wantOutput)
      cmds.push(["move-workspace-to-monitor", "--reference", newName, wantOutput]);
    if (wantOutput !== parkOutput) {
      const tStrip = tDs.strip(m);
      var count = 0;
      for (var t2 = 0; t2 < tStrip.length; t2++) {
        if (!isSpare(tStrip, tStrip[t2]) && !isDeskAnchor(tStrip[t2].name) && tStrip[t2].id !== ws.id)
          count++;
      }
      const arrive = (!isNaN(pos) && pos >= 1 && pos <= count + 1) ? pos : count + 1;
      cmds.push(["move-workspace-to-index", "--reference", newName, String(arrive)]);
    }

    // Bookkeeping, before dispatch. Foreign membership moves between the two sets'
    // maps when the move crosses displays.
    if (ld === null) {
      if (curKey !== null && curKey !== tKey && fmemb !== null) {
        const sDs = deskSet(curKey);
        var sFm = sDs.get("foreignMembers") || ({});
        delete sFm[wsName];
        sDs.set("foreignMembers", sFm);
      }
      var fm = tDs.get("foreignMembers") || ({});
      fm[wsName] = targetLabel;
      tDs.set("foreignMembers", fm);
    }
    if (curKey !== null && cur !== null) {
      const srcDs = deskSet(curKey);
      var lfS = srcDs.get("lastFocused") || ({});
      if (lfS[cur] === wsName) {
        // Deleted, not rewritten: the source workspace's focus memory must not point
        // into another workspace. It heals on the next visit.
        delete lfS[cur];
        srcDs.set("lastFocused", lfS);
      }
      var loS = srcDs.get("laneOrder") || ({});
      if (loS[cur] !== undefined) {
        const ix = loS[cur].indexOf(wsName);
        if (ix !== -1) {
          loS[cur].splice(ix, 1);
          srcDs.set("laneOrder", loS);
        }
      }
    }
    var loT = tDs.get("laneOrder") || ({});
    var tlist = (loT[targetLabel] || []).slice();
    const insAt = (!isNaN(pos) && pos >= 1 && pos <= tlist.length + 1) ? pos - 1 : tlist.length;
    tlist.splice(insAt, 0, newName);
    loT[targetLabel] = tlist;
    tDs.set("laneOrder", loT);
    var sc = cfg().scaffold || ({});
    var scDirty = false;
    if (Object.prototype.hasOwnProperty.call(sc, wsName)) {
      delete sc[wsName];
      delete scaffoldMissed[wsName];
      scDirty = true;
    }
    // An empty lane moved by hand is intent, and without a mark the culls take it
    // within a pass of arriving. Scaffold semantics verbatim: exempt until it first
    // holds a window. Only plugin-named lanes need it — the culls never touch
    // foreign names.
    if (!ws.isOccupied && isDeskLane(newName)) {
      sc[newName] = true;
      scDirty = true;
    }
    if (scDirty)
      persist("scaffold", sc);

    if (cmds.length > 0) {
      // A visible-strip departure or arrival is a mini-switch; the settle shield
      // exists for exactly the mid-flight misclassification it causes. Park-side
      // renames run on runnerBusy alone.
      const touchesReal = wantOutput !== parkOutput || (ws.output !== parkOutput && (ws.output === m.realName || m.managedKeys.indexOf(ws.output) !== -1));
      if (touchesReal)
        switching = true;
      if (!runSerial(cmds)) {
        switching = false;
        // The gate makes this near-impossible, but settings already point at the
        // new world: retry briefly (commitLaneRename's own recovery) rather than
        // dropping the rename the bookkeeping assumed.
        pendingLaneCmd = cmds;
        laneCmdTries = 0;
        laneCmdTimer.restart();
      } else if (newName !== wsName) {
        cullHoldoff = true;
      }
    }
    return "ok";
  }

  // Merge shelf lanes into a workspace, as ONE batch: the recovery half of the
  // lost-monitor shelf. Refs are names (adopted evacuees) or ids (the stream
  // output's unnamed in-place lanes) — an id means minting a desk name first, and
  // since the lane sits on an unfocused output where an index reference cannot be
  // trusted, the batch pins focus to the holding output for the rename and returns
  // it in the same serial chain, the adoption pass's own trick.
  function recoverLanes(laneRefs, targetLabel) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    const tq = parseQual(targetLabel);
    const tKey = normalizeSetKey(tq.key);
    const tDs = deskSet(tKey);
    targetLabel = tq.label;
    const m = readModel();
    const labels = tDs.labels(m);
    if (labels.indexOf(targetLabel) === -1)
      return "refused: no such workspace";
    var wss = [];
    for (var r = 0; r < laneRefs.length; r++) {
      const refStr = String(laneRefs[r]);
      var found = null;
      for (var i = 0; i < m.all.length; i++) {
        if ((m.all[i].name !== "" && m.all[i].name === refStr) || String(m.all[i].id) === refStr)
          found = m.all[i];
      }
      if (found === null)
        return "refused: no such lane: " + refStr;
      if (isDeskAnchor(found.name))
        return "refused: that is a workspace anchor";
      wss.push(found);
    }
    if (wss.length === 0)
      return "refused: nothing to recover";
    const active = tDs.active(m, labels);
    const wantOutput = (targetLabel === active && tDs.online(m)) ? tDs.output(m) : parkOutput;
    if (!m.parkExists && wantOutput === parkOutput)
      return "refused: no parking output (soft mode)";
    // The ten-lane ceiling, the move door's own rule, applied to the whole group.
    const foreignC = tDs.get("foreignMembers") || ({});
    var targetLanes = 0;
    for (var tc = 0; tc < m.all.length; tc++) {
      const tn = m.all[tc].name;
      if (tn === "" || isDeskAnchor(tn) || wss.some(w => w.id === m.all[tc].id))
        continue;
      if (laneLabelIn(tn, tKey) === targetLabel || (Object.prototype.hasOwnProperty.call(foreignC, tn) && foreignC[tn] === targetLabel))
        targetLanes++;
    }
    if (targetLanes + wss.length > 10)
      return "refused: that would put workspace " + targetLabel + " past ten workspaces (the digit row stops at Mod+0)";

    pendingNames = [];
    var cmds = [];
    var newNames = [];
    var oldNames = [];
    // Mint names first, focus pinned per holding output for the unnamed ones; the
    // moves run afterwards purely by name.
    for (var mi = 0; mi < wss.length; mi++) {
      const mws = wss[mi];
      const nn = freshLaneName(m, targetLabel, tKey);
      newNames.push(nn);
      oldNames.push(mws.name);
      if (mws.name !== "") {
        cmds.push(["set-workspace-name", nn, "--workspace", mws.name]);
      } else {
        if (mws.output !== m.realName)
          cmds.push(["focus-monitor", mws.output]);
        cmds.push(["set-workspace-name", nn, "--workspace", String(mws.idx)]);
        if (mws.output !== m.realName)
          cmds.push(["focus-monitor", m.realName]);
      }
    }
    var arriveBase = 0;
    if (wantOutput !== parkOutput) {
      const aStrip = tDs.strip(m);
      for (var t2 = 0; t2 < aStrip.length; t2++) {
        if (!isSpare(aStrip, aStrip[t2]) && !isDeskAnchor(aStrip[t2].name) && !wss.some(w => w.id === aStrip[t2].id))
          arriveBase++;
      }
    }
    for (var mv = 0; mv < wss.length; mv++) {
      if (wss[mv].output !== wantOutput)
        cmds.push(["move-workspace-to-monitor", "--reference", newNames[mv], wantOutput]);
      if (wantOutput !== parkOutput)
        cmds.push(["move-workspace-to-index", "--reference", newNames[mv], String(arriveBase + 1 + mv)]);
    }
    // Bookkeeping mirrors moveLane: order appended at the end, shelf records dropped.
    var lo = tDs.get("laneOrder") || ({});
    var tlist = (lo[targetLabel] || []).slice();
    for (var ap = 0; ap < newNames.length; ap++)
      tlist.push(newNames[ap]);
    lo[targetLabel] = tlist;
    tDs.set("laneOrder", lo);
    var lfR = cfg().lostFrom || ({});
    var lfDirty = false;
    for (var lc = 0; lc < oldNames.length; lc++) {
      if (oldNames[lc] !== "" && Object.prototype.hasOwnProperty.call(lfR, oldNames[lc])) {
        delete lfR[oldNames[lc]];
        lfDirty = true;
      }
      if (oldNames[lc] !== "")
        delete lostMissed[oldNames[lc]];
    }
    if (lfDirty)
      persist("lostFrom", lfR);
    const touchesReal = wantOutput !== parkOutput || wss.some(w => w.output !== parkOutput && (w.output === m.realName || m.managedKeys.indexOf(w.output) !== -1));
    if (touchesReal)
      switching = true;
    if (!runSerial(cmds)) {
      switching = false;
      return "refused: the runner is busy, try again";
    }
    cullHoldoff = true;
    return "ok";
  }

  function recoverLane(laneRef, targetLabel) {
    return recoverLanes([laneRef], targetLabel);
  }

  // A shelf group becomes a NEW workspace — the canonical recovery, because an
  // existing workspace may already be near the ten-lane ceiling and a lost monitor's
  // windows are a set worth keeping together. createDesktop's shape: mint the next
  // label on the real strip's spare, park the anchor, then name every group lane
  // into the new workspace. The new workspace is never the active one, so the lanes
  // stay parked where they already are — no index moves, no focus consequences
  // beyond the pin the unnamed in-place lanes need.
  function recoverGroupToNew(monKey) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    var group = null;
    for (var g = 0; g < lostGroups.length; g++) {
      if (lostGroups[g].key === monKey)
        group = lostGroups[g];
    }
    if (group === null)
      return "refused: nothing on the shelf for " + monKey;
    if (group.lanes.length > 10)
      return "refused: " + group.lanes.length + " lanes will not fit one workspace (the digit row stops at Mod+0)";
    const m = readModel();
    if (m.real.length === 0)
      return "refused: no session strip";
    if (!m.parkExists)
      return "refused: no parking output (soft mode)";
    const spare = m.real[m.real.length - 1];
    if (!isSpare(m.real, spare))
      return "busy"; // niri mints the next spare within a pass; retry-now
    const labels = allLabels(m);
    var maxL = 0;
    const pool = labels.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, l)).concat(cfg().dynamicDesktops || []);
    for (var mi = 0; mi < pool.length; mi++) {
      if (/^\d+$/.test(pool[mi]) && parseInt(pool[mi], 10) > maxL)
        maxL = parseInt(pool[mi], 10);
    }
    if (maxL >= 10)
      return "refused: ten workspaces is the ceiling (the digit chords stop at 0)";
    const label = String(maxL + 1);
    const anchor = anchorPrefix + label;

    // Resolve every lane against the live model before naming anything.
    var wss = [];
    for (var r = 0; r < group.lanes.length; r++) {
      const lane = group.lanes[r];
      var found = null;
      for (var i = 0; i < m.all.length; i++) {
        if ((lane.name !== "" && m.all[i].name === lane.name) || (lane.name === "" && m.all[i].id === lane.id))
          found = m.all[i];
      }
      if (found === null)
        return "refused: a shelf lane vanished, try again";
      wss.push(found);
    }

    pendingNames = [];
    var cmds = [];
    if (!m.focused || m.focused.output !== m.realName)
      cmds.push(["focus-monitor", m.realName]);
    cmds.push(["set-workspace-name", anchor, "--workspace", String(spare.idx)]);
    cmds.push(["move-workspace-to-monitor", "--reference", anchor, parkOutput]);
    var newNames = [];
    var oldNames = [];
    // Names first (focus pinned per holding output for the unnamed in-place lanes,
    // the adoption pass's trick), then the moves, purely by name.
    for (var mi2 = 0; mi2 < wss.length; mi2++) {
      const mws = wss[mi2];
      const nn = freshLaneName(m, label);
      newNames.push(nn);
      oldNames.push(mws.name);
      if (mws.name !== "") {
        cmds.push(["set-workspace-name", nn, "--workspace", mws.name]);
      } else {
        if (mws.output !== m.realName)
          cmds.push(["focus-monitor", mws.output]);
        cmds.push(["set-workspace-name", nn, "--workspace", String(mws.idx)]);
        if (mws.output !== m.realName)
          cmds.push(["focus-monitor", m.realName]);
      }
    }
    for (var mv = 0; mv < wss.length; mv++) {
      if (wss[mv].output !== parkOutput)
        cmds.push(["move-workspace-to-monitor", "--reference", newNames[mv], parkOutput]);
    }
    if (!runSerial(cmds))
      return "refused: the runner is busy, try again";
    cullHoldoff = true;
    delete removalTombstones[label];
    var dyn = cfg().dynamicDesktops || [];
    if (dyn.indexOf(label) === -1)
      dyn.push(label);
    persist("dynamicDesktops", dyn);
    var lo = cfg().laneOrder || ({});
    lo[label] = newNames.slice();
    persist("laneOrder", lo);
    var lfR = cfg().lostFrom || ({});
    var lfDirty = false;
    for (var lc = 0; lc < oldNames.length; lc++) {
      if (oldNames[lc] !== "" && Object.prototype.hasOwnProperty.call(lfR, oldNames[lc])) {
        delete lfR[oldNames[lc]];
        lfDirty = true;
      }
      if (oldNames[lc] !== "")
        delete lostMissed[oldNames[lc]];
    }
    if (lfDirty)
      persist("lostFrom", lfR);
    ToastService.showNotice("Workspace " + label + " created", group.title + (group.lanes.length === 1 ? "'s lane moved in." : "'s " + group.lanes.length + " lanes moved in."));
    return "ok";
  }

  // Bring a whole retired set back to a display — the recovery area's restore-all.
  // The record's structures move into displays.<target>; retired lanes rename into
  // the live namespace with fresh collision-proof counters; anchors are minted by
  // the ordinary recreation loop over the following passes, and the unpark pass
  // slides the restored on-screen workspace onto the display. A VIRGIN live set
  // (one workspace, zero windows, no custom names, no foreign members) is replaced
  // outright so the restored labels land verbatim; otherwise the recovered
  // workspaces append after the live ones.
  function restoreSet(recKeyStr, targetOutputStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    const recAll = cfg().recovery || ({});
    if (!Object.prototype.hasOwnProperty.call(recAll, recKeyStr)) {
      // The recovery area lists PENDING groups too — a display that is merely offline,
      // whose set is still live and whole. Restore-all does not speak that shape (it
      // moves a retired RECORD), so name the state instead of claiming the key does not
      // exist, and point at the door that is open.
      const dispAll = cfg().displays || ({});
      if (Object.prototype.hasOwnProperty.call(dispAll, recKeyStr))
        return "refused: " + monitorTitle(recKeyStr) + " is offline but not retired yet, bring its workspaces over one at a time or reconnect it";
      return "refused: nothing in recovery under " + recKeyStr;
    }
    const rec = recAll[recKeyStr];
    const tKey = normalizeSetKey(targetOutputStr);
    const ds = deskSet(tKey);
    const m = readModel();
    if (!ds.online(m))
      return "refused: that display is not connected";
    if (!m.parkExists)
      return "refused: no parking output (soft mode)";
    const rTilde = recKeyStr.indexOf("~");
    const rFrom = rTilde !== -1 ? recKeyStr.slice(0, rTilde) : recKeyStr;
    const rGen = rTilde !== -1 ? recKeyStr.slice(rTilde + 1) : null;
    const liveLabels = ds.labels(m);
    const recLabels = (rec.dynamicDesktops || []).map(l => String(l));
    if (recLabels.length === 0)
      return "refused: the record is empty";
    const virgin = liveLabels.length === 1
        && setWindowCount(m, tKey) === 0
        && Object.keys(ds.get("displayNames") || ({})).length === 0
        && Object.keys(ds.get("foreignMembers") || ({})).length === 0;
    var liveMax = 0;
    for (var lm = 0; lm < liveLabels.length; lm++) {
      if (/^\d+$/.test(liveLabels[lm]) && parseInt(liveLabels[lm], 10) > liveMax)
        liveMax = parseInt(liveLabels[lm], 10);
    }
    if ((virgin ? recLabels.length : liveLabels.length + recLabels.length) > 10)
      return "refused: that would put the display past ten workspaces (the digit row stops at Mod+0)";
    var lmap = ({});
    for (var rl5 = 0; rl5 < recLabels.length; rl5++)
      lmap[recLabels[rl5]] = virgin ? recLabels[rl5] : String(liveMax + 1 + rl5);
    pendingNames = [];
    var cmds = [];
    var renamed = ({});
    for (var i = 0; i < m.all.length; i++) {
      const w = m.all[i];
      const d = parseDesk(w.name);
      if (d === null || d.key !== rFrom || d.gen !== rGen || d.k === null)
        continue;
      const newLbl = lmap[d.label];
      if (newLbl === undefined)
        continue;
      const nn = freshLaneName(m, newLbl, tKey);
      cmds.push(["set-workspace-name", nn, "--workspace", w.name]);
      renamed[w.name] = nn;
      if (w.output !== parkOutput)
        cmds.push(["move-workspace-to-monitor", "--reference", nn, parkOutput]);
    }
    if (virgin) {
      // The stale virgin anchor goes unless a recovered label reuses it (the
      // verbatim map normally does); recreation re-mints anything missing.
      var reused = false;
      for (var vr in lmap) {
        if (Object.prototype.hasOwnProperty.call(lmap, vr) && lmap[vr] === liveLabels[0])
          reused = true;
      }
      if (!reused)
        cmds.push(["unset-workspace-name", ds.anchorName(liveLabels[0])]);
    }
    if (Object.keys(renamed).length === 0)
      return "refused: the recovery lanes vanished, try again";
    if (!runSerial(cmds))
      return "busy";
    const renOf = n => Object.prototype.hasOwnProperty.call(renamed, n) ? renamed[n] : n;
    const mapLbl = l => lmap[String(l)] !== undefined ? lmap[String(l)] : String(l);
    var dyn = virgin ? [] : (ds.get("dynamicDesktops") || []).slice();
    for (var dl = 0; dl < recLabels.length; dl++) {
      if (dyn.indexOf(lmap[recLabels[dl]]) === -1)
        dyn.push(lmap[recLabels[dl]]);
    }
    dyn.sort((x, y) => x.localeCompare(y, undefined, {numeric: true}));
    ds.set("dynamicDesktops", dyn);
    var dn = virgin ? ({}) : (ds.get("displayNames") || ({}));
    const rdn = rec.displayNames || ({});
    for (var k1 in rdn) {
      if (Object.prototype.hasOwnProperty.call(rdn, k1))
        dn[mapLbl(k1)] = rdn[k1];
    }
    ds.set("displayNames", dn);
    var lo = virgin ? ({}) : (ds.get("laneOrder") || ({}));
    const rlo = rec.laneOrder || ({});
    for (var k2 in rlo) {
      if (Object.prototype.hasOwnProperty.call(rlo, k2))
        lo[mapLbl(k2)] = (rlo[k2] || []).map(n => renOf(String(n)));
    }
    ds.set("laneOrder", lo);
    var lf = virgin ? ({}) : (ds.get("lastFocused") || ({}));
    const rlf = rec.lastFocused || ({});
    for (var k3 in rlf) {
      if (Object.prototype.hasOwnProperty.call(rlf, k3))
        lf[mapLbl(k3)] = renOf(String(rlf[k3]));
    }
    ds.set("lastFocused", lf);
    var fm = virgin ? ({}) : (ds.get("foreignMembers") || ({}));
    const rfm = rec.foreignMembers || ({});
    for (var k4 in rfm) {
      if (Object.prototype.hasOwnProperty.call(rfm, k4))
        fm[k4] = mapLbl(rfm[k4]);
    }
    ds.set("foreignMembers", fm);
    if (virgin && rec.activeDesktop !== undefined)
      ds.set("activeDesktop", mapLbl(rec.activeDesktop));
    var sc = cfg().scaffold || ({});
    var scD = false;
    for (var sn in renamed) {
      if (Object.prototype.hasOwnProperty.call(renamed, sn) && Object.prototype.hasOwnProperty.call(sc, sn)) {
        delete sc[sn];
        sc[renamed[sn]] = true;
        scD = true;
      }
    }
    if (scD)
      persist("scaffold", sc);
    var recNew = cfg().recovery || ({});
    delete recNew[recKeyStr];
    persist("recovery", recNew);
    delete recoveryMissed[recKeyStr];
    cullHoldoff = true;
    ToastService.showNotice("Workspaces restored", (rec.device || rFrom) + "'s " + recLabels.length + (recLabels.length === 1 ? " workspace is back." : " workspaces are back."));
    return "ok";
  }

  // Lift ONE workspace out of an absent display and into a live set, as a new workspace
  // at the end of that set's strip — the recovery area's per-entry restore and its
  // drag-onto-a-row. Plugin lanes rename into the minted label; foreign lanes keep their
  // names and re-member.
  //
  // Two sources, one path, told apart by the key exactly as the recovery-area model
  // tells them apart: a key carrying "~gen" is a RETIRED record under settings.recovery,
  // a bare connector is the still-live record of a display that is merely offline
  // (settings.displays), whose lanes still wear their live names. The second case is
  // what makes an unplugged display's workspaces reachable during the grace window
  // instead of only after retirement lands.
  //
  // It lands at the END of the target strip, never at the drop point: inserting at a
  // position means renumbering the workspaces above it, and the strip's own grip drag
  // already does that as a second gesture on proven code. One batch, no chaining — a
  // reorder verb called straight after this one would read a model that still trails
  // this batch by an event round trip.
  function recoverWorkspace(recKeyStr, labelStr, targetDisplayStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    const rTilde = recKeyStr.indexOf("~");
    const rFrom = rTilde !== -1 ? recKeyStr.slice(0, rTilde) : recKeyStr;
    const rGen = rTilde !== -1 ? recKeyStr.slice(rTilde + 1) : null;
    const rPendingSrc = rGen === null;
    const srcMapKey = rPendingSrc ? "displays" : "recovery";
    const recAll = cfg()[srcMapKey] || ({});
    if (!Object.prototype.hasOwnProperty.call(recAll, recKeyStr))
      return "refused: nothing in recovery under " + recKeyStr;
    const rec = recAll[recKeyStr];
    if ((rec.dynamicDesktops || []).map(l => String(l)).indexOf(String(labelStr)) === -1)
      return "refused: no such workspace in that record";
    const tKey = normalizeSetKey(targetDisplayStr);
    const ds = deskSet(tKey);
    const m = readModel();
    if (!m.parkExists)
      return "refused: no parking output (soft mode)";
    // A live record is only up for grabs while its display is away. Once it is back the
    // set owns a row of its own, and taking a workspace off a display you can see is a
    // different gesture with a different answer (lane drags, or the strip's own).
    if (rPendingSrc && m.managedKeys.indexOf(rFrom) !== -1)
      return "refused: " + monitorTitle(rFrom) + " is connected, drag its workspaces or lanes instead";
    if (rPendingSrc && rFrom === tKey)
      return "refused: that is the display it is already on, name another one";
    const labels = ds.labels(m);
    var maxL = 0;
    const pool = labels.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, qualLabel(l, tKey))).concat(ds.get("dynamicDesktops") || []);
    for (var mi = 0; mi < pool.length; mi++) {
      if (/^\d+$/.test(pool[mi]) && parseInt(pool[mi], 10) > maxL)
        maxL = parseInt(pool[mi], 10);
    }
    if (maxL >= 10)
      return "refused: ten workspaces is the ceiling (the digit chords stop at 0)";
    const newLbl = String(maxL + 1);
    const rFm = rec.foreignMembers || ({});
    pendingNames = [];
    var cmds = [];
    var renamed = ({});
    var newNames = [];
    var fmAdopt = [];
    for (var i = 0; i < m.all.length; i++) {
      const w = m.all[i];
      if (w.name === "")
        continue;
      const d = parseDesk(w.name);
      if (d !== null && d.key === rFrom && d.gen === rGen && d.k !== null && d.label === String(labelStr)) {
        const nn = freshLaneName(m, newLbl, tKey);
        cmds.push(["set-workspace-name", nn, "--workspace", w.name]);
        renamed[w.name] = nn;
        newNames.push(nn);
        if (w.output !== parkOutput)
          cmds.push(["move-workspace-to-monitor", "--reference", nn, parkOutput]);
      } else if (d !== null && d.key === rFrom && d.gen === rGen && d.k === null && d.label === String(labelStr)) {
        // The workspace's ANCHOR, which only a pending source still has (retirement
        // unsets anchors on its way past — the record is the structure). It has to go
        // with the workspace it marks: a desk-named lane left behind after its record
        // is gone outlives the removal and resurrects the workspace as a phantom
        // through inferredLabels, on a display that is not even here.
        cmds.push(["unset-workspace-name", w.name]);
      } else if (d === null && Object.prototype.hasOwnProperty.call(rFm, w.name) && String(rFm[w.name]) === String(labelStr)) {
        fmAdopt.push(w.name);
        newNames.push(w.name);
        if (w.output !== parkOutput)
          cmds.push(["move-workspace-to-monitor", "--reference", w.name, parkOutput]);
      }
    }
    if (newNames.length === 0)
      return "refused: nothing left of that workspace, it may have emptied";
    if (cmds.length > 0 && !runSerial(cmds))
      return "busy";
    var dyn = ds.get("dynamicDesktops") || [];
    if (dyn.indexOf(newLbl) === -1)
      dyn.push(newLbl);
    ds.set("dynamicDesktops", dyn);
    delete removalTombstones[qualLabel(newLbl, tKey)];
    const rdn2 = rec.displayNames || ({});
    if (rdn2[String(labelStr)] !== undefined) {
      var dn2 = ds.get("displayNames") || ({});
      dn2[newLbl] = rdn2[String(labelStr)];
      ds.set("displayNames", dn2);
    }
    var lo2 = ds.get("laneOrder") || ({});
    const recOrder = ((rec.laneOrder || ({}))[String(labelStr)] || []).map(n => Object.prototype.hasOwnProperty.call(renamed, n) ? renamed[n] : n);
    var ordered = [];
    for (var ro = 0; ro < recOrder.length; ro++) {
      if (newNames.indexOf(recOrder[ro]) !== -1)
        ordered.push(recOrder[ro]);
    }
    for (var nn2 = 0; nn2 < newNames.length; nn2++) {
      if (ordered.indexOf(newNames[nn2]) === -1)
        ordered.push(newNames[nn2]);
    }
    lo2[newLbl] = ordered;
    ds.set("laneOrder", lo2);
    if (fmAdopt.length > 0) {
      var fm2 = ds.get("foreignMembers") || ({});
      for (var fa = 0; fa < fmAdopt.length; fa++)
        fm2[fmAdopt[fa]] = newLbl;
      ds.set("foreignMembers", fm2);
    }
    var sc7 = cfg().scaffold || ({});
    var sc7D = false;
    for (var sn2 in renamed) {
      if (Object.prototype.hasOwnProperty.call(renamed, sn2) && Object.prototype.hasOwnProperty.call(sc7, sn2)) {
        delete sc7[sn2];
        sc7[renamed[sn2]] = true;
        sc7D = true;
      }
    }
    if (sc7D)
      persist("scaffold", sc7);
    // Trim the entry out of the source record; an emptied record goes ENTIRELY, and that
    // deletion is the whole "reconnect and it starts fresh" behaviour: bootstrap seeds a
    // display that has no record, so a plug that comes back after its last workspace was
    // dragged away mints a clean set instead of resurrecting an empty husk. The offline
    // clocks go with it or the next pass would keep counting against a record that is no
    // longer there.
    var recTrim = cfg()[srcMapKey] || ({});
    if (Object.prototype.hasOwnProperty.call(recTrim, recKeyStr)) {
      var tr = recTrim[recKeyStr];
      tr.dynamicDesktops = (tr.dynamicDesktops || []).filter(l => String(l) !== String(labelStr));
      if (tr.displayNames)
        delete tr.displayNames[String(labelStr)];
      if (tr.laneOrder)
        delete tr.laneOrder[String(labelStr)];
      if (tr.lastFocused)
        delete tr.lastFocused[String(labelStr)];
      if (tr.foreignMembers) {
        for (var fk2 in tr.foreignMembers) {
          if (Object.prototype.hasOwnProperty.call(tr.foreignMembers, fk2) && String(tr.foreignMembers[fk2]) === String(labelStr))
            delete tr.foreignMembers[fk2];
        }
      }
      // A live record also carries the set's active workspace; it cannot keep naming one
      // that has just moved to another display.
      if (rPendingSrc && String(tr.activeDesktop || "") === String(labelStr))
        tr.activeDesktop = String(tr.dynamicDesktops[0] || "");
      if (tr.dynamicDesktops.length === 0) {
        delete recTrim[recKeyStr];
        if (rPendingSrc) {
          delete offlineSinceMs[recKeyStr];
          delete offlineMissed[recKeyStr];
        }
      }
      persist(srcMapKey, recTrim);
    }
    cullHoldoff = true;
    return "ok";
  }

  // Send every lane of a shelf group back to its monitor once it is connected again.
  // Manual by design — the user asked for the windows to wait until asked for. Names
  // are unset on the way back so the lanes return to the plain unnamed state
  // external monitors keep; move first, unset second, or the reference is gone.
  function restoreLost(monKey) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    var group = null;
    for (var g = 0; g < lostGroups.length; g++) {
      if (lostGroups[g].key === monKey)
        group = lostGroups[g];
    }
    if (group === null)
      return "refused: nothing on the shelf for " + monKey;
    if (group.live)
      return "refused: those windows are already on " + monitorTitle(monKey) + ", reconnect the stream to see them";
    if (!group.present)
      return "refused: " + monitorTitle(monKey) + " is not connected";
    var cmds = [];
    var names = [];
    for (var l = 0; l < group.lanes.length; l++) {
      const lane = group.lanes[l];
      if (lane.name === "")
        continue;
      cmds.push(["move-workspace-to-monitor", "--reference", lane.name, monKey]);
      cmds.push(["unset-workspace-name", lane.name]);
      names.push(lane.name);
    }
    if (cmds.length === 0)
      return "refused: nothing to restore";
    if (!runSerial(cmds))
      return "refused: the runner is busy, try again";
    var lfR2 = cfg().lostFrom || ({});
    var lfDirty2 = false;
    for (var n2 = 0; n2 < names.length; n2++) {
      if (Object.prototype.hasOwnProperty.call(lfR2, names[n2])) {
        delete lfR2[names[n2]];
        lfDirty2 = true;
      }
      delete lostMissed[names[n2]];
    }
    if (lfDirty2)
      persist("lostFrom", lfR2);
    ToastService.showNotice("Restored to " + monitorTitle(monKey), names.length + (names.length === 1 ? " workspace is back." : " workspaces are back."));
    return "ok";
  }

  // Send a window to a workspace by explicit id — moveWindowToIndex for callers that
  // are not standing on the window. Same destination ladder, plus an active-target
  // branch: seeding the ACTIVE workspace's anchor would hide the window until a
  // switch round-trip, so it lands on a real-strip lane or the verb refuses.
  function sendWindowTo(windowIdStr, desktopLabel) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (desktopLabel === pendingClose)
      return "refused: that workspace is closing";
    const wid = parseInt(windowIdStr, 10);
    if (isNaN(wid))
      return "refused: bad window id";
    if (sentCloseIds[wid])
      return "refused: that window was asked to close";
    var win = null;
    const wins = CompositorService.windows;
    for (var i = 0; i < wins.count; i++) {
      if (wins.get(i).id === wid)
        win = wins.get(i);
    }
    if (win === null)
      return "refused: no such window";
    const tq = parseQual(desktopLabel);
    const tKey = normalizeSetKey(tq.key);
    const tDs = deskSet(tKey);
    const tLabel = tq.label;
    const m = readModel();
    const labels = tDs.labels(m);
    if (labels.indexOf(tLabel) === -1)
      return "refused: no such workspace";
    const active = tDs.active(m, labels);
    // Where the window lives now, as a qualified label, so the comparisons hold
    // across sets.
    var curDesk = null;
    for (var c = 0; c < m.all.length; c++) {
      if (m.all[c].id === win.workspaceId) {
        const cn = m.all[c].name;
        const cd = parseDesk(cn);
        if (cd !== null && cd.gen === null) {
          curDesk = qualLabel(cd.label, cd.key);
        } else if (cd === null) {
          const cf = fmLookup(cn);
          if (cf !== null) {
            curDesk = qualLabel(cf.label, cf.key);
          } else {
            const cKey = m.all[c].output === m.realName ? "" : (m.managedKeys.indexOf(m.all[c].output) !== -1 ? m.all[c].output : null);
            if (cKey !== null) {
              const cds = deskSet(cKey);
              const ca = cds.active(m, cds.labels(m));
              curDesk = ca !== null ? qualLabel(ca, cKey) : null;
            }
          }
        }
      }
    }
    if (curDesk === qualLabel(tLabel, tKey))
      return "refused: already there";
    if (curDesk !== null && curDesk === pendingClose)
      return "refused: its workspace is closing";
    const lf = tDs.get("lastFocused") || ({});
    var dest = null;
    if (tLabel === active && tDs.online(m)) {
      const aStrip = tDs.strip(m);
      if (lf[active] !== undefined) {
        for (var a2 = 0; a2 < aStrip.length; a2++) {
          if (aStrip[a2].name === lf[active])
            dest = lf[active];
        }
      }
      if (dest === null) {
        for (var b2 = 0; b2 < aStrip.length; b2++) {
          if (!isSpare(aStrip, aStrip[b2]) && !isDeskAnchor(aStrip[b2].name) && aStrip[b2].name !== "") {
            dest = aStrip[b2].name;
            break;
          }
        }
      }
      if (dest === null)
        return "refused: the active workspace has no named lane yet";
    } else {
      const tLanes = tDs.parkedLanesOf(m, tLabel);
      if (lf[tLabel] !== undefined) {
        for (var v2 = 0; v2 < tLanes.length; v2++) {
          if (tLanes[v2].name === lf[tLabel])
            dest = lf[tLabel];
        }
      }
      if (dest === null && tLanes.length > 0)
        dest = tLanes[0].name;
      if (dest === null)
        dest = tDs.anchorName(tLabel);
    }
    if (!runSerial([["move-window-to-workspace", "--window-id", String(wid), "--focus", "false", dest]]))
      return "busy";
    return "ok";
  }

  // Send a window to a FRESH lane of the active workspace (the map's new-lane drop
  // zone). The spare is unnamed, so it can only be addressed by index — and an
  // index resolves on the focused monitor, so when focus sits elsewhere the batch
  // pins it with focus-monitor first (a no-op when the user is already there,
  // which is the drag-in-the-window case). The spare is named into the active
  // workspace and the window moved to that NAME, all in one serial batch, so the
  // reconciler never sees the intermediate.
  function newLaneFor(windowIdStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    const wid = parseInt(windowIdStr, 10);
    if (isNaN(wid))
      return "refused: bad window id";
    if (sentCloseIds[wid])
      return "refused: that window was asked to close";
    var win = null;
    const wins = CompositorService.windows;
    for (var i = 0; i < wins.count; i++) {
      if (wins.get(i).id === wid)
        win = wins.get(i);
    }
    if (win === null)
      return "refused: no such window";
    const m = readModel();
    // The fresh lane lands on the FOCUSED display's on-screen workspace — the
    // drag-in-the-window case is the user working on that screen.
    const nKey = resolveFocusedSetKey(m);
    const nDs = deskSet(nKey);
    const strip = nDs.strip(m);
    if (strip.length === 0)
      return "refused: no session strip";
    const spare = strip[strip.length - 1];
    if (!isSpare(strip, spare))
      return "refused: the strip has no spare yet";
    // The same ten-lane ceiling Hyper+N enforces (newLaneScript above): the spare sitting
    // past index 10 means ten real lanes already, and an eleventh is a lane no digit
    // reaches. Every door that can mint one carries this refusal.
    if (spare.idx > 10)
      return "refused: ten workspaces is the ceiling (the digit row stops at Mod+0)";
    const labels = nDs.labels(m);
    const active = nDs.active(m, labels);
    if (active === null)
      return "refused: no active workspace";
    pendingNames = [];
    const name = freshLaneName(m, active, nKey);
    var cmds = [];
    const nOut = nDs.output(m);
    if (!m.focused || m.focused.output !== nOut)
      cmds.push(["focus-monitor", nOut]);
    cmds.push(["set-workspace-name", name, "--workspace", String(spare.idx)]);
    cmds.push(["move-window-to-workspace", "--window-id", String(wid), "--focus", "false", name]);
    if (!runSerial(cmds))
      return "busy";
    return "ok";
  }

  // Create a workspace WITHOUT switching to it — the manager's "+ New workspace" row
  // and its drop target. addDesktop switches because a keybind-created workspace that
  // appears silently reads as a no-op; a manager creating one while organizing is
  // the opposite case, so this names the spare as the anchor, parks it, optionally
  // seeds it with a dropped window (anchor seed, converted at switch-in) or adopts
  // a dropped lane as its first lane, and leaves the session where it is.
  function createDesktop(kindStr, refStr) {
    return createDesktopIn("", kindStr, refStr);
  }

  function createDesktopIn(key, kindStr, refStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    const ds = deskSet(key);
    const m = readModel();
    if (!ds.online(m))
      return "refused: that display is not connected";
    const strip = ds.strip(m);
    if (strip.length === 0)
      return "refused: no session strip";
    const spare = strip[strip.length - 1];
    if (!isSpare(strip, spare))
      return "busy"; // niri mints the next spare within a pass; retry-now
    const labels = ds.labels(m);
    var maxL = 0;
    const pool = labels.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, qualLabel(l, key))).concat(ds.get("dynamicDesktops") || []);
    for (var mi = 0; mi < pool.length; mi++) {
      if (/^\d+$/.test(pool[mi]) && parseInt(pool[mi], 10) > maxL)
        maxL = parseInt(pool[mi], 10);
    }
    if (maxL >= 10)
      return "refused: ten workspaces is the ceiling (the digit chords stop at 0)";
    const label = String(maxL + 1);
    const anchor = ds.anchorName(label);

    // Optional seed, validated before anything is named.
    const kind = String(kindStr || "");
    var seedWin = -1;
    var seedWs = null;
    var seedNewName = "";
    var seedForeign = false;
    if (kind === "window") {
      seedWin = parseInt(refStr, 10);
      if (isNaN(seedWin))
        return "refused: bad window id";
      if (sentCloseIds[seedWin])
        return "refused: that window was asked to close";
      var found = false;
      const wins = CompositorService.windows;
      for (var wi = 0; wi < wins.count; wi++) {
        if (wins.get(wi).id === seedWin)
          found = true;
      }
      if (!found)
        return "refused: no such window";
    } else if (kind === "lane") {
      const ln = ipcText(String(refStr || ""));
      if (ln === "")
        return "refused: the workspace has no name yet";
      if (isDeskAnchor(ln))
        return "refused: that is a workspace anchor";
      for (var si = 0; si < m.all.length; si++) {
        if (m.all[si].name === ln)
          seedWs = m.all[si];
      }
      if (seedWs === null)
        return "refused: no such workspace";
      pendingNames = [];
      seedForeign = parseDesk(ln) === null;
      // freshLaneName even though the label is newly minted: a stray lane of a
      // recycled label stranded on some output would collide, and the scan is
      // what notices.
      seedNewName = seedForeign ? ln : freshLaneName(m, label, key);
    }

    var cmds = [];
    // The spare is unnamed and only addressable by index, and an index resolves on
    // the focused monitor — pin it when focus sits elsewhere (a no-op otherwise).
    const cOut = ds.output(m);
    if (!m.focused || m.focused.output !== cOut)
      cmds.push(["focus-monitor", cOut]);
    cmds.push(["set-workspace-name", anchor, "--workspace", String(spare.idx)]);
    if (m.parkExists)
      cmds.push(["move-workspace-to-monitor", "--reference", anchor, parkOutput]);
    if (kind === "window") {
      cmds.push(["move-window-to-workspace", "--window-id", String(seedWin), "--focus", "false", anchor]);
    } else if (kind === "lane") {
      if (!seedForeign)
        cmds.push(["set-workspace-name", seedNewName, "--workspace", seedWs.name]);
      if (m.parkExists && seedWs.output !== parkOutput)
        cmds.push(["move-workspace-to-monitor", "--reference", seedNewName, parkOutput]);
    }

    if (!runSerial(cmds))
      return "busy";
    delete removalTombstones[qualLabel(label, key)];
    var dyn = ds.get("dynamicDesktops") || [];
    if (dyn.indexOf(label) === -1)
      dyn.push(label);
    ds.set("dynamicDesktops", dyn);
    if (kind === "lane") {
      if (seedNewName !== seedWs.name)
        cullHoldoff = true;
      // The adopted lane's old membership, wherever it lived, lets go of it.
      const oldD = parseDesk(seedWs.name);
      const oldFm = fmLookup(seedWs.name);
      var oldKey = null;
      var oldCur = null;
      if (oldD !== null && oldD.gen === null) {
        oldKey = oldD.key;
        oldCur = oldD.label;
      } else if (oldD === null && oldFm !== null) {
        oldKey = oldFm.key;
        oldCur = oldFm.label;
      }
      if (oldKey !== null && oldCur !== null) {
        const oDs = deskSet(oldKey);
        var loO = oDs.get("laneOrder") || ({});
        if (loO[oldCur] !== undefined) {
          const oix = loO[oldCur].indexOf(seedWs.name);
          if (oix !== -1) {
            loO[oldCur].splice(oix, 1);
            oDs.set("laneOrder", loO);
          }
        }
        var lfO = oDs.get("lastFocused") || ({});
        if (lfO[oldCur] === seedWs.name) {
          delete lfO[oldCur];
          oDs.set("lastFocused", lfO);
        }
        if (oldD === null && oldKey !== key) {
          var fmO = oDs.get("foreignMembers") || ({});
          delete fmO[seedWs.name];
          oDs.set("foreignMembers", fmO);
        }
      }
      var lo = ds.get("laneOrder") || ({});
      lo[label] = [seedNewName];
      ds.set("laneOrder", lo);
      if (seedForeign) {
        var fm = ds.get("foreignMembers") || ({});
        fm[seedWs.name] = label;
        ds.set("foreignMembers", fm);
      }
      var sc = cfg().scaffold || ({});
      var scDirty = false;
      if (Object.prototype.hasOwnProperty.call(sc, seedWs.name)) {
        delete sc[seedWs.name];
        delete scaffoldMissed[seedWs.name];
        scDirty = true;
      }
      if (!seedWs.isOccupied && !seedForeign) {
        sc[seedNewName] = true;
        scDirty = true;
      }
      if (scDirty)
        persist("scaffold", sc);
    }
    return "ok";
  }

  // Close every window on one NAMED lane, wherever it lives — the manager's
  // per-lane close. One shot by design: each window is asked once per call
  // (apps with unsaved state get to prompt), the map shows the count fall, and the
  // emptied plugin-named lane evaporates through the ordinary culls. A lane
  // the user named keeps its name while empty — that is what naming means — and a
  // second call on the empty survivor removes it explicitly. No cascade state, no
  // watchdog: the keybind flows keep those; a window with the map open IS the
  // progress display.
  function closeWorkspace(nameStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    const name = ipcText(String(nameStr || ""));
    if (name === "")
      return "refused: the workspace has no name yet";
    if (isDeskAnchor(name))
      return "refused: that is a workspace anchor";
    const m = readModel();
    var ws = null;
    for (var i = 0; i < m.all.length; i++) {
      if (m.all[i].name === name)
        ws = m.all[i];
    }
    if (ws === null)
      return "refused: no such workspace";
    var ids = [];
    const wins = CompositorService.windows;
    for (var w = 0; w < wins.count; w++) {
      if (wins.get(w).workspaceId === ws.id)
        ids.push(wins.get(w).id);
    }
    if (ids.length === 0) {
      // Empty: closing it means removing it. The name goes whoever minted it (the
      // deliberate-close rule the lane keybind established); membership and marks
      // go with it, or the reconciler reads the leftovers as evidence.
      var cmds2 = [];
      const wStrip = ws.output === m.realName ? m.real : (m.strips[ws.output] || []);
      if (ws.isActive && wStrip.length > 0) {
        // Step off first, or the unname leaves niri holding a nameless active
        // lane it will not collect.
        var stepped = false;
        for (var s2 = 0; s2 < wStrip.length; s2++) {
          const cand = wStrip[s2];
          if (cand.id !== ws.id && cand.name !== "" && !isDeskAnchor(cand.name)) {
            cmds2.push(["focus-workspace", cand.name]);
            stepped = true;
            break;
          }
        }
        if (!stepped) {
          const spare2 = wStrip[wStrip.length - 1];
          if (isSpare(wStrip, spare2)) {
            cmds2.push(["focus-monitor", ws.output]);
            cmds2.push(["focus-workspace", String(spare2.idx)]);
            stepped = true;
          }
        }
        if (!stepped)
          return "refused: nowhere to move focus";
      }
      cmds2.push(["unset-workspace-name", name]);
      if (!runSerial(cmds2))
        return "busy";
      // Membership bookkeeping in whichever set claimed the lane.
      const cd = parseDesk(name);
      const cfm = fmLookup(name);
      var curKey2 = null;
      var cur = null;
      if (cd !== null && cd.gen === null) {
        curKey2 = cd.key;
        cur = cd.label;
      } else if (cd === null && cfm !== null) {
        curKey2 = cfm.key;
        cur = cfm.label;
      }
      if (cd === null && cfm !== null) {
        const fDs = deskSet(cfm.key);
        var fm2 = fDs.get("foreignMembers") || ({});
        delete fm2[name];
        fDs.set("foreignMembers", fm2);
      }
      if (curKey2 !== null && cur !== null) {
        const cDs = deskSet(curKey2);
        var lo2 = cDs.get("laneOrder") || ({});
        if (lo2[cur] !== undefined) {
          const ix2 = lo2[cur].indexOf(name);
          if (ix2 !== -1) {
            lo2[cur].splice(ix2, 1);
            cDs.set("laneOrder", lo2);
          }
        }
        var lf2 = cDs.get("lastFocused") || ({});
        if (lf2[cur] === name) {
          delete lf2[cur];
          cDs.set("lastFocused", lf2);
        }
      }
      var sc2 = cfg().scaffold || ({});
      if (Object.prototype.hasOwnProperty.call(sc2, name)) {
        delete sc2[name];
        delete scaffoldMissed[name];
        persist("scaffold", sc2);
      }
      return "ok";
    }
    // Occupied: ask, once each. A scaffold mark would keep the emptied lane alive
    // against the very close being asked for, so it goes first.
    var sc3 = cfg().scaffold || ({});
    if (Object.prototype.hasOwnProperty.call(sc3, name)) {
      delete sc3[name];
      delete scaffoldMissed[name];
      persist("scaffold", sc3);
    }
    var cmds3 = [];
    for (var c3 = 0; c3 < ids.length; c3++)
      cmds3.push(["close-window", "--id", String(ids[c3])]);
    if (!runSerial(cmds3))
      return "busy";
    return "ok";
  }

  // The switcher strip: a pill row that appears under the top bar while the overview is
  // open. Top-layer like the bar (top-layer surfaces stay visible and clickable in
  // niri's overview); anchored top-LEFT, under the bar's left-side workspaces cluster
  // (not compositor-centered),
  // exclusiveZone 0 so it sits below the bar's reserved band without reserving space
  // itself. Skipped on the parking output. Left-click switches; right-click renames
  // inline (the pill mirrors the exclusive-grab capture editor, same as the bar pill).
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: stripWindow

      required property ShellScreen modelData

      // Drag state, shared by every row on this screen: dragFrom is the carried
      // thing (>= 0 a workspace pill of dragSetKey's row, -2 a lost-shelf group,
      // -4 a recovery entry), dragTarget the slot under the pointer within
      // dragTargetKey's row (-3 = that row's + pill). A workspace pill reorders
      // within its own row and crosses rows as a move-to-display (the drop is the
      // other row's + pill — moveDesktopTo lands at the end of that strip); the
      // shelf and recovery drags aim at any row.
      property int dragFrom: -1
      property string dragSetKey: ""
      property int dragTarget: -1
      property string dragTargetKey: ""

      // One row per online set, primary first. A set still waiting on its first
      // anchor renders no row.
      readonly property var onlineRows: root.deskRows.filter(r => r.online && r.pills.length > 0)

      // Cross-row hit test for the shelf and recovery drags: which row is under a
      // point, and which slot within it.
      function dropSlotAt(item, x, y) {
        const pt = item.mapToItem(rowsCol, x, y);
        const rowItem = rowsCol.childAt(Math.max(1, Math.min(pt.x, rowsCol.width - 1)), Math.max(1, Math.min(pt.y, rowsCol.height - 1)));
        if (rowItem && rowItem.rowKey !== undefined)
          return rowItem.slotAt(item, x, y);
        return null;
      }

      screen: modelData
      visible: CompositorService.overviewActive && (onlineRows.length > 0 || root.lostGroups.length > 0 || root.recoveryGroups.length > 0)
      color: "transparent"

      anchors.top: true
      anchors.left: true
      margins.top: Style.marginM
      margins.left: Style.marginM
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.namespace: "noctalia-niri-desktops"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      onVisibleChanged: {
        if (!visible && root.editOpen && root.editSource === "strip")
          root.cancelBarRename();
      }

      implicitWidth: stripStack.implicitWidth
      implicitHeight: stripStack.implicitHeight

      Column {
        id: stripStack
        spacing: Style.marginS

        Column {
          id: rowsCol
          spacing: Style.marginS

          Repeater {
            model: stripWindow.onlineRows

            delegate: Row {
              id: rowBlock

              required property var modelData
              required property int index

              readonly property string rowKey: modelData.key
              spacing: Style.marginS

              // Which slot of THIS row a stack-level drag is over: a pill index, -3
              // for the + pill, edge-clamped like the in-row drag.
              function slotAt(item, x, y) {
                const pr = item.mapToItem(pillRow, x, y);
                const under = pillRow.childAt(Math.max(1, Math.min(pr.x, pillRow.width - 1)), pillRow.height / 2);
                var slot = -1;
                if (under && under.index !== undefined)
                  slot = under.index;
                else if (under === plusPill)
                  slot = -3;
                else
                  slot = pr.x <= 0 ? 0 : rowBlock.modelData.pills.length - 1;
                return {
                  "key": rowBlock.rowKey,
                  "slot": slot
                };
              }

              // Device title, in the shelf label's own voice — and only when a second
              // row exists, so a single-display overview stays pixel-identical to the
              // one-set era. The row of THE SCREEN THIS OVERVIEW IS DRAWN ON reads
              // bold and full-tone — each surface marks itself, "you are here" in the
              // most literal sense (keyboard-focus bolding was tried first and
              // reverted on request: it answered a different question on every
              // screen at once).
              NText {
                anchors.verticalCenter: parent.verticalCenter
                visible: stripWindow.onlineRows.length >= 2
                text: rowBlock.modelData.title
                font.bold: rowBlock.modelData.output === stripWindow.modelData.name
                color: rowBlock.modelData.output === stripWindow.modelData.name ? Color.mOnSurface : Color.mOnSurfaceVariant
              }

              Rectangle {
                id: capsule
                implicitWidth: pillRow.implicitWidth + Style.margin2M
                implicitHeight: pillRow.implicitHeight + Style.margin2S
                radius: Style.radiusL
                // Unpainted, like the bar's own slab (by request 2026-08-23): the pills
                // carry the tone language, the row needs no box of its own.
                color: "transparent"
                // No outline, by request (2026-08-19): the pills inside carry the tone
                // language; a ring around the row read as one more box.
                border.width: 0

                Row {
                  id: pillRow
                  anchors.centerIn: parent
                  spacing: Style.marginS

                  Repeater {
                    model: rowBlock.modelData.pills

                    delegate: Rectangle {
                      id: pill

                      required property var modelData
                      required property int index

                      readonly property bool isActive: index === rowBlock.modelData.activeIndex
                      readonly property bool editing: root.editOpen && root.editSource === "strip" && root.editSetKey === rowBlock.rowKey && root.editLabel === modelData.label
                      readonly property bool hovered: pillMouse.containsMouse
                      // The slot the pointer is carrying a drag over, when the drag aims
                      // at this row and it is not the carried pill's own slot.
                      readonly property bool dropTarget: stripWindow.dragFrom !== -1 && stripWindow.dragTargetKey === rowBlock.rowKey && stripWindow.dragTarget === index && !(stripWindow.dragFrom === index && stripWindow.dragSetKey === rowBlock.rowKey)

                // The workspace unit, same as BarWidget.qml's pill: capsule height, label
                // plus marginM either side, never sized off its own text (which comes
                // out taller than the bar pill showing the same workspace).
                // Hugs the typed text, floor being the pill's own height; see BarWidget's
                // note for what the old fixed 140 did.
                implicitWidth: (editing ? Math.max(stripEditRow.implicitWidth + Style.marginS, implicitHeight) : pillLabel.implicitWidth) + Style.margin2M
                implicitHeight: root.desktopUnit(stripWindow.modelData.name)
                radius: Style.radiusL

                // NOT animated, unlike the lane pill's width. This pill's implicitWidth is
                // the head of a chain that ends at a layer surface: pill -> pillRow ->
                // capsule -> stripWindow.implicitWidth. Easing it asked the compositor for
                // a new surface size on every frame of the transition, which is a
                // reconfigure round trip each time, and the "expansion" arrived visibly
                // behind the pointer. The lane pills can afford the same easing because
                // they animate inside ONE fullscreen surface that never resizes - the same
                // split the lane-label header describes. Snapping costs one reconfigure per
                // hover and reads as instant, which is what a hover affordance should be.
                // While editing the pill reads as a text field: recessed surface + accent
                // ring, same treatment as the bar pill's editor. At rest the pill takes
                // the BAR's own tone mapping (2026-08-19): capsule tone for a workspace
                // holding windows, the lighter mOutline slate for an empty one, gold for
                // the active one — the strip and the bar are one design.
                color: editing ? Color.mSurface : (isActive ? Color.mPrimary : (hovered ? Color.mHover : (pill.modelData.count > 0 ? Style.capsuleColor : root.vacantTone)))
                border.color: editing ? Color.mPrimary : (dropTarget ? Color.mPrimary : (pill.modelData.urgent ? Color.mPrimary : "transparent"))
                border.width: editing ? 1 : (dropTarget ? 2 : (pill.modelData.urgent ? 2 : 0))
                opacity: stripWindow.dragFrom === index ? 0.55 : 1

                // The closing wash (see closeFlashDesk). An OVERLAY, deliberately: the
                // pill tones are the bar's settled tone map, shared by every pill on both
                // surfaces, and reaching into that color chain to paint a transient red
                // would be restyling it. Declared before the label so the wash sits over
                // the tone and UNDER the text, which stays readable through it. Not the
                // blink the lane labels' note forbids further down — that one was
                // ambient, on every scroll; this is one-shot, on the pill you just hit.
                Rectangle {
                  anchors.fill: parent
                  radius: pill.radius
                  color: Color.mError
                  opacity: root.closeFlashDesk === root.qualLabel(pill.modelData.label, rowBlock.rowKey) ? 0.7 : 0
                  visible: opacity > 0

                  Behavior on opacity {
                    NumberAnimation {
                      duration: Style.animationFast
                      easing.type: Easing.OutQuad
                    }
                  }
                }

                NText {
                  id: pillLabel
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.horizontalCenter: parent.horizontalCenter
                  visible: !pill.editing
                  text: root.displayLabelFor(root.deskSet(rowBlock.rowKey), pill.modelData)
                  color: pill.isActive ? Color.mOnPrimary : (pill.hovered ? Color.mOnHover : Color.mOnSurface)
                }

                // Mirror of the exclusive-grab capture editor (see Main's rename state):
                // readOnly, forced caret, identical mechanism and look to the bar pill's
                // in-place editor. Selection is the config's canonical light blue,
                // Catppuccin Mocha #89b4fa (see the note in BarWidget.qml).
                //
                // The index sits OUTSIDE the editable part, same split as the lane pill:
                // it is not yours to type over, and keeping it painted means the pill reads
                // the same mid-rename as it will after.
                Row {
                  id: stripEditRow
                  anchors.centerIn: parent
                  visible: pill.editing
                  spacing: 0

                  NText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: pill.modelData.label + " - "
                    font.pointSize: pillLabel.font.pointSize
                    color: Color.mOnSurface
                  }

                  TextInput {
                    id: stripMirror
                    anchors.verticalCenter: parent.verticalCenter
                    readOnly: true
                    cursorVisible: pill.editing
                    // Unfocused TextInputs only render their selection with this on (the
                    // mirror never has focus); see the note in BarWidget.qml.
                    persistentSelection: true
                    // Room for the caret on an empty name.
                    width: Math.max(contentWidth, 2)
                    text: root.barEditText
                    font.family: pillLabel.font.family
                    font.pointSize: pillLabel.font.pointSize
                    color: Color.mOnSurface
                    selectionColor: "#89b4fa"
                    selectedTextColor: "#11111b"

                    function syncFromMain() {
                      if (!pill.editing || root.barEditCursor < 0)
                        return;
                      cursorPosition = root.barEditCursor;
                      if (root.barEditSelStart !== root.barEditSelEnd)
                        select(root.barEditSelStart, root.barEditSelEnd);
                      else
                        deselect();
                    }

                    onTextChanged: syncFromMain()
                    onVisibleChanged: syncFromMain()

                    Connections {
                      target: root
                      enabled: pill.editing

                      function onEditOpenChanged() {
                        stripMirror.syncFromMain();
                      }

                      function onBarEditCursorChanged() {
                        stripMirror.syncFromMain();
                      }

                      function onBarEditSelStartChanged() {
                        stripMirror.syncFromMain();
                      }

                      function onBarEditSelEndChanged() {
                        stripMirror.syncFromMain();
                      }
                    }
                  }
                }

                MouseArea {
                  id: pillMouse
                  anchors.fill: parent
                  visible: !pill.editing
                  hoverEnabled: true
                  cursorShape: pillMouse.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                  acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                  preventStealing: true

                  // Drag-reorder: carry the pill sideways and drop it on a slot; the
                  // renumber keeps position == label, same verb as the manager's
                  // sidebar. Nothing moves visually but a dim on the carried pill and
                  // an accent ring on the slot — pill widths head a chain that ends
                  // at this layer surface, and animating them reconfigures the
                  // surface per frame (the width note above).
                  property real pressX: 0
                  property bool dragging: false
                  property bool dragConsumed: false

                  onPressed: mouse => {
                    pillMouse.pressX = mouse.x;
                    pillMouse.dragging = false;
                  }

                  onPositionChanged: mouse => {
                    if (!pillMouse.pressed || pill.editing)
                      return;
                    if (!pillMouse.dragging && Math.abs(mouse.x - pillMouse.pressX) > 10) {
                      pillMouse.dragging = true;
                      stripWindow.dragFrom = pill.index;
                      stripWindow.dragSetKey = rowBlock.rowKey;
                      stripWindow.dragTargetKey = rowBlock.rowKey;
                    }
                    if (pillMouse.dragging) {
                      // In this row: reorder onto a slot (own + pill clamps to the
                      // last slot, as the old row-local hit test did). In another
                      // row: the whole row is one drop — "move to that display" —
                      // aimed at its + pill, because moveDesktopTo lands at the end
                      // of the strip and a positional slot there would lie. The gap
                      // between rows keeps the last target (hysteresis).
                      const hit = stripWindow.dropSlotAt(pillMouse, mouse.x, mouse.y);
                      if (hit === null)
                        return;
                      stripWindow.dragTargetKey = hit.key;
                      if (hit.key === rowBlock.rowKey)
                        stripWindow.dragTarget = hit.slot === -3 ? rowBlock.modelData.pills.length - 1 : hit.slot;
                      else
                        stripWindow.dragTarget = -3;
                    }
                  }

                  onReleased: {
                    if (!pillMouse.dragging)
                      return;
                    const from = stripWindow.dragFrom;
                    const to = stripWindow.dragTarget;
                    const key = stripWindow.dragSetKey;
                    const targetKey = stripWindow.dragTargetKey;
                    stripWindow.dragFrom = -1;
                    stripWindow.dragTarget = -1;
                    stripWindow.dragSetKey = "";
                    stripWindow.dragTargetKey = "";
                    pillMouse.dragging = false;
                    pillMouse.dragConsumed = true;
                    if (from >= 0 && targetKey !== key) {
                      const verdict = root.moveDesktopTo(root.qualLabel(String(from + 1), key), targetKey);
                      if (verdict !== "ok")
                        ToastService.showNotice("Move did not land", (verdict === "busy" ? "the plugin is busy, try again" : verdict) + ".");
                    } else if (from >= 0 && to >= 0 && to !== from) {
                      const verdict = root.moveDesktop(root.qualLabel(String(from + 1), key), root.qualLabel(String(to + 1), key));
                      if (verdict !== "ok")
                        ToastService.showNotice("Reorder did not land", verdict + ", try again.");
                    }
                  }

                  onClicked: mouse => {
                    // A drag's release also fires clicked; the flag keeps a drop from
                    // doubling as a pick.
                    if (pillMouse.dragConsumed) {
                      pillMouse.dragConsumed = false;
                      return;
                    }
                    if (mouse.button === Qt.RightButton) {
                      root.startRename(pill.modelData.label, "strip", rowBlock.rowKey);
                      return;
                    }
                    if (mouse.button === Qt.MiddleButton) {
                      root.closeDesktop(pill.modelData.label, rowBlock.rowKey);
                      return;
                    }
                    // Clicking is a decisive pick (macOS Mission Control style): switch and
                    // leave the overview; another row's pill also takes the keyboard to
                    // that display. Keybind switches keep the overview as-is instead.
                    root.switchToIndex(pill.index, rowBlock.rowKey);
                    Niri.dispatch(["close-overview"]);
                  }
                }

              }
            }

            // New-workspace pill: the pointer path to Mod+Alt+N, sitting after the last
            // workspace like an empty slot. Dimmed and inert while the parking output is
            // still settling (addDesktop is a guarded no-op in soft mode) and at the
            // 10-workspace ceiling (the Mod+Alt digit chords reach 1-9 and 0 for the tenth).
                  Rectangle {
                    id: plusPill

                    readonly property bool usable: root.parkArrived && rowBlock.modelData.pills.length < 10
                    readonly property bool dropLit: (stripWindow.dragFrom === -2 || stripWindow.dragFrom === -4 || (stripWindow.dragFrom >= 0 && stripWindow.dragSetKey !== rowBlock.rowKey)) && stripWindow.dragTargetKey === rowBlock.rowKey && stripWindow.dragTarget === -3

                    // The workspace unit, exactly like the pills beside it. Sizing off its own text
                    // instead is what left it shorter than every pill in the row - the same bug
                    // the workspace pill's own note describes, never carried across to this one.
                    implicitWidth: Math.max(implicitHeight, plusLabel.implicitWidth + Style.margin2M)
                    implicitHeight: root.desktopUnit(stripWindow.modelData.name)
                    radius: Style.radiusL
                    opacity: usable ? 1.0 : 0.35
                    color: plusMouse.containsMouse && usable ? Color.mHover : Color.mSurfaceVariant
                    // A shelf or recovery drag hovering the + : the drop that makes a NEW
                    // workspace in this row's set out of the dragged group or entry (an
                    // existing workspace may sit near the ten-lane ceiling). A workspace
                    // pill carried over from ANOTHER row lights it too: the whole foreign
                    // row aims here, and the drop moves the workspace to this display.
                    border.color: plusPill.dropLit ? Color.mPrimary : "transparent"
                    border.width: plusPill.dropLit ? 2 : 0

                    NText {
                      id: plusLabel
                      anchors.centerIn: parent
                      text: "+"
                      color: plusMouse.containsMouse && plusPill.usable ? Color.mOnHover : Color.mOnSurfaceVariant
                    }

                    MouseArea {
                      id: plusMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: plusPill.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                      onClicked: {
                        if (plusPill.usable)
                          root.addDesktop(rowBlock.rowKey);
                      }
                    }
                  }
                }
              }
            }
          }
        }

        // The recovery shelf: one pill per lost monitor, beneath the workspace row.
        // Same capsule language as the row above. Click restores the group to its
        // monitor (once it is back); dragging it up onto a workspace pill merges its
        // lanes into that workspace through recoverLanes — re-indexing is just the
        // normal lane machinery. The stream group is "live": its windows still sit
        // on the stream display waiting for a viewer, so only the merge applies.
        Rectangle {
          id: shelfCapsule
          visible: root.lostGroups.length > 0
          implicitWidth: shelfRow.implicitWidth + Style.margin2M
          implicitHeight: shelfRow.implicitHeight + Style.margin2S
          radius: Style.radiusL
          // Unpainted, same as the workspace row above.
          color: "transparent"
          border.width: 0

          Row {
            id: shelfRow
            anchors.centerIn: parent
            spacing: Style.marginS

            NText {
              anchors.verticalCenter: parent.verticalCenter
              text: "lost"
              color: Color.mOnSurfaceVariant
            }

            Repeater {
              model: root.lostGroups

              delegate: Rectangle {
                id: shelfPill

                required property var modelData
                required property int index

                readonly property bool hovered: shelfMouse.containsMouse
                readonly property bool restorable: modelData.present && !modelData.live

                implicitWidth: shelfLabel.implicitWidth + Style.margin2M
                implicitHeight: root.desktopUnit(stripWindow.modelData.name)
                radius: Style.radiusL
                color: hovered ? Color.mHover : (restorable ? Style.capsuleColor : root.vacantTone)
                border.color: shelfPill.modelData.urgent ? Color.mPrimary : "transparent"
                border.width: shelfPill.modelData.urgent ? 2 : 0
                opacity: shelfMouse.dragging ? 0.55 : 1

                NText {
                  id: shelfLabel
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: shelfPill.modelData.title + " · " + shelfPill.modelData.count
                  color: shelfPill.hovered ? Color.mOnHover : Color.mOnSurface
                }

                MouseArea {
                  id: shelfMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: shelfMouse.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                  acceptedButtons: Qt.LeftButton
                  preventStealing: true

                  // Drag a group up onto a workspace pill: dragFrom -2 is the shelf's
                  // sentinel — every workspace pill's dropTarget test (dragFrom !== -1
                  // && dragFrom !== index) lights up under it, and the main row's own
                  // release handler ignores it (from >= 0 guards the reorder).
                  property real pressX: 0
                  property real pressY: 0
                  property bool dragging: false
                  property bool dragConsumed: false

                  onPressed: mouse => {
                    shelfMouse.pressX = mouse.x;
                    shelfMouse.pressY = mouse.y;
                    shelfMouse.dragging = false;
                  }

                  onPositionChanged: mouse => {
                    if (!shelfMouse.pressed)
                      return;
                    if (!shelfMouse.dragging && (Math.abs(mouse.x - shelfMouse.pressX) > 10 || Math.abs(mouse.y - shelfMouse.pressY) > 10)) {
                      shelfMouse.dragging = true;
                      stripWindow.dragFrom = -2;
                    }
                    if (shelfMouse.dragging) {
                      const slot = stripWindow.dropSlotAt(shelfMouse, mouse.x, mouse.y);
                      stripWindow.dragTarget = slot !== null ? slot.slot : -1;
                      stripWindow.dragTargetKey = slot !== null ? slot.key : "";
                    }
                  }

                  onReleased: {
                    if (!shelfMouse.dragging)
                      return;
                    const to = stripWindow.dragTarget;
                    const toKey = stripWindow.dragTargetKey;
                    stripWindow.dragFrom = -1;
                    stripWindow.dragTarget = -1;
                    stripWindow.dragTargetKey = "";
                    shelfMouse.dragging = false;
                    shelfMouse.dragConsumed = true;
                    const toRow = root.rowOf(toKey);
                    if (to === -3) {
                      // A new workspace out of the group. The legacy shelf verb mints in
                      // the primary set only; another row's + points at the primary one.
                      if (toKey !== "") {
                        ToastService.showNotice("Drop on the primary row's +", "A lost group becomes a new workspace on the main display; drop on a pill to merge instead.");
                        return;
                      }
                      const verdictN = root.recoverGroupToNew(shelfPill.modelData.key);
                      if (verdictN !== "ok")
                        ToastService.showNotice("Recover did not land", verdictN + ", try again.");
                    } else if (toRow !== null && to >= 0 && to < toRow.pills.length) {
                      const refs = shelfPill.modelData.lanes.map(l => l.name !== "" ? l.name : String(l.id));
                      const verdict = root.recoverLanes(refs, root.qualLabel(toRow.pills[to].label, toKey));
                      if (verdict !== "ok")
                        ToastService.showNotice("Recover did not land", verdict + ", try again.");
                    }
                  }

                  onClicked: {
                    if (shelfMouse.dragConsumed) {
                      shelfMouse.dragConsumed = false;
                      return;
                    }
                    if (shelfPill.modelData.live) {
                      ToastService.showNotice(shelfPill.modelData.title, "These windows are still on " + shelfPill.modelData.title + " , reconnect the stream to see them or drag the pill onto + for a new workspace.");
                      return;
                    }
                    if (!shelfPill.modelData.present) {
                      ToastService.showNotice(shelfPill.modelData.title + " is not connected", "Drag the pill onto + for a new workspace (an existing pill merges instead), or reconnect the monitor and click again.");
                      return;
                    }
                    const verdict = root.restoreLost(shelfPill.modelData.key);
                    if (verdict !== "ok")
                      ToastService.showNotice("Restore did not land", verdict + ", try again.");
                  }
                }
              }
            }
          }
        }

        // The recovery area: the workspaces of every display that is not here, one group
        // per device, each workspace a NAMED pill (the whole point — you recover
        // "3 - Trading", not "4 lanes"). A group appears the moment its display goes
        // offline and stays until something is done with it, whether or not the
        // retirement behind it has landed yet (see the pending/retired note on the
        // model). Click an entry while its device is back to lift it home; drag it onto
        // any row to bring that whole workspace to that display, where it lands as the
        // next workspace in the row and the row's own grip drag takes it from there. The
        // group header offers restore-all once the device is back. Grows downward
        // beneath the rows and wraps instead of widening past them.
        Repeater {
          model: root.recoveryGroups

          delegate: Column {
            id: recGroup

            required property var modelData

            spacing: Style.marginS

            Row {
              spacing: Style.marginS

              NText {
                anchors.verticalCenter: parent.verticalCenter
                // Say the state out loud rather than leaving a bare device name to mean
                // it. A group is here at all because its display went away, and the one
                // thing you need to know before reaching for it is whether the display
                // is back (click restores it home) or still gone (drag it somewhere
                // that is not).
                text: recGroup.modelData.device + (recGroup.modelData.present ? " — reconnected" : " — offline")
                color: Color.mOnSurfaceVariant
              }

              Rectangle {
                visible: recGroup.modelData.present
                implicitWidth: restoreAllLabel.implicitWidth + Style.margin2M
                implicitHeight: root.workspaceUnit(stripWindow.modelData.name)
                radius: Style.radiusL
                color: restoreAllMouse.containsMouse ? Color.mHover : Style.capsuleColor
                anchors.verticalCenter: parent.verticalCenter

                NText {
                  id: restoreAllLabel
                  anchors.centerIn: parent
                  text: "restore all"
                  color: restoreAllMouse.containsMouse ? Color.mOnHover : Color.mOnSurface
                }

                MouseArea {
                  id: restoreAllMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    const verdictA = root.restoreSet(recGroup.modelData.recKey, recGroup.modelData.fromKey);
                    if (verdictA !== "ok")
                      ToastService.showNotice("Restore did not land", verdictA + ", try again.");
                  }
                }
              }
            }

            Flow {
              width: Math.max(rowsCol.implicitWidth, 480)
              spacing: Style.marginS

              Repeater {
                model: recGroup.modelData.workspaces

                delegate: Rectangle {
                  id: recPill

                  required property var modelData
                  required property int index

                  readonly property bool hovered: recMouse.containsMouse
                  // The composed entry text, pill-style index mode: "3 - Trading",
                  // "1 - Workspace" for an unnamed one (the model's name field is the
                  // prose form, so the default folds back to the bare word here).
                  readonly property string entryText: recPill.modelData.label + " - " + (recPill.modelData.name === root.defaultDeskName + " " + recPill.modelData.label ? root.defaultDeskName : recPill.modelData.name) + " · " + recPill.modelData.winCount

                  implicitWidth: recLabel.implicitWidth + Style.margin2M
                  implicitHeight: root.desktopUnit(stripWindow.modelData.name)
                  radius: Style.radiusL
                  color: hovered ? Color.mHover : (recGroup.modelData.present ? Style.capsuleColor : root.vacantTone)
                  border.color: recPill.modelData.urgent ? Color.mPrimary : "transparent"
                  border.width: recPill.modelData.urgent ? 2 : 0
                  opacity: recMouse.dragging ? 0.55 : 1

                  NText {
                    id: recLabel
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: recPill.entryText
                    color: recPill.hovered ? Color.mOnHover : Color.mOnSurface
                  }

                  MouseArea {
                    id: recMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: recMouse.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true

                    property real pressX: 0
                    property real pressY: 0
                    property bool dragging: false
                    property bool dragConsumed: false

                    onPressed: mouse => {
                      recMouse.pressX = mouse.x;
                      recMouse.pressY = mouse.y;
                      recMouse.dragging = false;
                    }

                    onPositionChanged: mouse => {
                      if (!recMouse.pressed)
                        return;
                      if (!recMouse.dragging && (Math.abs(mouse.x - recMouse.pressX) > 10 || Math.abs(mouse.y - recMouse.pressY) > 10)) {
                        recMouse.dragging = true;
                        stripWindow.dragFrom = -4;
                      }
                      if (recMouse.dragging) {
                        const slot = stripWindow.dropSlotAt(recMouse, mouse.x, mouse.y);
                        // A whole workspace comes over WHOLE and lands as the next one
                        // in whichever row you let go over — so every drop on a row aims
                        // at that row's +, wherever in the row the pointer actually is.
                        // Lighting the pill under the pointer would promise a merge into
                        // it, which is what this gesture used to mean and no longer does:
                        // the entry carries a workspace with a name, an index and its own
                        // lanes, and pouring those lanes into someone else's workspace
                        // threw all three away. Once it has landed, the strip's own grip
                        // drag moves it to whatever index you want.
                        stripWindow.dragTarget = slot !== null ? -3 : -1;
                        stripWindow.dragTargetKey = slot !== null ? slot.key : "";
                      }
                    }

                    onReleased: {
                      if (!recMouse.dragging)
                        return;
                      const to = stripWindow.dragTarget;
                      const toKey = stripWindow.dragTargetKey;
                      stripWindow.dragFrom = -1;
                      stripWindow.dragTarget = -1;
                      stripWindow.dragTargetKey = "";
                      recMouse.dragging = false;
                      recMouse.dragConsumed = true;
                      if (to === -3) {
                        const verdictW = root.recoverWorkspace(recGroup.modelData.recKey, recPill.modelData.label, toKey === "" ? "primary" : toKey);
                        if (verdictW !== "ok")
                          ToastService.showNotice("Recover did not land", verdictW + ", try again.");
                      }
                    }

                    onClicked: {
                      if (recMouse.dragConsumed) {
                        recMouse.dragConsumed = false;
                        return;
                      }
                      if (!recGroup.modelData.present) {
                        ToastService.showNotice(recGroup.modelData.device + " is not connected", "Drag the pill onto a row to bring this workspace to another display, or reconnect and click again.");
                        return;
                      }
                      const verdictE = root.recoverWorkspace(recGroup.modelData.recKey, recPill.modelData.label, recGroup.modelData.fromKey);
                      if (verdictE !== "ok")
                        ToastService.showNotice("Restore did not land", verdictE + ", try again.");
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // Desktop-switch toast: a small OSD-style pill with the target workspace's name,
  // top-center under the bar, shown briefly after each switch outside the overview
  // (inside it, the switcher strip already tells the story). Switch names only; the
  // quit-chord confirmation lives in notifications, not this pill (quitNotify).
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: toastWindow

      required property ShellScreen modelData

      // Only the screen whose set switched shows the toast: a hop on the TV's strip
      // has no business flashing a pill over the desk monitor.
      readonly property bool mine: {
        const r = root.rowOf(root.toastSetKey);
        const out = r !== null && r.output !== null ? r.output : root.realOutputName;
        return out === modelData.name;
      }

      screen: modelData
      visible: toastRect.opacity > 0.001 && mine
      color: "transparent"

      anchors.top: true
      margins.top: Style.marginM
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.namespace: "noctalia-niri-desktops-toast"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      implicitWidth: toastRect.implicitWidth
      implicitHeight: toastRect.implicitHeight

      Rectangle {
        id: toastRect
        implicitWidth: toastLabel.implicitWidth + Style.margin2M * 2
        implicitHeight: toastLabel.implicitHeight + Style.margin2M
        radius: Style.radiusL
        color: Color.mSurface
        border.color: Color.mOutline
        border.width: 1
        opacity: toastTimer.running ? 1.0 : 0.0

        Behavior on opacity {
          NumberAnimation {
            duration: toastTimer.running ? 120 : 300
            easing.type: Easing.InOutQuad
          }
        }

        NText {
          id: toastLabel
          anchors.centerIn: parent
          text: root.toastName
          pointSize: Style.fontSizeM * 1.5
          color: Color.mOnSurface
        }
      }
    }
  }

  // Soft-mode notice. The parking output attaches about a second after login
  // (niri-desktops.nix gates modprobe on niri's IPC), so a healthy session latches
  // parkArrived on the first reconcile and nothing below ever renders. If the grace
  // expires the bring-up genuinely failed and no retry is possible before the next
  // niri start, so the chip says that and stays for the session rather than counting
  // down to a number. Soft mode is the right degradation and the chip does not gate
  // the binds: every lane is still on the real monitor and switching falls back to
  // scrolling, so disabling workspaces here would strand windows instead of freeing
  // them. parkFailed is the single source of truth for the chip: reconcile clears it
  // if the output shows up after the grace (the unit gates on niri's IPC and can lose
  // that race on a slow start), so a late arrival retracts the notice instead of
  // leaving it contradicting the recovery toast. A shell restart inside a soft-mode
  // session replays the warning once, accepted quirk (the alternative is plumbing
  // systemd unit state into QML).
  // Not a bar widget: Noctalia allows one bar widget per plugin and this plugin's slot
  // is the workspace name pinned left (niri-desktops.nix oneshot), so it floats under
  // the bar's right end instead.
  property bool parkArrived: false
  property bool parkFailed: false

  Timer {
    interval: 8000
    repeat: false
    running: !root.parkArrived
    onTriggered: {
      root.parkFailed = true;
      ToastService.showWarning("Hidden workspaces unavailable", "Parking output never came up; running in soft mode. Check the video= cmdline force (niri-desktops.nix).", 8000);
    }
  }

  PanelWindow {
    screen: root.sessionScreen
    visible: root.parkFailed
    color: "transparent"

    anchors.top: true
    anchors.right: true
    margins.top: Style.marginM
    margins.right: Style.marginM
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0

    WlrLayershell.namespace: "noctalia-niri-desktops-softmode"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    implicitWidth: softModeRect.implicitWidth
    implicitHeight: softModeRect.implicitHeight

    Rectangle {
      id: softModeRect
      implicitWidth: softModeLabel.implicitWidth + Style.margin2M * 2
      implicitHeight: softModeLabel.implicitHeight + Style.margin2M
      radius: Style.radiusL
      color: Color.mSurface
      border.color: Color.mOutline
      border.width: 1

      NText {
        id: softModeLabel
        anchors.centerIn: parent
        text: "Hidden workspaces unavailable (soft mode)"
        pointSize: Style.fontSizeM
        color: Color.mOnSurface
      }
    }
  }

  // Runner-paused chip, the same shape as the soft-mode chip above and stacked under
  // it when both apply. Visible while either stuck signal is at its limit; a lane
  // event retracts it (the liveness poll makes one at most an interval away whenever
  // niri is actually reachable), so it only PERSISTS when niri stops answering.
  PanelWindow {
    screen: root.sessionScreen
    visible: root.runnerPaused
    color: "transparent"

    anchors.top: true
    anchors.right: true
    margins.top: Style.marginM + (root.parkFailed ? softModeRect.implicitHeight + Style.marginM : 0)
    margins.right: Style.marginM
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0

    WlrLayershell.namespace: "noctalia-niri-desktops-runnerstuck"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    implicitWidth: runnerStuckRect.implicitWidth
    implicitHeight: runnerStuckRect.implicitHeight

    Rectangle {
      id: runnerStuckRect
      implicitWidth: runnerStuckLabel.implicitWidth + Style.margin2M * 2
      implicitHeight: runnerStuckLabel.implicitHeight + Style.margin2M
      radius: Style.radiusL
      color: Color.mSurface
      border.color: Color.mError
      border.width: 1

      NText {
        id: runnerStuckLabel
        anchors.centerIn: parent
        text: "niri rejecting commands (niri-desktops paused)"
        pointSize: Style.fontSizeM
        color: Color.mOnSurface
      }
    }
  }

  // Overview Tab cycling: while the niri overview is open, this 1x1 overlay holds the
  // exclusive keyboard grab so BARE Tab / Shift+Tab step forward / back through
  // workspaces with the overview staying up. niri has no overview-scoped binds and a
  // global Tab bind in config.kdl would steal Tab from every app, so the grab is the
  // only way to scope the key; overviewActive bounds its lifetime exactly. Compositor
  // binds (Mod+D, Mod+Alt+digits, Alt+Tab, ...) still fire first: an exclusive layer
  // grab only redirects keys that would otherwise reach the focused window, and the
  // overview swallows those anyway.
  //
  // The grab also starves niri's OWN overview keys: hardcoded_overview_bind (niri
  // src/input/mod.rs) only fires while the overview itself holds keyboard focus, and
  // this surface takes that focus. So niri's native mapping is re-dispatched here
  // verbatim — bare Left/Right = focus-column-left/right, Up/Down =
  // focus-window-or-workspace-up/down (all auto-repeating, like niri's repeat: true),
  // Return/Esc = close-overview (no repeat). Bare keys only, same as niri's
  // mods-must-be-empty check; modified arrows stay with the compositor binds.
  //
  // ---------- shared pill units ----------
  //
  // Two sizes exist in this shell and every pill is one of them: a WORKSPACE pill is the
  // bar capsule, a WORKSPACE pill is that capsule times the stock Lane widget's
  // pillSize. Surfaces sizing themselves from their own text merely look similar,
  // and nudging one never moves the other. All of them take these instead, so a
  // workspace is one size everywhere and
  // a lane is one size everywhere.
  //
  // pillSize is read out of the Lane widget's own settings rather than copied, so
  // the bar's slider moves the overview labels with it. Inlined into the binding, not
  // hidden behind a helper, because a binding cannot see what a function body touches
  // and this has to re-evaluate when the widget is reconfigured.
  readonly property real barPillSize: {
    const w = Settings.data.bar.widgets;
    const groups = [w?.left, w?.center, w?.right];
    for (var g = 0; g < groups.length; g++) {
      const arr = groups[g] || [];
      for (var i = 0; i < arr.length; i++) {
        if (arr[i].id === "Workspace" && arr[i].pillSize !== undefined)
          return arr[i].pillSize;
      }
    }
    return 0.6; // BarWidgetRegistry's default, for a bar with no Workspace widget
  }

  function desktopUnit(screenName) {
    return Style.getCapsuleHeightForScreen(screenName);
  }

  // toOdd here is not decoration: it is what the stock WorkspacePill does, so dropping
  // it would leave the overview label a pixel off the bar pill at half the pillSize
  // values.
  function workspaceUnit(screenName) {
    return Style.toOdd(Style.getCapsuleHeightForScreen(screenName) * barPillSize);
  }

  // ---------- overview lane labels ----------
  //
  // niri draws the overview itself, so the labels are an overlay that has to be placed
  // with niri's OWN layout math. Transcribed from src/layout/monitor.rs (niri 26.04):
  // workspaces_render_geo + workspace_size + workspace_gap + compute_overview_zoom.
  //
  //   zoom  = clamp(overview.zoom, 0.0001, 0.75)   // config.kdl declares none -> 0.5
  //   ws    = view_size * zoom
  //   gap   = view_size.h * 0.1 * zoom
  //   off   = (view_size - ws) / 2                 // the strip is centered on the output
  //   x(i)  = off.x
  //   y(i)  = off.y + (i - active_idx) * (ws.h + gap)
  //
  // view_size is the FULL output logical size (utils::output_size), NOT the working
  // area, so a layer surface with exclusionMode Ignore shares niri's origin exactly and
  // no bar/strut correction is needed.
  //
  // This is a copy of compositor internals, and the sharpest edge in this file: if a
  // niri bump changes the overview layout the labels drift quietly, with no build
  // failure to catch it (unlike niri-overview-ring.patch, which fails loudly). Re-read
  // workspaces_render_geo on every niri bump.
  readonly property real overviewZoom: 0.5

  // The model the overview labels read, republished on every lane event. The strips
  // themselves are built PER SCREEN inside the label surface below, not once here: niri
  // draws an overview on every display, and this side used to describe only the primary
  // strip, so every other display got the lanes with nothing saying which was which.
  // Reassigned rather than mutated, because the surfaces refresh off its change signal.
  property var laneModel: null

  function refreshLaneStrip() {
    laneModel = readModel();
  }

  // An overview lane pill acts on the display it is DRAWN on, never on whichever
  // display happens to hold the keyboard. Lane indices are per-output on both sides of
  // the wire — niri resolves a bare index on the focused output, and the QML halves
  // resolve against the focused set — so without this a click on a second display's
  // column moves, renames or closes the lane of the same number under the keyboard.
  // Same rule the workspace pills one level up already follow: clicking another
  // display's row acts there and takes the keyboard with it.
  function laneSetKeyFor(outputName) {
    const m = readModel();
    return outputName === m.realName ? "" : outputName;
  }

  function focusLaneOn(outputName, idx) {
    const m = readModel();
    if (m.focused !== null && m.focused.output === outputName) {
      Niri.dispatch(["focus-workspace", String(idx)]);
      return;
    }
    // Two actions, so the serial runner rather than two Niri.dispatch calls: those go
    // over separate IPC connections which niri may apply out of order (see runSerial),
    // and out of order here means focusing that index on the display being left. A
    // click that arrives while the runner is mid-batch is dropped rather than sent
    // unordered — the reconciler's batches are short, and the wrong strip moving is
    // the worse of the two.
    runSerial([["focus-monitor", outputName], ["focus-workspace", String(idx)]]);
  }

  // Kept 1x1 (not fullscreen like the rename capture below) so it never intercepts
  // overview pointer clicks; hidden while a rename is editing so that capture owns
  // the keyboard unambiguously. Tab ignores auto-repeat: holding it steps once, like
  // the digit binds.
  PanelWindow {
    id: overviewKeys

    // An exclusive-grab layer only receives keys on the FOCUSED output (the
    // rename-capture lesson), and with per-display sets the overview's keyboard is
    // wherever the user is: follow the focused set's display, sessionScreen as the
    // unplugged-display fallback. Tab then steps that display's own strip.
    screen: {
      const row = root.rowOf(root.focusedSetKey);
      const scr = row !== null && row.output !== null ? Quickshell.screens.find(s => s.name === row.output) : null;
      return scr !== undefined && scr !== null ? scr : root.sessionScreen;
    }
    visible: CompositorService.overviewActive && !root.editOpen
    color: "transparent"

    anchors.top: true
    anchors.left: true
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: 1
    implicitHeight: 1

    WlrLayershell.namespace: "noctalia-niri-desktops-overview-keys"
    WlrLayershell.layer: WlrLayer.Overlay
    // Constant Exclusive, not bound to visible: an unmapped surface holds no focus
    // anyway, and toggling interactivity on an already-mapped surface is exactly the
    // kind of commit-ordering the compositor may not re-evaluate.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    onVisibleChanged: {
      if (visible)
        grabItem.forceActiveFocus();
    }

    Item {
      id: grabItem
      anchors.fill: parent
      focus: true
      Keys.onPressed: event => {
        event.accepted = true;
        switch (event.key) {
        case Qt.Key_Tab:
          if (!event.isAutoRepeat)
            root.step(1);
          break;
        case Qt.Key_Backtab:
          if (!event.isAutoRepeat)
            root.step(-1);
          break;
        case Qt.Key_Escape:
        case Qt.Key_Return:
        case Qt.Key_Enter:
          if (!event.isAutoRepeat)
            Niri.dispatch(["close-overview"]);
          break;
        case Qt.Key_Left:
          if (event.modifiers === Qt.NoModifier)
            Niri.dispatch(["focus-column-left"]);
          break;
        case Qt.Key_Right:
          if (event.modifiers === Qt.NoModifier)
            Niri.dispatch(["focus-column-right"]);
          break;
        case Qt.Key_Up:
          if (event.modifiers === Qt.NoModifier)
            Niri.dispatch(["focus-window-or-workspace-up"]);
          break;
        case Qt.Key_Down:
          if (event.modifiers === Qt.NoModifier)
            Niri.dispatch(["focus-window-or-workspace-down"]);
          break;
        }
      }
    }
  }

  // Keyboard capture for the in-place bar rename: an invisible fullscreen overlay with
  // an exclusive keyboard grab. The hidden TextInput here is the REAL editor; the bar
  // widget renders a mirror of its text, caret, and selection inside the pill. Any
  // click back on the screen lands on this overlay and commits.
  PanelWindow {
    id: renameCapture

    // An exclusive-grab layer only receives keys on the FOCUSED output (the lesson
    // this file already records for the quick switcher and the overview keys), and
    // with per-display sets a rename can start on any display: the capture follows
    // the EDITED set's display, sessionScreen as the unplugged-display fallback.
    // editSetKey is assigned before editOpen flips, so the screen is right before
    // the surface maps.
    screen: {
      const row = root.rowOf(root.editSetKey);
      const scr = row !== null && row.output !== null ? Quickshell.screens.find(s => s.name === row.output) : null;
      return scr !== undefined && scr !== null ? scr : root.sessionScreen;
    }
    visible: root.editOpen
    color: "transparent"

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore

    WlrLayershell.namespace: "noctalia-niri-desktops-rename"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.editOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    onVisibleChanged: {
      if (visible) {
        // Reset the mirrored state, apply the prefill, then PUSH the resulting values
        // explicitly. Relying on the input's change signals is not enough: reopening
        // an edit with the same name leaves text/selection values unchanged inside
        // the input, no signals fire, and the mirror never paints the select-all
        // highlight (observed live). The -1 reset guarantees the pushes below are
        // value changes, so the mirrors always resync.
        root.barEditCursor = -1;
        root.barEditSelStart = -1;
        root.barEditSelEnd = -1;
        captureInput.text = root.barEditText;
        captureInput.forceActiveFocus();
        captureInput.selectAll();
        root.barEditText = captureInput.text;
        root.barEditCursor = captureInput.cursorPosition;
        root.barEditSelStart = captureInput.selectionStart;
        root.barEditSelEnd = captureInput.selectionEnd;
      }
    }

    TextInput {
      id: captureInput
      width: 600
      opacity: 0
      focus: true
      font.family: Settings.data.ui.fontDefault
      onTextChanged: root.barEditText = text
      onCursorPositionChanged: root.barEditCursor = cursorPosition
      onSelectionStartChanged: root.barEditSelStart = selectionStart
      onSelectionEndChanged: root.barEditSelEnd = selectionEnd
      onAccepted: root.commitBarRename()
      Keys.onEscapePressed: root.cancelBarRename()
    }

    // Declared AFTER the input so it stacks above it: the input is keyboard-only,
    // and its 600px-wide strip at the overlay's top-left otherwise eats clicks near
    // the editors as caret drags — observed live as click-away selecting the pill
    // text instead of committing the rename.
    MouseArea {
      anchors.fill: parent
      onClicked: root.commitBarRename()
    }
  }

  // The overview lane labels: an "<index> - <name>" pill sitting above the top-left
  // corner of every lane niri draws in the overview, styled like the bar's Lane
  // pills (active = primary, occupied = secondary, empty = the same faded secondary),
  // so the selected lane reads goldenrod and the rest white under the Gunmetal scheme.
  // Right-click renames in place, the same editor and mirror mechanism as the bar pill;
  // middle-click or the hover X closes the lane. Every lane wears its index, the trailing
  // spare included, so the column and the bar's lane pills spell the strip the same.
  // Geometry: see the overviewZoom block above for niri's layout math and its coupling.
  //
  // Fullscreen surface rather than one small surface per lane: the pills have to slide
  // with the lanes when the selection moves, and animating an Item's y inside one
  // surface is free where animating a layer surface's margins is a reconfigure per
  // frame. The cost is that the surface covers the output, so its input region is
  // masked down to the pills themselves and every other click falls through to the
  // overview untouched. Top layer, like the switcher strip: top-layer surfaces stay
  // visible and clickable over niri's overview. Skipped on the parking output.
  //
  // One of these per display, each labelling ITS OWN lanes. niri opens the overview on
  // every output at once, so anything less leaves a display showing a column of
  // thumbnails with nothing naming them.
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: laneLabels

      required property ShellScreen modelData

      // This screen's own lanes, in strip order. Split in three for the reason the whole
      // surface exists to animate: `strip` is IDENTITY ONLY (id, idx, name) and is
      // reassigned just when the set of lanes changes, because the array drives Repeater
      // delegate creation and rebuilding delegates would drop the y animation that makes
      // the labels ride niri's scroll. Everything that changes underneath a stable lane -
      // which one is selected, whether it holds windows - lives in activeIdx and flags,
      // reassigned every pass. Folding those into strip is what froze the selected-lane
      // highlight on whichever lane happened to be selected when it was last rebuilt.
      property var strip: []
      property var flags: []
      property int activeIdx: -1
      property string sig: ""

      // Taken from the model's every-lane list by output name rather than through
      // managedKeys, so a display that is present but carries no managed set - the stream
      // plug while it sits parked - still labels the overview niri draws on it.
      function refreshStrip() {
        const m = root.laneModel;
        var lanes = [];
        var fl = [];
        var act = -1;
        const mine = m ? m.all.filter(w => w.output === modelData.name).sort((a, b) => a.idx - b.idx) : [];
        for (var i = 0; i < mine.length; i++) {
          const ws = mine[i];
          lanes.push({
                       "id": ws.id,
                       "idx": ws.idx,
                       "name": ws.name,
                       "display": root.laneDisplayName(ws.name)
                     });
          fl.push({
                    "urgent": ws.isUrgent,
                    "occupied": ws.isOccupied
                  });
          if (ws.isActive)
            act = i;
        }
        activeIdx = act;
        flags = fl;
        const s = lanes.map(l => l.id + ":" + l.idx + ":" + l.display).join("|");
        if (s !== sig) {
          sig = s;
          strip = lanes;
        }
      }

      Component.onCompleted: refreshStrip()

      Connections {
        target: root
        function onLaneModelChanged() {
          laneLabels.refreshStrip();
        }
      }

      screen: modelData
      visible: CompositorService.overviewActive && strip.length > 0 && activeIdx >= 0
      color: "transparent"

      anchors.top: true
      anchors.bottom: true
      anchors.left: true
      anchors.right: true
      // Ignore, not Normal: this puts the surface's origin on the output's top-left,
      // which is the origin niri's overview geometry is expressed in (view_size is the
      // full output, not the working area). Normal would shift it under the bar and
      // every pill with it.
      exclusionMode: ExclusionMode.Ignore

      WlrLayershell.namespace: "noctalia-niri-desktops-overview-labels"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      // niri's overview layout, in this surface's coordinates.
      readonly property real laneW: width * root.overviewZoom
      readonly property real laneH: height * root.overviewZoom
      readonly property real laneStep: laneH + height * 0.1 * root.overviewZoom
      readonly property real laneX: Math.round((width - laneW) / 2)
      readonly property real laneY0: Math.round((height - laneH) / 2)

      // The lane unit, and the stock pill's own text ratio on top of it: this label
      // and the bar's lane pill are the same object in two places, not two things
      // that resemble each other. applyUiScale is off for the same reason - the stock
      // pill computes its point size from the pill and turns NText's scaling off, so
      // leaving it on here would split them apart at any ui scale but 1.
      readonly property real pillH: root.workspaceUnit(modelData.name)
      readonly property real pillFont: pillH * 0.5
      // Clearance between a label and the lane it names. niri leaves a gap of about 70px
      // between lanes and the pill is ~19 tall, so this is the only number deciding how
      // the leftover splits. At marginXS the label sat 4px off its own thumbnail and 46
      // from the one above - correct about which lane it belongs to, and visibly jammed
      // against it. marginM keeps the split lopsided enough that the label still reads as
      // the lower lane's, with room to breathe.
      readonly property real pillGap: Style.marginM

      // Input region: the pills and nothing else, so clicking a lane still reaches the
      // overview. Rebuilt when the delegate set changes; each region tracks its pill's
      // geometry, and collapses to zero size while that pill is hidden.
      property var maskRegions: []

      function rebuildMask() {
        var out = [];
        for (var i = 0; i < laneRepeater.count; i++) {
          const it = laneRepeater.itemAt(i);
          if (it && it.maskRegion)
            out.push(it.maskRegion);
        }
        maskRegions = out;
      }

      mask: Region {
        regions: laneLabels.maskRegions
      }

      Repeater {
        id: laneRepeater
        model: laneLabels.strip

        onItemAdded: (i, item) => Qt.callLater(laneLabels.rebuildMask)
        onItemRemoved: (i, item) => Qt.callLater(laneLabels.rebuildMask)

        delegate: Rectangle {
          id: lanePill

          required property var modelData
          required property int index

          // Written out rather than called through a helper: a binding cannot see the
          // properties a function body touches, so activeIdx has to appear here or
          // the pills never move when the selection does.
          readonly property real laneTopY: laneLabels.laneY0 + (index - laneLabels.activeIdx) * laneLabels.laneStep
          readonly property bool editing: root.editOpen && root.editSource === "lane" && root.laneEditWsId === modelData.id
          readonly property string labelText: root.laneLabelText(modelData.idx, modelData.display)

          // Read off the volatile halves, never off modelData: see laneLabels.strip.
          readonly property bool isActive: index === laneLabels.activeIdx
          readonly property bool isUrgent: laneLabels.flags[index]?.urgent ?? false
          readonly property bool isOccupied: laneLabels.flags[index]?.occupied ?? false

          // niri's trailing spare, tested here exactly as isSpare() tests it on the model
          // side: unnamed, unoccupied, last. It labels itself with its index like every
          // other lane, because that is what the bar's lane pills show and the two
          // surfaces are meant to read as one thing: the next number IS the next
          // lane, and clicking it goes there. It wore a "+" for a while, which said
          // the same thing in a second vocabulary the bar does not speak. Closing is
          // middle-click (closeLane refuses the spare); the pills carry no buttons.
          readonly property bool isSpare: index === laneLabels.strip.length - 1 && modelData.name === "" && !isOccupied
          readonly property bool hovered: laneMouse.containsMouse

          // Exactly the lanes niri itself draws: it culls any lane whose rect does
          // not intersect the output. The label is welded to its own lane's top edge, so
          // it also goes when the edge it labels leaves the top of the output - the lane
          // above the selected one is scrolled far enough up that its label is off-screen
          // with it. Pinning that label to the top of the output instead made it read as
          // bar furniture rather than as a label on a lane.
          //
          // The spare is the other thing niri stops drawing, since hide-spare-lane
          // (desktop/niri/hide-spare-lane/): it is culled from the overview until it is
          // the lane you are standing on, which is what Hyper+N makes it. Labelling a
          // thumbnail that is not there would be the loudest possible way to advertise
          // the lane the patch exists to hide. Kept unconditional rather than gated on
          // that option, because this plugin is a live symlink with no view of NixOS
          // config; with the patch off the cost is an unlabelled blank lane, which is
          // what the overview showed for the day the option was off.
          //
          // Both sides now leave on the same event. isActive turns over on niri's
          // workspace-activated, which fires the instant the switch starts, and the
          // compositor cuts the spare on that same frame when the overview is up. The
          // patch used to hold its copy until the switch animation settled, so the label
          // went first and the thumbnail hung on behind it.
          visible: laneTopY < laneLabels.height && laneTopY + laneLabels.laneH > 0 && y + height > 0 && !(isSpare && !isActive)

          x: laneLabels.laneX
          y: laneTopY - laneLabels.pillGap - height
          // Text plus Style.margin2M, floored at a square, so a bare index is a circle
          // and a name stretches it. The token, not stock's 0.6-of-the-height ratio: this
          // pill and the bar's lane pill are meant to be one object in two places,
          // and the bar's carries margin2M for the same reason both workspace pills do. The
          // ratio is tuned for a pill holding one or two digits, where the square floor
          // wins and the padding never shows; on a named lane it does, ~11px against 18.
          // While editing this must measure the whole edit row, not just the mirror: the
          // row is the "<index> - " prefix PLUS the mirror, and sizing off the mirror
          // alone left the pill short by the prefix. The row is centered, so it burst out
          // of both ends - index outside on the left, the name and its selection
          // outside on the right.
          // The close slot is taken only while hovered, and the pill eases into it.
          // Reserving it permanently held the geometry still but left every lane wearing
          // a lopsided gap for a button that was not there. The pill grows rightward off
          // a fixed left edge, so the pointer stays inside the pill it just widened and
          // there is no hover flutter. Not taken while editing (the X is hidden then),
          // and never on the spare, which has no X to make room for.
          width: Math.max(laneLabels.pillH, (editing ? laneEditRow.implicitWidth : laneLabel.implicitWidth) + Style.margin2M)
          height: laneLabels.pillH
          radius: Style.radiusM

          // Editing is exempt: the pill tracks what you type, and easing every keystroke
          // reads as rubber.
          Behavior on width {
            enabled: !lanePill.editing
            NumberAnimation {
              duration: Style.animationFast
              easing.type: Easing.OutQuad
            }
          }

          // Same tones as the bar's WorkspacePill, so both surfaces read as one thing:
          // capsule tone for a lane with windows, mOutline slate for an empty one,
          // primary for the selected lane (2026-08-19; stock's white occupied /
          // 30%-wash empty pair was the last surface still speaking the old language).
          // While editing the pill becomes a text field, matching the bar and strip
          // editors.
          //
          // Hover is deliberately NOT in these two expressions. It used to be, which put
          // the resting tone and the hover wash behind one Behavior and forced them to
          // share one duration - animationNormal, the 300ms the selection crossfade
          // wants, spent on a pointer that had already moved on. They are two dials now:
          // restTone crossfades at animationNormal, hoverMix washes at animationFast
          // (the bar's WorkspacePill and the context menus, so all three read as one
          // surface again), and the pill paints the blend. Put hover back in here and
          // the coupling comes back with it.
          readonly property color restTone: {
            if (editing)
              return Color.mSurface;
            if (lanePill.isActive)
              return Color.mPrimary;
            if (lanePill.isUrgent)
              return Color.mError;
            if (lanePill.isOccupied)
              return Style.capsuleColor;
            return root.vacantTone;
          }

          readonly property color restContentTone: {
            if (editing)
              return Color.mOnSurface;
            if (lanePill.isActive)
              return Color.mOnPrimary;
            if (lanePill.isUrgent)
              return Color.mOnError;
            // Both resting tones are dark surfaces now; one white text, same as the bar.
            return Color.mOnSurface;
          }

          // The animated halves. Carriers, because the Behaviors have to sit on the
          // inputs and not on the painted result - see root.blendTone. A Behavior does
          // intercept a binding-driven write, so these ease on a selection change exactly
          // as the old single Behavior did, and they are skipped on the initial
          // assignment exactly as it was.
          property color toneNow: lanePill.restTone
          property color contentToneNow: lanePill.restContentTone
          // 0 resting, 1 hovered. laneMouse is inert while editing so this would fall to
          // 0 on its own; gated anyway, so the wash can never sit over the edit field on
          // the strength of a pointer the MouseArea has stopped tracking.
          property real hoverMix: (laneMouse.containsMouse && !lanePill.editing) ? 1 : 0

          // The tone -> primary crossfade as the selection scrolls through the lanes.
          Behavior on toneNow {
            enabled: !Color.isTransitioning
            ColorAnimation {
              duration: Style.animationNormal
              easing.type: Easing.InOutQuad
            }
          }
          Behavior on contentToneNow {
            enabled: !Color.isTransitioning
            ColorAnimation {
              duration: Style.animationNormal
              easing.type: Easing.InOutQuad
            }
          }
          // The hover wash, on and off. animationFast in both directions: a wash that
          // lingers behind the pointer reads as lag, not as polish.
          Behavior on hoverMix {
            NumberAnimation {
              duration: Style.animationFast
              easing.type: Easing.InOutQuad
            }
          }

          color: root.blendTone(lanePill.toneNow, Color.mHover, lanePill.hoverMix)
          border.color: editing ? Color.mPrimary : "transparent"
          border.width: editing ? 1 : 0

          readonly property color contentColor: root.blendTone(lanePill.contentToneNow, Color.mOnHover, lanePill.hoverMix)
          // No Behavior on y, deliberately. The lane SLOTS are fixed - the selected lane
          // always sits centered, the next one always a step below - so what a scroll
          // changes is which lane occupies which slot, not where the slots are. Gliding
          // the pills along with niri's scroll made the labels read as loose furniture
          // sliding around the overview; snapping them leaves a still frame of pills
          // that simply re-label, which is what the slots actually do. The color
          // crossfade stays: that one carries the selection moving.
          //
          // Blanking the labels for the length of niri's spring was tried too, to hide
          // the moment where a still label sits over a lane that is still moving. It
          // reads as flashing, which is more distracting than the thing it hid. These
          // labels are static: they do not glide, they do not blink. Leave them alone.

          // Zero-sized while hidden so a pill that is not drawn cannot eat a click that
          // belongs to the overview.
          property var maskRegion: pillRegion

          Region {
            id: pillRegion
            x: lanePill.visible ? Math.round(lanePill.x) : 0
            y: lanePill.visible ? Math.round(lanePill.y) : 0
            width: lanePill.visible ? Math.round(lanePill.width) : 0
            height: lanePill.visible ? Math.round(lanePill.height) : 0
          }

          // The closing wash, the lane twin of the strip pill's (see closeFlashDesk for
          // why the acknowledgment exists and why it is an overlay). Keyed on the lane
          // ID, not the index: indexes renumber under a close. One-shot on the pill you
          // clicked — not the ambient blink the note above rules out. An URGENT lane is
          // already painted mError, so on that one the wash is a no-op; keeping one red
          // across every surface is worth the edge.
          Rectangle {
            anchors.fill: parent
            radius: lanePill.radius
            color: Color.mError
            opacity: root.closeFlashLaneId === lanePill.modelData.id ? 0.7 : 0
            visible: opacity > 0

            Behavior on opacity {
              NumberAnimation {
                duration: Style.animationFast
                easing.type: Easing.OutQuad
              }
            }
          }

          NText {
            id: laneLabel
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !lanePill.editing
            text: lanePill.labelText
            family: Settings.data.ui.fontFixed
            pointSize: laneLabels.pillFont
            applyUiScale: false
            // No forced capitalisation: the stock bar pill uppercases its labels, which
            // is a no-op on a bare index but throws away the case of a name you typed.
            font.weight: Font.Bold
            // No Behavior here. contentColor arrives already animated - its two inputs
            // carry their own, at two different durations - and a Behavior on top would
            // ease a value that is mid-ease, which both re-couples hover to the slower
            // duration and adds a second lag on every selection change.
            color: lanePill.contentColor
          }

          // Mirror of the exclusive-grab capture editor, identical mechanism to the bar
          // pill and the switcher strip: the capture window owns the real text, caret
          // and selection, this only paints them. The index stays outside the editable
          // part, so the pill reads the same mid-rename as it will after. Selection is
          // the config's canonical light blue, Catppuccin Mocha #89b4fa.
          Row {
            id: laneEditRow
            anchors.centerIn: parent
            visible: lanePill.editing
            spacing: 0

            NText {
              anchors.verticalCenter: parent.verticalCenter
              text: String(lanePill.modelData.idx) + " - "
              family: Settings.data.ui.fontFixed
              pointSize: laneLabels.pillFont
              applyUiScale: false
              font.weight: Font.Bold
              color: Color.mOnSurface
            }

            TextInput {
              id: laneMirror
              anchors.verticalCenter: parent.verticalCenter
              readOnly: true
              cursorVisible: lanePill.editing
              // Unfocused TextInputs only render their selection with this on (the
              // mirror never has focus; the capture editor does).
              persistentSelection: true
              // Room for the caret on an empty name.
              width: Math.max(contentWidth, 2)
              text: root.barEditText
              font.family: Settings.data.ui.fontFixed
              // The resolved size of the label beside it, not the raw pointSize: NText
              // scales pointSize by the UI ratio and a bare TextInput does not.
              font.pointSize: laneLabel.font.pointSize
              font.weight: Font.Bold
              color: Color.mOnSurface
              selectionColor: "#89b4fa"
              selectedTextColor: "#11111b"

              function syncFromMain() {
                if (!lanePill.editing || root.barEditCursor < 0)
                  return;
                cursorPosition = root.barEditCursor;
                if (root.barEditSelStart !== root.barEditSelEnd)
                  select(root.barEditSelStart, root.barEditSelEnd);
                else
                  deselect();
              }

              onTextChanged: syncFromMain()
              onVisibleChanged: syncFromMain()

              Connections {
                target: root
                enabled: lanePill.editing

                function onEditOpenChanged() {
                  laneMirror.syncFromMain();
                }
                function onBarEditCursorChanged() {
                  laneMirror.syncFromMain();
                }
                function onBarEditSelStartChanged() {
                  laneMirror.syncFromMain();
                }
                function onBarEditSelEndChanged() {
                  laneMirror.syncFromMain();
                }
              }
            }
          }

          MouseArea {
            id: laneMouse
            anchors.fill: parent
            // Inert during an edit: the rename capture is a higher layer and owns every
            // click then (click-away commits).
            enabled: !lanePill.editing
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: mouse => {
              // Every one of these carries the display the pill is drawn on: see
              // laneSetKeyFor for why an index alone aims at the wrong strip.
              const out = laneLabels.modelData.name;
              if (mouse.button === Qt.RightButton) {
                root.startLaneRename(String(lanePill.modelData.idx), root.laneSetKeyFor(out));
                return;
              }
              // Same gesture as the workspace pills one level up: middle-click closes
              // what the pill labels. The X below is the visible path to it.
              if (mouse.button === Qt.MiddleButton) {
                root.closeLane(String(lanePill.modelData.idx), root.laneSetKeyFor(out));
                return;
              }
              root.focusLaneOn(out, lanePill.modelData.idx);
            }
          }

        }
      }
    }
  }

  // Lane rename editor: no card here anymore. The patched stock WorkspacePill
  // (noctalia-lane-rename/workspace-rename-menu.patch) renders the mirror INSIDE
  // the pill being renamed - same in-place treatment as the workspace pills. It reads
  // this plugin's editing state (editOpen/editSource/laneEditWsId + the barEdit*
  // mirror values) via PluginService.loadedPlugins["sc-niri-desktops"].mainInstance; the
  // capture window above still owns the real editor and the keyboard.

  // Quick-switcher keyboard grab: 1x1, transparent, Exclusive for exactly the
  // session's lifetime (the overviewKeys pattern above, same constant-Exclusive
  // commit-ordering caution). niri consumes the chord itself before any surface
  // sees it; what this surface exists to catch is everything a bind cannot: the
  // ALT RELEASE (commit, and the session's only focus change), Escape (cancel),
  // Return (commit), arrows (step). Tab/Backtab are handled defensively but
  // normally never arrive (the compositor bind wins).
  //
  // ALT, not Super, since the chord moved to Alt+Tab on 2026-08-25 - this is the
  // one place the modifier is named in code, and naming the wrong one costs the
  // release, which is the commit. A real key WITHOUT the Alt modifier is the ghost
  // discriminator: the release beat the grab and someone is typing at their new
  // window - close instantly so as little as possible is eaten. With Alt held it is
  // chord mechanics, and the session stays as long as Alt does.
  PanelWindow {
    id: quickGrab

    screen: root.qsGrabScreen !== null ? root.qsGrabScreen : root.sessionScreen
    visible: root.qsActive && !root.editOpen
    color: "transparent"

    anchors.top: true
    anchors.left: true
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: 1
    implicitHeight: 1

    WlrLayershell.namespace: "noctalia-niri-desktops-quickswitch"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    onVisibleChanged: {
      if (visible)
        quickGrabItem.forceActiveFocus();
    }

    Item {
      id: quickGrabItem
      anchors.fill: parent
      focus: true
      Keys.onReleased: event => {
        event.accepted = true;
        if (event.isAutoRepeat)
          return;
        // Qt folds both Alts onto Key_Alt; xremap's Hyper asserts LeftAlt too, but a
        // Hyper chord never opens this session in the first place (niri matches
        // modifiers exactly, so Hyper+Tab is not Alt+Tab).
        if (event.key === Qt.Key_Alt)
          root.qsCommit();
      }
      Keys.onPressed: event => {
        event.accepted = true;
        switch (event.key) {
        case Qt.Key_Escape:
          root.qsCancel();
          return;
        case Qt.Key_Return:
        case Qt.Key_Enter:
          root.qsCommit();
          return;
        case Qt.Key_Left:
        case Qt.Key_Up:
          root.qsKeyStep(-1, event.isAutoRepeat);
          return;
        case Qt.Key_Right:
        case Qt.Key_Down:
          root.qsKeyStep(1, event.isAutoRepeat);
          return;
        case Qt.Key_Tab:
          root.qsKeyStep(1, event.isAutoRepeat);
          return;
        case Qt.Key_Backtab:
          root.qsKeyStep(-1, event.isAutoRepeat);
          return;
        case Qt.Key_Shift:
        case Qt.Key_Control:
        case Qt.Key_Alt:
        case Qt.Key_Super_L:
        case Qt.Key_Super_R:
        case Qt.Key_Meta:
        case Qt.Key_CapsLock:
          // Modifiers are chord mechanics, not typing.
          return;
        default:
          if (event.modifiers & Qt.AltModifier)
            return; // Alt held: a stray key mid-session, ignore
          root.qsClose(); // no Alt on a real key = ghost session, someone is typing
        }
      }
    }
  }

  // The quick-switcher map: the strip as PAGES. Each workspace is a page in bar
  // order, its occupied lanes as rows, each lane's windows as cards left to
  // right - so the highlight reads like text: across a lane, down to the next
  // lane, over to the next workspace, exactly the order the walk steps. Wide on
  // purpose: pages flow-wrap against the screen and there is room to burn.
  // Window PREVIEWS stay blocked at the toolkit level: this Quickshell build's
  // ScreencopyView only captures toplevels via a Hyprland-only protocol and
  // rejects niri's foreign-toplevel handles ("capture source set to non
  // captureable object"), and niri's own ext-image-copy-capture window path is
  // not wired up in noctalia-qs 0.0.12. Revisit cards-into-thumbnails when the
  // toolkit catches up. Clicking a card commits it; clicking anywhere else
  // commits the current selection.
  Variants {
    // Every screen but the parking output - the stream plug included: it is a
    // real monitor to the person on the Moonlight side. Each screen draws ONLY
    // its own content (per-screen model below); a screen with nothing to show
    // stays dark.
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: qsWindow

      required property ShellScreen modelData

      readonly property var deskModel: root.qsMapByOutput[modelData.name] !== undefined ? root.qsMapByOutput[modelData.name] : []

      screen: modelData
      visible: root.qsMapVisible && deskModel.length > 0
      color: "transparent"

      anchors.top: true
      anchors.bottom: true
      anchors.left: true
      anchors.right: true
      exclusionMode: ExclusionMode.Ignore

      WlrLayershell.namespace: "noctalia-niri-desktops-quickmap"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      readonly property int deskW: 480
      readonly property int deskGap: Style.marginM
      readonly property int perRow: Math.max(1, Math.floor((width * 0.92 + deskGap) / (deskW + deskGap)))
      readonly property int flowW: Math.min(Math.max(deskModel.length, 1), perRow) * (deskW + deskGap) - deskGap

      MouseArea {
        anchors.fill: parent
        onClicked: root.qsCommit()
      }

      Rectangle {
        anchors.centerIn: parent
        implicitWidth: Math.min(qsFlow.width, Math.floor(qsWindow.width * 0.94)) + Style.margin2M * 2
        implicitHeight: Math.min(qsFlow.implicitHeight, Math.floor(qsWindow.height * 0.88)) + Style.margin2M * 2
        radius: Style.radiusL
        color: Color.mSurface
        border.color: Color.mOutline
        border.width: 1

        // Content larger than the frame scrolls instead of overflowing: the frame
        // caps against the screen, the Flickable owns the rest, and stepping
        // reveals the selected card (the keyboard must never walk off-screen).
        Flickable {
          id: qsFlick
          anchors.fill: parent
          anchors.margins: Style.margin2M
          contentWidth: qsFlow.width
          contentHeight: qsFlow.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          function reveal(item) {
            const p = item.mapToItem(qsFlick.contentItem, 0, 0);
            const mrg = Style.marginM;
            if (contentHeight > height) {
              if (p.y < contentY + mrg)
                contentY = Math.max(0, p.y - mrg);
              else if (p.y + item.height > contentY + height - mrg)
                contentY = Math.min(contentHeight - height, p.y + item.height - height + mrg);
            }
            if (contentWidth > width) {
              if (p.x < contentX + mrg)
                contentX = Math.max(0, p.x - mrg);
              else if (p.x + item.width > contentX + width - mrg)
                contentX = Math.min(contentWidth - width, p.x + item.width - width + mrg);
            }
          }

          Flow {
            id: qsFlow
            width: qsWindow.flowW
            spacing: qsWindow.deskGap

          Repeater {
            model: qsWindow.deskModel

            delegate: Rectangle {
              id: qsDesk

              required property var modelData

              width: qsWindow.deskW
              implicitHeight: qsDeskCol.implicitHeight + Style.marginM * 2
              radius: Style.radiusL
              color: Color.mSurfaceVariant
              border.color: qsDesk.modelData.active ? Color.mPrimary : Color.mOutline
              border.width: qsDesk.modelData.active ? 2 : 1

              Column {
                id: qsDeskCol
                x: Style.marginM
                y: Style.marginM
                width: parent.width - Style.marginM * 2
                spacing: Style.marginS

                Item {
                  // Headerless pages (another output's windows, strays) carry no
                  // title and no display info at all - the cards are the content.
                  visible: qsDesk.modelData.title !== ""
                  width: parent.width
                  implicitHeight: qsDeskTitle.implicitHeight

                  NText {
                    id: qsDeskTitle
                    anchors.left: parent.left
                    width: parent.width * 0.7
                    text: qsDesk.modelData.title
                    pointSize: Style.fontSizeM * 0.85
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    color: qsDesk.modelData.active ? Color.mPrimary : Color.mOnSurface
                  }

                  NText {
                    anchors.right: parent.right
                    anchors.baseline: qsDeskTitle.baseline
                    text: {
                      var c = 0;
                      const ls = qsDesk.modelData.lanes;
                      for (var i = 0; i < ls.length; i++)
                        c += ls[i].wins.length;
                      return c === 0 ? "" : c + (c === 1 ? " window" : " windows");
                    }
                    pointSize: Style.fontSizeM * 0.68
                    color: Color.mOnSurfaceVariant
                  }
                }

                NText {
                  visible: qsDesk.modelData.lanes.length === 0
                  text: "empty"
                  pointSize: Style.fontSizeM * 0.72
                  color: Color.mOnSurfaceVariant
                }

                Repeater {
                  model: qsDesk.modelData.lanes

                  delegate: Column {
                    id: qsLane

                    required property var modelData
                    required property int index

                    width: parent.width
                    spacing: 3

                    NText {
                      text: qsLane.modelData.title !== "" ? qsLane.modelData.title : "lane " + (qsLane.index + 1)
                      pointSize: Style.fontSizeM * 0.65
                      font.capitalization: Font.AllUppercase
                      color: Color.mOnSurfaceVariant
                    }

                    Flow {
                      width: parent.width
                      spacing: Style.marginS

                      Repeater {
                        model: qsLane.modelData.wins

                        delegate: Rectangle {
                          id: qsCard

                          required property var modelData

                          readonly property bool selected: root.qsWalk[root.qsIndex] !== undefined && root.qsWalk[root.qsIndex].id === modelData.id

                          onSelectedChanged: {
                            if (selected)
                              qsFlick.reveal(qsCard);
                          }

                          Component.onCompleted: {
                            if (selected)
                              Qt.callLater(() => qsFlick.reveal(qsCard));
                          }

                          width: (parent.width - Style.marginS) / 2
                          height: 42
                          radius: Style.radiusM
                          color: selected ? Color.mHover : Color.mSurface
                          border.color: selected ? Color.mPrimary : "transparent"
                          border.width: selected ? 2 : 0

                          Row {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Style.marginS
                            spacing: Style.marginS

                            Image {
                              width: 26
                              height: 26
                              anchors.verticalCenter: parent.verticalCenter
                              sourceSize.width: 52
                              sourceSize.height: 52
                              source: "image://icon/" + qsCard.modelData.icon
                              fillMode: Image.PreserveAspectFit
                            }

                            NText {
                              width: qsCard.width - 26 - Style.marginS * 3
                              anchors.verticalCenter: parent.verticalCenter
                              text: qsCard.modelData.title
                              pointSize: Style.fontSizeM * 0.75
                              color: qsCard.selected ? Color.mOnSurface : Color.mOnSurfaceVariant
                              elide: Text.ElideRight
                            }
                          }

                          MouseArea {
                            anchors.fill: parent
                            onClicked: {
                              root.qsSelectId(qsCard.modelData.id);
                              root.qsCommit();
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          }
          }
        }
      }
    }
  }
}
