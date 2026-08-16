# Free kernel and host hardening (endpoint security plan Part 1, Layer 2 / Phase 1).
# The zero-cost subset only: attack-surface removal and exploit-mitigation switches
# that cost ~nothing at runtime. Deliberately NOT the (now-removed) hardened profile
# or linux_hardened kernel: those turned off SMT, swapped the allocator, and disabled
# browser sandboxing for real performance loss. See
# subsystems/security/plans/2026-08-08_endpoint-security-plan.md Layer 2 for the full rationale and
# for what is deliberately kept ON (SMT, mitigations=auto, unprivileged userns, the
# default kernel and allocator).
{
  flake.modules.nixos.hardening =
    { config, lib, ... }:
    let
      cfg = config.my.security.hardening;
    in
    {
      options.my.security.hardening.enable =
        lib.mkEnableOption "free kernel/sysctl hardening (zero-cost attack-surface reduction)";

      config = lib.mkIf cfg.enable {
        # Sysctl hardening. All free. Two have dev-visible edges (documented at each):
        # attaching a debugger to a running process and profiling with perf both need
        # sudo after this. Launching a program under gdb still works unprivileged.
        boot.kernel.sysctl = {
          "kernel.kptr_restrict" = 2; # hide kernel pointers from /proc (exploits need the map)
          "kernel.dmesg_restrict" = 1; # non-root cannot read the kernel log
          "kernel.unprivileged_bpf_disabled" = 1; # only root may call bpf() (root eBPF for osquery/opensnitch still works)
          "net.core.bpf_jit_harden" = 2; # harden the BPF JIT rather than disable it
          "kernel.yama.ptrace_scope" = 1; # a process may only ptrace its own children; attaching to a running PID needs sudo
          "kernel.perf_event_paranoid" = 3; # perf profiling needs sudo
          "kernel.sysrq" = 0; # disable the magic SysRq key (physical-access surface; travel machine)

          # Network path hardening: reject spoofed source addresses and ignore ICMP
          # redirects (a classic MITM primitive). Free.
          "net.ipv4.conf.all.rp_filter" = 1;
          "net.ipv4.conf.default.rp_filter" = 1;
          "net.ipv4.conf.all.accept_redirects" = 0;
          "net.ipv4.conf.default.accept_redirects" = 0;
          "net.ipv4.conf.all.send_redirects" = 0;
          "net.ipv6.conf.all.accept_redirects" = 0;
          "net.ipv6.conf.default.accept_redirects" = 0;
          "net.ipv4.conf.all.accept_source_route" = 0;
          "net.ipv6.conf.all.accept_source_route" = 0;
        };

        # Boot-time exploit mitigations. Free to ~1%. init_on_alloc zeroes freshly
        # allocated pages (kills a class of uninitialized-memory bugs) and is a mainstream
        # distro default; init_on_free is deliberately skipped as the one expensive half.
        # These apply on the NEXT reboot, not at switch.
        boot.kernelParams = [
          "slab_nomerge" # do not merge slab caches (harder heap grooming)
          "page_alloc.shuffle=1" # randomize the page allocator freelist
          "randomize_kstack_offset=on" # per-syscall kernel stack offset randomization
          "vsyscall=none" # remove the legacy fixed-address vsyscall page
          "debugfs=off" # disable debugfs (broad kernel-internals surface)
          "init_on_alloc=1" # zero pages on allocation
        ];

        # Attack-surface removal: refuse to autoload dead network protocols, museum
        # filesystems, ham-radio stacks, and the vivid test driver (a known CVE source).
        # A malicious USB device or crafted packet can otherwise trick the kernel into
        # autoloading one of these. Free. squashfs/udf/vfat are intentionally NOT here
        # (AppImage, optical media, ESP). Loading a module still works if ever needed.
        boot.blacklistedKernelModules = [
          # Dead/rare network protocols
          "dccp"
          "sctp"
          "rds"
          "tipc"
          "n-hdlc"
          "ax25"
          "netrom"
          "rose"
          "decnet"
          "econet"
          "af_802154"
          "ipx"
          "appletalk"
          "psnap"
          "p8023"
          "p8022"
          "can"
          "atm"
          # Museum filesystems
          "cramfs"
          "freevxfs"
          "jffs2"
          "hfs"
          "hfsplus"
          # Known-vulnerable test driver
          "vivid"
        ];

        # Protect the running kernel image: disables kexec (a live-kernel-replacement
        # primitive) and hibernation image loading. This machine never hibernates
        # (my.power.preventIdle), so the only effect is the security one. This also
        # covers kernel.kexec_load_disabled, so it is not set as a separate sysctl.
        security.protectKernelImage = true;
      };
    };
}
