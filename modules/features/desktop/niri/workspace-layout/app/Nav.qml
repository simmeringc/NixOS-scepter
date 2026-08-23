// Which page is current. Pages here are dynamic — one per workspace, keyed
// "workspace:<label>", plus "layouts" and "loose" — so the string is a key, not a
// filename; shell.qml resolves it. Selection follows the session's active workspace
// until the user picks a page by hand, and snaps back to following when the
// active workspace changes underneath them (shell.qml owns that rule).
pragma Singleton
import Quickshell

Singleton {
  property string current: ""
}
