// Modal stack. A stack rather than a single slot so an explanation can be opened from
// inside a diff or a confirmation without destroying what is underneath; Escape peels one
// layer at a time and only quits the app once nothing is open.
//
// No opening brace above the pragma. See 2026-08-17_style-guide.md.
pragma Singleton
import Quickshell

Singleton {
  id: root

  property var stack: []
  readonly property bool open: stack.length > 0
  readonly property var top: stack.length > 0 ? stack[stack.length - 1] : null

  function push(m) {
    var s = stack.slice();
    s.push(m);
    stack = s;
  }

  function pop() {
    var s = stack.slice();
    s.pop();
    stack = s;
  }

  function closeAll() {
    stack = [];
  }

  // An explanation from Docs.qml.
  function info(topic) {
    push({
      kind: "info",
      topic: topic
    });
  }

  // Command output held in a scrollable monospace pane: a SMART attribute table, a scrub
  // report, a snapshot listing. `body` starts empty and is filled by Store when the process
  // finishes, so the modal can open immediately and show that it is working.
  function output(title, subtitle) {
    push({
      kind: "output",
      title: title,
      subtitle: subtitle || "",
      body: "",
      running: true
    });
  }

  // Replace the top modal's body. Used by Store when a command completes; a no-op if the
  // user already closed it, which is the common case for a slow snapshot fetch.
  function fill(body, stillRunning) {
    if (!open || top.kind !== "output")
      return;
    var s = stack.slice();
    var m = {};
    for (var k in s[s.length - 1])
      m[k] = s[s.length - 1][k];
    m.body = body;
    m.running = stillRunning === true;
    s[s.length - 1] = m;
    stack = s;
  }

  // A gate in front of anything that changes the machine. The app never enforces: the
  // command it launches asks again in its own terminal. This exists so you know what is
  // about to happen before a terminal appears, which bare buttons did not tell you.
  function confirm(o) {
    push({
      kind: "confirm",
      title: o.title,
      body: o.body,
      detail: o.detail || "",
      actionLabel: o.actionLabel || "Continue",
      danger: o.danger === true,
      run: o.run
    });
  }
}
