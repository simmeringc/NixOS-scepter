# auditd: a trimmed forensic flight recorder (endpoint security plan Part 1, Layer 4 /
# Phase 4). Not an alarm, a black box: when a supply-chain compromise is suspected, the
# surviving execve + persistence-write records are what reconstruct what ran and what it
# touched. Deliberately NOT the stock Neo23x0 ruleset, which logs read/write/socket
# broadly and taxes exactly what a compiler does; this keeps execve, module loads, and
# writes to the persistence surfaces, and nothing high-frequency.
#
# Cost note, on the record: full execve logging on a build-heavy NixOS box is the main
# overhead (a rebuild spawns many processes). Accepted as the flight-recorder price;
# measure with a before/after `make -j` and, if too heavy, narrow execve (e.g. exclude
# the nixbld build users) as the tuning lever. backlog_wait_time = 0 makes audit DROP
# events rather than stall the workload when the backlog fills.
#
# LAUREL (raw audit -> enriched single-line JSON) is the intended next step but is NOT
# wired here: it currently fails to build from source in this nixpkgs pin, and raw
# auditd is fully queryable via ausearch/aureport meanwhile. Add it via
# security.auditd.plugins.laurel once it builds and can be verified live.
{
  flake.modules.nixos.auditd =
    { config, lib, ... }:
    let
      cfg = config.my.security.auditd;
      # This user's home; the user-persistence watches are absolute paths.
      home = "/home/simmeringc";
    in
    {
      options.my.security.auditd.enable =
        lib.mkEnableOption "trimmed auditd forensic flight recorder (execve + persistence watches)";

      config = lib.mkIf cfg.enable {
        security.auditd.enable = true; # also sets security.audit.enable (the kernel side)

        security.audit.rules = [
          # Buffer and failure handling. Drop events instead of stalling the machine
          # when the backlog fills; printk (not panic) on internal failure.
          "-b 8192"
          "--backlog_wait_time 0"
          "-f 1"

          # The forensic core: every program execution, both ABIs.
          "-a always,exit -F arch=b64 -S execve -k exec"
          "-a always,exit -F arch=b32 -S execve -k exec"

          # Kernel module load/unload (rootkit-style tampering).
          "-a always,exit -F arch=b64 -S init_module,finit_module,delete_module -k modules"

          # Persistence surfaces, system side: writes/attribute changes only (-p wa).
          "-w /etc/systemd/system -p wa -k persist"
          "-w /etc/crontab -p wa -k persist"
          "-w /etc/cron.d -p wa -k persist"
          "-w /var/spool/cron -p wa -k persist"

          # Persistence surfaces, this user: autostart, user units, shell rc, npm config.
          "-w ${home}/.config/autostart -p wa -k persist"
          "-w ${home}/.config/systemd/user -p wa -k persist"
          "-w ${home}/.bashrc -p wa -k persist"
          "-w ${home}/.zshrc -p wa -k persist"
          "-w ${home}/.profile -p wa -k persist"
          "-w ${home}/.npmrc -p wa -k persist"
        ];
      };
    };
}
