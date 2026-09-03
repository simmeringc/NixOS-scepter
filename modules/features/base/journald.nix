# Journal retention: two weeks on the SSD, always on. Until 2026-09-02 the nightly log
# archive (security/log-archive) carried each completed day of journal and audit to the
# vault, so the live journal only had to bridge a night, and systemd's default cap (10% of
# the filesystem, at most 4 GB) held about three days at this machine's rate. With the
# archive off (the machine is parked; the handoff notes), the SSD window is the only window, so
# it is set by time rather than left to the default size.
#
# The size ceiling is the safety net under the time limit, sized from the measured rate:
# 1.35 GB/day over the retained window on 2026-09-02, a busy day, so two weeks is under
# 20 GB; 40 GB leaves room for a worse fortnight on a disk with 600 GB free. Daily files
# make the time limit precise, because retention drops whole files, not entries.
# Merges into modules.nixos.base.
{
  flake.modules.nixos.base = {
    services.journald.extraConfig = ''
      MaxRetentionSec=14day
      MaxFileSec=1day
      SystemMaxUse=40G
    '';
  };
}
