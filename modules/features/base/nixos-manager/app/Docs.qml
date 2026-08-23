// Every explanation the app shows, in one place. The pages carry layout; this carries
// meaning. Keeping the copy here means an info dot is one topic key at the call site, the
// wording stays consistent across pages, and the reasoning from the plan survives in the
// tool instead of only in subsystems/.
//
// Each topic carries a title and a body. Blank lines separate paragraphs. No markdown:
// this is rendered as plain text, so write it as prose, not as source.
//
// No opening brace appears anywhere above the pragma. Quickshell finds the pragma with a
// naive scan and stops at the first brace it sees, so a brace up here silently registers
// this file as an ordinary component with none of its properties. There is no error. See
// 2026-08-17_style-guide.md.
pragma Singleton
import Quickshell

Singleton {
  id: root

  readonly property var topics: ({
      // ---------------------------------------------------------------- overview ----
      "overview.health": {
        title: "What the dots mean",
        body: "Green means the surface is fine. Amber means it wants a decision from you eventually, not urgently. Red means something is actually failing. Grey means there is no data yet.\n\nNothing in this application is ever an emergency. It reports on state that only changes when you change it. If you want a window that tells you something is wrong right now, that is Security Manager."
      },
      "overview.current": {
        title: "Current and booted",
        body: "Current is the generation the system profile points at. That is what a reboot will land on, and what a rollback moves.\n\nBooted is what is running under you at this moment, read from /run/booted-system.\n\nThey are usually the same. They differ whenever you have switched without rebooting, which on this machine is most of the time. When they differ it means the running kernel and the configured kernel are not the same build, which matters if you are about to debug something."
      },

      // ------------------------------------------------------------- generations ----
      "generations.what": {
        title: "System generations",
        body: "Every time this machine rebuilds, Nix writes a complete new system and leaves the old one alone. Each entry here is one of those: a whole bootable operating system, not a diff or a snapshot.\n\nSwitching between them is atomic and takes seconds. That is why this configuration leans on recovery rather than on being careful. Breaking the system is cheap when undoing it is one command.\n\nThey accumulate forever until something deletes them, and on this machine nothing does automatically. See the Store page."
      },
      "generations.markers": {
        title: "The markers",
        body: "A filled marker on the left means current: the system profile points here, so this is what boots next.\n\nAn outlined marker means booted: this is what is running right now.\n\nAfter a rebuild these are different, because the switch moved current forward and you are still running the old kernel until you reboot."
      },
      "generations.subject": {
        title: "Where the commit messages come from",
        body: "Every build records the exact git revision it came from, because system.configurationRevision is set in the configuration itself. That revision is stored inside the generation and has been for months.\n\nThis page reads it back and looks it up in the repository's history, which turns a list of timestamps into a list of what you were actually doing. The whole history is fetched in one call and joined in memory. Asking git once per generation would be three hundred processes to draw one list.\n\nA generation with no subject was built before that setting existed, or from a commit that is no longer reachable."
      },
      "generations.dirty": {
        title: "Dirty builds",
        body: "Dirty means the working tree had uncommitted changes when this generation was built. The commit shown is the last one, but it is not what produced this system.\n\nThat matters for exactly one reason: you cannot reconstruct a dirty generation from its commit. If you need to know what it contained, diff it against its neighbours rather than reading the commit."
      },
      "generations.diff": {
        title: "Comparing two generations",
        body: "Runs nvd, which lists every package whose version differs between the two systems, plus what was added and removed outright.\n\nThis is the honest answer to what changed. A commit message says what you meant to change; the diff says what actually moved, including everything that came along from a dependency bump you did not read."
      },
      "generations.rollback": {
        title: "Rolling back",
        body: "Activates an older generation immediately and makes it the boot default. Services restart to match it. This is the fastest recovery available on this system and it is faster than any backup restore, because nothing is being copied.\n\nIt is not destructive. The newer generations stay exactly where they are and you can switch forward again just as quickly.\n\nIt opens a terminal, because it needs your password and asks you to type the generation number first."
      },
      "generations.setboot": {
        title: "Setting the boot default",
        body: "Points the boot menu at a generation without touching what is running. Nothing changes until you reboot.\n\nThis is the safer of the two actions, and it is the right one when you suspect the problem is in something that only runs at boot: a kernel, an initrd, a filesystem mount."
      },
      "generations.sizes": {
        title: "Closure sizes",
        body: "The total size of everything a generation references. It is not what the generation costs you, because almost all of it is shared with every other generation.\n\nLoaded on demand rather than with the rest of the page: computing it for every generation takes about three seconds, and it is a number you look at occasionally rather than one you watch."
      },

      // ------------------------------------------------------------------ store -----
      "store.disks": {
        title: "Disk",
        body: "The Nix store lives on the root filesystem. /boot is the EFI system partition, which is small, separate, and holds a kernel and an initrd for each generation the boot menu offers.\n\nThe boot menu is capped at ten entries, which is why /boot is nearly empty despite there being hundreds of generations. Before that cap it was five times larger."
      },
      "store.gc": {
        title: "What a prune removes",
        body: "A generation survives if it is among the newest kept, or if it was built recently, or if it is the current or running one. Only generations that fail all of those are listed.\n\nDeleting a generation deletes the store paths that only it referenced. Anything still used by a surviving generation stays. That is why pruning hundreds of old generations often frees less than you expect, and why it is safe.\n\nIt is not reversible. A deleted generation cannot be booted or rolled back to."
      },
      "store.policy": {
        title: "Why nothing prunes automatically",
        body: "Garbage collection runs weekly on this machine, but it is deliberately configured to collect only unreferenced paths and never to delete a generation. No timer here has ever removed one, and that is on purpose: the full rollback history is the recovery story, and a timer that quietly deletes it is a timer that removes the safety net while you sleep.\n\nThe consequence is that generations accumulate until you act. This page exists to make acting a considered decision rather than a chore, which is the only way a manual policy actually gets followed."
      },
      "store.tree": {
        title: "Exploring the closure",
        body: "Opens nix-tree in a terminal, which shows what is in the system closure and how large each part is, sorted so the expensive things surface first.\n\nIt is the tool for the question this page cannot answer: not how much space is used, but by what, and why that is there at all."
      },

      // ------------------------------------------------------------------ flake -----
      "flake.inputs": {
        title: "Flake inputs",
        body: "The external sources this configuration is built from. Each one is pinned to an exact revision in the lock file, so a build today produces what a build did last month until something deliberately bumps it.\n\nThe age shown is how old the pinned revision is, not how long ago you updated. An input can be pinned to a commit that upstream made yesterday or two years ago."
      },
      "flake.updates": {
        title: "Why there is no update button here",
        body: "Updating the lock file is the single moment when this entire operating system changes, and it belongs to Security Manager, which puts a candidate branch, a build, a vulnerability scan, an agent review and a quarantine clock in front of it.\n\nA button here would bypass all of that. This page shows you what is pinned and how old it is. Acting on that is one window over.\n\nRun security-manager pull to build a candidate, then read it and security-manager apply."
      },

      // ----------------------------------------------------------------- search -----
      "search.packages": {
        title: "Searching packages and options",
        body: "Queries the same index search.nixos.org uses, from here instead of a browser. Works for package names and for NixOS option paths.\n\nUse it before writing a module. The answer to whether nixpkgs already has something is almost always yes."
      },
      "search.locate": {
        title: "Which package provides a file",
        body: "Answers the question a missing binary or a missing header actually poses: not which package sounds right, but which package ships this exact path.\n\nIt reads a local index that is rebuilt on a timer, because scanning every package in nixpkgs is not something you want to do per query. If it reports nothing at all, the index may not have been built yet rather than the file not existing."
      },
      "search.why": {
        title: "Why is this in my system",
        body: "Traces the shortest dependency chain from the running system to a given store path, one link at a time.\n\nThis is how you find out that a compiler is in your closure because of one package's test suite, or that something you never installed arrives through three layers of a desktop environment."
      }
    })
}
