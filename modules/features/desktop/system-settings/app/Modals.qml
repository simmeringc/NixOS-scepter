// Modal stack. A stack rather than a single slot so an explanation can be opened from
// inside a report, a diff or a confirmation without destroying what is underneath;
// Escape peels one layer at a time and only quits the app once nothing is open.
// This is the union of the five sibling stacks: every kind any section pushes lives
// here, so no migrated page carries modal state of its own.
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

  // One-off title-and-body text that has no Docs topic: a disabled button explaining
  // itself, a refusal with context. Rendered like an explanation.
  function inline(title, body) {
    push({
      kind: "info-inline",
      title: title,
      body: body
    });
  }

  // A single-field prompt (renaming a workspace, naming a layout). `run` takes the
  // entered text.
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

  // A gate in front of anything that changes the machine. The app never enforces: the
  // command it launches asks again in its own terminal where one is involved. This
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

  // Command output held in a scrollable monospace pane: a SMART attribute table, an
  // nvd diff, a snapshot listing. `body` starts empty and is filled by the owning
  // store when the process finishes, so the modal can open immediately and show that
  // it is working.
  function output(title, subtitle, owner) {
    push({
      kind: "output",
      title: title,
      subtitle: subtitle || "",
      owner: owner || "",
      body: "",
      running: true
    });
  }

  // Replace an output modal's body when its command completes; a no-op if the user
  // already closed it, which is the common case for a slow fetch. With five sections
  // sharing one stack, "the top modal" is no longer necessarily the caller's, so a
  // store passes the owner token it opened the modal with and the fill lands on the
  // newest output carrying that token, wherever it sits. Ownerless calls keep the
  // old top-only behavior.
  function fill(body, stillRunning, owner) {
    if (!open)
      return;
    var s = stack.slice();
    var ix = -1;
    if (owner) {
      for (var i = s.length - 1; i >= 0; i--) {
        if (s[i].kind === "output" && s[i].owner === owner) {
          ix = i;
          break;
        }
      }
    } else if (s[s.length - 1].kind === "output") {
      ix = s.length - 1;
    }
    if (ix === -1)
      return;
    var m = {};
    for (var k in s[ix])
      m[k] = s[ix][k];
    m.body = body;
    m.running = stillRunning === true;
    s[ix] = m;
    stack = s;
  }

  // The security candidate review, sectioned (ModalLayer loads the security section's
  // ReportBody, which fetches for itself). `openTerm` is optional: the section passes
  // a callback that opens the report in the house terminal, so this layer never has
  // to reach into a section store by name.
  function report(date, openTerm) {
    push({
      kind: "report",
      date: date || "",
      openTerm: openTerm || null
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
