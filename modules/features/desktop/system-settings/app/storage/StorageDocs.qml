// Every explanation string the storage section shows, in one map from topic key to a
// title and a body. Pages carry a topic key, never a sentence (2026-08-17_style-guide.md),
// which keeps wording consistent across pages and puts the reasoning from subsystems/storage/
// inside the tool instead of only in a document nobody opens while looking at a disk.
// The root Docs singleton merges this map into the one every InfoDot reads, so the keys
// here must stay unique across sections.
//
// NO OPENING BRACE APPEARS ANYWHERE ABOVE THE PRAGMA, and that is not a style preference.
// Quickshell finds the singleton pragma with a naive scan that stops at the first brace it
// sees, so a brace in a leading comment makes it read the pragma as being inside the object
// and register this file as an ordinary component instead. There is no error: the type
// resolves with none of its properties, every InfoDot silently finds nothing, and the whole
// section quietly loses its explanations. This header described the topic shape using
// literal braces when it was first written and hit exactly that, so the shape is spelled
// out in words here instead: a topic key maps to a title and a body. Do not quote the
// punctuation you are warning about. See 2026-08-17_style-guide.md.
//
// Bodies are PLAIN PROSE, NOT MARKDOWN. Blank lines separate paragraphs. Written the way
// you would explain it out loud, including the trade-off and the reason, because an
// explanation that only restates the label is worse than no explanation.
//
// A parenthetical in a title names the PROGRAM or unit doing the work. Knowing which piece
// of the stack you are looking at is situational awareness worth carrying in the label.
pragma Singleton
import Quickshell

Singleton {
  readonly property var topics: ({
      // ---- overview ----------------------------------------------------------------
      "overview.question": {
        title: "Is my data okay?",
        body: "That is the one question this app exists to answer, and until it was built nothing on this machine answered it in one place.\n\nThere are five things that have to be true, and they come from five different places that do not know about each other: a backup ran and succeeded, the cloud copy is not silently rotting, no file has rotted on the archive disk, no drive is failing, and the encrypted disk is where you left it.\n\nA restic tool can answer the first two. It structurally cannot answer the other three, because btrfs checksums, SMART attributes and encryption state are not restic's business. That is why this is one window over all five rather than a dashboard for the backup tool."
      },
      "overview.collector": {
        title: "Where these numbers come from (disk-manager collect)",
        body: "Reading a drive's health needs root. So does asking btrfs what its last scrub found, and so does every backup repository, because the password and the cloud key are deliberately readable only by root.\n\nThis window runs as you, not as root. Rather than asking for a password every time it refreshes, a small program runs every fifteen minutes as root and writes what it found to a plain file that anyone can read. The window reads that file.\n\nNothing in that file is sensitive: a drive model, a health verdict, a few counters, a scrub date. The serial numbers in it are already visible to any program on this machine.\n\nThe cost of doing it the obvious way is why. This machine records every program that starts, as a security measure, and an earlier version of a tool like this one was spawning several hundred programs per refresh and became one of the noisiest things on the system. One program every fifteen minutes is the fix.\n\nThe things that change when you press a button here - whether a disk is mounted, how full it is, whether a backup is running - are NOT read from that file. They are re-read live every minute, so a button never looks broken while a stale file catches up."
      },

      // ---- disks -------------------------------------------------------------------
      "disks.smart": {
        title: "Drive health (SMART)",
        body: "Every modern drive keeps a record about itself: how many hours it has run, how warm it is, and how many times it has struggled to read or write a sector. SMART is the standard for asking it.\n\nThe overall verdict is a single pass or fail the drive computes itself. It is worth reading, but it is the LATE warning: a drive that says FAILED is usually already losing data. The counters below it are the early warning, and they are the reason this card shows numbers rather than just the verdict.\n\nNothing on this machine watched any disk until this was built. The spinning drive is the only mechanical device here and the only one whose failure announces itself in advance, which is worth exactly nothing if nobody is listening."
      },
      "disks.attrs": {
        title: "The four counters worth watching",
        body: "Pending sectors is the one to watch. It counts places the drive tried to read, could not read cleanly, and has not given up on yet. A count that is zero and stays zero is a healthy drive. A count that climbs is a drive going bad, and it usually climbs for a while before anything else notices.\n\nReallocated sectors counts places the drive HAS given up on and swapped for a spare. Every drive ships with spares and using a few is normal over a decade; a number that grows month over month is not.\n\nReported uncorrectable and offline uncorrectable are reads that failed outright. Any number above zero here means data was lost, even if you have not noticed which.\n\nSolid state drives report differently, because they fail differently: instead of sectors they report how much of their rated write life is used up and how many spare blocks remain. Same idea, different units.\n\nThe honest summary: rising pending is the signal to act on. The verdict flipping to FAILED is the signal you already missed."
      },
      "disks.selftest": {
        title: "Self-tests (smartctl -t)",
        body: "A self-test is the drive checking itself, on its own time, at low priority. You can keep using the machine while one runs.\n\nThe short test takes about two minutes and checks the electronics, the heads, and a sample of the surface. The long test reads the entire surface, which on a 4 TB disk takes hours, and is the only one that finds a bad spot in a file you have not opened in a year.\n\nBoth run automatically here: a short one every night, a long one every Saturday. These buttons are for when you want an answer now, usually because a counter moved."
      },
      "disks.usage": {
        title: "Fill level",
        body: "How full a filesystem is, read live rather than from the fifteen-minute file, because this is the one number that changes while you watch it.\n\nThe dot on this page goes amber past 85 percent and red past 95. Those are not arbitrary: a nearly full filesystem fragments badly, and on this machine a full root disk also means no room to build a new system generation, which is the state that is genuinely painful to get out of."
      },
      "disks.model": {
        title: "What this drive is",
        body: "Model, serial number, size, and how it connects.\n\nSpinning versus solid state matters more here than it usually does. The 4 TB drive is a shingled disk, which means it writes overlapping tracks and rewriting in place is very slow. It is excellent at storing things once and reading them many times, which is what an archive is, and bad at anything that rewrites in place.\n\nThat single fact is why no backup repository is ever kept on that disk, and why nothing here defragments or rebalances it."
      },

      // ---- vault -------------------------------------------------------------------
      "vault.encryption": {
        title: "Why this disk is encrypted (LUKS2)",
        body: "This machine dual-boots, and the other side is Windows. Left as it came, this disk was formatted in a way Windows reads natively, which means the whole library would have been visible to Windows Search, to Defender, to OneDrive, and to anything running with your user token over there. Including ransomware.\n\nEncrypting it is the reciprocal of a control that already existed in the other direction: this desktop is already stopped from seeing the Windows disk. Nothing stopped Windows from seeing this one.\n\nIt is total, because Windows ships no driver for this format at all. Not restricted, not permissioned. Unreadable.\n\nWhat it does NOT protect against, stated plainly: an accidental 'initialize disk' from the other side still destroys the partition table and the header, and four terabytes are gone no matter how good the key was. The answers to that are the cloud copy and the header backup, not the encryption."
      },
      "vault.unlock": {
        title: "Locked, unlocked, and mounted",
        body: "Three states, not two.\n\nLocked means the disk is ciphertext and nothing can read it. Unlocked means the key has been applied and the filesystem exists as far as the kernel is concerned. Mounted means it is attached to a folder you can walk into.\n\nThis machine unlocks it automatically using a key file it holds, so in normal use you never type anything. The passphrase is a second, independent key, kept in your password manager, and its job is to open this disk on some OTHER Linux machine over a cable. It is deliberately not used here.\n\nThe disk also mounts on first access rather than at boot, so it stays asleep until something actually reads it. That is also why locking it does not always stick: reading the folder wakes it straight back up. That is the automount working, not the lock failing."
      },
      "vault.scrub": {
        title: "Bitrot and scrubbing (btrfs scrub)",
        body: "The failure this disk will actually see is not a dead drive. It is one file that silently goes bad and is discovered years later, when you finally play it.\n\nThis filesystem stores a checksum with every block, so it can tell the difference between the data it wrote and the data it just read back. A scrub reads every block on the disk and checks every one of those checksums. When it finds a mismatch it names the file.\n\nThat naming is the entire point. The older, simpler filesystem choice would hand over the corrupted bytes without comment.\n\nThis is a single disk, so it can DETECT damage but not repair it. The repair loop is: the scrub names the bad file, and you restore that one file from the cloud copy. Which is why both halves have to exist.\n\nA scrub that finds nothing is the report. Zero errors from a scrub that has never run is not the same thing, and this app will not show you the second as if it were the first."
      },
      "vault.header": {
        title: "The header backup",
        body: "A few megabytes at the very start of the disk hold the key slots. Corrupt those sectors and every byte on the drive is unrecoverable, permanently, no matter how good the passphrase was.\n\nA copy of them was made before a single byte of data existed on this disk. That copy is useless to anyone without the passphrase, so it is safe to keep anywhere.\n\nThis is the step that gets skipped, and it is the one item in the whole design that cannot be recovered from when it is."
      },

      // ---- backups -----------------------------------------------------------------
      "backups.repos": {
        title: "One repository per disk (restic)",
        body: "There are two backup jobs and they are separate on purpose: one for the internal drive and one for the archive disk, each going to its own cloud bucket behind its own key.\n\nThe split is not tidiness. The two have genuinely different rules. The internal drive's history ages out after ninety days, because it is full of things that change. The archive's history is kept forever and nothing ever deletes from it, because a file that was ever backed up should stay recoverable even after the original is gone and years have passed.\n\nKeeping them in one repository would mean one retention rule for both, and whichever rule you picked would be wrong for half the data.\n\nEverything is encrypted on this machine before it is uploaded. The cloud provider stores files whose names are hashes and whose contents it cannot read. Not just the file contents: the names, the paths and the folder structure are all hidden too."
      },
      "backups.retention": {
        title: "What is kept, and the line nobody should tidy",
        body: "The archive repository has an EMPTY retention policy, and that is not an oversight.\n\nAn empty policy means no command that removes old snapshots is ever generated. That is what makes it an archive rather than a backup: nothing expires, so deleting a file locally does not start a clock on its last copy.\n\nIt is also the single most dangerous line in the configuration to clean up. Adding a sensible-looking retention rule there would mark old archive data for deletion, and the cloud provider would delete it for real ninety days later.\n\nThe whole archive now rests on two things: that empty list, and the fact that the key it uploads with has no permission to delete anything. There is nothing behind those two."
      },
      "backups.verify": {
        title: "Deep verify (restic check)",
        body: "A backup that has never been read back is a hope, not a backup.\n\nEvery month a slice of each repository is downloaded again and cryptographically checked against what it should be. It is a rotating twelfth rather than a percentage, so across a year the whole repository is covered without any single night pulling hundreds of gigabytes.\n\nThe result of that check had no home before this app. The timers ran and nobody saw what they found."
      },
      "backups.schedule": {
        title: "When backups run",
        body: "The internal drive is backed up hourly. The archive disk daily, once it holds anything.\n\nHourly sounds expensive and is not. Only changed chunks are ever sent: the first run of the internal drive took nearly three hours for 89 gigabytes, and the next one took twenty-one seconds for the same data.\n\nA run missed while the machine was off is caught up on the next boot rather than skipped."
      },

      // ---- snapshots ---------------------------------------------------------------
      "snapshots.browse": {
        title: "Browsing a snapshot",
        body: "This is the part that replaced a separate web application, and it is deliberately not a file browser.\n\nPressing browse mounts the entire repository as a read-only folder and opens it in your file manager. Every snapshot appears as a directory named by its date. You walk into the one you want, find the file, and copy it out. That is the restore.\n\nWriting a snapshot browser here was considered and rejected: browsing files is a problem that already has a very good answer on this machine, and a custom one would have been worse at it.\n\nTwo honest costs. The first walk into a large snapshot is slow, because the metadata is fetched from the cloud on demand as you click. And the mount needs the repository password, which is why it asks for yours.\n\nThe terminal it opens IS the mount. Closing it, or pressing Ctrl+C in it, is how you unmount."
      },
      "snapshots.age": {
        title: "Why this list can be old",
        body: "Everything else in this window is read from the local machine and costs nothing. This list is a network call to the cloud provider, and it needs the repository password.\n\nSo it is not fetched on the one-minute refresh. A daily timer keeps it warm, the age is always stated, and the fetch button is there for when you have just run a backup and want to watch it appear.\n\nA snapshot list four hours old is not misleading. Fetching it every minute would be slow and would bill you for the privilege."
      },
      "snapshots.restore": {
        title: "It is not a backup until a restore has succeeded",
        body: "That rule is the whole standard here, and it has been met once, on the day the first repository was created: two files were pulled back out of the cloud and both were byte-for-byte identical to the originals.\n\nEverything else about a backup system is preparation for that sentence.\n\nWhich is also why this page exists rather than a status light. A restore path you have never walked is a restore path you do not have."
      },

      // ---- pipeline ----------------------------------------------------------------
      "pipeline.flow": {
        title: "The shape of the pipeline",
        body: "Two lanes, one per disk, and they only look symmetrical.\n\nThe internal drive is the working set: everything on it changes, so it is snapshotted hourly and its history ages out after ninety days. The vault is the archive: everything on it is finished, so it is snapshotted daily and its history is never deleted at all.\n\nEach lane ends in its own cloud bucket behind its own key, so a leaked credential reaches one repository rather than both. Everything is encrypted on this machine before upload: the provider stores files whose names are hashes and whose contents, names and paths it cannot read.\n\nThe arrows only point one way. Nothing in the cloud is ever synced back down automatically; the restore path is always a person deciding, on the Snapshots page or in a terminal."
      },
      "pipeline.settings": {
        title: "Where these settings come from",
        body: "Every schedule, retention rule and bucket name on this page is read from the same generated configuration the timers actually run, not restated by hand. If the configuration changes, this page changes with it; it cannot drift.\n\nThat rule exists because a dashboard that describes what the system was supposed to do is worse than no dashboard. Two exceptions, both stated as prose rather than read live: the bucket lifecycle rule, which lives at the cloud provider, and the drive self-test cadence, which is written into the smartd configuration as a scheduling expression no one should have to read."
      },
      "pipeline.watchers": {
        title: "The processes around the flow",
        body: "The pipeline moves data; these watch it and the disks it crosses.\n\nsmartd asks every drive to test itself: a short test nightly, a long surface read on Saturdays. The scrub reads every block on the vault monthly and checks its checksum, which is the only thing that will ever notice a file silently rotting. The monthly deep verify re-downloads a slice of each repository and proves the cloud copy still decrypts.\n\nAnd the collector feeding this window runs every fifteen minutes as root, writing what it found to a plain file, so this app never needs a password just to look."
      },

      // ---- keys --------------------------------------------------------------------
      "keys.model": {
        title: "How the keys nest",
        body: "One key sits at the root: the age key, a small file in the home directory. It decrypts the secrets file in the configuration repo, and out of that come all the working keys - the repository password, the two cloud bucket keys, and the vault's keyfile. Lose everything else and the age key rebuilds it; lose the age key and its Bitwarden copy, and the secrets file is permanent ciphertext.\n\nBitwarden is the other root. It holds the copies that survive this machine dying: the age key, the vault passphrase, and the cloud master key.\n\nTwo facts worth holding on to. First, the internal drive is not yet encrypted, so today physical possession of the NVMe is possession of the age key, and through it the backups. That is the accepted risk the encryption endgame closes. Second, the repository password has no copy in Bitwarden yet, and it should: it is the one working key whose loss would lock the backups even with the buckets intact."
      },
      "keys.roll": {
        title: "What rolling a key takes",
        body: "Each card states its own procedure, but the shape is always the same three steps: mint the new secret, teach every holder about it, retire the old one. The middle step is the one that gets forgotten - a key rolled in the cloud console but not in the secrets file just breaks the next backup.\n\nRolling everything once, calmly, with nothing compromised, is a planned exercise on this machine and worth doing: the first key roll should not be the one performed under pressure.\n\nOne honest limitation, for the vault: removing a LUKS key slot does not un-know an old header backup. A header image made before the roll still contains the old slots, so someone holding that image and an old passphrase can still open the disk. Rolling slots protects against a leaked passphrase going forward; truly re-keying the data is a full re-encryption, which is a different and much longer operation."
      },

      // ---- tools -------------------------------------------------------------------
      "tools.surface": {
        title: "The tools underneath",
        body: "Nothing in this window is doing anything you could not do from a terminal, and this page is where it says so.\n\nEvery number on the other pages came from one of these programs, and every button ran one of them. They are listed here so the window is a way into the system rather than a wall in front of it, and so that when you are on a machine with no desktop you know what to reach for.\n\nA tool this machine does not have is shown as absent rather than offered as a button that fails when pressed."
      },
      "tools.absent": {
        title: "Why something is missing",
        body: "This machine installs what it needs and nothing else, so a tool being absent is usually a decision rather than an oversight.\n\nIf you want one of these, it belongs in the configuration rather than installed by hand, or it disappears at the next rebuild."
      }
    })
}
