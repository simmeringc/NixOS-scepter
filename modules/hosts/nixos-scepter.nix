# Host: nixos-scepter (this machine). Thin composer built through flake.lib.mkHost: it declares
# the hardware scan, the profile, and which host-specific my.* options to flip. All the
# cross-host wiring (Home Manager integration, importing the module tree) lives in
# modules/hosts/mkHost.nix.
#
# Named `nixos-scepter.nix` (not default.nix): in the dendritic convention `default.nix` and
# `flake.nix` are entry points and are not treated as modules. This file is a module. The
# name is the hostname, because nix-init.sh looks up hardware/$(hostname).nix; renaming the
# host without renaming both files makes it generate a fresh scan with no disko layout.
{ config, ... }:
{
  flake.nixosConfigurations.nixos-scepter = config.flake.lib.mkHost {
    hostname = "nixos-scepter";
    hardware = ../../hardware/nixos-scepter.nix;
    modules = [
      {
        # Primary user: the one place the login name is written. Every module reads it from
        # my.user (base/users.nix); the home directory defaults to /home/<name>.
        my.user = {
          name = "simmeringc";
          fullName = "Conner Simmering";
          email = "personal@example.com";
        };
      }
      {
        # Workstation profile: desktop + GUI apps + full dev toolchain. This is what turns
        # on audio, fonts, the apps, the editor/terminal, etc. via the role mechanism
        # (modules/features/profiles/profiles.nix).
        my.profiles.workstation.enable = true;

        # Host hardware and services. These are explicit per host, not implied by the
        # profile (another workstation may have no NVIDIA GPU, no VMs, etc.).
        my.hardware.nvidia.enable = true; # RTX 50-series (Blackwell)
        my.hardware.bluetooth.enable = true; # BlueZ stack (pair the MX Master mouse, etc.)
        my.hardware.logitech.enable = true; # Solaar + receiver support for the MX Master
        my.hardware.argyllcms.enable = true; # Calibrite Display Pro HL: udev rules + spotread/dispcal
        my.hardware.ddcutil.enable = true; # scriptable monitor OSD: LG brightness + RGB gains over DDC/CI
        my.network.tailscale.enable = true; # mesh VPN; run `sudo tailscale up` once after rebuild
        my.network.mullvad.enable = true; # official app; `mullvad account login` once, then connect
        my.network.proton.enable = true; # official app; log in inside protonvpn-app
        # mosh bootstraps over SSH and no sshd runs here (Tailscale SSH is the only remote
        # shell, and it is not the OpenSSH mosh needs), so this was dead weight. Off since
        # 2026-09-04; flip it with sshd if a roaming shell is ever wanted.
        my.network.mosh.enable = false;
        my.network.syncthing.enable = true; # P2P sync of KeePassXC db + notes with the phone
        my.network.sunshine.enable = true; # remote desktop over the tailnet; pair Moonlight once at https://localhost:47990
        my.services.immich.enable = true; # photo server; first run: create admin at http://localhost:2283
        my.gaming.steam.enable = true; # Steam + Proton-GE; client runs via xwayland-satellite on niri
        my.gamedev.enable = true; # game-making toolchain: Godot, Aseprite, Tiled, Blender (modules/features/gamedev/)
        my.trading.enable = true; # trading toolchain: TradingView (modules/features/trading/)
        my.production.enable = true; # media production suite: video, audio, music, image, vector, streaming (modules/features/production/)
        my.office.enable = true; # office suite: documents, spreadsheets, presentations (modules/features/office/)

        # Secrets backbone (sops-nix + age): decrypts secrets/secrets.yaml to /run/secrets.
        # The backup layer's credentials ride on it. See subsystems/storage/2026-08-08_backup-encryption-plan.md.
        my.security.sops.enable = true;

        # Endpoint security, Part 1 (subsystems/security/plans/2026-08-08_endpoint-security-plan.md).
        # All land in SAFE starting states: opensnitch fail-open (visibility), usbguard
        # observe (blocks nothing). Kernel-param hardening applies on the next reboot.
        # Live-VERIFY items (need a running/rebooted session, none block the switch):
        # usbguard mode advance (observe -> block-soak -> block, regenerating rules on the
        # travel hardware first); opensnitch rule tightening + confirming its Qt UI renders
        # under Wayland; the privacy-dot widget appearing in the Noctalia bar (restart the
        # shell); and LAUREL actually populating /var/log/laurel/audit.log.
        my.security.hardening.enable = true; # Phase 1: free sysctl/kernel/module hardening
        my.security.storeVerify.enable = true; # Phase 1: store-integrity + dotfile-drift timers
        my.security.supplyChain.enable = true; # Phase 2: minimal cache trust + npm/pnpm ignore-scripts
        my.security.opensnitch.enable = true; # Phase 3: outbound firewall
        my.security.opensnitch.mode = "log-only"; # UI does not autostart: no popups; launch opensnitch-ui to review
        my.security.osquery.enable = true; # Phase 4: scheduled persistence-surface queries
        my.security.auditd.enable = true; # Phase 4: trimmed forensic flight recorder
        my.security.auditd.laurel.enable = true; # Phase 4: LAUREL enriched-JSON audit log (overlay-fixed build)
        # Two weeks live on the SSD since 2026-09-02, because the nightly archive to the
        # vault is off (parked; the handoff notes) and this window is the only window. Sized from
        # the measured busy rate, 58 generations over three days: 256 x 256 MB = 64 GB
        # covers a fortnight like that; idle, the same budget holds far longer. LAUREL
        # rotates by size, not time, so this is the honest form of "two weeks".
        my.security.auditd.laurel.generations = 256;
        # Nightly, to ~/nixos-logs on the root SSD (the module's default). Off from
        # 2026-09-02 to 2026-09-03 while it still targeted the vault, which no longer
        # automounts; now it targets a disk that is always there.
        my.security.logArchive.enable = true;
        my.security.networkLog.enable = true; # The third stream: connections (measured 840/hr, 3.9 MB/day compressed)
        my.security.persistence.enable = true; # Phase 4: persistence alerts + persistence-report CLI
        my.security.privacyIndicator.enable = true; # Phase 4: OverSight-style mic/camera privacy dot (niri/Noctalia)
        my.security.manager.enable = true; # Part 4: `security-surface`, the confinement baseline report
        my.security.keyRotation.enable = true; # `rotate-keys`: roll every credential in one run (subsystems/security/key-rotation/)
        # TPM2 unlock of the root: the initrd tries the chip, the passphrase stays as the
        # fallback. The keyslot is enrolled by hand once (reinstall runbook, Part 6) and
        # re-enrolled after lanzaboote. See boot/tpm2-unlock.nix.
        my.boot.tpm2Unlock.enable = true;
        # Secure Boot (lanzaboote). Keys made 2026-09-03 (`sbctl create-keys`, Part 7
        # step 1 of the reinstall runbook); from here every generation is signed. The
        # firmware side (enrolment, Secure Boot on) follows in Part 7 steps 3 and 4.
        # See boot/secure-boot.nix.
        my.boot.secureBoot.enable = true;
        my.security.usbguard.enable = true; # Phase 5: USB allowlist (mode = observe until soak done)

        # The Windows disk belongs to Windows and is never mounted from here. ntfs3
        # ignores NTFS ACLs, so mounting it would hand anything running as the user the
        # registry hives and every Windows profile. Hiding it by disk serial also covers
        # its ESP and recovery partitions. The WD Blue and the T7 Shield are separate
        # physical disks and stay mountable; do not "simplify" this into an ntfs rule.
        my.security.hiddenDisks = [ "TPBF2503310120100275" ]; # T-FORCE TM8FPZ002T (dual-boot Windows)

        # The drives that stay visible (WD Blue, the T7 Shield) mount non-executable.
        # They hold data, never anything this machine should run in place.
        my.security.udisksMounts.noexec = true;

        # Update security, Part 2 (subsystems/security/plans/2026-08-08_os-update-security-plan.md):
        # Security Manager, the update pipeline. Weekly user timer pulls a candidate branch
        # (build-not-switch), scans and triages it; apply is always a deliberate
        # `security-manager apply` after the per-input quarantine (7d trusted / 30d unknown).
        # Also enables fwupd as the separate firmware door (security-manager firmware-apply).
        my.security.manager.updates.enable = true;

        # Auto-updating is paused while the system is being set up (2026-08-23): the
        # weekly pull timer stays unarmed; `security-manager pull` remains hand-run until then.
        my.security.manager.updates.autoPull = false;

        # Ingest security, Part 3 (subsystems/security/plans/2026-08-11_ingest-security-plan.md):
        # the scanner toolchain and its sandbox (phases I0 + I2). The `security-manager ingest`
        # pipeline itself (I1) is not built yet, so these are hand-callable building
        # blocks. canaryPaths is deliberately empty: a wrong entry hides a real leak,
        # so it stays unset until the planted-token paths are actually known.
        my.security.manager.ingest.enable = true;

        # Corpus policy for the migration batch. The rule this encodes: scan CODE, never
        # personal content. Everything that can execute or carry a credential stays in
        # scope; everything that is a thing the operator wrote or received is out.
        #
        # Learned the hard way, three times: content exists in more formats than the
        # obvious one. Excluding *.md left the same notes as .csv and .db beside them,
        # and excluding *.eml left 23.6k extensionless mail that only `file` magic could
        # see. Cut by tree as well as by extension, and verify with magic afterwards.
        # Whole trees, shadowed with an empty tmpfs inside the sandbox so a scanner
        # cannot reach them at all. This is the enforced half of the policy: skipPaths
        # below is a regex a scanner may or may not honour, these are simply not there.
        # Anything that is a directory rather than a pattern belongs here.
        my.security.manager.ingest.skipTrees = [
          "documents" # personal records
          "writing" # Scrivener manuscripts
          "notes/archive" # Evernote imports and backups, all pre-2025
          "business/client/01_archived" # ~23.6k extensionless mail files
        ];

        my.security.manager.ingest.skipPaths = [
          # Authored and received content, by format.
          "(?i)\\.(md|markdown|txt|org)$"
          "(?i)\\.(pdf|docx?|xlsx?m?|pptx?|rtf|odt|pages|numbers)$"
          "(?i)\\.(mbox|enex|eml|pst|olm)$"
          "(?i)\\.(csv|db|sqlite3?|canvas|mdb)$"

          # ... and by tree, because format rules alone kept missing it.
          "/notes/archive/" # Evernote imports and backups, all pre-2025
          "/Evernote/"
          "/_resources/" # Evernote note attachments
          # NOT anchored with ^. The scanner sees these under the sandbox mount point
          # (/batch/documents/...), so a start-of-string anchor never matches and the
          # rule is silently dead. Verified by counting findings with and without the
          # config on a planted-credential tree; see the first-run notes in
          # subsystems/security/plans/2026-08-11_ingest-security-plan.md.
          "(^|/)documents/" # personal records
          "(^|/)writing/" # Scrivener manuscripts
          "/\\.trash/" # deleted notes are still notes
          "/business/client/01_archived/" # ~23.6k extensionless mail files
        ];

        # Backup layer, and the whole of it: restic is the only backup tool here.
        # Both buckets exist, and each carries
        # its own application key scoped to that bucket with capabilities exactly
        # listBuckets,listFiles,readFiles,writeFiles. Verified against the API rather than
        # the console, by authorizing as each key and confirming it is refused when it
        # tries to list the other bucket.
        # Off since 2026-09-02: B2 is being sunset with the move to the Mac, and this box
        # is parked (the handoff notes). The last snapshots of both repositories were taken that
        # day, by hand, before this flipped. The declarations below stay as they were, so
        # turning this back on restores the exact shape.
        my.services.restic.enable = false;

        # The media vault: 4 TB WD Blue, LUKS2 + btrfs, mounted at /vault on first access.
        # M2 of subsystems/storage/2026-08-16_media-vault-plan.md; the disk was formatted
        # by hand at M1. UUIDs are of the LUKS CONTAINER and of the btrfs
        # INSIDE it, which are different things that lsblk prints next to each other.
        my.services.mediaVault.enable = true;
        my.services.mediaVault.luksUuid = "9ff8a400-a1ad-46c2-b363-5150138cb870";
        my.services.mediaVault.fsUuid = "da33c43d-0dfe-427f-9a67-21be85f7a972";
        # Parked 2026-09-02: the vault mounts by hand only. See the handoff notes.
        my.services.mediaVault.automount = false;

        # The HDD repo: M4 of the vault plan, deliberately not set until M3 had filled
        # the disk and a reboot had shown the vault unlocking and mounting on its own,
        # because pointing restic at a half-copied library would have snapshotted it
        # mid-migration. This one line is the whole wiring: the job, its
        # daily timer and its monthly verify timer all follow from it, and it is also what
        # starts requiring the restic/b2-env-hdd1 secret (in sops since Phase 0).
        #
        # The path is an automount, which is intended: restic's first read triggers the
        # unlock. It is also why the job errors rather than silently backing up an empty
        # directory if the disk is ever gone.
        my.services.restic.hdd1Path = "/mnt/hdd-1";

        # No Backrest, per the retirement decided in
        # subsystems/storage/2026-08-16_storage-health-plan.md. It bought a snapshot
        # browser and cost the only reason a B2 credential and the repo password had to
        # be user-readable, which put them in reach of anything running as the user.
        # What took its place is the Disk Manager below, which does the browsing over
        # `restic mount` with no server and no user-readable credential, and can also
        # answer for the disks underneath - which Backrest structurally could not.

        # Disk Manager (subsystems/storage/2026-08-16_storage-health-plan.md, S0 and S1):
        # the one place that answers "is my data okay?". Drive health, fill levels, the
        # vault's encryption and scrub state, restic job results, and the snapshot browser
        # that replaced Backrest.
        #
        # It exists because that plan opened by scoring the question one and a half out of
        # five: the backup rows were collected, the verify timers' results were surfaced
        # nowhere, no scrub was configured, and nothing at all watched any disk. Enabling
        # this turns on smartd (the sensor that did not exist) and the collector timer that
        # feeds the window.
        #
        # It OVERRIDES that plan's own rejection of "a separate application beside
        # Security Manager". The plan argued this was a section, not a program, and it was right
        # about the surface it had in mind. The surface that got built is every disk in the
        # machine plus the restore path, which is a concern of its own and sits beside a
        # file manager rather than inside a security suite. Security Manager keeps the security
        # posture and still shows its backup rows; the overlap is known and is the cheaper
        # half of the trade. Reasoning at the head of the module.
        my.storage.diskManager.enable = true;

        # The T7 Shield carries a Cryptomator vault from the lock-up of 2026-09-04
        # (subsystems/storage/2026-09-04_t7-lock.md); this is what opens it here.
        my.storage.cryptomator.enable = true;

        # The vault's LUKS header image, re-taken by rotate-keys after the 2026-09-03
        # keyslot roll and again on 2026-09-05 when the container was labelled hdd-1-luks
        # (labels live in the header). It lives beside the root SSD's header and the Secure Boot key tar
        # in nixos-files/drive-boot-keys/ on the vault and on the T7 (Bitwarden uploads
        # were broken that day; the rule is still Bitwarden). The Keys page watches that
        # this file still exists; nothing reads it, and while the vault is parked
        # (opened by hand, mediaVault.automount = false) the row reads missing. The date
        # in the name is when it was made and changes only when the header is re-taken,
        # which any key slot change requires - update this path then.
        my.storage.diskManager.luksHeaderBackup = "/mnt/hdd-1/nixos-files/drive-boot-keys/luks-header-hdd-1_2026-09-05_020236.img";

        # Dolphin's sidebar in two sections: System for the folders KDE puts there, and a
        # second one below it for ~/inbox that takes over the name Places. Neither the rename
        # nor the second section is a setting in KDE - the labels are compiled into kio - so
        # this patches kio and rebuilds every KDE package on the host from source. See
        # storage/file-manager/dolphin/.
        #
        # ON since 2026-08-28. It was off while the rebuild kept dying: the daemon built
        # sixteen packages at once and earlyoom killed it four times. base/nix.nix caps that
        # at four jobs now (cores left uncapped by decision), which is what made the build
        # finishable.
        #
        # The standing cost, which is the reason to reconsider rather than the reason it was
        # off: kio sits under every KDE package here, so this drops all of them out of the
        # binary cache - 72 derivations including krita - and any nixpkgs bump that moves
        # kio pays it again. The patch is written against kio 6.28.0's kfileplacesitem.cpp,
        # so a refactor upstream fails the whole system rebuild until the patch is fixed. If
        # that ever blocks an update, set this false and rebuild: kio returns from the cache
        # and the sidebar falls back to one Places section with ~/inbox as a plain entry.
        # See subsystems/file-management/2026-08-21_places-sidebar-sections.md.
        my.storage.dolphin.placesSections.enable = true;

        # NixOS Manager (subsystems/nixos-operations/plans/2026-08-17_nixos-manager-plan.md):
        # the other app. Generations, store, flake pins and package lookup, in a window
        # and on the CLI. It is the counterpart to Security Manager and not an extension of it:
        # Security Manager owns change that has not happened yet, this owns state that already
        # exists. Nothing here can update anything, on purpose.
        #
        # It exists because 333 generations had accumulated with no way to look at them,
        # and because pruning is deliberately manual here (base/nix.nix keeps
        # nix.gc.options empty so no timer ever deletes a generation). A manual policy is
        # only followed if the manual act is easy and shows its consequence first.
        my.nixos-management.enable = true;

        # Virtualization stack: full VMs (any OS, kernel-level isolation) and the
        # lightweight container tier. See modules/features/virtualization/.
        my.virtualization.libvirt.enable = true; # QEMU/KVM VMs; then `virsh net-start default` once
        my.virtualization.podman.enable = true; # rootless Podman containers (Docker-compatible)

        # niri (scrollable-tiling Wayland compositor) + Noctalia shell is the desktop, and as
        # of 2026-08-27 the only one: GNOME and Plasma were removed rather than left dormant.
        # See desktop/niri/ and subsystems/window-management/.
        my.desktop.environment = "niri";

        # Device Manager: the session peripherals - displays, sound, microphone, Bluetooth -
        # and the Moonlight stream, one window over the device-manager CLI (fifth app).
        # See desktop/device-manager/ and subsystems/device-management/.
        my.desktop.deviceManager.enable = true;

        # System Settings: the one window consolidating the five app faces, opened from the
        # gear in the bar or Mod+Shift+Period. The domain CLIs above stay the brains.
        # See desktop/system-settings/ and subsystems/system-settings/.
        my.desktop.systemSettings.enable = true;

        # Noctalia color scheme, pinned on each login over IPC (see desktop/niri/). Gunmetal is
        # this repo's custom scheme (noctalia-colorschemes.nix): a transparent-gunmetal surface with
        # a goldenrod active workspace and white inactive workspaces. (Catppuccin-Blue, the
        # prior Mocha-with-blue-accent scheme, is still shipped and selectable.)
        my.desktop.niri.colorScheme = "Gunmetal";

        # Where this machine is, for every consumer: the bar's weather card and the Mousam
        # weather app both read this one option. The coordinates are declared, not looked up,
        # so nothing is ever asked where this machine is: not the IP geolocator (pinned off),
        # not a geocoder, not the app's city search. These are Boulder's city center, which is
        # the right precision for a weather grid point; the name is only a label.
        # The time zone is separate and canonical in base/locale.nix.
        # See desktop/location.nix.
        my.desktop.location = {
          city = "Boulder, Colorado";
          latitude = "40.015";
          longitude = "-105.271";
          units = "imperial"; # degrees F, miles, inches, on every weather surface
        };

        # sRGB gamut clamp: patch niri to program the KMS color pipeline so the wide-gamut LG
        # panel stops oversaturating sRGB content. Runtime mode switching via
        # ~/.config/niri/srgb-clamp-mode; the module seeds it to `warm` (the 24/7 state,
        # warmth carried by the CTM) when absent, since no file means a bare clamp and the
        # pointer bake assumes warm. See desktop/niri/srgb-clamp/niri-srgb-clamp.nix.
        #
        # ON, but the daily mode applies NO gamut matrix. The 2026-08-27 entry of
        # subsystems/color-management/2026-07-05_srgb-clamp-results.md found the reference
        # was wrong: the Mac renders wide-gamut, this panel cannot reach it, and the
        # uncorrected panel is the closest match, so every clamp made it worse. Mode `warm`
        # keeps the KMS pipeline for the warmth CTM alone. The measured-primaries matrix
        # (35% of the EDID-derived one, dE 15.9 -> ~0 against the sRGB spec) stays available
        # as mode `clamp` for measurement work. Row sums are exactly 2^32 in every mode, so
        # grays and white pass through untouched and this cannot fight the DDC white point.
        my.desktop.niri.srgbClamp.enable = true;

        # The warm layer above that calibration: per-channel gamma multipliers held by
        # gamma-hold, meter-matched 2026-08-20 to the MacBook's lived white (True Tone +
        # f.lux) to within instrument noise on both axes. Retires the always-on wlsunset
        # night light, which could only move one axis and left a +0.0072 green cast;
        # wlsunset stays as the selectable fallback engine. Defaults carry the measured
        # multipliers, and the meter has been returned, so they cannot be re-derived.
        # Device Manager's Color page is the control surface. See
        # desktop/niri/warm-layer/ and subsystems/color-management/2026-08-21_lived-white-match.md.
        my.desktop.niri.warmLayer.enable = true;

        # Every panel rests at unity. The LG's warmth is carried by the clamp's `warm`
        # mode (the CTM, seeded below) since 2026-08-28, not by this ramp, and the pointer
        # bitmaps are baked for exactly that split: a warm ramp on top lands on the
        # pointer as well and turns it orange, which is what the 2026-09-03 fresh home
        # showed with no state file to say otherwise. Guest panels rest unwarmed because
        # the lived white was measured for the LG alone. The dial (Device Manager, Color)
        # still moves any of them at runtime; the measured multipliers remain its 100.
        my.desktop.niri.warmLayer.outputDefaults."DP-3" = "1.0 1.0 1.0";
        my.desktop.niri.warmLayer.outputDefaults."DP-2" = "1.0 1.0 1.0";
        my.desktop.niri.warmLayer.outputDefaults."HDMI-A-2" = "1.0 1.0 1.0";

        # The pointer, warmed to match the calibration above. The NVIDIA hardware cursor
        # plane joins the CRTC colour pipeline part way down: it misses DEGAMMA and the CTM,
        # which is where the whole warm white lives, so Adwaita's white outline stayed a cold
        # white against a warm desktop. The bitmaps carry those two stages pre-applied
        # instead, which costs nothing at runtime -- the alternative, niri's
        # disable-cursor-plane, buys the same pixels with a repaint per pointer move and
        # 16.7 ms of added pointer latency on DP-3. Safe to hard-code because the meter has
        # been returned and the matrix cannot be re-derived.
        #
        # PAIRED WITH the cursor block in desktop/niri/config.kdl, which is what niri reads
        # for its own pointer; the module asserts the two agree. See the drift notes in
        # desktop/niri/warm-pointer/ and subsystems/cursors/2026-08-28_pointer-warmth-baked.md.
        my.desktop.niri.warmPointer.enable = true;

        # Text rasterisation. The base is grayscale antialiasing with slight hinting, correct
        # at this density and the same choice macOS makes. What each toggle reaches and what
        # it costs is at the option in desktop/fonts.nix; the measurements are in
        # subsystems/typography/2026-08-15_font-improvements.md.
        #
        # OFF and untried. It must stay off during a colour measurement run, because it puts
        # real colour into glyph edges that the sRGB CTM above then transforms, so a run taken
        # with it on is not comparable to one taken with it off. It reaches only the browser.
        my.desktop.fontRendering.subpixel.enable = false;
        # ON since 2026-08-27. On its own this toggle does NOTHING -- measured, -0.5% ink,
        # indistinguishable from off. It is the curve below that darkens, and fonts.nix
        # asserts the pair stays together so this cannot be left half-set again.
        # Run subsystems/typography/tools/stem-darkening-ab.sh to see it. Only Ghostty
        # honours this -- Chromium and Qt Quick set the properties themselves and ignore the
        # environment. It is read from the PAM environment at session start, so a change here
        # needs a full login, not just a rebuild, and it applies to any session on this host.
        my.desktop.fontRendering.stemDarkening.enable = true;
        # This is the setting that actually darkens anything: +11.3% ink against darkening
        # off, measured one window at a time at a locked geometry, 0.00% spread over three
        # rounds. lucidglyph's curve was tried first at +34% and read bold rather than
        # darker, so this sits about a third of the way from off to that.
        #
        # It also keeps the default's hairline darkening instead of zeroing it the way
        # lucidglyph does. lucidglyph gives that up and buys it back with a fontconfig
        # embolden rule below 14px, which this machine does not ship because that rule reaches
        # the browser, GTK and Qt rather than only the terminal. Keeping the hairlines is what
        # makes skipping the embolden rule safe.
        my.desktop.fontRendering.stemDarkening.curve = "500,400,1000,375,2000,375,3000,0";

        # Right-click a workspace pill to name that lane (patches noctalia-shell's
        # Workspace context menu; editor + name validation live in the niri-desktops
        # plugin). See desktop/niri/noctalia-lane-rename/.
        my.desktop.niri.laneRename.enable = true;

        # Noctalia launcher patch. Its hold-to-cycle half is dead code since the
        # chords retired for the Mod+Tab quick switcher (2026-08-22); it stays for
        # its second half, which keeps the stock ">win" provider from leaking
        # hidden-desktop windows into the static menus. See desktop/niri/switcher-cycle/.
        my.desktop.niri.switcherCycle.enable = true;

        # Stop drawing the empty lane niri always keeps at the bottom of every output,
        # in the overview and in the bar pills, until it is the lane you are standing on.
        # Going down from the last lane brings it in, going back up takes it away, and
        # that step IS the new-lane affordance.
        #
        # Off for a day (2026-08-23) because leaving the spare left it on screen for the
        # whole switch animation and then popped it, which read as a lane lingering
        # behind you. The patch now cuts it on the frame the switch starts when the
        # overview is up, so it goes when you go. Patches niri and noctalia-shell.
        # See desktop/niri/hide-spare-lane/.
        my.desktop.niri.hideSpareLane.enable = true;

        # Every live MPRIS player as a controllable row in the media panel (patches
        # noctalia-shell) - pause one thing and resume another without blind-switching
        # by name first. See desktop/niri/noctalia-media-sessions/.
        my.desktop.niri.mediaSessions.enable = true;

        # Reconnect the shell's niri event stream after a kick (patches noctalia-qs).
        # niri drops readers that fall behind and the stock module never re-dialed, so
        # one kick froze every pill, focus and overview state at kick-time values for
        # the rest of the session. See desktop/niri/quickshell-niri-reconnect/.
        my.desktop.niri.quickshellNiriReconnect.enable = true;

        # OFF: the two-minute session snapshot, the login restore, and the
        # closed-window tracker. The first real reboot restored a session that was not worth
        # having (empty terminals, a squeezed monitoring grid, one lane lost outright), for
        # reasons that are design rather than bugs. Off means no window comes back.
        # The SHAPE does: niri-desktops rebuilds the desktops and their
        # lanes empty at every niri start, from its own settings rather than a snapshot.
        # The wslayout CLI, app and presets are untouched and still work by hand.
        # Flip back to true to resume the snapshot; its bind and tracker are separate now.
        # See subsystems/recovery/2026-08-16_session-recovery-plan.md.
        my.desktop.niri.sessionRecovery.enable = false;

        # Every niri start opens ONE workspace with ONE lane. The plugin would rebuild
        # the previous session's workspaces and lanes, empty; by request (2026-09-03)
        # that shape is not wanted either. See desktop/niri/niri-desktops/fresh-session.nix.
        my.desktop.niri.freshSession.enable = true;

        # The reopen half is on its own switch: wslayout-track feeds
        # the undo stack behind Mod+Shift+T (config.kdl), needing nothing from the snapshot
        # above. Plan R7 kept exactly this piece.
        my.desktop.niri.reopenClosed.enable = true;

        # Pad the tray capsule so the programs showing a tray icon read as one group,
        # matching the padding every other bar capsule already has.
        # See desktop/niri/noctalia-tray-group/.
        my.desktop.niri.trayGroup.enable = true;

        # Drag a tray icon to reorder it. The order is written into the repo
        # (noctalia-tray-order/state/order.json), so it is version controlled and
        # travels to another machine. See desktop/niri/noctalia-tray-order/.
        my.desktop.niri.trayOrder.enable = true;

        # Bar glyphs back at their pre-compact size: the compact density shrank every
        # capsuleHeight-derived icon while the sc- plugin icons stayed fixed 13pt.
        # See desktop/niri/noctalia-bar-glyphs/.
        my.desktop.niri.barGlyphs.enable = true;

        # Notification toast aligned to the window grid: card top on the focused
        # window's top line, side edge on the window gutter (16, niri's layout gap).
        # See desktop/niri/noctalia-toast-align/.
        my.desktop.niri.toastAlign.enable = true;

        # Notifications that must be dismissed by hand instead of expiring on their own.
        # Stock Noctalia expires everything, critical included (15s), unless the sender
        # asked for -t 0, so a message worth acting on vanishes at the same rate as one
        # that is not. See desktop/niri/noctalia-sticky-notifications.nix.
        #
        # Thunderbird is listed for its calendar reminders. Calendar alarms open
        # Thunderbird's own dialog and never reach the notification daemon; what arrives
        # here is the blanket 15-minute notice set by calendar.notifications.times in
        # comms/thunderbird.nix. See subsystems/notifications/.
        my.desktop.niri.stickyNotifications.enable = true;
        my.desktop.niri.stickyNotifications.patterns = [ "Thunderbird" ];

        # Clicking a notification card takes you to the window that sent it, the same way
        # Mod+Alt+Tab does. Stock Noctalia already tries, by app name and with a plain
        # focus-window, which cannot separate two windows of one app and cannot cross a
        # workspace at all: so a click on anything living on another desktop read as the
        # click doing nothing. See desktop/niri/notification-jump/.
        my.desktop.niri.notificationJump.clickToJump = true;

        # Lock screen clock: folded into the header card's date line in the same format
        # the bar uses, replacing the stock stacked 24-hour block in the card's corner.
        # See desktop/niri/noctalia-lock-clock/.
        my.desktop.niri.lockClock.enable = true;

        # Session menu: an action this machine cannot perform is not offered at all, rather
        # than counting its countdown down and silently doing nothing. Hibernate is the one
        # that qualifies here. See desktop/niri/noctalia-session-menu/.
        my.desktop.niri.sessionMenuUnavailable.enable = true;

        # Clipboard history (Mod+Alt+C) pastes on Enter instead of only copying, and the
        # paste chord is chosen from the focused window: Ctrl+Shift+V into a terminal,
        # Ctrl+V into a GTK/Qt field. Without this the stock hardcoded Ctrl+Shift+V pastes
        # into shells and browsers and silently does nothing in native text entries.
        # See desktop/niri/noctalia-smart-paste.nix and desktop/niri/niri-clipboard.nix.
        my.desktop.niri.smartPaste.enable = true;

        # Keybind cheatsheet: keep each key label legible against its own pill. Gunmetal
        # sets mSecondary to pure white for the workspace pills, and the plugin paints the
        # Ctrl pill with mSecondary and its label white, so Ctrl rendered as an empty box
        # in every Hyper chord. See desktop/niri/noctalia-keybind-cheatsheet.nix.
        my.desktop.niri.cheatsheetContrast.enable = true;

        # Keybind cheatsheet, other direction: arm the crosshair in its header and the next
        # chord pressed is reported instead of run, filtering the sheet to that one bind.
        # Needs the compositor to stand down over zwp_keyboard_shortcuts_inhibit_v1, so the
        # two dictation binds (allow-inhibiting=false) stay unprobeable on purpose, and what
        # a chord reports is what niri was handed after the mac-keys xremap layer, not what
        # the keycap says. See desktop/niri/noctalia-keybind-cheatsheet.nix.
        my.desktop.niri.cheatsheetKeyProbe.enable = true;

        # While a fullscreen window is focused the desktop gets out of its way: niri's binds
        # drop to a fullscreen set (so Mod+Q cannot close a game), an unfocused fullscreen
        # app goes silent. Dictation is NOT swapped any more: its key is Right Ctrl, which no
        # game binds, so voxtype just keeps running. See desktop/niri/fullscreen-focus/ and
        # subsystems/window-management/window-behavior/2026-08-13_gaming-keybind-isolation.md.
        my.desktop.niri.fullscreenFocus.enable = true;

        # A picture-in-picture player follows you between lanes instead of staying on the
        # one that spawned it, which is the macOS behaviour and the one thing niri 26.04
        # cannot do on its own. Chrome's PiP window is the default match and config.kdl
        # floats it. See desktop/niri/sticky-windows/ and
        # subsystems/window-management/window-behavior/2026-08-17_media-pip-across-workspaces.md.
        my.desktop.niri.stickyWindows.enable = true;

        # Caps Lock -> Hyper AND macOS-style Super copy/paste everywhere, via app-aware xremap.
        # macKeys supersedes the keyd-based capsHyper and turns it off (two evdev grabbers would
        # fight): xremap does the same Caps->Hyper remap PLUS Super+C/V/Shift+V/X/A/Z -> Ctrl+...
        # for GUI apps, exempting ghostty (where Ctrl+C must stay SIGINT). The terminal and
        # compositor sides live in dev/shell/ghostty.nix and desktop/niri/config.kdl. See
        # input/mac-keys.nix.
        my.input.capsHyper.enable = false;
        my.input.macKeys.enable = true;

        # Two mice share this desk and must feel identical. The Terra Pro is a gaming mouse and
        # resolves finer than the MX Master, so without these declarations libinput takes both
        # for 1000 DPI and the Terra Pro's extra counts read as a permanently faster pointer.
        # Only the RATIO between the two matters, so a wrong absolute pair still feels right.
        # Re-measure whenever either mouse's own DPI changes. See
        # input/mouse-dpi/mouse-dpi.nix.
        my.input.mouseDpi = {
          enable = true;
          devices = {
            # The Teevolution Terra Pro, wired. It reports itself under its controller vendor's
            # name (compx), which is the string the hwdb match needs, not the brand on the box.
            #
            # 1600 is READ OFF THE MOUSE, not inferred. Its firmware holds four DPI stages,
            # 400/1600/1600/3200, and it currently sits on the second. The underside button
            # cycles them, so one press silently makes this number wrong and unmatches the two
            # mice. Nothing here can detect that; suspect it first if the Terra Pro ever feels
            # off again. Setting the stage count to 1 in the configurator makes it unpressable.
            #
            # That configurator, https://www.controlhub.top/teevolink/, is both where the value
            # is read and where it is locked. It is a WebHID page needing a Chromium browser,
            # and it can only see the mouse because allowHidAccess opens its raw HID nodes to
            # the logged-in user.
            "compx Teevo Terra Pro" = {
              bus = "usb";
              vendor = "3554";
              product = "f522";
              dpi = 1600;
              allowHidAccess = true;
            };
            # Logitech's stock setting, and the value libinput already assumed for it. Declared
            # anyway so the pair is one readable table instead of one number plus a default.
            "Logitech MX Master 3S" = {
              bus = "bluetooth";
              vendor = "046d";
              product = "b034";
              dpi = 1000;
            };
          };
        };

        # Both peripherals keep their settings in firmware and expose them only through a
        # vendor WebHID page, so give each a launcher entry instead of a bookmark nobody
        # finds. Purely a shortcut: deleting this changes no device setting, because the
        # devices remember their own. See input/web-configurators.nix.
        my.input.webConfigurators = {
          teevolution = {
            name = "Teevolution Terra Pro";
            url = "https://www.controlhub.top/teevolink/";
            description = "Mouse DPI, polling rate and debounce";
            icon = "input-mouse";
          };
          nuphy = {
            name = "NuPhy Air75 V3";
            # The configurator itself, not nuphy.io, which is the marketing page it is
            # reached from and which does not touch the keyboard. The #/mode fragment is
            # part of the address: the app is a hash-router, so dropping it lands on the
            # tool's own front page instead of the mode editor.
            url = "https://drive.nuphy.io/v1/#/mode";
            description = "Keyboard layout and lighting";
            icon = "input-keyboard";
            # The board claims four hidraw nodes and the configurator needs the
            # vendor-defined one; matching on the USB id covers all four.
            hid = {
              vendor = "19f5";
              product = "1028";
            };
          };
        };

        # Desktop power policy (see modules/features/power/). This workstation stays awake
        # and at full speed: always the high-performance profile, and never auto-suspend or
        # blank from inactivity. Applies under whichever desktop is active. The screen still
        # locks after 15 idle minutes - awake is a performance choice, unattended-and-unlocked
        # is not.
        my.power.performance.enable = true;
        my.power.preventIdle.enable = true;
        my.power.autoLock.minutes = 15;
      }
      (
        { config, ... }:
        {
          # Both backup copies of this repo, fast-forwarded after a rotation so no drive
          # keeps a secrets.yaml that only the retired age key can open.
          # The T7 path is inside its Cryptomator vault, so it exists only while the vault
          # is unlocked in the app; rotate-keys reports a missing checkout and moves on.
          my.security.keyRotation.syncTargets = [
            "/mnt/hdd-1/nixos-files/nixos"
            "${config.my.user.home}/.local/share/Cryptomator/mnt/encrypted/nixos-files/nixos"
          ];
        }
      )
    ];
  };
}
