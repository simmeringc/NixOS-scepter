// Modal stack. A stack rather than a single slot so one explanation can be opened from
// inside another without destroying what is underneath; Escape peels one layer at a
// time and only closes the window once nothing is open.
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

  // A single-field prompt (renaming a desktop). `run` takes the entered text.
  function prompt(o) {
    push({
      kind: "prompt",
      title: o.title,
      body: o.body || "",
      value: o.value || "",
      placeholder: o.placeholder || "",
      actionLabel: o.actionLabel || "Save",
      run: o.run
    });
  }
}
