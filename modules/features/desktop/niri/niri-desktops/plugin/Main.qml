// niri-desktops: macOS-Spaces-style desktops for niri with HARD isolation. niri's
// overview, Mod+Page_Up/Down, and the workspace strip are all strictly per-output, so
// hiding is real: the physical monitor only ever holds the ACTIVE desktop's lanes, and
// every other desktop's lanes are parked on the invisible parking output ("DP-1", an
// unused connector on the render GPU forced connected by niri-desktops.nix, positioned
// out of pointer reach in config.kdl).
//
// Model:
// - An anchor is a workspace named "desk:<label>", created at runtime and never declared
//   in config.kdl (a declared one resurrects on every config reload, which makes removing
//   a desktop impossible). Anchors are pure markers and the single source of truth for
//   which desktops exist: they live permanently on the parking output. Labels are kept
//   exactly "1".."N" in strip order — position IS the label, because the digit chords
//   address desktops positionally while the pills paint the label — so a removal renames
//   every anchor and lane above the gap down by one (removeDesktop), a create always
//   appends at the end (addDesktop), and a reorder rotates the labels between the two
//   positions through the temp label "mv" (moveDesktop, driven by the Workspace Layout
//   window over IPC).
// - Desktops and their lanes are REBUILT EMPTY at every niri start
//   (restoreForFreshSession): a restart cannot bring a window back, but it can bring back
//   the shape those windows lived in, which is the scaffolding to refill. Nothing inside a
//   desktop is restored and nothing is respawned. A lane put back this way is marked
//   scaffold and is exempt from the empty-lane culls until it first holds a window.
// - A lane is a content workspace. Lanes of the active desktop sit on the real output
//   unnamed-or-named as the user left them; when parked they are named "desk:<label>·k"
//   so they can be referenced across outputs by name (index references only resolve on
//   the focused monitor). Foreign-named lanes (e.g. "thunderbird") keep their name and
//   their desktop membership is remembered in plugin settings.
// - Switching = bring the target desktop's parked lanes over, focus its last-focused
//   lane, then park the current desktop's lanes. All moves reference workspaces by name,
//   so focus never has to visit the parking output.
//
// A reconciler runs on every workspace change: it parks stray anchors (session start),
// names unnamed occupied lanes into the active desktop, pulls focus back if it ever
// lands on the parking output (niri can move focus there on output hotplug), and
// persists active desktop / per-desktop focus memory in plugin settings so a Noctalia
// restart loses nothing. If the parking output is missing (connector not forced),
// everything degrades to soft mode: all lanes visible, switching just focuses the anchor.
//
// Two surfaces ride the niri overview (CompositorService.overviewActive): the DESKTOP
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
  // "real" output: readModel() picks realName from the focused workspace, and a
  // Moonlight session focusing the stream output must not flip the plugin's notion of
  // where the session lives, or the healing passes would start migrating lanes onto
  // the invisible stream display. Workspaces on the stream output belong to neither
  // strip; the plugin ignores them entirely.
  readonly property string streamOutput: "DP-2"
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

  // Pills, recomputed by reconcile(): [{label, name, count, urgent}].
  property var desktops: []
  property int activeIndex: -1
  // The active desktop, in the three forms its surfaces need: the name alone for the
  // rename editor's seed and for prose, the anchor label because the bar capsule paints
  // the index outside the editable part, and the composed pill text the capsule shows at
  // rest. Composed here rather than in BarWidget so the bar and the overview strip
  // cannot drift into two spellings of the same desktop.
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


  // Desktop-switch toast: a transient OSD-style pill with the target desktop's name.
  // The swap itself is instant (a full-screen fade was tried first and felt heavy).
  // Suppressed while the overview is open: the switcher strip already shows the move.
  // Switch names ONLY: the quit-chord confirmation deliberately does NOT ride this
  // pill; it goes to real notifications (see quitNotify) — no toasts for quit
  // operations.
  property string toastName: ""

  Timer {
    id: toastTimer
    interval: 950
    repeat: false
  }

  // Middle-click close in progress: desktop label whose windows were asked to close.
  property string pendingClose: ""

  // True while a switch's action batch is in flight; the reconciler stays out of the
  // way until the settle timer clears it (our model snapshots lag behind niri).
  property bool switching: false

  // Where the last accepted switch request is taking us, in flight or queued, and -1
  // once the reconciler confirms we arrived. Two things depend on it.
  //
  // A switch asked for while one is already in flight must never be dropped: the
  // settle window is ~400ms, so each dropped request makes Tab cycling go deaf for most
  // of a second per hop — the whole "switching desktops lags" complaint. It is queued
  // now and applied the moment the runner settles.
  //
  // And step() counts from HERE rather than activeIndex, because activeIndex only moves
  // when the debounced reconciler catches up: counting from it made every Tab in a burst
  // compute the same neighbour, so three presses moved one desktop.
  property int intendedIndex: -1
  property bool switchQueued: false

  function drainPendingSwitch() {
    if (!switchQueued)
      return;
    switchQueued = false;
    switchToIndex(intendedIndex);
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
  // a workspace event arrives: the model moved, so the next attempt starts from fresh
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
        if (exitCode !== 0)
          ToastService.showWarning("Desktop reorder incomplete",
                                   "niri rejected part of the rename chain; compare the pills against niri msg -j workspaces.",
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

  // Guards the reconciler's WRITE side at startup: Noctalia populates the workspace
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

  // Debounce: workspace events arrive in bursts (every move fires one).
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
  // desktops, not once. Measured end to end: a switch dispatches at ~80ms, niri's last
  // layout event lands ~100ms later, so the model is current well inside 150ms. At 400ms
  // repeated switching ran at ~500ms/step; at 150 it runs at ~250.
  Timer {
    id: settleTimer
    interval: 150
    repeat: false
    onTriggered: {
      root.switching = false;
      root.reconcile();
      // A hidden window chosen in the switcher: its desktop is on-screen now, so the
      // deferred focus can land where a pre-switch focus could not.
      if (root.pendingFocusWindowId !== -1) {
        Niri.dispatch(["focus-window", "--id", String(root.pendingFocusWindowId)]);
        root.pendingFocusWindowId = -1;
      }
      root.drainPendingSwitch();
    }
  }

  // Persisted state (settings.json survives shell restarts AND niri restarts): which
  // desktop is active, last-focused lane name per desktop, foreign lane membership,
  // per-desktop lane order, and the scaffold set (lanes rebuilt empty at session start).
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

  // "desk:2" -> anchor of desktop "2"; "desk:2·3" -> lane of desktop "2"; else null.
  function anchorLabel(name) {
    if (!name.startsWith(anchorPrefix) || name.indexOf(laneSep) !== -1)
      return null;
    return name.slice(anchorPrefix.length);
  }

  function laneLabel(name) {
    if (!name.startsWith(anchorPrefix))
      return null;
    const sep = name.indexOf(laneSep);
    return sep === -1 ? null : name.slice(anchorPrefix.length, sep);
  }

  // What a lane pill in the stock Workspace widget should show as its name. The desk:*
  // shapes are this plugin's plumbing, never something the user typed, so they map to
  // "" and the pill falls back to its bare index; anything else is a user name. Read by
  // the patched WorkspacePill (noctalia-lane-rename/).
  function laneDisplayName(wsName) {
    if (!wsName)
      return "";
    if (anchorLabel(wsName) !== null || laneLabel(wsName) !== null)
      return "";
    return wsName;
  }

  // Names allocated in the current batch but not yet visible in the model.
  property var pendingNames: []

  // Collision-proof lane naming: derive the next number from the names that actually
  // exist (both outputs plus in-flight allocations), so nothing depends on persisted
  // counters and a settings loss can never mint a duplicate (niri rejects duplicates).
  function freshLaneName(m, label) {
    var maxK = 0;
    // Every output, not just real+park: a lane of this label stranded elsewhere
    // still owns its k, and minting that k again makes niri reject the rename
    // mid-batch with the rest of the chain still running.
    const scan = m.all;
    for (var i = 0; i < scan.length; i++) {
      if (laneLabel(scan[i].name) === label) {
        const k = parseInt(scan[i].name.slice(scan[i].name.indexOf(laneSep) + 1), 10);
        if (!isNaN(k) && k > maxK)
          maxK = k;
      }
    }
    for (var p = 0; p < pendingNames.length; p++) {
      if (laneLabel(pendingNames[p]) === label) {
        const kp = parseInt(pendingNames[p].slice(pendingNames[p].indexOf(laneSep) + 1), 10);
        if (!isNaN(kp) && kp > maxK)
          maxK = kp;
      }
    }
    const name = anchorPrefix + label + laneSep + (maxK + 1);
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
    for (var r = 0; r < all.length; r++) {
      if (all[r].output !== parkOutput && all[r].output !== streamOutput && all[r].isFocused) {
        realName = all[r].output;
        break;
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
    return {
      "real": real,
      "park": park,
      // Every workspace on every output, for the paths that must not be blind to
      // strays: relabel chains, lane-name minting, and removal sweeps all reference
      // by name, and a name they cannot see is a collision or an orphan.
      "all": all,
      "realName": realName,
      "parkExists": park.length > 0,
      "focused": focused
    };
  }

  // All desktop labels: anchors found on either output (transiently both during session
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

  // Every desktop that must exist, whether or not its anchor currently does: recorded
  // desktops, plus labels inferred from lane names on either output, the membership of
  // foreign-named lanes that ARE STILL PRESENT, and the persisted active desktop. This
  // is what anchor recreation and the no-anchor bootstrap work from.
  function inferredLabels(m) {
    var inferred = (cfg().dynamicDesktops || []).slice();
    const scanAll = m.real.concat(m.park);
    for (var i = 0; i < scanAll.length; i++) {
      const l = laneLabel(scanAll[i].name);
      if (l !== null && inferred.indexOf(l) === -1)
        inferred.push(l);
    }
    // Foreign membership counts as evidence only while the lane it names is still there.
    // The mapping deliberately outlives the lane (it is what routes the mail row back to
    // its home desktop when it reappears), so reading the map itself as proof made a
    // removed desktop immortal: unset the anchor and the next pass re-adopted the label
    // from a mapping whose workspace had been gone for days, then rebuilt the anchor.
    //
    // Indexed through hasOwnProperty because the key is a workspace NAME and names are
    // whatever the user typed: plain `fm["toString"]` walks the prototype and hands back
    // a function, which would then be pushed as a desktop label and persisted. The
    // for-in loop this replaced never saw inherited keys, so the hazard is new here.
    const fm = cfg().foreignMembers || ({});
    for (var j = 0; j < scanAll.length; j++) {
      const fn = scanAll[j].name;
      if (!Object.prototype.hasOwnProperty.call(fm, fn))
        continue;
      const fl = fm[fn];
      if (inferred.indexOf(fl) === -1)
        inferred.push(fl);
    }
    const ad = cfg().activeDesktop;
    if (ad !== undefined && ad !== "" && inferred.indexOf(ad) === -1)
      inferred.push(ad);
    return inferred.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, l));
  }

  function activeLabel(m, labels) {
    // Heal from ground truth first: lanes named desk:X·k sitting on the real output mean
    // desktop X is what the user is looking at, whatever settings claim.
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

  // The trailing empty unnamed workspace niri keeps at the bottom of every output.
  function isSpare(strip, ws) {
    return ws.name === "" && !ws.isOccupied && strip.length > 0 && strip[strip.length - 1].id === ws.id;
  }

  // Parked lanes belonging to a desktop, in park-strip order: named lanes by label plus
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

  // ---------- reconciler ----------

  // Session recovery, scaffolding only. A niri restart takes every window with it and
  // Wayland offers no way to bring one back (subsystems/recovery/), but the SHAPE the
  // windows lived in is recorded here already — which desktops exist, what they are
  // called, which lanes each holds and in what order — so a restart can put the shape
  // back and hand you somewhere to work from. Desktops and lanes return EMPTY. Nothing is
  // respawned, no command is re-run, and no geometry is reapplied: those are exactly the
  // parts of the old wslayout session snapshot that came back wrong, and none of them is
  // needed to have the layout you left.
  //
  // The opposite rule, one fresh desktop per session on the grounds that desktops
  // should die with the workspaces they group, is rejected: that is true of their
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
    // workspace, and mistaking one for a fresh session would rebuild a live session's
    // desktops on top of themselves.
    //
    // pluginApi is in the guard rather than left to persist()'s own null check: this runs
    // exactly once, so latching the check while persist() was still a no-op would skip
    // the restore for the whole session.
    if (!pluginApi || !startupGraceOver || m.focused === null || m.real.length === 0)
      return;
    const scan = m.real.concat(m.park);
    for (var i = 0; i < scan.length; i++) {
      if (anchorLabel(scan[i].name) !== null || laneLabel(scan[i].name) !== null) {
        sessionChecked = true;
        return;
      }
    }
    // Not latched before here: without a free spare or with the runner busy there is
    // nothing to build on yet, and latching would skip the restore for the whole session.
    // The reconciler runs again on the next workspace event and on every runner exit.
    const spare = m.real[m.real.length - 1];
    if (runnerBusy || !isSpare(m.real, spare))
      return;
    sessionChecked = true;

    var labels = (cfg().dynamicDesktops || []).slice().sort((x, y) => x.localeCompare(y, undefined, {
                                                                                        numeric: true
                                                                                      }));
    if (labels.length === 0) {
      // First login after this plugin landed, or after the last desktop was removed:
      // nothing recorded to rebuild, so let the bootstrap seed the usual single desktop.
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
        // An anchor name recorded as a lane would mint a second desktop; a blank one
        // cannot be referenced at all.
        if (nm === "" || anchorLabel(nm) !== null || Object.prototype.hasOwnProperty.call(taken, nm))
          continue;
        taken[nm] = true;
        cmds.push(["set-workspace-name", nm, "--workspace", String(idx++)]);
        laneCount++;
        // Only lanes WE name are ever culled for being empty, so only those need the
        // exemption. A lane the user named ("thunderbird") already survives empty.
        if (laneLabel(nm) !== null)
          marks[nm] = true;
        if (label === active)
          activeLanes.push(nm);
        else
          toPark.push(nm);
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
    // when there was a shape worth rebuilding: the everyday single empty desktop would
    // make this a login chime.
    if (labels.length > 1 || laneCount > 0)
      ToastService.showNotice("Desktops restored",
                              "The shape is back, empty: "
                              + labels.length + (labels.length === 1 ? " desktop, " : " desktops, ")
                              + laneCount + (laneCount === 1 ? " lane." : " lanes."));
  }

  // A lane rebuilt empty by the restore above, still never used. The four places that
  // unname an empty lane to let niri collect it all skip these: an evaporating scaffold
  // is no scaffold at all — the shape would be gone by the second desktop switch, before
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
  // hand-named desktop and write the label straight back into dynamicDesktops — the
  // resurrection failure: remove a desktop, stale-adopt its label, recreate it
  // seconds later. A tombstoned label is not evidence. The
  // tombstone clears the moment a model arrives without the anchor, or when
  // addDesktop legitimately re-mints the label.
  property var removalTombstones: ({})

  // One reconcile pass of cull silence after any batch that RENAMES workspaces. The
  // settle-time pass can read a model the event stream has not caught up with: the
  // old names are still visible, their scaffold marks have already migrated with the
  // rename, and the empty-lane culls would unset-workspace-name an old name that by
  // now belongs to an occupied renamed lane — an unnamed occupied park workspace no
  // pass ever rescues. Set at every relabel dispatch; cleared after one completed
  // fixes pass, by which point a fresh model has been requested twice.
  property bool cullHoldoff: false

  function reconcile() {
    if (switching)
      return;
    const m = readModel();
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
        ToastService.showNotice("Hidden desktops up", "Parking output arrived late; isolation is live after all.");
      } else if (startupGraceOver) {
        ToastService.showNotice("Hidden desktops up", "Parking output arrived; isolation is live.");
      }
    }
    const labels = allLabels(m);
    // A model without the anchor is the removal confirmed: the tombstone has done its
    // job and the label may be adopted again if it ever legitimately reappears.
    Object.keys(removalTombstones).forEach(tl => {
      if (labels.indexOf(tl) === -1)
        delete removalTombstones[tl];
    });
    const active = activeLabel(m, labels);

    if (active === null) {
      desktops = [];
      activeIndex = -1;
      // Bootstrap: no anchors exist at all (fresh login before recreation, or a
      // config reload culled formerly-declared ones with lanes still parked). Infer
      // which desktops must exist and recreate one anchor per pass; the normal path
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

    // Every desktop is runtime-managed: record anything inferred but not yet in
    // settings (migration from the config-declared era, a hand-named desk:* lane, or
    // an anchor lost to a reload), so all desktops are removable and all of them get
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
      const allWs = m.real.concat(m.park);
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

    if (m.parkExists) {
      // Compositor fixes run as one ordered batch; skipped while a batch is in flight
      // (the runner's exit schedules another pass, so nothing is lost). A full model
      // always has exactly one focused workspace; anything else means it is still
      // loading, and we must not act on it.
      if (!runnerBusy && startupGraceOver && m.focused !== null && m.real.length > 0) {
        pendingNames = [];
        var fixes = [];

        // Focus watchdog: niri can land focus on the parking output (observed on output
        // hotplug and when a focused workspace gets parked). focus-monitor needs no
        // referencable workspace on the real output, so it always works.
        if (m.focused && m.focused.output === parkOutput && m.realName !== null)
          fixes.push(["focus-monitor", m.realName]);

        // Park stray anchors (session start: declared workspaces are born on the real
        // output) and stray lanes of non-active desktops (leftovers of an interrupted
        // switch). Convergent: each pass finds less to do.
        const foreign = cfg().foreignMembers || ({});
        for (var i = 0; i < m.real.length; i++) {
          const ws = m.real[i];
          const lbl = laneLabel(ws.name);
          if (anchorLabel(ws.name) !== null || (lbl !== null && lbl !== active) || (foreign[ws.name] !== undefined && foreign[ws.name] !== active && ws.name !== ""))
            fixes.push(["move-workspace-to-monitor", "--reference", ws.name, parkOutput]);
        }

        // Symmetric recovery: lanes of the ACTIVE desktop stranded on the parking output
        // (interrupted switch, or lost settings defaulting active back to the first
        // desktop) come home.
        for (var h = 0; h < m.park.length; h++) {
          const pw = m.park[h];
          if (pw.name !== "" && (laneLabel(pw.name) === active || foreign[pw.name] === active))
            fixes.push(["move-workspace-to-monitor", "--reference", pw.name, m.realName]);
        }

        // Cull parked lanes that ended up empty (last window closed while hidden, or an
        // occupancy snapshot went stale during a switch): unnaming an empty non-focused
        // workspace makes niri remove it. Anchors and foreign names are never touched.
        // Held off for one pass after a relabel batch (cullHoldoff above).
        if (!cullHoldoff) {
          for (var e = 0; e < m.park.length; e++) {
            const ew = m.park[e];
            if (laneLabel(ew.name) !== null && !ew.isOccupied && laneLabel(ew.name) !== active && !isScaffold(ew.name))
              fixes.push(["unset-workspace-name", ew.name]);
          }
        }

        // Middle-click close in progress: ask every not-yet-asked window on that
        // desktop to close. Runs here (not at click time) so it retries whenever an
        // earlier batch kept the runner busy.
        if (pendingClose !== "") {
          const closeIds = desktopWindowIds(m, pendingClose, pendingClose === active);
          var sc = sentCloseIds;
          for (var ci = 0; ci < closeIds.length; ci++) {
            if (!sc[closeIds[ci]]) {
              sc[closeIds[ci]] = true;
              fixes.push(["close-window", "--id", String(closeIds[ci])]);
            }
          }
          sentCloseIds = sc;
        }

        // Middle-click close of a single LANE. Same contract as the desktop close: only
        // a request is recorded at click time, the commands are issued here, and each
        // window is asked exactly once. Keyed on workspace id rather than index because
        // indices renumber the instant any workspace is removed. Nothing here removes
        // the lane: once the last window goes it is empty, and the sweep above takes it
        // the moment focus moves off.
        if (pendingCloseLaneId !== -1) {
          var tgt = null;
          for (var lz = 0; lz < m.real.length; lz++) {
            if (m.real[lz].id === pendingCloseLaneId)
              tgt = m.real[lz];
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
            // the unname lands focus has already moved and niri collects the workspace.
            // Prefer the lane above so focus lands adjacent, falling back to the one
            // below (the spare). With nowhere to step - a single-lane strip - the lane
            // stays, because you have to be standing somewhere.
            if (tgt.isActive) {
              var ti = -1;
              for (var tj = 0; tj < m.real.length; tj++) {
                if (m.real[tj].id === tgt.id)
                  ti = tj;
              }
              const away = ti > 0 ? m.real[ti - 1] : (ti >= 0 && ti + 1 < m.real.length ? m.real[ti + 1] : null);
              if (away !== null) {
                fixes.push(["focus-workspace", String(away.idx)]);
                // Any name it carries, plugin-assigned or one you typed: you closed the
                // lane, so the name goes with it. Anchors are never on the real strip,
                // but the guard costs nothing and says so.
                if (tgt.name !== "" && anchorLabel(tgt.name) === null)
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

        // Cull emptied lanes of the ACTIVE desktop as soon as focus leaves them, which
        // is stock niri's own rule: the empty workspace you are standing on stays (it is
        // your scratch space), the one you walked away from goes. Naming is what took
        // that away — niri only garbage-collects UNNAMED workspaces, and this plugin
        // names every occupied lane so it can be referenced once parked — so unnaming an
        // empty lane simply hands it back to niri to remove. Before this, emptied lanes
        // sat on the strip until you switched desktops and the park cull above caught
        // them.
        //
        // Guarded on isActive, not isFocused: isFocused is global and goes false the
        // moment a layer surface takes the keyboard, and this plugin's own overview grab
        // does exactly that. Sweeping on isFocused would delete the lane under you every
        // time you opened the overview.
        if (!cullHoldoff) {
          for (var pv = 0; pv < m.real.length; pv++) {
            const rl = m.real[pv];
            if (laneLabel(rl.name) === active && !rl.isOccupied && !rl.isActive && !isScaffold(rl.name))
              fixes.push(["unset-workspace-name", rl.name]);
          }
        }

        // Recreate runtime-added desktops after a niri restart (their anchors are not
        // declared in config.kdl). One per pass: each consumes the real strip's spare
        // and niri spawns the next spare, so this converges over a few passes.
        const dyn = cfg().dynamicDesktops || [];
        for (var y = 0; y < dyn.length; y++) {
          if (labels.indexOf(dyn[y]) === -1 && m.real.length > 0 && isSpare(m.real, m.real[m.real.length - 1])) {
            fixes.push(["set-workspace-name", anchorPrefix + dyn[y], "--workspace", String(m.real[m.real.length - 1].idx)]);
            break;
          }
        }

        // Name unnamed occupied lanes into the active desktop so they stay referencable
        // (and parkable) by name. The bottom spare stays unnamed: it is niri's own.
        for (var n = 0; n < m.real.length; n++) {
          const lane = m.real[n];
          if (lane.name === "" && lane.isOccupied && !isSpare(m.real, lane))
            fixes.push(["set-workspace-name", freshLaneName(m, active), "--workspace", String(lane.idx)]);
        }

        // With the strip stable (nothing to fix), record the active desktop's lane
        // arrangement. Cross-output moves do not preserve order (arrivals interleave,
        // observed live), so this stored order is what a later switch restores.
        if (fixes.length === 0) {
          var order = [];
          for (var d = 0; d < m.real.length; d++) {
            if (m.real[d].name !== "" && anchorLabel(m.real[d].name) === null)
              order.push(m.real[d].name);
          }
          var lo = cfg().laneOrder || ({});
          if (JSON.stringify(lo[active]) !== JSON.stringify(order)) {
            lo[active] = order;
            persist("laneOrder", lo);
          }
        }

        // The holdoff protected exactly this pass; the next one culls normally.
        cullHoldoff = false;
        runSerial(fixes);
      }

      // Track membership of foreign-named lanes (e.g. "thunderbird"). Sticky on purpose:
      // at login every window is born on the real output whatever desktop is active, and
      // the sticky mapping is what routes the mail row back to its home desktop (the
      // stray-parking pass above moves it there).
      var dirty = false;
      var fm = cfg().foreignMembers || ({});
      for (var g = 0; g < m.real.length; g++) {
        const wsg = m.real[g];
        if (wsg.name !== "" && anchorLabel(wsg.name) === null && laneLabel(wsg.name) === null && fm[wsg.name] === undefined) {
          fm[wsg.name] = active;
          dirty = true;
        }
      }
      if (dirty)
        persist("foreignMembers", fm);

      if (m.focused && m.focused.output === m.realName && m.focused.name !== "") {
        var lf = cfg().lastFocused || ({});
        if (lf[active] !== m.focused.name) {
          lf[active] = m.focused.name;
          persist("lastFocused", lf);
        }
      }
    } else if (!runnerBusy && startupGraceOver && m.focused !== null && m.real.length > 0) {
      // Soft mode: the parking output is missing, so none of the parking fixes above
      // can run. Still recreate recorded desktops' anchors on the real strip, one per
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
          if (!isSpare(m.real, m.real[c]) && anchorLabel(m.real[c].name) === null)
            count++;
          urgent = urgent || m.real[c].isUrgent;
        }
      } else {
        const lanes = parkedLanesOf(m, label);
        count = lanes.length;
        for (var u = 0; u < lanes.length; u++)
          urgent = urgent || lanes[u].isUrgent;
        // A column seeded onto the anchor of an empty desktop counts as a lane.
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
    // Nothing is in flight here (reconcile bails while switching), so unless a switch is
    // still queued behind this one we have arrived: step() goes back to counting from
    // where we actually are. That also drops a stale intent if something outside the
    // plugin moved the active desktop, which would otherwise send the next Tab somewhere
    // the user never asked for.
    if (!switchQueued)
      intendedIndex = -1;
    activeName = act >= 0 ? pills[act].name : "";
    activeDeskLabel = act >= 0 ? pills[act].label : "";
    activePillText = act >= 0 ? displayLabel(pills[act]) : "";
    // Close an edit whose subject disappeared underneath it. The two edit kinds are
    // keyed differently and the check has to follow: a desktop edit by label, a lane
    // edit by workspace id. Without the editSource split the desktop test also ran for
    // lane edits, where editLabel is "" and no pill can ever match it, so EVERY
    // reconcile pass closed the editor - meaning any workspace event landing mid-rename
    // (a window opening, focus moving, a lane filling) silently cancelled what the user
    // was typing. Reconcile runs on every workspace change, so that was often.
    if (editOpen && editSource !== "lane" && !pills.some(p => p.label === editLabel))
      editOpen = false;
    if (editOpen && editSource === "lane" && !laneStrip.some(l => l.id === laneEditWsId))
      editOpen = false;

    // Finish a middle-click close: once the closed desktop is empty it is removed.
    // Closing the desktop you are standing on switches away first (macOS removes the
    // current Space the same way); the last remaining desktop is kept, just emptied.
    if (pendingClose !== "") {
      var pc = -1;
      for (var pj = 0; pj < pills.length; pj++) {
        if (pills[pj].label === pendingClose)
          pc = pj;
      }
      if (pc === -1) {
        pendingClose = "";
        // Keyed on WINDOWS, not on the pill's count, which is a count of lanes. Every
        // window can be gone while the count sits at 1, because the lane you are standing
        // on survives the sweep by design (an empty active lane is scratch space). So the
        // close would stall here forever: the desktop was emptied, never emptied ENOUGH
        // to finish, and the pill stayed on the strip with the view still on it. Windows
        // are also what the gesture is actually about - "close this desktop" means close
        // what is running on it - and the lane bookkeeping settles on its own once the
        // switch below parks the strip.
      } else if (desktopWindowIds(m, pendingClose, pendingClose === active).length === 0) {
        if (pills.length <= 1) {
          pendingClose = "";
        } else if (pc === act) {
          // Land on the NEIGHBOUR, not on the first desktop: the strip reads left to
          // right, so closing one should leave you where it stood, which is the desktop
          // to its left. Closing the leftmost has no left to go to, so it falls right.
          // Indices here are still the pre-removal ones, since the removal is a pass
          // behind - pc - 1 is the pill you can see beside the one going away.
          if (!runnerBusy && !switching)
            switchToIndex(pc > 0 ? pc - 1 : 1);
          // Removal happens on the pass after the switch settles.
        } else if (!runnerBusy && !switching) {
          // Cleared only when the removal batch actually dispatched: a refusal (an
          // occupied lane this pass's model had not shown yet) keeps the request
          // armed so the next pass retries. Clearing first was how a refused removal
          // silently orphaned the close — every window gone, the pill still there,
          // nothing retrying and nothing reported. The close watchdog remains the
          // give-up path.
          if (removeDesktop(pendingClose))
            pendingClose = "";
        }
        // Otherwise the runner is busy; the next pass retries.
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

  function switchToIndex(i) {
    // A switch retires a pending quit confirmation: the pill named what was active,
    // and it should not outlive the hop it was shown before.
    confirmCloseTimer.stop();
    if (i < 0 || i >= desktops.length)
      return;
    if (switching) {
      intendedIndex = i;
      switchQueued = true;
      return;
    }
    if (i === activeIndex) {
      intendedIndex = -1;
      switchQueued = false;
      return;
    }
    intendedIndex = i;
    const target = desktops[i].label;
    const m = readModel();
    const labels = allLabels(m);
    const active = activeLabel(m, labels);

    if (!m.parkExists) {
      // Soft mode without the parking output: everything is on one strip anyway, so
      // switching is just focusing the anchor. Persist the target as active or
      // consecutive steps (Tab cycling) would never advance their base index and the
      // pill highlight would stay put; the reconciler's heal-from-lanes still wins
      // whenever real desk:X lanes exist to contradict it.
      persist("activeDesktop", target);
      Niri.dispatch(["focus-workspace", anchorPrefix + target]);
      return;
    }

    if (runnerBusy) {
      // Someone else's batch (a reconciler fix) is in flight; queue rather than drop,
      // and the runner drains it on exit.
      switchQueued = true;
      return;
    }
    pendingNames = [];
    var cmds = [];

    // Make every current lane referencable by name before anything moves. Empty lanes
    // WE named get unnamed instead of parked, so niri culls them once focus leaves:
    // that matches niri's native "empty lanes evaporate behind you" behavior (foreign
    // named lanes like "thunderbird" are the user's, they park even when empty, and a
    // scaffold lane parks with them until it has been used once).
    var curLanes = [];
    for (var c = 0; c < m.real.length; c++) {
      var lane = m.real[c];
      if (isSpare(m.real, lane) || anchorLabel(lane.name) !== null)
        continue;
      if (lane.name === "") {
        if (!lane.isOccupied)
          continue; // transient empty lane, let niri cull it
        lane.name = freshLaneName(m, active);
        cmds.push(["set-workspace-name", lane.name, "--workspace", String(lane.idx)]);
      } else if (laneLabel(lane.name) !== null && !lane.isOccupied && !isScaffold(lane.name)) {
        cmds.push(["unset-workspace-name", lane.name]);
        continue;
      }
      curLanes.push(lane);
    }

    // Remember the leaving desktop's arrangement, and bring the target's lanes over in
    // ITS stored arrangement (park-strip order is meaningless, see the reconciler note).
    var lo = cfg().laneOrder || ({});
    lo[active] = curLanes.map(l => l.name);
    persist("laneOrder", lo);

    var tLanes = parkedLanesOf(m, target);
    const tOrder = lo[target] || [];
    tLanes.sort((a, b) => {
                  var ia = tOrder.indexOf(a.name);
                  var ib = tOrder.indexOf(b.name);
                  if (ia === -1) ia = tOrder.length;
                  if (ib === -1) ib = tOrder.length;
                  return ia - ib;
                });
    for (var t = 0; t < tLanes.length; t++)
      cmds.push(["move-workspace-to-monitor", "--reference", tLanes[t].name, m.realName]);

    // A column seeded onto the anchor of an empty desktop (moveWindowTo): give it a real
    // lane. The real strip's spare gets named as the desktop's first lane (niri spawns a
    // fresh spare below), and the anchor's windows teleport onto it by id. The anchor
    // itself never leaves the parking output: it is a pure marker, and only
    // removeDesktop's renumber ever renames one.
    var anchorGotLane = null;
    const tAnchorName = anchorPrefix + target;
    var tAnchor = null;
    for (var a = 0; a < m.park.length; a++) {
      if (m.park[a].name === tAnchorName)
        tAnchor = m.park[a];
    }
    if (tAnchor !== null && tAnchor.isOccupied && m.real.length > 0) {
      anchorGotLane = freshLaneName(m, target);
      const spare = m.real[m.real.length - 1];
      cmds.push(["set-workspace-name", anchorGotLane, "--workspace", String(spare.idx)]);
      const wins = CompositorService.windows;
      for (var w = 0; w < wins.count; w++) {
        const win = wins.get(w);
        if (win.workspaceId === tAnchor.id)
          cmds.push(["move-window-to-workspace", "--window-id", String(win.id), "--focus", "false", anchorGotLane]);
      }
    }

    // Land focus on the target before the current desktop leaves. An empty target has
    // nothing to focus yet; parking the current lanes drags focus onto the parking
    // output, and the focus-monitor epilogue lands it on the real strip's fresh spare.
    const lf = cfg().lastFocused || ({});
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
      // Empty target: focus the real strip's spare BEFORE parking. Focus must never
      // visit the parking output mid-switch: niri warps the pointer to a monitor's
      // center on monitor-focus changes, which read as the mouse jumping on every
      // switch (this replaces an unconditional focus-monitor epilogue that warped
      // even as a no-op; the reconciler's watchdog remains the rescue path).
      const spareWs = m.real[m.real.length - 1];
      if (isSpare(m.real, spareWs))
        cmds.push(["focus-workspace", String(spareWs.idx)]);
    }

    for (var k = 0; k < curLanes.length; k++)
      cmds.push(["move-workspace-to-monitor", "--reference", curLanes[k].name, parkOutput]);

    // Normalize the final order to the stored park order, independent of where niri
    // chooses to insert arriving workspaces.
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
      toastName = displayName(target);
      toastTimer.restart();
    }
    persist("activeDesktop", target);
  }

  // Window ids living on a desktop's lanes (including a column seeded on its anchor).
  function desktopWindowIds(m, label, isActiveDesk) {
    var wsIds = [];
    if (isActiveDesk) {
      for (var r = 0; r < m.real.length; r++) {
        if (!isSpare(m.real, m.real[r]) && anchorLabel(m.real[r].name) === null)
          wsIds.push(m.real[r].id);
      }
    } else {
      const lanes = parkedLanesOf(m, label);
      for (var l = 0; l < lanes.length; l++)
        wsIds.push(lanes[l].id);
      for (var a = 0; a < m.park.length; a++) {
        if (anchorLabel(m.park[a].name) === label && m.park[a].isOccupied)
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

  // Middle-click on a pill: gracefully close every window on that desktop (apps with
  // unsaved state get to prompt). Only a REQUEST is recorded here; the reconciler
  // issues the close commands, so a busy runner or an in-flight switch can never
  // silently swallow the click (it retries on the next pass). Each window is asked
  // exactly once (sentCloseIds), and a runtime-added desktop is removed automatically
  // once its last lane empties out; declared ones remain, empty.
  property var sentCloseIds: ({})

  function closeDesktop(label) {
    // Never armed mid-batch: a relabel in flight renames labels under the request,
    // and a close recorded against the old numbering closes the wrong desktop.
    // Dropping the click is fine — the strip repaints inside a second.
    if (switching)
      return;
    pendingClose = label;
    sentCloseIds = ({});
    closeFollowupTimer.restart();
    closeWatchDeskLast = -1;
    closeWatchTimer.restart();
    reconcileSoon();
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

  function quitNotify(summary, body, ms) {
    Logger.i("NiriDesktops", "quit prompt: " + summary + " / " + body + " (" + ms + "ms)");
    var cmd = ["notify-send", "-p", "-a", "Desktops", "-t", String(ms), summary, body];
    if (quitNotifyId > 0)
      cmd.splice(1, 0, "-r", String(quitNotifyId));
    quitNotifyProc.command = cmd;
    quitNotifyProc.running = true;
    // Started at spawn, not when the id comes back on stdout: the count has to cover the
    // notification's whole life, and a few ms of extra caution at the tail costs nothing.
    quitNotifyLife.interval = ms;
    quitNotifyLife.restart();
  }

  // A window sent to another desktop leaves without taking the focus, which is the point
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

  // Keybind entry (Mod+Alt+Q): closeDesktop aimed at the desktop you are on, behind
  // the double-press gate.
  function closeCurrent() {
    if (activeIndex < 0 || activeIndex >= desktops.length) {
      Logger.i("NiriDesktops", "closeCurrent: no active desktop (activeIndex " + activeIndex + ")");
      return;
    }
    const label = desktops[activeIndex].label;
    if (confirmedClose("desktop", label)) {
      closeDesktop(label);
      return;
    }
    // Canonical reference: kind + number + name, so the prompt says exactly what a
    // second press takes ("Desktop 2 (work)"). displayName alone drops the number
    // once a desktop is named; the label IS the number you press to reach it.
    const custom = customName(label);
    quitNotify("Press again to quit",
               defaultDeskName + " " + label + (custom !== "" ? " (" + custom + ")" : ""),
               confirmCloseTimer.interval);
  }

  // The same gesture one level down: middle-click a lane and every window on it is
  // asked to close, then the lane evaporates on its own through the sweep. Takes an
  // index at the boundary and resolves it to a stable workspace id immediately, the
  // same shape as startLaneRename, and refuses the trailing spare for the same reason
  // (it holds nothing, and it is niri's, not a lane).
  property int pendingCloseLaneId: -1
  property var sentCloseLaneIds: ({})

  function closeLane(idxStr) {
    if (switching)
      return; // same rule as closeDesktop: indices are shifting under the click
    const idx = parseInt(idxStr, 10);
    if (isNaN(idx))
      return;
    const m = readModel();
    for (var i = 0; i < m.real.length; i++) {
      if (m.real[i].idx === idx && !isSpare(m.real, m.real[i])) {
        pendingCloseLaneId = m.real[i].id;
        sentCloseLaneIds = ({});
        closeWatchLaneLast = -1;
        closeWatchTimer.restart();
        reconcileSoon();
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
    for (var i = 0; i < m.real.length; i++) {
      if (!m.real[i].isActive)
        continue;
      if (isSpare(m.real, m.real[i]))
        return;
      if (confirmedClose("lane", String(m.real[i].id))) {
        closeLane(String(m.real[i].idx));
      } else {
        // Canonical reference, the lane twin of closeCurrent's: kind + number + name.
        // "Workspace", niri's own user-facing word, and idx is the number you press
        // (Mod+N) to reach it.
        const nm = laneDisplayName(m.real[i].name);
        quitNotify("Press again to quit",
                   "Workspace " + m.real[i].idx + (nm !== "" ? " (" + nm + ")" : ""),
                   confirmCloseTimer.interval);
      }
      return;
    }
  }

  // "New lane" is really "go to the spare": niri keeps exactly one unnamed empty
  // workspace at the end of every strip, and it becomes a real lane the moment a window
  // lands on it (the reconciler then names it into the active desktop). It earns a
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
    [ -n "$idx" ] && exec niri msg action focus-workspace "$idx"
  `

  function newLane() {
    Quickshell.execDetached(["sh", "-c", newLaneScript, "new-lane"]);
  }

  // Apps prompting about unsaved state or running processes do so INVISIBLY on a
  // hidden desktop, which reads as "the desktop just will not close". If windows
  // survive the close requests, bring the user there so the prompts can be answered.
  Timer {
    id: closeFollowupTimer
    interval: 2000
    repeat: false
    onTriggered: {
      if (root.pendingClose === "")
        return;
      for (var i = 0; i < root.desktops.length; i++) {
        if (root.desktops[i].label === root.pendingClose && root.desktops[i].count > 0 && i !== root.activeIndex) {
          root.switchToIndex(i);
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
        const active = root.activeLabel(m, root.allLabels(m));
        const n = root.desktopWindowIds(m, root.pendingClose, root.pendingClose === active).length;
        if (n > 0 && n === root.closeWatchDeskLast) {
          const custom = root.customName(root.pendingClose);
          root.quitNotify("Close canceled",
                          root.defaultDeskName + " " + root.pendingClose
                          + (custom !== "" ? " (" + custom + ")" : "")
                          + " kept " + n + (n === 1 ? " window." : " windows."), 5000);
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
          const nm = root.laneDisplayName(lane.name);
          root.quitNotify("Close canceled",
                          "Workspace " + lane.idx + (nm !== "" ? " (" + nm + ")" : "")
                          + " kept " + n2 + (n2 === 1 ? " window." : " windows."), 5000);
          root.pendingCloseLaneId = -1;
          root.closeWatchLaneLast = -1;
        } else {
          root.closeWatchLaneLast = n2;
        }
      }
    }
  }

  function step(delta) {
    if (desktops.length === 0)
      return;
    const cur = intendedIndex >= 0 ? intendedIndex : (activeIndex >= 0 ? activeIndex : 0);
    switchToIndex(((cur + delta) % desktops.length + desktops.length) % desktops.length);
  }

  // Send the focused window to another desktop without following it (its lanes stay
  // hidden). Lands on the desktop's last-focused lane; an empty desktop gets the window
  // seeded onto its anchor, converted into a real lane on the next switch there.
  function moveWindowToIndex(i) {
    if (switching || i < 0 || i >= desktops.length || i === activeIndex)
      return;
    const target = desktops[i].label;
    const m = readModel();
    if (!m.parkExists)
      return;
    const win = CompositorService.getFocusedWindow();
    if (!win)
      return;

    const tLanes = parkedLanesOf(m, target);
    const lf = cfg().lastFocused || ({});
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
      dest = anchorPrefix + target;
    runSerial([["move-window-to-workspace", "--window-id", String(win.id), "--focus", "false", dest]]);
    // Named the way the quit prompts name a desktop: "Desktop 2", or the name you typed
    // in parentheses after it, so one desktop reads the same wherever it is announced.
    const custom = customName(target);
    sendNotify(defaultDeskName + " " + target + (custom !== "" ? " (" + custom + ")" : ""), win);
  }

  // ---------- quick switcher: tap to flip, hold for the map ----------
  //
  // Mod+Tab / Mod+Shift+Tab (config.kdl). Design and trade-offs:
  // subsystems/window-management/2026-08-22_quick-switcher-rebuild.md. The short
  // form: the FIRST press flips to the most-recently-used other window immediately
  // and renders NOTHING - a tap is a silent instant flip. The session only grows a
  // UI when it lives past the show delay or sees more presses: the map, a
  // representation of the desktop strip (desktops in bar order, each desktop's
  // windows as cards under its pill) with the highlight walking RECENCY order
  // across the fixed spatial layout. The quickGrab surface at the bottom of this
  // file is up for exactly the session's lifetime; it sees what niri binds cannot:
  // the Super RELEASE (commit), Escape (cancel back to the anchor), Return
  // (commit), arrows (step). Steps arrive here as repeated verb calls - niri
  // processes its binds before the grab sees anything, and bind repeat stays ON -
  // so autorepeat bursts at the keyboard's 50Hz (repeat-rate, config.kdl) are
  // collapsed to a readable scroll by the burst throttle below.
  //
  // MRU is tracked from focus changes and GATED while a session is open, so
  // browsing cannot scramble the order the walk was frozen from; the committed
  // target is recorded once at close. mruIds dies with the shell by design: the
  // first chord after a restart has no recency to flip on and opens the map
  // instead of guessing (walk falls back to strip order).
  property var mruIds: []
  property bool qsActive: false
  property bool qsMapVisible: false
  property var qsWalk: []      // frozen at session start: [{id,title,appId,icon,desk,wsIdx}]
  property var qsMapDesks: []  // walk grouped for the map: [{label,title,active,wins}]
  property int qsIndex: 0
  property int qsAnchorId: -1
  property bool qsSawEvent: false  // a grab key or second verb call arrived this session
  property double qsLastCallMs: 0
  property double qsLastAppliedMs: 0

  // Tunables. qsShowDelay: taps shorter than this render nothing at all.
  // qsIdleClose: failsafe once interaction has been seen - a lost Super release can
  // linger the map this long, never strand it. qsGhostClose: the same failsafe
  // before ANY interaction, i.e. the release beat the grab entirely; shorter, so
  // the rare ghost map dies quickly (a session someone is actually holding open
  // gets its first event from autorepeat at ~200ms, well inside it).
  // qsBurstGap: verb calls closer than this are keyboard autorepeat, not human
  // taps (50Hz = 20ms apart; nobody taps at 20ms). qsBurstApply: minimum spacing
  // of APPLIED steps inside such a burst.
  readonly property int qsShowDelay: 180
  readonly property int qsIdleClose: 2000
  readonly property int qsGhostClose: 900
  readonly property int qsBurstGap: 60
  readonly property int qsBurstApply: 140

  Connections {
    target: CompositorService
    function onActiveWindowChanged() {
      root.updateMru();
    }
  }

  function updateMru() {
    if (qsActive)
      return; // session flips and steps must not scramble the frozen walk's source
    const w = CompositorService.getFocusedWindow();
    if (!w)
      return;
    mruIds = [w.id].concat(mruIds.filter(i => i !== w.id)).slice(0, 50);
  }

  // Every window on either strip, with its desktop resolved the way
  // focusWindowAnywhere routes a hidden choice: real-output lanes are the active
  // desktop; parked lanes resolve lane name, then foreign membership, then anchor
  // name. Stream-output windows belong to neither strip and are skipped; a window
  // whose workspace resolves to no desktop still rows up with desk "" (it walks
  // and draws in a trailing group rather than becoming unreachable).
  function qsWindowRows() {
    const m = readModel();
    var wsInfo = ({});
    for (var r = 0; r < m.real.length; r++)
      wsInfo[m.real[r].id] = ({ "desk": root.activeDeskLabel, "idx": m.real[r].idx });
    const foreign = cfg().foreignMembers || ({});
    for (var p = 0; p < m.park.length; p++) {
      const ws = m.park[p];
      var label = laneLabel(ws.name);
      if (label === null && Object.prototype.hasOwnProperty.call(foreign, ws.name) && typeof foreign[ws.name] === "string")
        label = foreign[ws.name];
      if (label === null)
        label = anchorLabel(ws.name);
      wsInfo[ws.id] = ({ "desk": label === null ? "" : label, "idx": ws.idx });
    }
    var rows = [];
    const wins = CompositorService.windows;
    for (var i = 0; i < wins.count; i++) {
      const win = wins.get(i);
      const info = wsInfo[win.workspaceId];
      if (info === undefined)
        continue;
      var icon = win.appId;
      const appEntry = ThemeIcons.findAppEntry(win.appId);
      if (appEntry && appEntry.icon)
        icon = appEntry.icon;
      rows.push({
                  "id": win.id,
                  "title": win.title || win.appId || "",
                  "appId": win.appId || "",
                  "icon": icon || "application-x-executable",
                  "desk": info.desk,
                  "wsIdx": info.idx
                });
    }
    return rows;
  }

  // The walk: anchor first, then every MRU-ranked live window, then the rest in
  // strip order (desktop position, lane idx, id). The map's LAYOUT is always strip
  // order; this list is only the order the highlight travels.
  function qsFreezeWalk(anchorId) {
    var rows = qsWindowRows();
    var pos = ({});
    for (var d = 0; d < desktops.length; d++)
      pos[desktops[d].label] = d;
    rows.sort((a, b) => {
      const pa = pos[a.desk] !== undefined ? pos[a.desk] : 999;
      const pb = pos[b.desk] !== undefined ? pos[b.desk] : 999;
      if (pa !== pb)
        return pa - pb;
      if (a.wsIdx !== b.wsIdx)
        return a.wsIdx - b.wsIdx;
      return a.id - b.id;
    });
    var byId = ({});
    for (var i = 0; i < rows.length; i++)
      byId[rows[i].id] = rows[i];
    var walk = [];
    if (anchorId !== -1 && byId[anchorId] !== undefined) {
      walk.push(byId[anchorId]);
      delete byId[anchorId];
    }
    for (var mi = 0; mi < mruIds.length; mi++) {
      if (byId[mruIds[mi]] !== undefined) {
        walk.push(byId[mruIds[mi]]);
        delete byId[mruIds[mi]];
      }
    }
    for (var s = 0; s < rows.length; s++) {
      if (byId[rows[s].id] !== undefined)
        walk.push(rows[s]);
    }
    return walk;
  }

  // Verb entry: first call starts a session (flip or map), later calls step it.
  function quickSwitch(dir) {
    if (CompositorService.overviewActive || root.editOpen)
      return; // those surfaces own the keyboard; contending grabs help nobody
    const now = Date.now();
    if (qsActive) {
      qsSawEvent = true;
      const burst = (now - qsLastCallMs) < qsBurstGap;
      qsLastCallMs = now;
      if (!qsMapVisible)
        qsShowMap();
      if (burst && (now - qsLastAppliedMs) < qsBurstApply) {
        qsPoke();
        return;
      }
      qsLastAppliedMs = now;
      qsStep(dir);
      return;
    }
    // Fresh model reads for the walk; async, so they help the map and the next
    // session rather than this flip - the flip's correctness rides the event
    // stream and its reconnect layer (deviation from the plan's per-press
    // one-shot, recorded in the subsystem doc).
    Niri.refreshWorkspaces();
    Niri.refreshWindows();
    const focused = CompositorService.getFocusedWindow();
    qsAnchorId = focused ? focused.id : -1;
    const walk = qsFreezeWalk(qsAnchorId);
    if (walk.length < 2)
      return; // nowhere to go; a 1-window map is noise
    qsWalk = walk;
    qsLastCallMs = now;
    qsLastAppliedMs = now;
    qsSawEvent = false;
    qsActive = true; // before any dispatch: gates updateMru
    var flipIdx = -1;
    if (dir > 0) {
      for (var i = 0; i < walk.length; i++) {
        if (walk[i].id !== qsAnchorId && mruIds.indexOf(walk[i].id) !== -1) {
          flipIdx = i;
          break;
        }
      }
    }
    if (flipIdx !== -1) {
      // The tap path: flip now, show nothing unless the session outlives the delay.
      qsIndex = flipIdx;
      focusWindowAnywhere(walk[flipIdx].id);
      qsShowTimer.restart();
    } else {
      // No recency to flip on (fresh shell), or an explicitly backward entry:
      // never a blind hop - open the map at once.
      qsIndex = dir < 0 ? walk.length - 1 : 1;
      qsShowMap();
    }
    qsPoke();
  }

  function qsStep(dir) {
    if (qsWalk.length === 0)
      return;
    qsIndex = (qsIndex + (dir < 0 ? qsWalk.length - 1 : 1)) % qsWalk.length;
    qsPoke();
  }

  // Arrow/Tab keys arriving at the grab: same step, with Qt's own isAutoRepeat
  // standing in for the burst heuristic.
  function qsKeyStep(dir, isRepeat) {
    qsSawEvent = true;
    if (!qsMapVisible)
      qsShowMap();
    const now = Date.now();
    if (isRepeat && (now - qsLastAppliedMs) < qsBurstApply) {
      qsPoke();
      return;
    }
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

  // Group the frozen walk for the map: desktops in strip order (empty ones too -
  // the map is the strip, not a search result), a trailing "elsewhere" group for
  // rows whose workspace resolved to no desktop.
  function qsShowMap() {
    var groups = [];
    var byLabel = ({});
    for (var d = 0; d < desktops.length; d++) {
      const g = ({
                   "label": desktops[d].label,
                   "title": displayLabel(desktops[d]),
                   "active": desktops[d].label === activeDeskLabel,
                   "wins": []
                 });
      groups.push(g);
      byLabel[desktops[d].label] = g;
    }
    var stray = ({ "label": "", "title": "elsewhere", "active": false, "wins": [] });
    for (var i = 0; i < qsWalk.length; i++) {
      const row = qsWalk[i];
      if (byLabel[row.desk] !== undefined)
        byLabel[row.desk].wins.push(row);
      else
        stray.wins.push(row);
    }
    // Cards draw in strip order within a desktop regardless of walk rank.
    for (var s = 0; s < groups.length; s++)
      groups[s].wins.sort((a, b) => a.wsIdx !== b.wsIdx ? a.wsIdx - b.wsIdx : a.id - b.id);
    if (stray.wins.length > 0)
      groups.push(stray);
    qsMapDesks = groups;
    qsMapVisible = true;
  }

  function qsPoke() {
    qsIdleTimer.interval = qsSawEvent ? qsIdleClose : qsGhostClose;
    qsIdleTimer.restart();
  }

  function qsCommit() {
    if (!qsActive)
      return;
    const target = qsWalk[qsIndex];
    qsClose();
    if (target !== undefined) {
      // Record the destination even when it is already focused (the tap already
      // flipped, so no focus-change event will fire to do it for us).
      mruIds = [target.id].concat(mruIds.filter(i => i !== target.id)).slice(0, 50);
      focusWindowAnywhere(target.id);
    }
  }

  function qsCancel() {
    if (!qsActive)
      return;
    const anchor = qsAnchorId;
    qsClose();
    if (anchor !== -1)
      focusWindowAnywhere(anchor);
  }

  function qsClose() {
    qsActive = false;
    qsMapVisible = false;
    qsShowTimer.stop();
    qsIdleTimer.stop();
  }

  Timer {
    id: qsShowTimer
    interval: root.qsShowDelay
    repeat: false
    onTriggered: {
      if (root.qsActive && !root.qsMapVisible)
        root.qsShowMap();
    }
  }

  // The failsafe: commit wherever the selection sits. For a ghost session (the
  // release beat the grab; nothing was ever pressed again) the selection is the
  // flip target, already focused - the commit is a no-op and the map, if it ever
  // rendered, dies quietly.
  Timer {
    id: qsIdleTimer
    interval: root.qsGhostClose
    repeat: false
    onTriggered: root.qsCommit()
  }

  // macOS Cmd+` equivalent, desktop-scoped: focus the focused app's next window on the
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

    function switchTo(desktop: string): void {
      root.switchToIndex(parseInt(desktop, 10) - 1);
    }

    function next(): void {
      root.step(1);
    }

    function prev(): void {
      root.step(-1);
    }

    function moveWindowTo(desktop: string): void {
      root.moveWindowToIndex(parseInt(desktop, 10) - 1);
    }

    function addDesktop(): void {
      root.addDesktop();
    }

    function renameDesktop(desktop: string, name: string): void {
      // ipcText: a multi-word name arrives split by the transport unless the
      // caller URI-encodes it; plain single-word callers pass through unchanged.
      if (parseInt(desktop, 10) - 1 >= 0 && parseInt(desktop, 10) - 1 < root.desktops.length)
        root.renameDesktop(root.desktops[parseInt(desktop, 10) - 1].label, root.ipcText(name));
    }

    function removeDesktop(desktop: string): void {
      if (parseInt(desktop, 10) - 1 >= 0 && parseInt(desktop, 10) - 1 < root.desktops.length)
        root.removeDesktop(root.desktops[parseInt(desktop, 10) - 1].label);
    }

    // Manager verbs (the Workspace Layout window / wslayout CLI). Unlike the
    // keybind verbs these RETURN a status string, because their caller is a
    // program that can report a refusal; see the manager-verbs section.
    function moveDesktop(from: string, to: string): string {
      return root.moveDesktop(from, to);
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

    // Background create for the manager's "+ New desktop": kind "" for empty,
    // "window" to seed with a dropped window, "lane" to adopt a dropped workspace.
    function createDesktop(kind: string, ref: string): string {
      return root.createDesktop(kind, ref);
    }

    // Close every window on a named workspace, wherever it lives; on an already
    // empty one, remove it. The manager's per-workspace close.
    function closeWorkspace(name: string): string {
      return root.closeWorkspace(name);
    }

    function closeDesktop(desktop: string): void {
      if (parseInt(desktop, 10) - 1 >= 0 && parseInt(desktop, 10) - 1 < root.desktops.length)
        root.closeDesktop(root.desktops[parseInt(desktop, 10) - 1].label);
    }

    // Mod+Alt+Q, the opposite of Mod+Alt+N: closeDesktop aimed at the desktop you are
    // on, behind the double-press confirmation (first press arms and toasts, the same
    // chord again within the window sweeps). The close sweep already handles the
    // active case (switches to the neighbour first, keeps the last desktop standing,
    // just emptied).
    function closeCurrent(): void {
      root.closeCurrent();
    }

    // Mod+Alt+R. renameAt is the same thing aimed at a desktop you are not on.
    function renameCurrent(): void {
      root.startCurrentDesktopRename();
    }

    // Mod+Tab / Mod+Shift+Tab: the quick switcher. The first call flips (or opens
    // the map when there is no recency to flip on); calls while a session is
    // alive step it. Semantics live in the quick-switcher section.
    function quickSwitch(): void {
      root.quickSwitch(1);
    }

    function quickSwitchBack(): void {
      root.quickSwitch(-1);
    }

    // Passive probe for verifying the session without synthetic input (the house
    // rule): current session state and the walk's ids, JSON.
    function quickState(): string {
      return JSON.stringify({
                              "active": root.qsActive,
                              "map": root.qsMapVisible,
                              "anchor": root.qsAnchorId,
                              "index": root.qsIndex,
                              "walk": root.qsWalk.map(w => w.id),
                              "mru": root.mruIds.slice(0, 8)
                            });
    }

    function renameAt(desktop: string): void {
      const i = parseInt(desktop, 10) - 1;
      if (i >= 0 && i < root.desktops.length)
        root.startRename(root.desktops[i].label, CompositorService.overviewActive ? "strip" : "bar");
    }

    // Rename a LANE (a real-strip workspace) by its niri idx. Called by the patched
    // stock Workspace widget's context-menu item (noctalia-lane-rename/); see the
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
    // those walk desktops, these walk the focused app's windows within one.
    function cycleSameApp(): void {
      root.cycleSameApp(1);
    }

    function cycleSameAppBack(): void {
      root.cycleSameApp(-1);
    }

    // Window switcher chords (Alt+Tab, Alt+Shift+Tab, Hyper+Tab): open the launcher
    // in the given mode ("win" every desktop, "dwin" this one), or STEP the selection
    // when already open in that mode - the step is what makes the chord
    // hold-to-cycle. The session semantics live in switcherChord.
    function windowSwitcher(mode: string): void {
      root.switcherChord(mode === "dwin" ? "dwin" : "win", 1);
    }

    function windowSwitcherBack(mode: string): void {
      root.switcherChord(mode === "dwin" ? "dwin" : "win", -1);
    }

    // Mod+Alt+Space / Mod+Ctrl+Space: the same lists as static browsable menus, no
    // release-commit.
    function windowMenu(mode: string): void {
      root.windowMenu(mode === "dwin" ? "dwin" : "win");
    }

    // Verification surface: the live launcher-session state as JSON, for scripted
    // testing of the switcher (which is otherwise only observable through focus
    // changes on a moving desktop). Reads the first open launcher across screens.
    function switcherState(): string {
      const screens = Quickshell.screens;
      for (var s = 0; s < screens.length; s++) {
        if (!PanelService.isLauncherOpen(screens[s]))
          continue;
        const c = root.launcherCore(screens[s]);
        if (c === null)
          continue;
        var rows = [];
        for (var r = 0; r < c.results.length; r++)
          rows.push(c.results[r].windowId !== undefined ? c.results[r].windowId : null);
        return JSON.stringify({
                                "open": true,
                                "searchText": String(c.searchText),
                                "selectedIndex": c.selectedIndex,
                                "cycleSession": c.cycleSession === true,
                                "anchor": root.switcherAnchorId,
                                "sessionDir": root.switcherSessionDir,
                                "tapPending": root.switcherTapPending,
                                "rows": rows
                              });
      }
      return JSON.stringify({ "open": false, "anchor": root.switcherAnchorId, "sessionDir": root.switcherSessionDir });
    }
  }

  // ---------- window switcher: hold-to-cycle launcher sessions ----------

  // The launcher core driving this screen's launcher, wherever it lives (SmartPanel
  // or the overlay layer).
  function launcherCore(screen) {
    if (Settings.data.appLauncher.overviewLayer)
      return PanelService.overlayLauncherCore;
    const panel = PanelService.getPanel("launcherPanel", screen);
    return panel ? panel.launcherCoreRef : null;
  }

  // First press opens the launcher prefilled (">win " / ">dwin ") with the cycle
  // armed from the start: releasing Alt commits the selection with no Enter
  // (LauncherCore.cycleSession, switcher-cycle/launcher-cycle-session.patch), so a
  // quick tap-and-release jumps straight to the preselected neighbor - classic
  // Alt+Tab. (Arming from the first press matters: waiting for a held STEP leaves a
  // tap sitting in a menu. The patch's prose still describes the waiting variant and
  // can catch up on the next noctalia rebuild.) The menu opens with animations
  // suppressed (openWithoutAnimation) and laid out as a wheel in the chord's
  // direction; pressing the chord again while held steps the selection down it, the
  // opposite chord reverses the wheel in place (the highlight never travels up),
  // typing filters with the session still armed, and
  // Escape cancels. A tap faster than the launcher's keyboard grab loses
  // the Alt release and the menu stays open - the pre-change behavior, not a
  // lockup. The refresh pair feeds the central model fresh state at open because
  // the event stream may be dead (see the liveness poll above); the switcher's list
  // and preselect both read that model. Guarded so a stock LauncherCore (patch not
  // built yet) degrades to stepping without the release-commit rather than
  // throwing.
  function switcherChord(mode, dir) {
    // The session screen directly, NOT pluginApi.withCurrentScreen: that helper asks
    // the compositor model for the focused screen (null or stale whenever the menu
    // itself holds the keyboard, or the event stream is dead) and silently DROPS
    // calls while a previous detection is pending - observed live as lost steps and
    // the menu re-opening on another screen, which dismissed the session. Every
    // single-instance surface of this plugin is pinned to sessionScreen already.
    const screen = root.sessionScreen;
    if (screen === null)
      return;
    const match = mode === "dwin" ? ">dwin" : ">win";
    const core = launcherCore(screen);
    root.lastSwitcherDir = dir;
    if (PanelService.isLauncherOpen(screen) && core !== null) {
      if (String(core.searchText).startsWith(match)) {
        // A step is the user taking over: stand the preselect enforcement down, and
        // a self-commit is deliberate from here on.
        root.preselState = null;
        root.switcherTapPending = false;
        if (core.cycleSession !== undefined)
          core.cycleSession = true;
        // The highlight only ever travels DOWN. A step in the session's own
        // direction is a plain next; the OPPOSITE chord reverses the wheel in place
        // instead of retreating upward - it re-anchors at the current selection,
        // flips the layout, and the row below the top is the window you just came
        // from. Spinning the wheel the other way, not walking backward up a list.
        if (dir * root.switcherSessionDir > 0) {
          core.selectNextWrapped();
        } else {
          const cur = core.results[core.selectedIndex];
          if (cur !== undefined && cur.windowId !== undefined)
            root.switcherAnchorId = cur.windowId;
          root.switcherSessionDir = dir < 0 ? -1 : 1;
          core.updateResults();
          core.selectedIndex = core.results.length > 1 ? 1 : 0;
          root.preselState = ({ "screen": screen, "match": match, "dir": dir, "ticks": 0 });
          preselTimer.restart();
        }
      } else {
        // A chord into an open launcher converts it into a fresh switcher session,
        // same as opening one. No anchor probe: the launcher already holds the
        // keyboard, so niri has nothing to report - the last known anchor stands.
        root.switcherSessionDir = dir < 0 ? -1 : 1;
        PanelService.setLauncherSearchText(screen, match + " ");
        if (core.cycleSession !== undefined)
          core.cycleSession = true;
        root.switcherTapPending = true;
        root.preselState = ({ "screen": screen, "match": match, "dir": dir, "ticks": 0 });
        preselTimer.restart();
      }
      return;
    }
    root.switcherSessionDir = dir < 0 ? -1 : 1;
    Niri.refreshWorkspaces();
    Niri.refreshWindows();
    root.withFreshAnchor(() => {
                           root.openWithoutAnimation();
                           PanelService.openLauncherWithSearch(screen, match + " ");
                           const opened = core !== null ? core : launcherCore(screen);
                           if (opened !== null && opened.cycleSession !== undefined)
                             opened.cycleSession = true;
                           root.switcherTapPending = true;
                           root.preselState = ({ "screen": screen, "match": match, "dir": dir, "ticks": 0 });
                           preselTimer.restart();
                         });
  }

  // Static window menus (Mod+Alt+Space every desktop, Mod+Ctrl+Space this one): the
  // same provider list as the chords, opened as a plain browsable menu. No cycle
  // session, so nothing commits on a modifier release - arrow through, Enter,
  // Escape, or type to filter, and the chord again closes it. The list still leads
  // with the focused window in forward order, so Down from rest is "next window".
  function windowMenu(mode) {
    // sessionScreen directly, same reasoning as switcherChord.
    const screen = root.sessionScreen;
    if (screen === null)
      return;
    const match = mode === "dwin" ? ">dwin" : ">win";
    root.lastSwitcherDir = 1;
    root.switcherSessionDir = 1;
    root.switcherTapPending = false;
    root.preselState = null;
    const core = launcherCore(screen);
    if (PanelService.isLauncherOpen(screen) && core !== null) {
      if (String(core.searchText).startsWith(match)) {
        // The instant path, not close(): see openWithoutAnimation.
        if (core.closeImmediately !== undefined)
          core.closeImmediately();
        else
          core.close();
      } else {
        // Launcher already holds the keyboard: the last known anchor stands (see
        // the chord's branch).
        PanelService.setLauncherSearchText(screen, match + " ");
        if (core.cycleSession !== undefined)
          core.cycleSession = false;
      }
      return;
    }
    Niri.refreshWorkspaces();
    Niri.refreshWindows();
    root.withFreshAnchor(() => {
                           root.openWithoutAnimation();
                           PanelService.openLauncherWithSearch(screen, match + " ");
                           const opened = core !== null ? core : launcherCore(screen);
                           if (opened !== null && opened.cycleSession !== undefined)
                             opened.cycleSession = false;
                         });
  }

  // The session's fixed point. While the menu is open niri reports NO focused window
  // (the launcher holds the keyboard), so anything read from getFocusedWindow()
  // mid-session goes null or stale - the wheel rotation, the preselect and the
  // redirect all wobbled off it live (observed 2026-08-19: a backward tap committed
  // the forward neighbor). Captured ONCE at chord/menu entry and never re-read for
  // the rest of the session.
  //
  // Captured FRESH, not from the model: the same dead-event-stream failure that hit
  // the app cycle also fed this a stale focus (anchor 68 with 80 focused, observed
  // via switcherState), so the entry points hop through a one-shot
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

  // Direction of the last switcher chord, and whether the session is still inside its
  // tap window: opened (or converted) by a chord, no step, no typing, preselect still
  // enforcing. DesktopWindowsProvider reads both to redirect a row-0 self-commit to
  // the intended neighbor when a fast tap's Alt release beats the preselect - see its
  // createActivateHandler. switcherSessionDir is the direction the CURRENT session's
  // list is laid out in (the provider reads lastSwitcherDir at open): the step mapping
  // above and the wheel layout both key off it.
  property int lastSwitcherDir: 1
  property int switcherSessionDir: 1
  property bool switcherTapPending: false

  // On open the selection starts one row past the focused window - and because the
  // provider lays the bare list out in the session's direction (a wheel: row 0 is the
  // focused window, deeper rows are further along the chord's direction), that target
  // is row 1 for BOTH chords. No jump to the bottom of the list for the backward one.
  // Starting on row 0 itself would spend the first step going nowhere. A short
  // enforcing timer rather than one callLater: the
  // launcher's own onOpened schedules an updateResults that resets selectedIndex to 0
  // AFTER any single deferred write (observed live), so the preselect re-applies for
  // the whole at-rest session and stands down the moment it is touched - a step
  // (switcherChord clears preselState directly), typing (the search text leaves the
  // bare prefix), or the user moving the selection themselves (arrows work from the
  // first instant).
  property var preselState: null

  Timer {
    id: preselTimer
    interval: 60
    repeat: true
    onTriggered: {
      const st = root.preselState;
      if (st === null) {
        preselTimer.stop();
        return;
      }
      const c = root.launcherCore(st.screen);
      // cycleSession stopped meaning "user stepped" when arming moved to open: the
      // step now clears preselState in switcherChord, and typing still stands the
      // enforcement down through the searchText check.
      const done = c === null
          || String(c.searchText) !== st.match + " ";
      if (done) {
        root.switcherTapPending = false;
        root.preselState = null;
        preselTimer.stop();
        return;
      }
      // The redirect window expires on a clock, but enforcement does NOT: a results
      // rebuild (the entry refresh landing, a window closing) resets the selection to
      // 0 whenever it happens, and with a wall-clock cutoff a rebuild after the
      // cutoff left the session sitting on row 0 (observed live: a 600ms-held chord
      // showed selectedIndex 0). Enforcement runs until the session ends or the user
      // touches it - a step, typing, or moving the selection themselves.
      if (++st.ticks > 6)
        root.switcherTapPending = false;
      // Belt for the open-branch arming: the core can be null until the panel exists.
      if (c.cycleSession !== undefined && !c.cycleSession)
        c.cycleSession = true;
      if (c.results.length === 0)
        return;
      // The user moving the selection stands enforcement down; a reset to 0 is the
      // launcher's own updateResults and gets re-applied over.
      if (st.applied !== undefined && c.selectedIndex !== st.applied && c.selectedIndex !== 0) {
        root.switcherTapPending = false;
        root.preselState = null;
        preselTimer.stop();
        return;
      }
      // The session anchor, not live focus: niri reports no focused window while the
      // menu is open, so a live read here flips to null mid-session.
      var idx = -1;
      if (root.switcherAnchorId !== -1) {
        for (var i = 0; i < c.results.length; i++) {
          if (c.results[i].windowId === root.switcherAnchorId) {
            idx = i;
            break;
          }
        }
      }
      const n = c.results.length;
      // Wheel layout: the row after the anchor is the target in either direction.
      c.selectedIndex = idx === -1 ? 0 : (idx + 1) % n;
      st.applied = c.selectedIndex;
    }
  }

  // Focus a window wherever it lives. Visible workspace: a plain focus. Parked
  // workspace: resolve the window's desktop, switch there, and focus once the switch
  // settles - a bare focus-window on a parked window drops keyboard focus onto the
  // invisible parking output, where the focus watchdog yanks it straight back, which
  // reads as "choosing a hidden window does nothing".
  property int pendingFocusWindowId: -1

  function focusWindowAnywhere(id) {
    const wins = CompositorService.windows;
    var wsId = -1;
    for (var i = 0; i < wins.count; i++) {
      if (wins.get(i).id === id)
        wsId = wins.get(i).workspaceId;
    }
    if (wsId === -1)
      return;
    const m = readModel();
    var parked = null;
    for (var p = 0; p < m.park.length; p++) {
      if (m.park[p].id === wsId)
        parked = m.park[p];
    }
    if (parked === null) {
      Niri.dispatch(["focus-window", "--id", String(id)]);
      return;
    }
    const foreign = cfg().foreignMembers || ({});
    var label = laneLabel(parked.name);
    if (label === null && foreign[parked.name] !== undefined)
      label = foreign[parked.name];
    if (label === null)
      label = anchorLabel(parked.name);
    if (label !== null) {
      for (var d = 0; d < desktops.length; d++) {
        if (desktops[d].label === label) {
          pendingFocusWindowId = id;
          switchToIndex(d);
          return;
        }
      }
    }
    Niri.dispatch(["focus-window", "--id", String(id)]);
  }

  // Anchors keep immutable internal labels ("1", "2", ...): niri recreates declared
  // workspaces by their configured name, so renaming is purely presentational, stored
  // in plugin settings and applied everywhere the desktop is shown.
  // The name the user typed, "" when they never typed one. Separate from displayName
  // because the two callers want opposite things from an unnamed desktop: prose wants
  // the "Desktop N" stand-in, the pills and the rename editor want the empty string.
  function customName(label) {
    const names = cfg().displayNames || ({});
    return names[label] !== undefined ? String(names[label]) : "";
  }

  // Prose: toasts and anywhere a desktop is named in a sentence, where the index has to
  // be part of the name for it to identify anything.
  function displayName(label) {
    const custom = customName(label);
    if (custom !== "")
      return custom;
    return /^\d+$/.test(label) ? defaultDeskName + " " + label : label;
  }

  // What an unnamed desktop is called. A word, not "Desktop N": the index is supplied
  // by the pill format below and by displayName above, so carrying it in the name too
  // would print it twice.
  readonly property string defaultDeskName: "Desktop"

  // Pill text, on the strip and in the bar capsule alike: always "index - name", with
  // the default name standing in until you rename it. The anchor label IS the desktop
  // index, so every desktop leads with the number you press to reach it, the same way
  // the overview lane pills do. No lane count: the pill is an identity, and the number
  // of lanes behind it was a second number competing with the index for what "1" meant.
  function displayLabel(desk) {
    const custom = customName(desk.label);
    return desk.label + " - " + (custom === "" ? defaultDeskName : custom);
  }

  function renameDesktop(label, name) {
    var names = cfg().displayNames || ({});
    const trimmed = String(name).trim();
    if (trimmed === "")
      delete names[label]; // back to the default "Desktop N"
    else
      names[label] = trimmed;
    persist("displayNames", names);
    reconcileSoon();
  }

  // Create a desktop at runtime and switch straight to it (creating silently in the
  // background reads as a no-op). One batch: the real strip's spare becomes the new
  // anchor, the current desktop's lanes get named and parked, the anchor parks too,
  // and focus lands on the fresh empty strip. Remembered in settings so the reconciler
  // recreates the anchor after a niri restart (runtime-named workspaces do not survive
  // one, unlike the config.kdl-declared anchors).
  function addDesktop() {
    const m = readModel();
    if (!m.parkExists || runnerBusy || switching || m.real.length === 0)
      return;
    const spare = m.real[m.real.length - 1];
    if (!isSpare(m.real, spare))
      return;
    const labels = allLabels(m);
    // Mint max+1, never lowest-free: a new desktop always lands at the END of the
    // strip. Lowest-free filled the gap a removal left, inserting the new desktop
    // mid-strip — and because it read only the model, WHICH number it minted depended
    // on how stale that snapshot was. The pool is the union of what the compositor
    // shows (minus tombstoned names on their way out) and what settings record, so
    // neither side's staleness can pick the label. With removeDesktop keeping labels
    // contiguous the two mints agree in the steady state.
    var maxL = 0;
    const pool = labels.filter(l => !Object.prototype.hasOwnProperty.call(removalTombstones, l)).concat(cfg().dynamicDesktops || []);
    for (var mi = 0; mi < pool.length; mi++) {
      if (/^\d+$/.test(pool[mi]) && parseInt(pool[mi], 10) > maxL)
        maxL = parseInt(pool[mi], 10);
    }
    // 9-desktop ceiling: the Mod+Alt digit chords address 1-9, and a desktop no key
    // can reach is a trap. The strip's + pill dims at the same bound.
    if (maxL >= 9)
      return;
    const label = String(maxL + 1);
    const active = activeLabel(m, labels);

    pendingNames = [];
    var cmds = [];
    cmds.push(["set-workspace-name", anchorPrefix + label, "--workspace", String(spare.idx)]);
    // niri spawns a fresh spare right below the newly named anchor; focus it up front
    // so focus never visits the parking output during the parks below (niri warps the
    // pointer on monitor-focus changes).
    cmds.push(["focus-workspace", String(spare.idx + 1)]);

    // Same leave-the-desktop routine as switching to an empty target: name every lane
    // first (index references stay valid while nothing moves), then park them.
    var curLanes = [];
    for (var c = 0; c < m.real.length; c++) {
      var lane = m.real[c];
      if (isSpare(m.real, lane) || anchorLabel(lane.name) !== null)
        continue;
      if (lane.name === "") {
        if (!lane.isOccupied)
          continue;
        lane.name = freshLaneName(m, active);
        cmds.push(["set-workspace-name", lane.name, "--workspace", String(lane.idx)]);
      } else if (laneLabel(lane.name) !== null && !lane.isOccupied && !isScaffold(lane.name)) {
        cmds.push(["unset-workspace-name", lane.name]);
        continue;
      }
      curLanes.push(lane);
    }
    for (var k = 0; k < curLanes.length; k++)
      cmds.push(["move-workspace-to-monitor", "--reference", curLanes[k].name, parkOutput]);
    cmds.push(["move-workspace-to-monitor", "--reference", anchorPrefix + label, parkOutput]);

    switching = true;
    if (!runSerial(cmds)) {
      switching = false;
      return;
    }
    delete removalTombstones[label];
    var dyn = cfg().dynamicDesktops || [];
    if (dyn.indexOf(label) === -1)
      dyn.push(label);
    persist("dynamicDesktops", dyn);
    var lo = cfg().laneOrder || ({});
    lo[active] = curLanes.map(l => l.name);
    persist("laneOrder", lo);
    persist("activeDesktop", label);
    if (!CompositorService.overviewActive) {
      toastName = displayName(label);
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
  property string barEditText: ""
  property int barEditCursor: 0
  property int barEditSelStart: 0
  property int barEditSelEnd: 0

  // Seeded with the typed name, not the display name: on an unnamed desktop the editor
  // now opens empty, the way a lane rename does. Seeding "Desktop 2" there would make
  // committing it verbatim a real rename, and the pill would come back "2 - Desktop 2".
  function startRename(label, source) {
    editLabel = label;
    editSource = source;
    barEditText = customName(label);
    editOpen = true;
  }

  // Right-clicking the bar capsule: always the bar, because that is the surface you
  // clicked.
  function startBarRename() {
    if (activeIndex >= 0)
      startRename(desktops[activeIndex].label, "bar");
  }

  // Keybind entry (Mod+Alt+R): the desktop you are on, edited in the surface you are
  // looking at - the overview strip while the overview is up, the bar capsule
  // otherwise. renameAt makes the same choice for a given index; this is its
  // argument-free sibling, because a keybind has nowhere to get one.
  function startCurrentDesktopRename() {
    if (activeIndex >= 0)
      startRename(desktops[activeIndex].label, CompositorService.overviewActive ? "strip" : "bar");
  }

  function commitBarRename() {
    if (editSource === "lane") {
      // Lanes: an empty commit is a deliberate "clear the name" (the pill reverts to
      // its number), unlike desktops below where empty means cancel: a desktop always
      // needs a display name, a lane does not.
      commitLaneRename();
      editOpen = false;
      return;
    }
    // An empty field on commit means the user cleared it and clicked away: treat as
    // cancel rather than silently deleting the display name (renameDesktop with an
    // empty string reverts to the default, which lost a name once).
    if (editLabel !== "" && barEditText.trim() !== "")
      renameDesktop(editLabel, barEditText);
    editOpen = false;
  }

  function cancelBarRename() {
    editOpen = false;
  }

  // ---------- lane rename (right-click on a stock Workspace pill) ----------
  //
  // Lanes are niri workspaces, and workspace NAMES are this plugin's key space:
  // desk:<label> anchors and desk:<label>·k lanes are plumbing, anything else is a
  // user-facing "foreign" lane name tracked in foreignMembers. So a lane rename must
  // not be a raw `niri msg` from outside: it validates here (a desk:-prefixed name
  // would reclassify the lane and the reconciler would park it on the invisible
  // output; niri rejects duplicates silently) and migrates the name-keyed bookkeeping
  // (foreignMembers, lastFocused, laneOrder) in the same step, BEFORE the niri call,
  // so the reconcile pass the rename triggers already sees a coherent world. Entry:
  // the patched stock Workspace widget (noctalia-lane-rename/) calls startLaneRename
  // below on right-click-menu or double-click, reaching this instance through
  // PluginService; renameLane is the same thing over IPC, for callers outside the
  // shell, and renameCurrentLane is that verb's argument-free sibling for the keybind
  // (Hyper+R), which has no pointer to say which lane it means.
  // The editor reuses the exclusive-grab capture window; the mirror renders
  // INSIDE the patched stock pill itself, so lane rename is in-place exactly like
  // desktop rename.
  readonly property int laneNameMax: 32
  property int laneEditWsId: -1
  property string laneEditWsName: ""
  property var pendingLaneCmd: null
  property int laneCmdTries: 0

  // The trailing spare is not renameable from a pointer: it carries no gesture of its
  // own, and naming it would just stop it being the spare.
  function startLaneRename(idxStr) {
    startLaneRenameOf(idxStr, false);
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
  // nothing: it becomes a real lane of the active desktop and niri mints the next spare
  // below it, exactly the transition a window landing on it causes. An empty lane with
  // a name the user typed is not swept either - the reconciler only culls desk:*·k
  // plumbing names - so a named-but-empty lane stays put, which is the point of naming
  // one before filling it.
  function startCurrentLaneRename() {
    const m = readModel();
    for (var i = 0; i < m.real.length; i++) {
      if (m.real[i].isActive) {
        startLaneRenameOf(String(m.real[i].idx), true);
        return;
      }
    }
  }

  function startLaneRenameOf(idxStr, allowSpare) {
    const idx = parseInt(idxStr, 10);
    if (isNaN(idx))
      return;
    const m = readModel();
    for (var i = 0; i < m.real.length; i++) {
      if (m.real[i].idx === idx && (allowSpare || !isSpare(m.real, m.real[i]))) {
        laneEditWsId = m.real[i].id;
        laneEditWsName = m.real[i].name;
        editLabel = "";
        editSource = "lane";
        // Prefill only a USER name; the desk:* plumbing shapes are not for editing.
        barEditText = (laneLabel(laneEditWsName) === null && anchorLabel(laneEditWsName) === null) ? laneEditWsName : "";
        editOpen = true;
        return;
      }
    }
  }

  function commitLaneRename() {
    const m = readModel();
    var ws = null;
    for (var i = 0; i < m.real.length; i++) {
      if (m.real[i].id === laneEditWsId) {
        ws = m.real[i];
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
      const scan = m.real.concat(m.park);
      for (var d = 0; d < scan.length; d++) {
        if (scan[d].name === name && scan[d].id !== ws.id)
          return; // duplicate: niri would reject it and runSerial swallows errors
      }
    }
    // Membership and memory migrate first: a lane on the real strip belongs to the
    // active desktop, and the old name must stop being a key everywhere.
    const labels = allLabels(m);
    const act = activeLabel(m, labels.length > 0 ? labels : inferredLabels(m));
    const oldName = ws.name;
    var fm = cfg().foreignMembers || ({});
    if (name !== "" && act !== null)
      fm[name] = (oldName !== "" && fm[oldName] !== undefined) ? fm[oldName] : act;
    if (oldName !== "" && fm[oldName] !== undefined)
      delete fm[oldName];
    persist("foreignMembers", fm);
    var lf = cfg().lastFocused || ({});
    for (var k in lf) {
      if (oldName !== "" && lf[k] === oldName)
        lf[k] = name; // a cleared name drops focus memory; heals on the next pass
    }
    persist("lastFocused", lf);
    var lo = cfg().laneOrder || ({});
    for (var k2 in lo) {
      const ix = (lo[k2] || []).indexOf(oldName);
      if (ix !== -1) {
        if (name !== "")
          lo[k2][ix] = name;
        else
          lo[k2].splice(ix, 1);
      }
    }
    persist("laneOrder", lo);
    // The niri side, serialized like every other mutation. Clearing the name of an
    // EMPTY lane makes niri cull it: that is native "empty unnamed lanes evaporate"
    // behavior, not data loss.
    var cmd;
    if (name === "")
      cmd = [["unset-workspace-name", oldName]];
    else if (oldName !== "")
      cmd = [["set-workspace-name", name, "--workspace", oldName]];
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

  // A workspace name under an old-label -> new-label map: "desk:3" -> "desk:2",
  // "desk:3·1" -> "desk:2·1", anything else (foreign names) unchanged.
  function mapWsName(map, name) {
    const a = anchorLabel(name);
    if (a !== null && map[a] !== undefined)
      return anchorPrefix + map[a];
    const l = laneLabel(name);
    if (l !== null && map[l] !== undefined)
      return anchorPrefix + map[l] + name.slice(name.indexOf(laneSep));
    return name;
  }

  // The rename chain for an ordered old-label -> new-label step list: each step
  // renames the anchor and every lane carrying that label, IN STEP ORDER, tracking
  // working names so a lane renamed by one step is found by a later one
  // (moveDesktop's temp hop renames the moved desktop's lanes twice). The scan must
  // be EVERY output: a lane stranded off the real+park strips still owns its name,
  // and a chain that misses it collides on the freed name — the rest of the chain
  // still runs, the temp lingers past its tombstone, and inferredLabels resurrects
  // it as a phantom desktop.
  function relabelCmds(steps, scan) {
    var cmds = [];
    var names = scan.map(w => w.name);
    for (var s = 0; s < steps.length; s++) {
      const from = steps[s].from;
      const to = steps[s].to;
      cmds.push(["set-workspace-name", anchorPrefix + to, "--workspace", anchorPrefix + from]);
      for (var i = 0; i < names.length; i++) {
        if (laneLabel(names[i]) === from) {
          const nn = anchorPrefix + to + names[i].slice(names[i].indexOf(laneSep));
          cmds.push(["set-workspace-name", nn, "--workspace", names[i]]);
          names[i] = nn;
        }
      }
    }
    return cmds;
  }

  // Rewrite every settings structure keyed or valued by desktop label or lane name
  // through an old-label -> new-label map, in one place: a structure missed here is
  // exactly how a renumber corrupts state, because a stale key resurfaces the next
  // time its label is reused. Keys are user-typed names, so every loop guards with
  // hasOwnProperty (the same prototype hazard inferredLabels documents).
  function migrateLabels(map) {
    if (Object.keys(map).length === 0)
      return;
    const ren = l => map[l] !== undefined ? map[l] : l;
    persist("dynamicDesktops", (cfg().dynamicDesktops || []).map(ren));
    const dn0 = cfg().displayNames || ({});
    var dn = ({});
    for (var k1 in dn0) {
      if (Object.prototype.hasOwnProperty.call(dn0, k1))
        dn[ren(k1)] = dn0[k1];
    }
    persist("displayNames", dn);
    // Values here are workspace NAMES (the desktop's last-focused lane), so both the
    // key and the value move.
    const lf0 = cfg().lastFocused || ({});
    var lf = ({});
    for (var k2 in lf0) {
      if (Object.prototype.hasOwnProperty.call(lf0, k2))
        lf[ren(k2)] = mapWsName(map, String(lf0[k2]));
    }
    persist("lastFocused", lf);
    const lo0 = cfg().laneOrder || ({});
    var lo = ({});
    for (var k3 in lo0) {
      if (Object.prototype.hasOwnProperty.call(lo0, k3))
        lo[ren(k3)] = (lo0[k3] || []).map(n => mapWsName(map, String(n)));
    }
    persist("laneOrder", lo);
    const fm0 = cfg().foreignMembers || ({});
    var fm = ({});
    for (var k4 in fm0) {
      if (Object.prototype.hasOwnProperty.call(fm0, k4))
        fm[k4] = ren(String(fm0[k4]));
    }
    persist("foreignMembers", fm);
    // Scaffold marks are keyed by lane name; a mark left on the OLD name hands the
    // renamed lane to the empty-lane culls, silently unmaking a restored shape.
    const sc0 = cfg().scaffold || ({});
    var sc = ({});
    for (var k5 in sc0) {
      if (Object.prototype.hasOwnProperty.call(sc0, k5))
        sc[mapWsName(map, k5)] = true;
    }
    persist("scaffold", sc);
    const ad = cfg().activeDesktop;
    if (ad !== undefined && map[ad] !== undefined)
      persist("activeDesktop", map[ad]);
    // Label-keyed TRANSIENT state moves too: a pending close, an armed quit
    // confirmation, or an open rename editor recorded against the old numbering
    // would otherwise land on whatever desktop inherits the label.
    if (pendingClose !== "" && map[pendingClose] !== undefined)
      pendingClose = map[pendingClose];
    if (confirmCloseKind === "desktop" && map[confirmCloseTarget] !== undefined)
      confirmCloseTarget = map[confirmCloseTarget];
    if (editOpen && editSource !== "lane" && map[editLabel] !== undefined)
      editLabel = map[editLabel];
    // The in-memory strike list is keyed by lane name too; clearing it only ever
    // delays a mark's drop by one pass.
    scaffoldMissed = ({});
  }

  // Remove a desktop. Must be empty, not active, and not the last one standing.
  //
  // "Empty" counts WINDOWS, not lanes: refusal is occupancy only — a window on a
  // lane, or seeded straight onto the anchor. Every empty lane is unnamed in the same
  // batch as the anchor, whoever named it: scaffolding (a pill count of 3 empty lanes
  // must not make a desktop unremovable), and foreign-named lanes too, because
  // removal only ever runs with zero windows on the desktop and an empty user-named
  // lane dies with it. Refusing those was a silent forever-refusal: no sweep culls an
  // empty foreign lane, so the desktop could never be removed and never said so. A
  // named lane outliving its anchor would also be an orphan the reconciler reads as
  // evidence the desktop still exists (inferredLabels), which resurrects it.
  //
  // Then the renumber: every numeric label above the removed one comes down by one —
  // anchor and lanes, in the SAME serial batch, ascending so each target name is
  // freed before it is claimed (the unset frees desk:2, then desk:3 -> desk:2 frees
  // desk:3 for desk:4, and so on). All by name reference, which resolves across
  // outputs, so parked lanes, real-strip lanes, and lanes stranded on any other
  // output rename alike (the sweep and the chain both scan every output; a missed
  // stray outlives the removal and resurrects the desktop).
  // This is what keeps labels exactly 1..N: without it a delete left a gap, the pill
  // numbers above the gap stopped matching the positional digit chords, and the next
  // create filled the gap mid-strip.
  //
  // Returns whether the removal batch was dispatched; the pending-close flow keeps
  // its request armed on false and retries next pass.
  function removeDesktop(label) {
    if (runnerBusy || switching || desktops.length <= 1)
      return false;
    for (var i = 0; i < desktops.length; i++) {
      if (desktops[i].label === label && i === activeIndex)
        return false;
    }
    const rm = readModel();
    var cmds = [["unset-workspace-name", anchorPrefix + label]];
    // One sweep over EVERY output: parked lanes, real-strip strays (an interrupted
    // switch the reconciler has not healed yet), and lanes stranded anywhere else
    // all follow the same rule — occupied refuses, empty goes with the anchor. A
    // lane missed here outlives the removal and resurrects the desktop through
    // inferredLabels.
    const foreignRm = cfg().foreignMembers || ({});
    for (var r = 0; r < rm.all.length; r++) {
      const rw = rm.all[r];
      if (rw.name === "")
        continue;
      if (anchorLabel(rw.name) === label) {
        if (rw.isOccupied)
          return false; // a column seeded straight onto the anchor
        continue; // the unset already leads the batch
      }
      if (laneLabel(rw.name) === label || (Object.prototype.hasOwnProperty.call(foreignRm, rw.name) && foreignRm[rw.name] === label)) {
        if (rw.isOccupied)
          return false;
        cmds.push(["unset-workspace-name", rw.name]);
      }
    }

    const removedN = parseInt(label, 10);
    var shifted = [];
    const allNow = allLabels(rm);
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
    cmds = cmds.concat(relabelCmds(steps, rm.all));

    if (!runSerial(cmds))
      return false;
    cullHoldoff = true;
    // The tombstone names what actually VANISHES from the compositor. With a renumber
    // that is the pre-removal maximum (the removed label is re-occupied at once by
    // its renamed successor, and tombstoning a name that stays present would never
    // clear); only a removal of the top desktop tombstones the label itself.
    removalTombstones[shifted.length > 0 ? String(shifted[shifted.length - 1]) : label] = true;
    // The removed label's own entries go first, THEN the shift: migrating first would
    // land a shifted entry on the removed label's stale one.
    persist("dynamicDesktops", (cfg().dynamicDesktops || []).filter(l => l !== label));
    var names = cfg().displayNames || ({});
    delete names[label];
    persist("displayNames", names);
    var lf = cfg().lastFocused || ({});
    delete lf[label];
    persist("lastFocused", lf);
    var lo = cfg().laneOrder || ({});
    delete lo[label];
    persist("laneOrder", lo);
    // Foreign-named lanes that called this desktop home. Removal only runs on an empty
    // desktop so none of them hold windows, and inferredLabels no longer reads an absent
    // one as proof the desktop exists — but leaving them would still hand the label
    // back its old tenants the next time it is reused, which is not what "remove" means.
    var fm = cfg().foreignMembers || ({});
    var fmDirty = false;
    for (var k in fm) {
      if (fm[k] === label) {
        delete fm[k];
        fmDirty = true;
      }
    }
    if (fmDirty)
      persist("foreignMembers", fm);
    migrateLabels(map);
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

  // Reorder one desktop to a new strip position, renumbering so position stays the
  // label (the invariant the digit chords ride). The rotation is pure renames — no
  // workspace changes output — chained through the temp label "mv": letter-initial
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
      return "refused: a desktop rename is open";
    const m = readModel();
    const labels = allLabels(m);
    const n = labels.length;
    const from = parseInt(fromStr, 10);
    const to = parseInt(toStr, 10);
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
    if (!runSerial(relabelCmds(steps, m.all))) {
      switching = false;
      relabelInFlight = false;
      return "busy";
    }
    cullHoldoff = true;
    // The temp's one-pass shield: a stale post-batch model still showing desk:mv
    // must not be adopted. Clears the moment a model arrives without it.
    removalTombstones["mv"] = true;
    migrateLabels(map);
    return "ok";
  }

  // Reorder the lanes of one desktop. The active desktop's strip is reordered
  // physically — ascending assignment to final positions, because every move
  // renumbers the rest and only final-position order is self-consistent. A hidden
  // desktop's order is settings only: park order is meaningless, and the switch-in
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
    const m = readModel();
    const labels = allLabels(m);
    if (labels.indexOf(desktopLabel) === -1)
      return "refused: no such desktop";
    const active = activeLabel(m, labels);
    const foreign = cfg().foreignMembers || ({});
    var current = [];
    if (desktopLabel === active) {
      for (var i = 0; i < m.real.length; i++) {
        const ws = m.real[i];
        if (isSpare(m.real, ws) || anchorLabel(ws.name) !== null)
          continue;
        if (ws.name === "") {
          // An occupied unnamed lane has no name to reference; the reconciler
          // names it within a pass, and the caller retries.
          if (ws.isOccupied)
            return "refused: an unnamed lane is settling";
          continue;
        }
        current.push(ws.name);
      }
    } else {
      for (var j = 0; j < m.all.length; j++) {
        const wj = m.all[j];
        if (wj.name === "" || anchorLabel(wj.name) !== null)
          continue;
        if (laneLabel(wj.name) === desktopLabel || (Object.prototype.hasOwnProperty.call(foreign, wj.name) && foreign[wj.name] === desktopLabel))
          current.push(wj.name);
      }
    }
    if (JSON.stringify(order.map(o => String(o)).sort()) !== JSON.stringify(current.slice().sort()))
      return "refused: order does not match the desktop's lanes";
    if (desktopLabel === active) {
      if (runnerBusy)
        return "busy";
      var cmds = [];
      for (var k = 0; k < order.length; k++)
        cmds.push(["move-workspace-to-index", "--reference", String(order[k]), String(k + 1)]);
      if (!runSerial(cmds))
        return "busy";
    } else {
      var lo = cfg().laneOrder || ({});
      lo[desktopLabel] = order.map(o => String(o));
      persist("laneOrder", lo);
    }
    return "ok";
  }

  // Move one lane to another desktop. Bookkeeping first — the commitLaneRename
  // ordering: membership and memory migrate before the compositor is asked, so the
  // reconcile pass the batch triggers already sees a coherent world. Plugin-named
  // lanes are renamed into the target's namespace; foreign lanes keep their name
  // and retarget foreignMembers. The lane is located on ANY output and lands on the
  // output its new desktop lives on.
  function moveLane(wsName, targetLabel, positionStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    wsName = ipcText(wsName);
    if (wsName === "")
      return "refused: the lane has no name yet";
    if (anchorLabel(wsName) !== null)
      return "refused: that is a desktop anchor";
    const m = readModel();
    const labels = allLabels(m);
    if (labels.indexOf(targetLabel) === -1)
      return "refused: no such desktop";
    var ws = null;
    for (var i = 0; i < m.all.length; i++) {
      if (m.all[i].name === wsName)
        ws = m.all[i];
    }
    if (ws === null)
      return "refused: no such lane";
    const active = activeLabel(m, labels);
    const foreign = cfg().foreignMembers || ({});
    const ll = laneLabel(wsName);
    const cur = ll !== null ? ll : (Object.prototype.hasOwnProperty.call(foreign, wsName) ? foreign[wsName] : (ws.output === m.realName ? active : null));
    if (cur === targetLabel)
      return "refused: already there";
    const wantOutput = targetLabel === active ? m.realName : parkOutput;
    if (!m.parkExists && wantOutput === parkOutput)
      return "refused: no parking output (soft mode)";
    const pos = parseInt(positionStr, 10);

    pendingNames = [];
    const newName = ll !== null ? freshLaneName(m, targetLabel) : wsName;
    var cmds = [];
    // Parking the lane the user is TYPING on drags focus onto the invisible
    // output. Step off first: a named neighbor by name, else pin resolution to the
    // session output and take the spare by index (the spare has no name, and a
    // bare index resolves on the focused monitor — which is exactly what
    // focus-monitor pins).
    if (ws.isFocused && wantOutput === parkOutput) {
      var stepped = false;
      for (var s2 = 0; s2 < m.real.length; s2++) {
        const cand = m.real[s2];
        if (cand.id !== ws.id && cand.name !== "" && anchorLabel(cand.name) === null) {
          cmds.push(["focus-workspace", cand.name]);
          stepped = true;
          break;
        }
      }
      if (!stepped) {
        const spare2 = m.real[m.real.length - 1];
        if (isSpare(m.real, spare2)) {
          cmds.push(["focus-monitor", m.realName]);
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
    if (wantOutput === m.realName) {
      var count = 0;
      for (var t2 = 0; t2 < m.real.length; t2++) {
        if (!isSpare(m.real, m.real[t2]) && anchorLabel(m.real[t2].name) === null && m.real[t2].id !== ws.id)
          count++;
      }
      const arrive = (!isNaN(pos) && pos >= 1 && pos <= count + 1) ? pos : count + 1;
      cmds.push(["move-workspace-to-index", "--reference", newName, String(arrive)]);
    }

    // Bookkeeping, before dispatch.
    var fm = cfg().foreignMembers || ({});
    if (ll === null)
      fm[wsName] = targetLabel;
    persist("foreignMembers", fm);
    var lf = cfg().lastFocused || ({});
    if (cur !== null && lf[cur] === wsName) {
      // Deleted, not rewritten: the source desktop's focus memory must not point
      // into another desktop. It heals on the next visit.
      delete lf[cur];
      persist("lastFocused", lf);
    }
    var lo = cfg().laneOrder || ({});
    if (cur !== null && lo[cur] !== undefined) {
      const ix = lo[cur].indexOf(wsName);
      if (ix !== -1)
        lo[cur].splice(ix, 1);
    }
    var tlist = (lo[targetLabel] || []).slice();
    const insAt = (!isNaN(pos) && pos >= 1 && pos <= tlist.length + 1) ? pos - 1 : tlist.length;
    tlist.splice(insAt, 0, newName);
    lo[targetLabel] = tlist;
    persist("laneOrder", lo);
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
    if (!ws.isOccupied && laneLabel(newName) !== null) {
      sc[newName] = true;
      scDirty = true;
    }
    if (scDirty)
      persist("scaffold", sc);

    if (cmds.length > 0) {
      // A real-strip departure or arrival is a mini-switch; the settle shield
      // exists for exactly the mid-flight misclassification it causes. Park-side
      // renames run on runnerBusy alone.
      const touchesReal = wantOutput === m.realName || ws.output === m.realName;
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

  // Send a window to a desktop by explicit id — moveWindowToIndex for callers that
  // are not standing on the window. Same destination ladder, plus an active-target
  // branch: seeding the ACTIVE desktop's anchor would hide the window until a
  // switch round-trip, so it lands on a real-strip lane or the verb refuses.
  function sendWindowTo(windowIdStr, desktopLabel) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (desktopLabel === pendingClose)
      return "refused: that desktop is closing";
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
    const labels = allLabels(m);
    if (labels.indexOf(desktopLabel) === -1)
      return "refused: no such desktop";
    const active = activeLabel(m, labels);
    const foreign = cfg().foreignMembers || ({});
    var curDesk = null;
    for (var c = 0; c < m.all.length; c++) {
      if (m.all[c].id === win.workspaceId) {
        const cn = m.all[c].name;
        curDesk = laneLabel(cn) !== null ? laneLabel(cn) : (anchorLabel(cn) !== null ? anchorLabel(cn) : (Object.prototype.hasOwnProperty.call(foreign, cn) ? foreign[cn] : (m.all[c].output === m.realName ? active : null)));
      }
    }
    if (curDesk === desktopLabel)
      return "refused: already there";
    if (curDesk !== null && curDesk === pendingClose)
      return "refused: its desktop is closing";
    const lf = cfg().lastFocused || ({});
    var dest = null;
    if (desktopLabel === active) {
      if (lf[active] !== undefined) {
        for (var a2 = 0; a2 < m.real.length; a2++) {
          if (m.real[a2].name === lf[active])
            dest = lf[active];
        }
      }
      if (dest === null) {
        for (var b2 = 0; b2 < m.real.length; b2++) {
          if (!isSpare(m.real, m.real[b2]) && anchorLabel(m.real[b2].name) === null && m.real[b2].name !== "") {
            dest = m.real[b2].name;
            break;
          }
        }
      }
      if (dest === null)
        return "refused: the active desktop has no named lane yet";
    } else {
      const tLanes = parkedLanesOf(m, desktopLabel);
      if (lf[desktopLabel] !== undefined) {
        for (var v2 = 0; v2 < tLanes.length; v2++) {
          if (tLanes[v2].name === lf[desktopLabel])
            dest = lf[desktopLabel];
        }
      }
      if (dest === null && tLanes.length > 0)
        dest = tLanes[0].name;
      if (dest === null)
        dest = anchorPrefix + desktopLabel;
    }
    if (!runSerial([["move-window-to-workspace", "--window-id", String(wid), "--focus", "false", dest]]))
      return "busy";
    return "ok";
  }

  // Send a window to a FRESH lane of the active desktop (the map's new-lane drop
  // zone). The spare is unnamed, so it can only be addressed by index — and an
  // index resolves on the focused monitor, so when focus sits elsewhere the batch
  // pins it with focus-monitor first (a no-op when the user is already there,
  // which is the drag-in-the-window case). The spare is named into the active
  // desktop and the window moved to that NAME, all in one serial batch, so the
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
    if (m.real.length === 0)
      return "refused: no session strip";
    const spare = m.real[m.real.length - 1];
    if (!isSpare(m.real, spare))
      return "refused: the strip has no spare yet";
    const labels = allLabels(m);
    const active = activeLabel(m, labels);
    if (active === null)
      return "refused: no active desktop";
    pendingNames = [];
    const name = freshLaneName(m, active);
    var cmds = [];
    if (!m.focused || m.focused.output !== m.realName)
      cmds.push(["focus-monitor", m.realName]);
    cmds.push(["set-workspace-name", name, "--workspace", String(spare.idx)]);
    cmds.push(["move-window-to-workspace", "--window-id", String(wid), "--focus", "false", name]);
    if (!runSerial(cmds))
      return "busy";
    return "ok";
  }

  // Create a desktop WITHOUT switching to it — the manager's "+ New desktop" row
  // and its drop target. addDesktop switches because a keybind-created desktop that
  // appears silently reads as a no-op; a manager creating one while organizing is
  // the opposite case, so this names the spare as the anchor, parks it, optionally
  // seeds it with a dropped window (anchor seed, converted at switch-in) or adopts
  // a dropped workspace as its first lane, and leaves the session where it is.
  function createDesktop(kindStr, refStr) {
    const gate = verbGate();
    if (gate !== "")
      return gate;
    if (pendingClose !== "" || pendingCloseLaneId !== -1)
      return "refused: a close is pending";
    const m = readModel();
    if (m.real.length === 0)
      return "refused: no session strip";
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
    if (maxL >= 9)
      return "refused: nine desktops is the ceiling (the digit chords stop at 9)";
    const label = String(maxL + 1);
    const anchor = anchorPrefix + label;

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
      if (anchorLabel(ln) !== null)
        return "refused: that is a desktop anchor";
      for (var si = 0; si < m.all.length; si++) {
        if (m.all[si].name === ln)
          seedWs = m.all[si];
      }
      if (seedWs === null)
        return "refused: no such workspace";
      pendingNames = [];
      seedForeign = laneLabel(ln) === null;
      // freshLaneName even though the label is newly minted: a stray lane of a
      // recycled label stranded on some output would collide, and the scan is
      // what notices.
      seedNewName = seedForeign ? ln : freshLaneName(m, label);
    }

    var cmds = [];
    // The spare is unnamed and only addressable by index, and an index resolves on
    // the focused monitor — pin it when focus sits elsewhere (a no-op otherwise).
    if (!m.focused || m.focused.output !== m.realName)
      cmds.push(["focus-monitor", m.realName]);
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
    delete removalTombstones[label];
    var dyn = cfg().dynamicDesktops || [];
    if (dyn.indexOf(label) === -1)
      dyn.push(label);
    persist("dynamicDesktops", dyn);
    if (kind === "lane") {
      if (seedNewName !== seedWs.name)
        cullHoldoff = true;
      var lo = cfg().laneOrder || ({});
      // The adopted workspace's old membership, if any, lets go of it.
      const oldLl = laneLabel(seedWs.name);
      const foreignBefore = cfg().foreignMembers || ({});
      const oldCur = oldLl !== null ? oldLl : (Object.prototype.hasOwnProperty.call(foreignBefore, seedWs.name) ? foreignBefore[seedWs.name] : null);
      if (oldCur !== null && lo[oldCur] !== undefined) {
        const oix = lo[oldCur].indexOf(seedWs.name);
        if (oix !== -1)
          lo[oldCur].splice(oix, 1);
      }
      lo[label] = [seedNewName];
      persist("laneOrder", lo);
      var fm = cfg().foreignMembers || ({});
      if (seedForeign) {
        fm[seedWs.name] = label;
        persist("foreignMembers", fm);
      }
      var lf = cfg().lastFocused || ({});
      if (oldCur !== null && lf[oldCur] === seedWs.name) {
        delete lf[oldCur];
        persist("lastFocused", lf);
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

  // Close every window on one NAMED workspace, wherever it lives — the manager's
  // per-workspace close. One shot by design: each window is asked once per call
  // (apps with unsaved state get to prompt), the map shows the count fall, and the
  // emptied plugin-named lane evaporates through the ordinary culls. A workspace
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
    if (anchorLabel(name) !== null)
      return "refused: that is a desktop anchor";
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
      if (ws.isActive && ws.output === m.realName) {
        // Step off first, or the unname leaves niri holding a nameless active
        // workspace it will not collect.
        var stepped = false;
        for (var s2 = 0; s2 < m.real.length; s2++) {
          const cand = m.real[s2];
          if (cand.id !== ws.id && cand.name !== "" && anchorLabel(cand.name) === null) {
            cmds2.push(["focus-workspace", cand.name]);
            stepped = true;
            break;
          }
        }
        if (!stepped) {
          const spare2 = m.real[m.real.length - 1];
          if (isSpare(m.real, spare2)) {
            cmds2.push(["focus-monitor", m.realName]);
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
      const ll = laneLabel(name);
      const fm2 = cfg().foreignMembers || ({});
      const cur = ll !== null ? ll : (Object.prototype.hasOwnProperty.call(fm2, name) ? fm2[name] : null);
      if (Object.prototype.hasOwnProperty.call(fm2, name)) {
        delete fm2[name];
        persist("foreignMembers", fm2);
      }
      var lo2 = cfg().laneOrder || ({});
      if (cur !== null && lo2[cur] !== undefined) {
        const ix2 = lo2[cur].indexOf(name);
        if (ix2 !== -1) {
          lo2[cur].splice(ix2, 1);
          persist("laneOrder", lo2);
        }
      }
      var lf2 = cfg().lastFocused || ({});
      if (cur !== null && lf2[cur] === name) {
        delete lf2[cur];
        persist("lastFocused", lf2);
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
  // niri's overview); anchored top-LEFT, under the bar's left-side desktops cluster
  // (not compositor-centered),
  // exclusiveZone 0 so it sits below the bar's reserved band without reserving space
  // itself. Skipped on the parking output. Left-click switches; right-click renames
  // inline (the pill mirrors the exclusive-grab capture editor, same as the bar pill).
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: stripWindow

      required property ShellScreen modelData

      screen: modelData
      visible: CompositorService.overviewActive && root.desktops.length > 0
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

      implicitWidth: capsule.implicitWidth
      implicitHeight: capsule.implicitHeight

      Rectangle {
        id: capsule
        implicitWidth: pillRow.implicitWidth + Style.margin2M
        implicitHeight: pillRow.implicitHeight + Style.margin2S
        radius: Style.radiusL
        color: Color.mSurface
        // No outline, by request (2026-08-19): the pills inside carry the tone
        // language; a ring around the row read as one more box.
        border.width: 0

        Row {
          id: pillRow
          anchors.centerIn: parent
          spacing: Style.marginS

          Repeater {
            model: root.desktops

            delegate: Rectangle {
              id: pill

              required property var modelData
              required property int index

              readonly property bool isActive: index === root.activeIndex
              readonly property bool editing: root.editOpen && root.editSource === "strip" && root.editLabel === modelData.label
              // One hover state for the pill and its close button. The two MouseAreas
              // stack, so the top one steals containsMouse from the one below and the
              // pill would drop its hover color the moment the pointer reached the X.
              readonly property bool hovered: pillMouse.containsMouse || closeMouse.containsMouse
              // Room for the X, taken only while the button is showing, never
              // reserved permanently: the shift is fine once it is eased, and a
              // permanent slot leaves
              // every pill carrying a gap for a button that is not there. A pill only
              // ever grows to the RIGHT, so the pills it pushes move away from the
              // pointer and the one under it keeps its hover.
              readonly property real closeSlot: Math.round(implicitHeight * 0.68)

              // The desktop unit, same as BarWidget.qml's pill: capsule height, label
              // plus marginM either side, never sized off its own text (which comes
              // out taller than the bar pill showing the same desktop).
              // Hugs the typed text, floor being the pill's own height; see BarWidget's
              // note for what the old fixed 140 did.
              implicitWidth: (editing ? Math.max(stripEditRow.implicitWidth + Style.marginS, implicitHeight) : pillLabel.implicitWidth + (hovered ? Style.marginS + closeSlot : 0)) + Style.margin2M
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
              // the BAR's own tone mapping (2026-08-19): capsule tone for a desktop
              // holding windows, the lighter mOutline slate for an empty one, gold for
              // the active one — the strip and the bar are one design.
              color: editing ? Color.mSurface : (isActive ? Color.mPrimary : (hovered ? Color.mHover : (pill.modelData.count > 0 ? Style.capsuleColor : root.vacantTone)))
              border.color: editing ? Color.mPrimary : (pill.modelData.urgent ? Color.mPrimary : "transparent")
              border.width: editing ? 1 : (pill.modelData.urgent ? 2 : 0)

              NText {
                id: pillLabel
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.horizontalCenter
                // Slides left by half the slot as the pill opens, keeping the label
                // centered in what is left rather than under the X. Closed, the offset is
                // zero and the label sits centered in the pill as it always did. Rides the
                // width's easing so the two do not disagree mid-open.
                // Snaps with the pill for the reason above: easing this while the width
                // jumps would leave the label sliding after a pill that already arrived.
                anchors.horizontalCenterOffset: pill.hovered ? -(pill.closeSlot + Style.marginS) / 2 : 0
                visible: !pill.editing
                text: root.displayLabel(pill.modelData)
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
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: mouse => {
                  if (mouse.button === Qt.RightButton) {
                    root.startRename(pill.modelData.label, "strip");
                    return;
                  }
                  if (mouse.button === Qt.MiddleButton) {
                    root.closeDesktop(pill.modelData.label);
                    return;
                  }
                  // Clicking is a decisive pick (macOS Mission Control style): switch and
                  // leave the overview. Keybind switches keep the overview as-is instead.
                  root.switchToIndex(pill.index);
                  Niri.dispatch(["close-overview"]);
                }
              }

              // The pointer path to the middle-click close, which is real but invisible:
              // nothing on the pill says the button exists. Same action, not a second one
              // - closeDesktop asks every window on that desktop to close, and the
              // reconciler removes the desktop once the last one goes. Declared after
              // pillMouse so it sits above it and takes the click instead of switching.
              Rectangle {
                id: closeButton
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                // Same inset as the label's leading margin, so the pill's two ends match.
                anchors.rightMargin: Style.marginM
                width: pill.closeSlot
                height: pill.closeSlot
                radius: width / 2
                visible: !pill.editing && pill.hovered
                color: closeMouse.containsMouse ? Color.mError : "transparent"

                // Drawn, not typed. A text "×" centers its LINE BOX, and the glyph's ink
                // does not sit centered inside that box: measured a device pixel low and a
                // device pixel right of the circle on a 26px button, which is visible at
                // this size. Two crossed bars have no metrics to disagree with - they
                // rotate about their own center, so the cross is exactly concentric with
                // the circle whatever the font does.
                readonly property color markColor: closeMouse.containsMouse ? Color.mOnError : (pill.isActive ? Color.mOnPrimary : Color.mOnHover)
                readonly property real markArm: Math.round(width * 0.46)
                readonly property real markThickness: Math.max(1, Math.round(width * 0.14))

                Rectangle {
                  anchors.centerIn: parent
                  width: closeButton.markArm
                  height: closeButton.markThickness
                  radius: height / 2
                  rotation: 45
                  antialiasing: true
                  color: closeButton.markColor
                }

                Rectangle {
                  anchors.centerIn: parent
                  width: closeButton.markArm
                  height: closeButton.markThickness
                  radius: height / 2
                  rotation: -45
                  antialiasing: true
                  color: closeButton.markColor
                }

                MouseArea {
                  id: closeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.closeDesktop(pill.modelData.label)
                }
              }
            }
          }

          // New-desktop pill: the pointer path to Mod+Alt+N, sitting after the last
          // desktop like an empty slot. Dimmed and inert while the parking output is
          // still settling (addDesktop is a guarded no-op in soft mode) and at the
          // 9-desktop ceiling (the Mod+Alt digit chords only reach 9).
          Rectangle {
            id: plusPill

            readonly property bool usable: root.parkArrived && root.desktops.length < 9

            // The desktop unit, exactly like the pills beside it. Sizing off its own text
            // instead is what left it shorter than every pill in the row - the same bug
            // the desktop pill's own note describes, never carried across to this one.
            implicitWidth: Math.max(implicitHeight, plusLabel.implicitWidth + Style.margin2M)
            implicitHeight: root.desktopUnit(stripWindow.modelData.name)
            radius: Style.radiusL
            opacity: usable ? 1.0 : 0.35
            color: plusMouse.containsMouse && usable ? Color.mHover : Color.mSurfaceVariant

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
                  root.addDesktop();
              }
            }
          }
        }
      }
    }
  }

  // Desktop-switch toast: a small OSD-style pill with the target desktop's name,
  // top-center under the bar, shown briefly after each switch outside the overview
  // (inside it, the switcher strip already tells the story). Switch names only; the
  // quit-chord confirmation lives in notifications, not this pill (quitNotify).
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: toastWindow

      required property ShellScreen modelData

      screen: modelData
      visible: toastRect.opacity > 0.001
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
  // scrolling, so disabling desktops here would strand windows instead of freeing
  // them. parkFailed is the single source of truth for the chip: reconcile clears it
  // if the output shows up after the grace (the unit gates on niri's IPC and can lose
  // that race on a slow start), so a late arrival retracts the notice instead of
  // leaving it contradicting the recovery toast. A shell restart inside a soft-mode
  // session replays the warning once, accepted quirk (the alternative is plumbing
  // systemd unit state into QML).
  // Not a bar widget: Noctalia allows one bar widget per plugin and this plugin's slot
  // is the desktop name pinned left (niri-desktops.nix oneshot), so it floats under
  // the bar's right end instead.
  property bool parkArrived: false
  property bool parkFailed: false

  Timer {
    interval: 8000
    repeat: false
    running: !root.parkArrived
    onTriggered: {
      root.parkFailed = true;
      ToastService.showWarning("Hidden desktops unavailable", "Parking output never came up; running in soft mode. Check the video= cmdline force (niri-desktops.nix).", 8000);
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
        text: "Hidden desktops unavailable (soft mode)"
        pointSize: Style.fontSizeM
        color: Color.mOnSurface
      }
    }
  }

  // Runner-paused chip, the same shape as the soft-mode chip above and stacked under
  // it when both apply. Visible while either stuck signal is at its limit; a workspace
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
  // desktops with the overview staying up. niri has no overview-scoped binds and a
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
  // Two sizes exist in this shell and every pill is one of them: a DESKTOP pill is the
  // bar capsule, a WORKSPACE pill is that capsule times the stock Workspace widget's
  // pillSize. Surfaces sizing themselves from their own text merely look similar,
  // and nudging one never moves the other. All of them take these instead, so a
  // desktop is one size everywhere and
  // a workspace is one size everywhere.
  //
  // pillSize is read out of the Workspace widget's own settings rather than copied, so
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

  // Lanes of the real output in strip order, for the overview labels. Split in three on
  // purpose. laneStrip is IDENTITY ONLY (id, idx, name) and is reassigned just when the
  // set of lanes changes, because the array drives Repeater delegate creation and
  // rebuilding delegates would drop the y animation that makes the labels ride niri's
  // scroll. Everything that changes underneath a stable lane — which one is selected,
  // whether it holds windows — lives in laneActiveIdx and laneFlags, reassigned every
  // pass. Folding those into laneStrip is what froze the selected-lane highlight on
  // whichever lane happened to be selected when the strip was last rebuilt.
  property var laneStrip: []
  property var laneFlags: []
  property int laneActiveIdx: -1
  property string laneSignature: ""
  // Which output these lanes belong to. readModel() only ever describes one real strip,
  // so on a second real monitor the labels stay off rather than drawing this monitor's
  // lanes over that monitor's overview.
  property string laneOutput: ""

  function refreshLaneStrip() {
    const m = readModel();
    laneOutput = m.realName ?? "";
    var lanes = [];
    var flags = [];
    var act = -1;
    for (var i = 0; i < m.real.length; i++) {
      const ws = m.real[i];
      lanes.push({
                   "id": ws.id,
                   "idx": ws.idx,
                   "name": ws.name,
                   "display": laneDisplayName(ws.name)
                 });
      flags.push({
                   "urgent": ws.isUrgent,
                   "occupied": ws.isOccupied
                 });
      if (ws.isActive)
        act = i;
    }
    laneActiveIdx = act;
    laneFlags = flags;
    const sig = lanes.map(l => l.id + ":" + l.idx + ":" + l.display).join("|");
    if (sig !== laneSignature) {
      laneSignature = sig;
      laneStrip = lanes;
    }
  }

  // Kept 1x1 (not fullscreen like the rename capture below) so it never intercepts
  // overview pointer clicks; hidden while a rename is editing so that capture owns
  // the keyboard unambiguously. Tab ignores auto-repeat: holding it steps once, like
  // the digit binds.
  PanelWindow {
    id: overviewKeys

    screen: root.sessionScreen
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

    screen: root.sessionScreen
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
  // corner of every lane niri draws in the overview, styled like the bar's Workspace
  // pills (active = primary, occupied = secondary, empty = the same faded secondary),
  // so the selected lane reads goldenrod and the rest white under the Gunmetal scheme.
  // Right-click renames in place, the same editor and mirror mechanism as the bar pill;
  // middle-click or the hover X closes the lane. Every lane wears its index, the trailing
  // spare included, so the column and the bar's workspace pills spell the strip the same.
  // Geometry: see the overviewZoom block above for niri's layout math and its coupling.
  //
  // Fullscreen surface rather than one small surface per lane: the pills have to slide
  // with the lanes when the selection moves, and animating an Item's y inside one
  // surface is free where animating a layer surface's margins is a reconfigure per
  // frame. The cost is that the surface covers the output, so its input region is
  // masked down to the pills themselves and every other click falls through to the
  // overview untouched. Top layer, like the switcher strip: top-layer surfaces stay
  // visible and clickable over niri's overview. Skipped on the parking output.
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput)

    delegate: PanelWindow {
      id: laneLabels

      required property ShellScreen modelData

      screen: modelData
      visible: CompositorService.overviewActive && modelData.name === root.laneOutput && root.laneStrip.length > 0 && root.laneActiveIdx >= 0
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

      // The workspace unit, and the stock pill's own text ratio on top of it: this label
      // and the bar's workspace pill are the same object in two places, not two things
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
        model: root.laneStrip

        onItemAdded: (i, item) => Qt.callLater(laneLabels.rebuildMask)
        onItemRemoved: (i, item) => Qt.callLater(laneLabels.rebuildMask)

        delegate: Rectangle {
          id: lanePill

          required property var modelData
          required property int index

          // Written out rather than called through a helper: a binding cannot see the
          // properties a function body touches, so laneActiveIdx has to appear here or
          // the pills never move when the selection does.
          readonly property real laneTopY: laneLabels.laneY0 + (index - root.laneActiveIdx) * laneLabels.laneStep
          readonly property bool editing: root.editOpen && root.editSource === "lane" && root.laneEditWsId === modelData.id
          readonly property string labelText: modelData.display === "" ? String(modelData.idx) : String(modelData.idx) + " - " + modelData.display

          // Read off the volatile halves, never off modelData: see laneStrip.
          readonly property bool isActive: index === root.laneActiveIdx
          readonly property bool isUrgent: root.laneFlags[index]?.urgent ?? false
          readonly property bool isOccupied: root.laneFlags[index]?.occupied ?? false

          // niri's trailing spare, tested here exactly as isSpare() tests it on the model
          // side: unnamed, unoccupied, last. It labels itself with its index like every
          // other lane, because that is what the bar's workspace pills show and the two
          // surfaces are meant to read as one thing: the next number IS the next
          // workspace, and clicking it goes there. It wore a "+" for a while, which said
          // the same thing in a second vocabulary the bar does not speak. All that is
          // left of the distinction is the close X, which it does not get because
          // closeLane refuses the spare.
          readonly property bool isSpare: index === root.laneStrip.length - 1 && modelData.name === "" && !isOccupied
          // Hovered covers the close button too, so sliding onto the X does not dismiss
          // the thing under the cursor.
          readonly property bool hovered: laneMouse.containsMouse || laneCloseMouse.containsMouse
          // The desktop pill's close button, at its size, not this pill's proportion of
          // its own smaller unit. The X is one control in two places, so it is one size
          // in both; taking 0.68 of the workspace unit instead made the lane button
          // visibly the smaller sibling (13px against 17px at default density and a 0.75
          // pillSize). Clamped to the pill height, which only bites at pillSize values
          // low enough that the desktop button would otherwise hang out of the pill.
          readonly property real closeSlot: Math.min(Math.round(root.desktopUnit(laneLabels.modelData.name) * 0.68), laneLabels.pillH)

          // Exactly the lanes niri itself draws: it culls any workspace whose rect does
          // not intersect the output. The label is welded to its own lane's top edge, so
          // it also goes when the edge it labels leaves the top of the output - the lane
          // above the selected one is scrolled far enough up that its label is off-screen
          // with it. Pinning that label to the top of the output instead made it read as
          // bar furniture rather than as a label on a workspace.
          //
          // The spare is the other thing niri stops drawing, since hide-spare-lane
          // (desktop/niri/hide-spare-lane/): it is culled from the overview until it is
          // the lane you are standing on, which is what Hyper+N makes it. Labelling a
          // thumbnail that is not there would be the loudest possible way to advertise
          // the workspace the patch exists to hide. Held to the same rule as the
          // compositor's, minus its mid-switch grace: this side cannot see a workspace
          // switch, so the label leaves a beat before the lane does on the way out, which
          // is the quieter order of the two.
          visible: laneTopY < laneLabels.height && laneTopY + laneLabels.laneH > 0 && y + height > 0 && !(isSpare && !isActive)

          x: laneLabels.laneX
          y: laneTopY - laneLabels.pillGap - height
          // Text plus Style.margin2M, floored at a square, so a bare index is a circle
          // and a name stretches it. The token, not stock's 0.6-of-the-height ratio: this
          // pill and the bar's workspace pill are meant to be one object in two places,
          // and the bar's carries margin2M for the same reason both desktop pills do. The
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
          width: Math.max(laneLabels.pillH, (editing ? laneEditRow.implicitWidth : laneLabel.implicitWidth + (hovered && !isSpare ? closeSlot : 0)) + Style.margin2M)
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
          color: {
            if (editing)
              return Color.mSurface;
            if (laneMouse.containsMouse)
              return Color.mHover;
            if (lanePill.isActive)
              return Color.mPrimary;
            if (lanePill.isUrgent)
              return Color.mError;
            if (lanePill.isOccupied)
              return Style.capsuleColor;
            return root.vacantTone;
          }
          border.color: editing ? Color.mPrimary : "transparent"
          border.width: editing ? 1 : 0

          readonly property color contentColor: {
            if (editing)
              return Color.mOnSurface;
            if (laneMouse.containsMouse)
              return Color.mOnHover;
            if (lanePill.isActive)
              return Color.mOnPrimary;
            if (lanePill.isUrgent)
              return Color.mOnError;
            // Both resting tones are dark surfaces now; one white text, same as the bar.
            return Color.mOnSurface;
          }

          // The tone -> primary crossfade as the selection scrolls through the lanes.
          Behavior on color {
            enabled: !Color.isTransitioning
            ColorAnimation {
              duration: Style.animationNormal
              easing.type: Easing.InOutQuad
            }
          }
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

          NText {
            id: laneLabel
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
            // Slides left by half the slot as the pill opens, so the label stays centered
            // in what is left rather than sitting under the X. Rides the same easing as
            // the width, or the two would visibly disagree mid-open.
            anchors.horizontalCenterOffset: (lanePill.hovered && !lanePill.isSpare) ? -lanePill.closeSlot / 2 : 0
            visible: !lanePill.editing

            Behavior on anchors.horizontalCenterOffset {
              NumberAnimation {
                duration: Style.animationFast
                easing.type: Easing.OutQuad
              }
            }
            text: lanePill.labelText
            family: Settings.data.ui.fontFixed
            pointSize: laneLabels.pillFont
            applyUiScale: false
            // No forced capitalisation: the stock bar pill uppercases its labels, which
            // is a no-op on a bare index but throws away the case of a name you typed.
            font.weight: Font.Bold
            color: lanePill.contentColor

            Behavior on color {
              enabled: !Color.isTransitioning
              ColorAnimation {
                duration: Style.animationNormal
                easing.type: Easing.InOutQuad
              }
            }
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
              if (mouse.button === Qt.RightButton) {
                root.startLaneRename(String(lanePill.modelData.idx));
                return;
              }
              // Same gesture as the desktop pills one level up: middle-click closes
              // what the pill labels. The X below is the visible path to it.
              if (mouse.button === Qt.MiddleButton) {
                root.closeLane(String(lanePill.modelData.idx));
                return;
              }
              Niri.dispatch(["focus-workspace", String(lanePill.modelData.idx)]);
            }
          }

          // The pointer path to the middle-click close, mirroring the desktop pill's own
          // close button down to the drawn cross: a text "x" centers its line box rather
          // than its ink, which is visibly off at this size, and two crossed bars rotate
          // about their own center so the mark is concentric with the circle whatever the
          // font does. Declared after laneMouse so it sits above it and takes the click
          // instead of focusing the lane. Never on the spare, which closeLane refuses.
          Rectangle {
            id: laneCloseButton
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Math.round(laneLabels.pillH * 0.15)
            width: lanePill.closeSlot
            height: lanePill.closeSlot
            radius: width / 2
            visible: !lanePill.editing && lanePill.hovered && !lanePill.isSpare
            color: laneCloseMouse.containsMouse ? Color.mError : "transparent"

            readonly property color markColor: laneCloseMouse.containsMouse ? Color.mOnError : lanePill.contentColor
            readonly property real markArm: Math.round(width * 0.46)
            readonly property real markThickness: Math.max(1, Math.round(width * 0.14))

            Rectangle {
              anchors.centerIn: parent
              width: laneCloseButton.markArm
              height: laneCloseButton.markThickness
              radius: height / 2
              rotation: 45
              antialiasing: true
              color: laneCloseButton.markColor
            }

            Rectangle {
              anchors.centerIn: parent
              width: laneCloseButton.markArm
              height: laneCloseButton.markThickness
              radius: height / 2
              rotation: -45
              antialiasing: true
              color: laneCloseButton.markColor
            }

            MouseArea {
              id: laneCloseMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.closeLane(String(lanePill.modelData.idx))
            }
          }
        }
      }
    }
  }

  // Lane rename editor: no card here anymore. The patched stock WorkspacePill
  // (noctalia-lane-rename/workspace-rename-menu.patch) renders the mirror INSIDE
  // the pill being renamed - same in-place treatment as the desktop pills. It reads
  // this plugin's editing state (editOpen/editSource/laneEditWsId + the barEdit*
  // mirror values) via PluginService.loadedPlugins["sc-niri-desktops"].mainInstance; the
  // capture window above still owns the real editor and the keyboard.

  // Quick-switcher keyboard grab: 1x1, transparent, Exclusive for exactly the
  // session's lifetime (the overviewKeys pattern above, same constant-Exclusive
  // commit-ordering caution). niri consumes the chord itself before any surface
  // sees it; what this surface exists to catch is everything a bind cannot: the
  // Super RELEASE (commit), Escape (cancel back to the anchor), Return (commit),
  // arrows (step). Tab/Backtab are handled defensively but normally never arrive
  // (the compositor bind wins). A non-nav key while the map has not rendered
  // means the release beat the grab and someone is already typing at their new
  // window: close instantly so as little as possible is eaten.
  PanelWindow {
    id: quickGrab

    screen: root.sessionScreen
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
        if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R || event.key === Qt.Key_Meta)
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
          root.qsSawEvent = true;
          root.qsPoke();
          return;
        default:
          if (!root.qsMapVisible) {
            root.qsClose();
            return;
          }
          root.qsSawEvent = true;
          root.qsPoke();
        }
      }
    }
  }

  // The quick-switcher map: the desktop strip in bar order, each desktop's windows
  // as icon+title cards under its pill, the highlight walking the session's
  // recency order across the FIXED layout - spatial truth for orientation, recency
  // truth for the walk, which is the whole design (subsystem doc D4). Window
  // PREVIEWS stay blocked at the toolkit level: this Quickshell build's
  // ScreencopyView only captures toplevels via a Hyprland-only protocol and
  // rejects niri's foreign-toplevel handles ("capture source set to non
  // captureable object"), and niri's own ext-image-copy-capture window path is
  // not wired up in noctalia-qs 0.0.12. Revisit cards-into-thumbnails when the
  // toolkit catches up. Clicking a card commits it; clicking anywhere else
  // commits the current selection.
  Variants {
    model: Quickshell.screens.filter(s => s.name !== root.parkOutput && s.name !== root.streamOutput)

    delegate: PanelWindow {
      id: qsWindow

      required property ShellScreen modelData

      screen: modelData
      visible: root.qsMapVisible
      color: "transparent"

      anchors.top: true
      anchors.bottom: true
      anchors.left: true
      anchors.right: true
      exclusionMode: ExclusionMode.Ignore

      WlrLayershell.namespace: "noctalia-niri-desktops-quickmap"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      MouseArea {
        anchors.fill: parent
        onClicked: root.qsCommit()
      }

      Rectangle {
        anchors.centerIn: parent
        implicitWidth: qsStrip.implicitWidth + Style.margin2M * 2
        implicitHeight: qsStrip.implicitHeight + Style.margin2M * 2
        radius: Style.radiusL
        color: Color.mSurface
        border.color: Color.mOutline
        border.width: 1

        Row {
          id: qsStrip
          anchors.centerIn: parent
          spacing: Style.marginM

          Repeater {
            model: root.qsMapDesks

            delegate: Column {
              id: qsDesk

              required property var modelData

              spacing: Style.marginS
              width: 236

              Rectangle {
                width: parent.width
                implicitHeight: qsDeskLabel.implicitHeight + Style.marginS
                radius: Style.radiusM
                color: qsDesk.modelData.active ? Color.mPrimary : Color.mSurfaceVariant

                NText {
                  id: qsDeskLabel
                  anchors.centerIn: parent
                  text: qsDesk.modelData.title
                  pointSize: Style.fontSizeM * 0.8
                  color: qsDesk.modelData.active ? Color.mOnPrimary : Color.mOnSurfaceVariant
                }
              }

              Repeater {
                model: qsDesk.modelData.wins

                delegate: Rectangle {
                  id: qsCard

                  required property var modelData

                  readonly property bool selected: root.qsWalk[root.qsIndex] !== undefined && root.qsWalk[root.qsIndex].id === modelData.id

                  width: 236
                  implicitHeight: qsCardRow.implicitHeight + Style.marginS
                  radius: Style.radiusM
                  color: selected ? Color.mHover : "transparent"
                  border.color: selected ? Color.mPrimary : "transparent"
                  border.width: selected ? 2 : 0

                  Row {
                    id: qsCardRow
                    anchors.verticalCenter: parent.verticalCenter
                    x: Style.marginS
                    spacing: Style.marginS

                    Image {
                      width: 22
                      height: 22
                      anchors.verticalCenter: parent.verticalCenter
                      sourceSize.width: 44
                      sourceSize.height: 44
                      source: "image://icon/" + qsCard.modelData.icon
                      fillMode: Image.PreserveAspectFit
                    }

                    NText {
                      width: 236 - 22 - Style.marginS * 3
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
