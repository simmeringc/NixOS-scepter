// Every explanation the console shows, in one place. The pages carry layout; this
// carries meaning. Keeping the copy here means an info dot is one topic key at the
// call site, the wording stays consistent across pages, and the reasoning from the
// two plan documents survives in the tool instead of only in docs/security/.
//
// Each topic carries a title and a body. Blank lines separate paragraphs. No
// markdown: this is rendered as plain text, so write it as prose, not as source.
//
// TRAP, found the hard way 08-09-26: never put an opening brace in a comment ABOVE
// `pragma Singleton`. Quickshell finds the pragma with a naive scan and stops at the
// first brace it sees, so a brace in a leading comment makes it read the pragma as
// being inside the object and register the file as an ordinary component instead.
// There is no error. The type simply resolves to something with none of its
// properties, and every binding against it fails at runtime. This header used to
// describe the topic shape with braces and cost an hour.
pragma Singleton
import Quickshell

Singleton {
  id: root

  // Consumers read this map directly; there is no accessor method, because one map is
  // less machinery than a wrapper around it.
  readonly property var topics: ({
      // ---------------------------------------------------------------- overview ----
      "overview.health": {
        title: "What the dots mean",
        body: "Green means the surface is doing its job. Amber means the posture is not finished or a signal is degraded, so it wants a decision from you eventually. Red means something is failing right now. Grey means the surface has no data, either because the feature is scaffolded off or because its collector could not read anything.\n\nAmber is the normal resting state for parts of this system that are deliberately mid-rollout, like USB sitting in observe mode. It is a reminder, not an alarm."
      },
      "overview.events": {
        title: "Critical events",
        body: "Only the records worth waking up for: persistence alerts, integrity failures, blocked USB devices, and audit-flagged writes. Routine outbound connections stay on the Events page.\n\nQuiet is the expected state. On a healthy machine this list is empty for weeks at a time."
      },

      // ---------------------------------------------------------------- updates -----
      "updates.pipeline": {
        title: "The update pipeline",
        body: "Nothing on this system updates itself. The whole operating system changes at exactly one moment, when the flake lock file is bumped and you switch to the result. Airlock is the gate in front of that moment.\n\nOnce a week a timer creates a candidate: a branch with the new lock file, built but never switched to, scanned for known vulnerabilities, read by an agent, and then left to age. You read it and press apply, or you do not. Nothing else can change the system.\n\nThat is the entire security model. It works because Nix makes the change atomic and the rollback native."
      },
      "updates.state": {
        title: "Pipeline state",
        body: "Idle means no candidate is waiting. Aging means a candidate is built and serving its quarantine. Ready means the clock has run out and apply is open. Attention means a candidate failed to build and needs a human. Expedite means the agent found a fix for something actively dangerous and thinks the wait is the worse trade.\n\nThe state shown is the worst of all waiting candidates."
      },
      "updates.candidate": {
        title: "What a candidate is",
        body: "A git branch named for the day it was pulled, carrying the new flake lock plus its own review report. The full system was built from it, so applying later is close to instant and you already know it compiles.\n\nIt was built, not switched. Nothing about the running system changed. The built result is pinned so garbage collection cannot delete it while it ages.\n\nDiscarding a candidate throws away the branch and the build. The next pull starts fresh."
      },
      "updates.clock": {
        title: "The quarantine clock",
        body: "How long until apply opens for this candidate. It counts from the pull, and the candidate's clock is the slowest of every input that moved.\n\nThe wait is the defense. Nearly every real supply-chain attack of the last two years was found and pulled within hours or days of publication. Software that sat untouched for a week while the world looked at it is far safer than software published this morning."
      },
      "updates.build": {
        title: "Build result",
        body: "Whether the full system closure built from this candidate. A failed build cannot be applied, and the report still lands on the branch so you can read why.\n\nA build failure is usually your own configuration rather than anything upstream did. Fix it on the main branch, discard the candidate, and pull again. The rebuilt candidate deserves a fresh clock, because the evidence the old one gathered was never valid."
      },
      "updates.cve": {
        title: "New and fixed vulnerabilities",
        body: "Three independent scanners run over both the candidate and the running system, so the report shows what the update fixes as well as what it drags in. The number here is what is new relative to what you are running now.\n\nTreat it as triage input, not a pass or fail. Nix patches vulnerabilities without bumping version numbers, so scanners that match on versions over-report constantly. Confirmed false positives go in the whitelist file and stop appearing."
      },
      "updates.agent": {
        title: "The agent verdict",
        body: "Every candidate is read by a headless agent with one standing question: is anything suspicious here. It gets the changed inputs, the version manifest, the closure diff, the recipe diff, and the scan delta. It writes a verdict and its reasoning into the report. It never merges anything.\n\nRoutine means normal churn. Review means something deserves your eyes before you apply. Expedite means it found a fix for an actively exploited problem and thinks you should jump the queue.\n\nIt runs with tools denied and is told the report is data, not instructions, because that report embeds upstream text an attacker could influence."
      },
      "updates.quarantine": {
        title: "Quarantine policy",
        body: "Trusted inputs are the heavily watched ones where a malicious commit would be caught fast by thousands of other people. They wait seven days. Anything unrecognized waits thirty, because a brand new input with few eyes on it is exactly the shape of the attacks that have worked.\n\nSeven was a deliberate choice over fourteen. Documented time-to-removal for real incidents is hours to days, so a week keeps almost all of the protection at half the staleness.\n\nChanging this edits one line in your host configuration, shows you the diff, switches, and commits. It is a real configuration change, not a console preference."
      },
      "updates.apply": {
        title: "Apply",
        body: "The only way the system changes. It refuses until the quarantine clock has run out, then rescans against fresh vulnerability feeds, merges the branch into main, and switches.\n\nThe rescan is the point of having waited. Feeds move during quarantine, and something clean on day zero may be flagged today. Anything that appeared since the pull is shown before you commit to the switch.\n\nIt also refuses if your repository is not on the main branch or has uncommitted changes. A dirty tree is not the moment to change the operating system."
      },
      "updates.expedite": {
        title: "Expedite",
        body: "Jumping the quarantine queue, for when freshness is itself the security property. A browser fix for something being exploited today is worth more than a week of waiting.\n\nIt still shows you the whole report and still demands you type the word to confirm. The merge-gate rescan still runs. The only thing skipped is the clock."
      },
      "updates.rollback": {
        title: "Rollback and generations",
        body: "Every switch leaves the previous system intact as a generation, and every generation is a boot menu entry. This is why the posture leans on recovery rather than detection: undoing a bad update is a reboot, not a restore.\n\nRolling back changes the running system to that generation. It does not touch your repository, so the next apply will move you forward again unless you also fix the cause."
      },
      "updates.firmware": {
        title: "Firmware",
        body: "Firmware is the one update channel that never rides the apply button, because a generation rollback cannot roll back a BIOS. If it goes wrong there is no undo.\n\nPending firmware is reported here so you know it exists. Applying it is its own deliberate action, and it hands you to the vendor tool, which shows the release notes and asks per device."
      },
      "updates.report": {
        title: "Reading the report",
        body: "The report is the human half of the pipeline. Everything the machine gathered, in one document, committed to the candidate branch so its history is the audit trail.\n\nThe section worth your attention is the recipe diff. It shows what changed in the build instructions rather than in the resulting files, and it is small enough to actually read. A routine version bump touches a version string and a hash and nothing else. Anything that also edits build phases, adds a patch, repoints the source URL, or grows a dependency is where an attack inside the package set has to show itself.\n\nThe version manifest tells you which packages moved. The closure diff sizes the change. The scan delta lists what the update fixes and what it introduces."
      },
      "updates.runnow": {
        title: "Run updates now",
        body: "Does the same work the weekly timer does: create a candidate branch, update the lock file, build it, scan it, and have the agent read it. It runs at low priority in the background and notifies you when the candidate lands.\n\nIt changes nothing about the running system. Pulling more often than weekly is harmless, it just means more candidates aging in parallel."
      },
      "updates.inputs": {
        title: "Flake inputs",
        body: "The external sources this configuration is built from. Each one is pinned to an exact revision in the lock file, so a build today produces what a build did yesterday until you deliberately bump it.\n\nThe trusted list gets the shorter quarantine. Anything not on it is treated as unknown and waits far longer, which is the correct default for a small project with few reviewers."
      },
      "updates.generations": {
        title: "System generations",
        body: "Each entry is a complete, bootable past state of this machine, kept in the boot menu. Switching between them is atomic and takes seconds.\n\nThey accumulate until garbage collection removes the old ones. The current generation is marked. Rolling back to a specific one is the fastest recovery available on this system, faster than any backup restore."
      },

      // ---------------------------------------------------------------- network -----
      "network.firewall": {
        title: "Outbound connection monitoring",
        body: "OpenSnitch attributes outbound connections to the process that made them. It is the closest equivalent to LuLu on macOS.\n\nIt runs as visibility, not as a boundary. Linux has no real application identity, so an allowed binary is effectively an open proxy for anything that can invoke it. The value is seeing the surprise phone-home, not believing you have built a wall.\n\nIt fails open on purpose. Under this compositor a prompt can render behind other windows, and a firewall that silently blocks traffic with no visible prompt is worse than one that logs."
      },
      "network.mode": {
        title: "Observe and prompt",
        body: "Observe (log-only) declares a catch-all allow rule. Every connection matches something, so the daemon never has to ask and nothing is ever blocked. It keeps attributing and recording. This is the current setting, chosen after the first activation prompted on essentially every connection including local ones.\n\nThe catch-all is what makes observe quiet, not the absence of a window. The daemon asks whatever review interface is connected however it was started, so without the rule, opening the window would start prompting again.\n\nPrompt drops the catch-all and asks you to decide on unmatched connections, the way LuLu did. It is the stricter posture and the noisier one.\n\nSwitching modes edits your host configuration and rebuilds."
      },
      "network.events24h": {
        title: "Outbound events",
        body: "Connections in the last day that matched no rule.\n\nIn observe mode this is deliberately not applicable: the catch-all rule matches everything, so nothing is ever unmatched and the count would be a structural zero rather than a quiet day. The console says so instead of showing a 0 you might read as 'nothing talked to the network'.\n\nIn prompt mode it becomes meaningful again, as a proxy for how much unattributed outbound traffic this machine generates."
      },

      // ---------------------------------------------------------------- firewall ----
      "firewall.inbound": {
        title: "Inbound firewall",
        body: "The system firewall, and the only part of this surface that actually refuses traffic. It denies inbound by default: anything not explicitly opened is dropped, silently, so a port scan gets no answer rather than a refusal.\n\nNothing was installed to get this. It is NixOS's own networking.firewall, on by default, carried by whichever backend the config selects. That is why it has an option name in the title rather than a program name.\n\nThis is the opposite posture to the outbound monitor below, which allows by default and only watches. Worth keeping straight: inbound is a wall, outbound is a camera."
      },
      "firewall.reachable": {
        title: "Open and answering",
        body: "Ports the firewall opens that also have a service listening behind them. This is the real inbound attack surface of this machine: every other opening leads nowhere, and every other listener is covered.\n\nRead as protocol/port, because a number can be open on TCP and UDP independently and those are two different holes."
      },
      "firewall.idle": {
        title: "Openings with nothing behind them",
        body: "Ports the firewall opens where nothing is listening. Harmless in the sense that traffic arrives at a closed door, but they are holes doing no work, usually left by a service that was turned off while its opening stayed declared.\n\nWorth closing when you see them, on the principle that the opening list should describe what this machine actually does."
      },
      "firewall.ranges": {
        title: "Port ranges",
        body: "Ranges are opened for protocols that bind a fresh port per session, such as mosh. Nothing listens in the range until a session starts, so unlike a single port an empty range is normal and is not counted as idle.\n\nThe catch is that a range cannot be checked the same way. If the service that uses it can no longer be reached at all, the whole range is open for nothing and only you can tell."
      },
      "firewall.shielded": {
        title: "Listening, closed to the LAN",
        body: "Services bound to all interfaces rather than just loopback, that the firewall does not open a port for. They are running and reachable locally, but nothing on your LAN can get to them. This is the firewall earning its keep on services that bound themselves wider than they needed to.\n\nOne caveat: trusted interfaces bypass the opening list entirely, so these are still reachable from anything on your tailnet."
      },
      "firewall.trusted": {
        title: "Trusted interfaces",
        body: "Interfaces where the opening list does not apply and every port is reachable. Traffic arriving over these is treated as already inside.\n\nThat is the point of a private network overlay, but it means the inbound surface for anything on your tailnet is not the list above, it is every service running on this machine."
      },

      // ---------------------------------------------------------------- usb ---------
      "usb.allowlist": {
        title: "USB device allowlist",
        body: "A device not on the list never enumerates, which defeats the class of attack where a charger, cable, or stick claims to be a keyboard and types commands. Charging needs no enumeration, so honest power still works.\n\nThis machine travels, which is what puts the attack in scope. The rules pin devices by a hash of their identity, not just vendor and product, so a lookalike does not inherit trust."
      },
      "usb.modes": {
        title: "The enforcement ladder",
        body: "Observe blocks nothing. Rules are loaded and matched so you can confirm coverage, at zero risk. This is where you start.\n\nBlock-soak blocks new devices but always allows anything present at boot, so locking your own keyboard out is impossible. Run it about a week.\n\nBlock is the endgame: even a device present at boot must match a rule, which covers the case where something was plugged in while the machine was off.\n\nBefore leaving observe, regenerate the rules on the hardware you actually travel with, or you will arrive somewhere with a keyboard that does not enumerate."
      },
      "usb.devices": {
        title: "Connected devices",
        body: "The live device table from the daemon, with the decision it applied to each. In observe mode everything shows as allowed because nothing is being enforced yet.\n\nHubs and host controllers appear here too. They are part of the chain a device attaches through, and the rules reference them, so they need to be on the list."
      },

      // ---------------------------------------------------------------- audit -------
      "audit.recorder": {
        title: "The flight recorder",
        body: "Not an alarm. A black box. It records every program execution, kernel module load, and write to the persistence surfaces, so that if you ever suspect a compromise there is something to reconstruct it from.\n\nThe raw audit stream is enriched into one JSON record per event, which makes it searchable instead of an archaeology exercise.\n\nIt is deliberately not the stock broad ruleset, which logs reads, writes, and sockets across the board and taxes exactly what a compiler does all day."
      },
      "audit.retention": {
        title: "Retention",
        body: "How much history the recorder actually holds. This is the number that decides whether it can answer a question, and it is easy to get wrong.\n\nEvery program execution is logged, and development work executes thousands of processes a minute, so the log rotates fast. Measured on this machine, the original budget held under six minutes. A recorder whose window is shorter than the time it takes to notice a problem answers nothing.\n\nThe budget is now about a gigabyte. If that still is not enough, the next lever is narrowing what counts as worth recording rather than buying more disk."
      },
      "audit.readable": {
        title: "Log access",
        body: "The recorder writes as its own unprivileged user. The operator account is granted read access declaratively so this console can show you the log without asking for a password.\n\nThis gives away nothing that was protected. On this machine rebuilding the system needs no password, so the user account is already equivalent to root. That trade is on the record in the endpoint plan."
      },
      "audit.flagged": {
        title: "Flagged events",
        body: "Writes to the persistence surfaces and kernel module loads. The execution stream is deliberately excluded here, because it is thousands of records a minute and it is forensic material rather than a feed to watch.\n\nThese are searched across every surviving log generation, not just the newest, because the rare records are exactly the ones that would otherwise have rotated away."
      },

      // ---------------------------------------------------------------- persistence -
      "persistence.surfaces": {
        title: "Persistence surfaces",
        body: "The places software installs itself to survive a reboot: autostart entries, user services, shell startup files, and personal binary directories.\n\nThis is the Nix home-field advantage. On a normal system you have no master list to compare against, so you are guessing about what belongs. Here almost everything is a symlink placed by the configuration, so anything that is a real file is either drift or an intruder."
      },
      "persistence.undeclared": {
        title: "Undeclared entries",
        body: "Real files in the persistence surfaces that your configuration did not put there. This number should be zero.\n\nIt is currently not zero, and most of what it counts is harmless: directories the service manager creates for its own bookkeeping, plus one application that wrote its own autostart entry. Account for each one, then either declare it in the configuration or remove it.\n\nA number you have explained is fine. A number you have not looked at is the problem."
      },
      "persistence.alerts": {
        title: "Instant alerts",
        body: "Watches that fire a desktop notification the moment anything writes to the autostart or personal binary directories. Silent in normal life, loud on the day something installs itself.\n\nThey deliberately do not watch the directories the configuration itself rewrites on every rebuild, because that would fire constantly and train you to ignore it."
      },

      // ---------------------------------------------------------------- integrity ---
      "integrity.hardening": {
        title: "Kernel hardening",
        body: "The subset of hardening that costs essentially nothing at runtime: attack-surface removal and exploit mitigations. Simultaneous multithreading stays on, the default allocator stays, and browser sandboxing keeps working.\n\nThe heavier hardened kernel profile was deliberately skipped. It disabled real performance and, on this hardware, some of it broke more than it protected.\n\nThese apply at boot, not at switch, so this check is also how you find out whether the reboot after a configuration change actually happened."
      },
      "integrity.sysctl": {
        title: "Runtime restrictions",
        body: "Debugger attachment is limited to your own child processes, so attaching to a running process needs elevation. Unprivileged access to the kernel's programmable filters is off. The kernel log is root-only.\n\nThe first two have a visible edge for development work: attaching a debugger to an already-running process and profiling both need elevation now. Launching a program under a debugger still works normally."
      },
      "integrity.store": {
        title: "Store integrity",
        body: "A weekly pass that re-hashes every path in the package store against the recorded hash and reports anything whose contents no longer match.\n\nThis is why dedicated file-integrity tools are pointless here. The store already is the integrity database for the entire operating system, complete and cryptographic, with no baseline to maintain.\n\nThe honest limit: it catches corruption and tampering, not an attacker with root who also rewrites the database."
      },
      "integrity.dotfiles": {
        title: "Configuration drift",
        body: "Managed configuration files are symlinks into the store. The most common way to persist on a Linux desktop is replacing a shell startup file with a real file carrying a payload.\n\nSo the check is simply: did a managed file stop being a symlink. Cheap, and high signal."
      },

      // ---------------------------------------------------------------- privacy -----
      "privacy.mic": {
        title: "Microphone detection",
        body: "Truth comes from the audio server: a capture stream in the running state, with the noise-suppression plumbing filtered out so it does not read as permanent use.\n\nThis updates the moment the audio graph changes rather than on a timer, so it reflects reality within about a second of a program opening the microphone."
      },
      "privacy.cam": {
        title: "Camera detection",
        body: "Any process holding a video device open. This has to be polled, because a program opening the device directly never touches the audio server's graph and so announces nothing.\n\nThere is no camera on this machine, so this path is unverified until the travel laptop."
      },
      "privacy.dot": {
        title: "Always-on indicator",
        body: "The dot in your bar is the part of this layer that actually warns you. These pages only speak when you come looking; the dot speaks the moment something opens the microphone or camera, and it names the program. It is the Privacy Dot plugin, reading the same two detections this page reads, every couple of seconds.\n\nWatching means three things hold at once: the shell is up, the plugin is enabled, and its files resolve. Any one of them false and the ambient warning is gone while the cards below still read green, which is why this leads the page.\n\nOne hole worth knowing: a plugin that loads and then fails in its own code still counts as watching here. Read a green as switched on, not as proven drawing."
      },

      // ---------------------------------------------------------------- vault -------
      "vault.secrets": {
        title: "Secrets",
        body: "Encrypted secrets are committed to the repository as ciphertext and decrypted into memory at boot by a key that never leaves this machine. Committing the ciphertext is safe and is what makes the configuration reproducible.\n\nThe key itself is backed up in your password manager. It is deliberately not derived from the host's own keys, because the planned reinstall replaces those, and the key that guards the backups has to survive a wipe."
      },
      "vault.backups": {
        title: "Backups",
        body: "The backup layer is written and wired but deliberately switched off, waiting on cloud credentials. Until those exist there is nothing to schedule.\n\nThis is the layer that actually answers ransomware. Detection is optional when recovery is certain, and that is the whole reason this posture spends its effort here rather than on scanning.\n\nThe next step is on you: create the storage buckets, add the credentials to the encrypted secrets file, and turn the two toggles on."
      },

      // ---------------------------------------------------------------- events ------
      "events.sources": {
        title: "Where these come from",
        body: "USB arrivals and blocks from the device daemon. Outbound connections with no matching rule from the firewall. Persistence alerts from the file watches. Integrity failures from the weekly tripwires. Flagged writes and module loads from the audit recorder.\n\nThe system journal is not persistent across reboots on this machine, so most of this covers the current boot only. The audit recorder keeps its own history, which is why it is worth having."
      }
    })
}
