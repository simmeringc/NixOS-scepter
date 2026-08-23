// Modal stack. A stack rather than a single slot so one explanation can be opened
// from inside a confirmation without destroying what is underneath; Escape peels one
// layer at a time and only closes the window once nothing is open.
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

  // A single-field prompt (renaming a workspace). `run` takes the entered text.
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

  // A gate in front of anything that rearranges the session or deletes a file. The
  // window never enforces — the plugin and the CLI keep their own gates — this
  // exists so you know what is about to happen before anything moves.
  function confirm(o) {
    push({
      kind: "confirm",
      title: o.title,
      body: o.body || "",
      detail: o.detail || "",
      actionLabel: o.actionLabel || "Continue",
      danger: o.danger === true,
      run: o.run
    });
  }

  // The restore preview: `wslayout restore --plan` JSON, rendered as what would be
  // placed, what would be launched, and what nothing can bring back.
  function plan(name, data) {
    push({
      kind: "plan",
      name: name,
      data: data
    });
  }
}
