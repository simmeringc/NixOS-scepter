// Every explanation this window shows, in one map of topic to title-and-body. Pages
// carry a topic key, never a sentence, so wording stays consistent wherever a topic is
// used. Bodies are plain prose, blank lines between paragraphs, no markdown. Migrated
// sections keep their copy in their own Docs singleton and join the merge chain below.
// TRAP inherited from the suite: never put an opening brace in a comment above the
// singleton pragma. Quickshell scans for the pragma naively and stops at the first
// brace, so a brace up here registers the file as an ordinary component instead of a
// singleton, with no error and every binding silently failing. Do not even quote the
// brace characters when editing this warning.
pragma Singleton
import Quickshell
import qs.devices
import qs.nixos
import qs.security
import qs.storage
import qs.workspaces

Singleton {
  id: root

  // Topics this file owns: the global surfaces (Overview, the wordmark dot). Section
  // topics live in app/<section>/<Section>Docs.qml and are merged below; a topic key
  // colliding across sections is a defect of the merge and gets section-prefixed.
  readonly property var base: ({
      "app": {
        title: "What this window is",
        body: "One window over the machine's control surfaces: security, storage, the NixOS system itself, the peripherals, and the window layouts. Each section in the sidebar is a face over its own command-line tool — security-manager, disk-manager, nixos-manager, device-manager, wslayout. Every fact shown here is a read of that tool's JSON, and every action launches the same command you could type in a terminal, so the window can never do something the CLI cannot, and closing it loses nothing.\n\nSections wake lazily. Nothing is collected for a section until you visit it, so an open window costs only what you are actually looking at. This Overview page reads one cheap rollup instead of starting every section's collectors — that is a deliberate trade: the rollup can lag a section's own page by up to half a minute, and in exchange glancing here is nearly free."
      },

      "overview.health": {
        title: "The dots",
        body: "Green means the surface was checked and is doing its job. Amber means the posture is not final or a signal is degraded — it wants a decision eventually, not right now. Red means something is failing right now. Grey means no data: the surface is off, or nothing has been collected yet.\n\nA surface with no data is never shown green. That rule is what makes the dots worth looking at — green has to mean something was actually verified, so a broken collector reads grey, not fine.\n\nThe dot beside the wordmark is the worst state across every section, taken from the same rollup the bar's gear icon reads. When it is green the whole window can be closed."
      },

      "keys": {
        title: "Keyboard",
        body: "j and k, or the arrow keys, step through the current section's pages. The digits jump: 1 through 9 for the first nine rows, 0 for the tenth. In the Spaces section these walk every entry, including the live workspace pages.\n\nThe bracket keys switch sections: [ goes left along the rail, ] goes right, and each section remembers the page you left it on.\n\nSlash focuses search. Type a few letters, use the arrows to pick a result, and Enter opens it. Escape clears the search first, then peels open dialogs one at a time, and closes the window once nothing is open. q closes it immediately.\n\nCtrl+R refreshes whatever section you are looking at. There is no refresh button because everything here refreshes itself; the key exists for impatience, not necessity."
      },

      "overview.sections": {
        title: "A section's row",
        body: "Each row is one section's own rollup: the state and the one-line summary are produced by that section's command-line tool, not by this window, so the row and the terminal can never disagree. Open lands on the section's first page and starts its collectors — that first visit is the moment the section begins costing anything.\n\nA grey row saying not collected means exactly that: the aggregator has no data for the section yet. It is never a guess at fine."
      }
    })

  // The merged map every InfoDot and info modal reads. Each migrated section adds its
  // Docs singleton's map as one more argument on this single line, in sidebar order,
  // for example SecurityDocs.topics after base:
  readonly property var topics: Object.assign({}, base, SecurityDocs.topics, StorageDocs.topics, NixosDocs.topics, DeviceDocs.topics, WorkspaceDocs.topics)
}
