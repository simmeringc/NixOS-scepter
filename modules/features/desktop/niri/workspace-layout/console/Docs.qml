// Every explanation this window shows, in one place. The layout carries structure;
// this carries meaning. Same split as the Airlock console: an info dot is one topic
// key at the call site, and the wording stays consistent wherever it is used.
//
// These topics exist because the first cut of this window showed raw internals and was
// unreadable to anyone who had not written it: "desk:1·2" (a plugin anchor name),
// "DP-3" (a connector), "col 1" (a niri scrolling column). Those are now named
// properly in the model, and what remains unfamiliar is explained here rather than
// left to be guessed at.
//
// Each topic carries a title and a body. Blank lines separate paragraphs. No markdown:
// this renders as plain text, so write prose, not source.
//
// TRAP inherited from Airlock/Docs.qml: never put an opening brace in a comment ABOVE
// `pragma Singleton`. Quickshell scans for the pragma naively and stops at the first
// brace, so a brace up here registers the file as an ordinary component instead of a
// singleton, with no error and every binding silently failing.
pragma Singleton
import Quickshell

Singleton {
  id: root

  readonly property var topics: ({
      "app": {
        title: "What this window shows",
        body: "A live picture of how your windows are arranged right now, and a way to save an arrangement and put it back later.\n\nIt is a view, not a second source of truth. Everything here comes from asking niri directly, and the same information is available in a terminal with `wslayout show`. Anything you change here is done by asking niri, exactly as a keybind would.\n\nIt updates itself as you move windows around, so you can leave it open on a second workspace and watch."
      },

      "desktop": {
        title: "Desktops",
        body: "A desktop is a group of workspaces, the way Spaces work on a Mac. Only one desktop is on screen at a time; the rest are parked off-screen until you switch to one.\n\nThis is not a niri feature. It comes from the desktops plugin in the bar, which is why desktops have names and numbers of their own, separate from workspace numbers.\n\nWritten as \"index - name\", like everything else here: \"1 - testero\". The index leads because it is the number you press to get there and the part that is always true; the name is optional, and until you set one the stand-in is just \"Desktop\". That is the same text the bar pill shows, deliberately, since the bar and this window are visible at once.\n\nDouble-click one to rename it. You type the name; the index stays in front of it."
      },

      "workspace": {
        title: "Workspaces",
        body: "A workspace is one scrollable strip of windows on one display. Each desktop holds several.\n\nWritten as \"index - name\", the same as desktops. The index matches the number on the bar pill, so \"2 - scratch\" here is the pill labelled the same way. Until you name one it reads \"2 - Workspace\".\n\nTo rename a workspace, right-click its pill in the bar. It is done there rather than here on purpose: workspace names are the desktops plugin's internal key space, and renaming one has to migrate that plugin's bookkeeping in the same step. Doing it from the outside would quietly corrupt which desktop the workspace belongs to."
      },

      "column": {
        title: "Columns and stacks",
        body: "niri is a scrolling window manager. A workspace is a row of columns that extends off the side of the screen, and you scroll along it rather than tiling into a fixed grid.\n\nEach column holds one window by default. Put more than one in the same column and they stack vertically and share its width; that is what a column showing two or three windows means here.\n\nWidths on screen are real: a column drawn twice as wide as its neighbour is twice as wide on your monitor."
      },

      "display": {
        title: "Which display",
        body: "The monitor a workspace is currently on, by its own name rather than the connector it is plugged into.\n\n\"Off-screen\" means the workspace is parked on a virtual display that is not physically anywhere. That is how inactive desktops are hidden: their workspaces are moved to a virtual output so the real monitor only ever shows the active desktop. Switch to that desktop and they come back.\n\nSaving a layout never captures parked workspaces as something to restore, and restoring never moves a window off-screen."
      },

      "size": {
        title: "The numbers on each window",
        body: "The window's size in logical pixels, width by height, as niri currently has it.\n\nLogical rather than physical: this display runs at a scale factor, so these numbers are smaller than the actual pixel count and are the ones niri works in.\n\nA saved layout records these and asks for them back on restore. They are a request, not a guarantee. A window with a minimum size, or one whose column no longer has room, keeps whatever size it can."
      },

      "presets": {
        title: "Saved layouts",
        body: "A preset records where every window sat: which workspace, which column, the stacking order inside a column, and each window's size. It also records how each window was started, read from the running process at the moment you saved.\n\nRestoring matches the windows you have open against the ones the preset expects, by application first and title second. Anything missing is started again using the recorded command. Anything it cannot place is reported rather than quietly skipped.\n\nIt restores the ARRANGEMENT, not the work. A terminal comes back running the command it was running; it does not come back with your shell history or a half-typed line. An editor comes back open; it does not come back at the same scroll position."
      },

      "presets.storage": {
        title: "Where saved layouts live",
        body: "In the nixos repo, at modules/features/desktop/niri/workspace-layout/presets/. Saving one writes a file straight into the working tree, so it is version controlled and backed up with the rest of the configuration.\n\nThat is deliberate. A saved layout is something you author and want back later, which makes it configuration rather than scratch state. Left in a state directory it would be backed up by nothing.\n\nCommit after saving one, or it exists only on this disk.\n\nThe file travels to another machine; whether it MEANS anything there is a different question. Displays, workspace names and pixel sizes all come from the machine that captured it, so restoring a preset from a different host warns you first."
      },

      "focus": {
        title: "The highlighted window",
        body: "The window with the accent outline is the one that currently has focus, and the workspace outlined the same way is the one you are on.\n\nClick any window here to jump to it. Click a workspace name to switch to that workspace."
      }
    })
}
