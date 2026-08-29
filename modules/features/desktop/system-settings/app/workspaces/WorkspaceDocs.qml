// Every explanation the workspaces section shows, in one place. The layout carries
// structure; this carries meaning. Same split as the rest of the suite: an info dot
// is one topic key at the call site, and the wording stays consistent wherever it is
// used. The root Docs singleton merges this map into its own; the one key renamed in
// the move is the old "app" topic, now "workspaces.app", because the root map already
// owns "app" for the whole window.
//
// Each topic carries a title and a body. Blank lines separate paragraphs. No
// markdown: this renders as plain text, so write prose, not source.
//
// TRAP inherited from the suite: never put an opening brace in a comment ABOVE the
// singleton pragma below. Quickshell scans for the pragma naively and stops at the
// first brace, so a brace up here registers the file as an ordinary component
// instead of a singleton, with no error and every binding silently failing. Do not
// even quote the brace characters in this warning.
pragma Singleton
import Quickshell

Singleton {
  id: root

  readonly property var topics: ({
      "workspaces.app": {
        title: "What this section shows",
        body: "A live picture of how your windows are arranged, and the controls to rearrange it. The sidebar lists your workspaces — one page each, so nothing is one long scroll — plus the saved layouts. Drag things by their grips; drop them on gaps, on lanes, or straight onto a workspace in the sidebar.\n\nIt is a view, not a second source of truth. Everything here comes from asking niri directly, and every change goes through the same machinery a keybind would use. The same information is available in a terminal with `wslayout show`, and every action here has a wslayout command.\n\nIt updates itself as you move windows around, and the shown page follows the workspace you are on until you pick one by hand."
      },

      "workspace": {
        title: "Workspaces",
        body: "A workspace is a group of lanes, the way Spaces work on a Mac. Only one workspace is on screen at a time; the rest are parked off-screen until you switch to one.\n\nThis is not a niri feature. It comes from the workspaces plugin in the bar, which is why workspaces have names and numbers of their own, separate from lane numbers.\n\nWritten as \"index - name\", like everything else here. The index leads because it is the number you press to get there, and it is always true: reordering workspaces renumbers them so position and number never disagree.\n\nTwo different acts, kept apart on purpose: clicking a workspace in the sidebar shows its page here, and the Switch button on that page moves your actual screen there. The gold dot in the sidebar marks the workspace that is on screen right now. Double-click the page's name to rename; drag the sidebar grip to reorder.\n\nTen workspaces, ten lanes each: the digit rows end at 0, and a space no key can reach is a trap, so every door that could make an eleventh refuses and says so.\n\nNew workspaces come from the sidebar's + row — click for an empty one, or drop a window or lane on it to start the workspace with that. Close workspace asks every window on it to close and removes the workspace once it is empty; the on-screen workspace switches you to a neighbor first, and the last workspace standing is kept, just emptied.\n\nEvery online display carries its own workspace set: with a second display up, the sidebar sections by device and every workspace lives in exactly one section. The digit chords and the bar act on the display holding your keyboard. A display that goes offline keeps its set in the Recovery section — workspaces by name — until you restore them from there or from the overview."
      },

      "drag": {
        title: "Rearranging by drag",
        body: "Three levels, one gesture: the grip. Anything with a grip drags; window tiles show theirs when you hover.\n\nDrag a workspace's grip in the sidebar to reorder workspaces. The numbering follows the move: whatever lands in position one becomes workspace 1, and the keyboard shortcuts follow, because the number IS the position.\n\nDrag a lane by its grip to reorder it within its workspace, drop it on a workspace in the sidebar to move it there — windows and all — or drop it on another workspace's page. Moving an empty lane keeps it: a deliberate drag is treated as intent, so it will not evaporate before you fill it.\n\nDrag a window tile onto any lane, onto \"new lane\" on the on-screen workspace's page, or onto a workspace in the sidebar. Column order inside a lane stays niri's business: arrange that with the window keys, where you can see it happen.\n\nThe sidebar's \"+ New workspace\" row is a drop target too: drop a window or a lane on it and a new workspace is created around it, in the background — your screen stays where it is.\n\nEverything applies live. If the plugin is mid-switch it answers \"busy\" and the window retries; a refusal is reported in the error bar, never swallowed."
      },

      "lane": {
        title: "Lanes",
        body: "A lane is one scrollable strip of windows on one display. Each workspace holds several.\n\nWritten as \"index - name\", the same as workspaces. The index matches the number on the bar pill. Until you name one it reads \"2 - Lane\".\n\nTo rename a lane, right-click its pill in the bar. It is done there rather than here on purpose: lane names are the workspaces plugin's internal key space, and renaming one has to migrate that plugin's bookkeeping in the same step.\n\nHover a lane for its actions. Move to lists every other workspace — and + New workspace — so moving a whole lane is one pick; it is the same move as dragging the grip onto a sidebar workspace, for whenever the gesture is not the handy path. The close button asks its windows to close — apps with unsaved work get to prompt — and the emptied lane removes itself. A lane you named yourself keeps its name while empty, because that is what naming means; close it again to remove it.\n\nA lane that has just been created and not yet settled (no name assigned yet) cannot be dragged for a moment; the plugin names it within a second."
      },

      "column": {
        title: "Columns and stacks",
        body: "niri is a scrolling window manager. A lane is a row of columns that extends off the side of the screen, and you scroll along it rather than tiling into a fixed grid.\n\nEach column holds one window by default. Put more than one in the same column and they stack vertically and share its width; that is what a column showing two or three windows means here.\n\nWidths on screen are real: a column drawn twice as wide as its neighbour is twice as wide on your monitor.\n\nThis window moves windows BETWEEN lanes; ordering columns WITHIN one stays on niri's own keys, where the change is visible as it happens."
      },

      "display": {
        title: "Which display",
        body: "The monitor a lane is currently on, by its own name rather than the connector it is plugged into.\n\n\"Off-screen\" means the lane is parked on a virtual display that is not physically anywhere. That is how inactive workspaces are hidden: their lanes are moved to a virtual output so the real monitor only ever shows the active workspace. Switch to that workspace and they come back.\n\nSaving a layout never captures parked lanes as something to respawn, and restoring never strands a window off-screen."
      },

      "size": {
        title: "The numbers on each window",
        body: "The window's size in logical pixels, width by height, as niri currently has it.\n\nLogical rather than physical: this display runs at a scale factor, so these numbers are smaller than the actual pixel count and are the ones niri works in.\n\nA saved layout records these and asks for them back on restore. They are a request, not a guarantee. A window with a minimum size, or one whose column no longer has room, keeps whatever size it can."
      },

      "presets": {
        title: "Saved layouts",
        body: "A layout records where every window sat: which lane, which column, the stacking order inside a column, and each window's size. It also records how each window was started, read from the running process at the moment you saved.\n\nSaving: the Save layout button on a workspace's page captures that workspace; Save & manage captures the on-screen workspace or everything. Each saved layout is its own sidebar entry — open it for the shape at a glance and every verb it takes, including Update from current, which recaptures it in place.\n\nThree ways to bring one back. Restore matches your open windows against the layout, moves them into place, and launches anything missing with its recorded command. Place-only does the same but never launches anything. Preview shows exactly what either would do — what moves, what launches, what has no way back — before anything happens.\n\nIt restores the ARRANGEMENT, not the work. A terminal comes back running the command it was running; an editor comes back open, not at the same scroll position."
      },

      "presets.storage": {
        title: "Where saved layouts live",
        body: "In the nixos repo, at modules/features/desktop/niri/workspace-layout/presets/. Saving one writes a file straight into the working tree, so it is version controlled and backed up with the rest of the configuration.\n\nThat is deliberate. A saved layout is something you author and want back later, which makes it configuration rather than scratch state.\n\nCommit after saving one, or it exists only on this disk.\n\nThe file travels to another machine; whether it MEANS anything there is a different question. Displays, lane names and pixel sizes all come from the machine that captured it, so a layout from a different host is marked here and restoring it warns first."
      },

      "focus": {
        title: "The highlighted window",
        body: "The window with the accent outline is the one that currently has focus, and the lane outlined the same way is the one you are on.\n\nClick any window here to jump to it. Click a lane name to switch to that lane. Switching workspaces is the button on the workspace's page — sidebar clicks only change what this window shows."
      },

      "health": {
        title: "The workspaces feeds",
        body: "Green means every feed this section depends on answered: niri's IPC, the live event stream, and the saved-layouts list. Amber means something is degraded — usually the event stream dropped and the section is falling back to polling, so what you see can lag by up to ten seconds. Red means niri is not answering at all.\n\nGrey means not checked yet. A surface with no data is never shown green: green has to mean something was actually verified."
      }
    })
}
