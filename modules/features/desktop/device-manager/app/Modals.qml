// Modal stack. A stack rather than a single slot so an explanation can be opened from
// inside a confirmation without destroying what is underneath; Escape peels one layer
// at a time and only quits the app once nothing is open.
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

  // A gate in front of anything that changes the machine. The app never enforces:
  // the command it launches asks again in its own terminal where one is involved.
  // This exists so you know what is about to happen before anything moves.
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
