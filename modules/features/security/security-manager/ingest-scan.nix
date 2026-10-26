# Ingest scanner toolchain (ingest security plan Part 3, phase I2).
# The scanners the data door runs over a staged batch, plus the containment they run
# inside. This file owns the TOOLS and their sandbox. It does not own the pipeline:
# `security-manager ingest` (phase I1) is a separate build that does not exist yet, so these are
# the building blocks it will call, usable by hand until then.
#
# Why this is a module and not a package list: every scanner here is a parser eating
# attacker-controlled bytes, which is the exact shape of the thing being defended
# against. ClamAV alone shipped 14 parser CVEs between March and August 2026. The
# sandbox is the point; the packages are incidental to it.
#
# ClamAV runs with NO daemon and NO freshclam timer, per the plan's skip table: a
# resident on-access scanner is net attack surface on a single-operator box. Signatures
# are fetched on demand into a user-owned database directory instead. That is also
# fresher than a timer would be, because an ingest scan is a rare deliberate act and the
# fetch rides along with it.
#
# Staging lives outside $HOME (phase I0). That placement is the single highest-value
# control in the plan and it does not depend on any scanner detecting anything: nothing
# thumbnails, indexes, syncs, or backs up a batch until it is deliberately promoted.
{
  flake.modules.nixos.security-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # The ingest options live under my.security.manager.ingest; a sibling of the
      # update pipeline's .updates subtree, not a child of it.
      icfg = config.my.security.manager.ingest;

      # Signature database. Kept beside the staging tree rather than in /var/lib/clamav
      # so the whole ingest surface is one directory the operator owns, and so nothing
      # here collides with services.clamav if it is ever enabled for another reason.
      clamavDb = "${icfg.stateDir}/clamav-db";

      freshclamConf = pkgs.writeText "security-manager-freshclam.conf" ''
        DatabaseDirectory ${clamavDb}
        DatabaseMirror database.clamav.net
        # Foreground, single run. There is no daemon to notify and no timer behind this.
        Foreground yes
        NotifyClamd no
      '';

      # Secret scanning has to know what it is allowed to ignore, or the operator learns
      # to scroll past secret findings, which is worse than not scanning. Planted canary
      # tokens are the known-noise case here (see my.security.manager.ingest.canaryPaths).
      # Media and archives are skipped by path, not by hoping gitleaks is fast. A secret
      # cannot hide in an h264 stream in a form a regex would find, and a corpus is
      # mostly video by weight, so scanning it is hours of disk read for zero findings.
      # This also keeps the [allowlist] block non-empty, which gitleaks requires: it
      # rejects an empty allowlist outright and every scan would fail to start.
      skipExtensions = [
        "mp4"
        "mov"
        "mkv"
        "avi"
        "m4v"
        "wmv"
        "flv"
        "mpg"
        "mpeg"
        "webm"
        "mp3"
        "m4a"
        "m4b"
        "wav"
        "aac"
        "flac"
        "aiff"
        "ogg"
        "wma"
        "opus"
        "jpg"
        "jpeg"
        "png"
        "heic"
        "gif"
        "tiff"
        "tif"
        "bmp"
        "webp"
        "psd"
        "raw"
        "cr2"
        "nef"
        "dng"
        "exr"
        "xmp"
        "cfa"
        "ai"
        "zip"
        "rar"
        "7z"
        "tar"
        "gz"
        "bz2"
        "xz"
        "iso"
        "cab"
        "dmg"
        "pkg"
      ];

      # Categories no ingest scan should ever read, regardless of corpus. A secret cannot
      # hide in these in a form a regex would find, and together they are most of the
      # bytes and most of the file count.
      universalSkips = [
        "(?i)\\.(${lib.concatStringsSep "|" skipExtensions})$" # media and archives
        "/\\.git/objects/" # git object store: zlib blobs, unreadable and enormous
        "/\\.(svn|hg)/" # other VCS object stores
        "\\.pyc$" # compiled bytecode
        "/__pycache__/"
        "/node_modules/"
      ];

      gitleaksConf = pkgs.writeText "security-manager-gitleaks.toml" ''
        title = "security-manager ingest"

        [extend]
        useDefault = true

        [allowlist]
        description = "Categories with no findable secrets, plus operator-declared skips and canary tokens."
        paths = [
        ${lib.concatMapStringsSep "\n" (p: "  '${p}',") (
          universalSkips ++ icfg.skipPaths ++ icfg.canaryPaths
        )}
        ]
      '';

      # Run one scanner over one batch, contained. Findings come out on stdout: the
      # sandbox has no writable path into the host by design, so a scanner cannot leave
      # anything behind and the caller owns where the report lands.
      #
      # --unshare-all is what makes this worth having. It removes the network, so a
      # parser bug in clamscan cannot become an outbound connection. Verified to work
      # unprivileged on this machine; hardening.nix deliberately keeps unprivileged user
      # namespaces enabled, and removing them would break this.
      #
      # The memory cap is a systemd scope rather than `ulimit -v`, because Go binaries
      # (gitleaks, trufflehog) reserve enormous virtual address space at startup and die
      # under an address-space rlimit. MemoryMax caps resident pages, which is the thing
      # actually worth bounding.
      sandbox = pkgs.writeShellApplication {
        name = "security-manager-ingest-sandbox";
        runtimeInputs = [
          pkgs.bubblewrap
          pkgs.coreutils
          pkgs.systemd
        ];
        text = ''
          if [ "$#" -lt 2 ]; then
            echo "usage: security-manager-ingest-sandbox <batch-dir> <command> [args...]" >&2
            echo "  runs <command> with <batch-dir> mounted read-only at /batch," >&2
            echo "  no network, a ${icfg.sandbox.timeout} timeout and a ${toString icfg.sandbox.memoryMaxMb}M memory cap." >&2
            exit 2
          fi

          batch=$1
          shift

          if [ ! -d "$batch" ]; then
            echo "security-manager-ingest-sandbox: not a directory: $batch" >&2
            exit 2
          fi
          batch=$(realpath "$batch")

          # Resolve the scanner to an absolute path on the HOST, before entering the
          # sandbox: inside, PATH carries only this wrapper's own runtimeInputs, so a
          # bare `file` or `clamscan` would not resolve.
          #
          # Deliberately NOT realpath'd. Coreutils ships one multi-call binary with a
          # symlink per applet, so resolving the link collapses `touch` to `coreutils`
          # and the tool loses its own name from argv[0]. The system profile is bound
          # read-only below instead, which keeps the symlink chain intact.
          cmd=$1
          shift
          if ! resolved=$(command -v "$cmd" 2>/dev/null); then
            echo "security-manager-ingest-sandbox: command not found: $cmd" >&2
            exit 127
          fi

          # The signature database is bound only when it exists, so the sandbox is still
          # usable for the non-ClamAV scanners before the first signature fetch.
          clamavBind=()
          if [ -d "${clamavDb}" ]; then
            clamavBind=(--ro-bind "${clamavDb}" "${clamavDb}")
          fi

          # Excluded trees are shadowed with an empty tmpfs, so a scanner cannot open
          # them at all. This is deliberately NOT a scanner-config setting and NOT a
          # flag: the list is baked in from my.security.manager.ingest.skipTrees at build
          # time, so nothing the caller passes can widen it.
          #
          # That matters because the caller is expected to be an agent. A scanner config
          # is advice; a missing mount is a fact. It is the same rule-floor principle the
          # ingest plan applies to verdicts: the agent may narrow scope, never widen it.
          #
          # Prevention rather than detection, and it replaces the failure this repo has
          # already hit twice: a scope rule that looked correct, matched nothing, and
          # reported nothing when it failed.
          shadow=()
          for t in ${lib.escapeShellArgs icfg.skipTrees}; do
            if [ -e "$batch/$t" ]; then
              shadow+=(--tmpfs "/batch/$t")
            fi
          done

          exec systemd-run --user --scope --quiet \
            --property=MemoryMax=${toString icfg.sandbox.memoryMaxMb}M \
            --property=MemorySwapMax=0 \
            -- timeout --signal=TERM --kill-after=30s ${icfg.sandbox.timeout} \
            bwrap \
              --ro-bind /nix/store /nix/store \
              --ro-bind "$batch" /batch \
              "''${shadow[@]}" \
              "''${clamavBind[@]}" \
              --proc /proc \
              --dev /dev \
              --tmpfs /tmp \
              --tmpfs /run \
              --ro-bind /run/current-system/sw /run/current-system/sw \
              --ro-bind ${gitleaksConf} /etc/security-manager/gitleaks.toml \
              --unshare-all \
              --die-with-parent \
              --new-session \
              --chdir /batch \
              -- "$resolved" "$@"
        '';
      };

      # Supervises a long scan and halts it on a fault, rather than letting it burn an
      # hour producing something that has to be thrown away. Tree exclusions are already
      # unbypassable (see the shadow mounts above), so this covers what a mount cannot:
      #
      #   STALLED  no bytes read across N polls while a scanner is alive
      #   DEAD     no scanner and no supervisor, with no completion recorded
      #   LEAK     a scanner holds a regular file open under an excluded tree. Should be
      #            impossible now; kept because "impossible" is a claim, and a cheap
      #            check that never fires is the correct cost for finding out it was wrong
      #
      # Matters most when the caller is an agent: an unattended run that quietly does the
      # wrong thing for an hour is worse than one that stops and says so.
      watchdog = pkgs.writeShellApplication {
        name = "security-manager-ingest-watchdog";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.procps
          pkgs.gnugrep
          pkgs.gawk
        ];
        text = ''
          interval=''${AIRLOCK_WATCHDOG_INTERVAL:-60}
          stallLimit=''${AIRLOCK_WATCHDOG_STALL:-5}
          excluded=${
            lib.escapeShellArg (
              if icfg.skipTrees == [ ] then
                "\0no-trees-declared\0"
              else
                "/(${lib.concatStringsSep "|" icfg.skipTrees})/"
            )
          }

          say() { echo "[$(date +%H:%M:%S)] watchdog: $*"; }
          say "up. interval ''${interval}s, stall limit $stallLimit."

          last=0
          stalled=0
          while true; do
            pid=$(pgrep -x 'gitleaks|yara|clamscan|b3sum|file' 2>/dev/null | tail -1) || true

            if [ -z "$pid" ]; then
              say "no scanner running; nothing to supervise."
              exit 0
            fi

            name=$(ps -o comm= -p "$pid" 2>/dev/null || echo "?")
            bytes=$(awk '/^read_bytes/{print $2}' /proc/"$pid"/io 2>/dev/null || echo 0)

            # readlink per fd rather than `ls -l | grep`: filenames in this corpus contain
            # spaces, quotes and newlines, and ls output cannot be parsed safely.
            leak=$(
              for fd in /proc/"$pid"/fd/*; do
                target=$(readlink "$fd" 2>/dev/null) || continue
                case "$target" in
                  /batch/*) [ -f "$target" ] && printf '%s\n' "$target" ;;
                  *) : ;;
                esac
              done | grep -E "$excluded" | head -3
            ) || true
            if [ -n "$leak" ]; then
              say "LEAK: $name has an excluded file open. Halting."
              printf '  %s\n' "$leak"
              kill -TERM "$pid" 2>/dev/null || true
              exit 2
            fi

            if [ "$bytes" -le "$last" ]; then
              stalled=$(( stalled + 1 ))
              say "$name: no progress ($stalled/$stallLimit), $(( bytes / 1000000 )) MB read"
              if [ "$stalled" -ge "$stallLimit" ]; then
                say "STALLED: $name made no progress for $stallLimit polls. Halting."
                kill -TERM "$pid" 2>/dev/null || true
                exit 3
              fi
            else
              stalled=0
              say "$name: +$(( (bytes - last) / 1000000 )) MB, $(( bytes / 1000000 )) MB total"
            fi
            last=$bytes
            sleep "$interval"
          done
        '';
      };

      # Signature refresh. Deliberately OUTSIDE the sandbox, because it is the one step
      # that legitimately needs the network. Run it immediately before a scan; there is
      # no timer keeping it warm.
      signatures = pkgs.writeShellApplication {
        name = "security-manager-ingest-signatures";
        runtimeInputs = [
          pkgs.clamav
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${clamavDb}"
          echo "security-manager: refreshing ClamAV signatures into ${clamavDb}"
          # 1 means "already up to date", which is success for our purposes.
          freshclam --config-file=${freshclamConf} --datadir="${clamavDb}" || [ "$?" -eq 1 ]
          echo "security-manager: signatures ready"
        '';
      };
    in
    {
      options.my.security.manager.ingest = {
        enable = lib.mkEnableOption "ingest scanner toolchain and its sandbox (ingest security plan Part 3)";

        stateDir = lib.mkOption {
          type = lib.types.str;
          # Renamed with the suite 2026-08-23. Scans made under the old name remain at
          # /var/lib/airlock/ingest, and the records that cite them point there; only
          # new runs land here.
          default = "/var/lib/security-manager/ingest";
          description = ''
            Where batches are staged and the signature database lives. Must stay outside
            $HOME: the whole point is that no thumbnailer, indexer, sync client, or
            backup job sees a batch before it is deliberately promoted.
          '';
        };

        owner = lib.mkOption {
          type = lib.types.str;
          default = config.my.user.name;
          defaultText = lib.literalExpression "config.my.user.name";
          description = ''
            User owning the staging tree. The plan rejects a separate ingest uid on
            purpose: only nixos-rebuild is NOPASSWD here, so a dedicated user would add
            a password prompt to every command in exchange for protection the accepted
            single-operator posture does not claim.
          '';
        };

        skipTrees = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [
            "documents"
            "writing"
          ];
          description = ''
            Directories, relative to the batch root, that a scanner must not be able to
            open. Each is shadowed with an empty tmpfs inside the sandbox, so the files
            are not merely filtered out, they are not reachable.

            Prefer this over skipPaths for anything that is a whole tree. skipPaths is a
            regex handed to a scanner, which means it fails silently when it does not
            match; a shadowed mount cannot fail silently, because the directory is
            visibly empty. Both this repo's scope escapes were skipPaths rules that
            looked right and matched nothing.

            Deliberately not overridable at the command line. The expected caller is an
            agent, and an agent must be able to narrow scope but never widen it.
          '';
        };

        skipPaths = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [
            "(?i)\\.(md|pdf|docx?)$"
            "/business/client/01_archived/"
          ];
          description = ''
            Regexes for paths this operator has decided not to scan, on top of the
            universal media/archive/VCS skips the module already applies. Policy, not
            safety: markdown cannot execute and a decade of mail is a deliberate choice
            to leave alone, but both are legitimate things to scan if you want them.

            Set this rather than filtering the file list separately. The scan set and
            this allowlist have to agree, and the way they drift apart is one of them
            being edited and the other forgotten.
          '';
        };

        canaryPaths = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "crypto/.*" ];
          description = ''
            Regexes for paths holding deliberately planted canary tokens, excluded from
            gitleaks findings. Leave empty until the real list is known: a wrong entry
            here silently hides a real leak, which is the one failure this whole door
            exists to prevent.
          '';
        };

        sandbox = {
          timeout = lib.mkOption {
            type = lib.types.str;
            default = "6h";
            description = "Wall-clock cap per scanner invocation, as a timeout(1) duration.";
          };

          memoryMaxMb = lib.mkOption {
            type = lib.types.ints.positive;
            default = 4096;
            description = ''
              Resident memory cap per scanner invocation, in MiB, enforced as a systemd
              scope. A decompression bomb should kill its own scanner, not the desktop.
            '';
          };
        };
      };

      # Coupled to the update pipeline's enable exactly as it was to airlock.enable
      # before the rename: the ingest door is part of the suite, not free-standing.
      config = lib.mkIf (config.my.security.manager.updates.enable && icfg.enable) {
        # Staging outside $HOME (phase I0). 0700 so a batch is not world-readable while
        # it sits unreviewed; the corpus is personal data before it is anything else.
        systemd.tmpfiles.rules = [
          "d ${icfg.stateDir} 0700 ${icfg.owner} users - -"
          "d ${clamavDb} 0700 ${icfg.owner} users - -"
          # Brave's download directory (browsers/brave.nix). Every browser download lands
          # here unreviewed and leaves only by a deliberate copy into $HOME.
          "d ${icfg.stateDir}/downloads 0700 ${icfg.owner} users - -"
        ];

        environment.systemPackages = [
          sandbox
          signatures
          watchdog

          # Typing. `file` is the bucketing engine: extensions are a claim, magic is
          # evidence, and a disagreement between them is itself a finding.
          pkgs.file

          # Hashing. BLAKE3 is read-bound on NVMe, so a manifest costs disk speed and
          # not much else. Feeds dedup, the transfer proof, and post-promotion verify.
          pkgs.b3sum

          # Carrier malware. Weighted toward Windows signatures, which suits a corpus
          # coming off a Windows machine. Detection is partial (~60% on commodity
          # samples), so this is "do not re-share it", never a guarantee.
          pkgs.clamav

          # Pattern rules for the cases signatures miss, notably web shells in old site
          # backups and obfuscated loaders.
          pkgs.yara

          # Secrets, the finding class with the highest real hit rate over a decade of
          # accumulated notes. Two engines because they disagree usefully: gitleaks is
          # regex/entropy over paths, trufflehog additionally verifies live credentials.
          pkgs.gitleaks
          pkgs.trufflehog

          # Office macros and PDF active content (olevba, oleid). The documents bucket
          # is scanned by tools only and never read by an agent, so a boolean verdict
          # per file is exactly the right output shape.
          pkgs.oletools

          # Archive listing (bsdtar from libarchive): zip, 7z, rar, tar and iso, read
          # without extracting, so a `../` path or an absolute symlink is seen before
          # anything is unpacked. It parses attacker bytes too, so run it through the
          # sandbox: `security-manager-ingest-sandbox <dir> bsdtar -tvf <archive>`.
          pkgs.libarchive

          # NFD to NFC filename normalization. macOS stores decomposed filenames and
          # Linux does not normalize, so accented names arrive looking correct and
          # failing lookups. Needed here because the corpus transited a Mac.
          pkgs.convmv
        ];

        # The gitleaks config is referenced by path rather than installed, so the
        # pipeline passes `--config` explicitly and an accidental bare `gitleaks` run
        # does NOT silently inherit the canary allowlist.
        environment.etc."security-manager/gitleaks.toml".source = gitleaksConf;
      };
    };
}
