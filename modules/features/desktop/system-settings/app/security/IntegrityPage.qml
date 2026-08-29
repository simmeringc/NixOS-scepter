// Integrity: whether the hardened states actually hold, and whether the two tripwires
// are still running. Kernel parameters apply at boot, so this page is also how you
// find out if a reboot after a configuration change ever happened.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var integ: (SecurityStore.overview || {}).integrity || {}
  readonly property var sysctl: integ.sysctl || {}
  readonly property var missing: integ.cmdline_missing || []

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Kernel hardening (sysctl, kernel params)"
      dotState: SecurityStore.health("integrity")
      info: "integrity.hardening"

      KVRow {
        k: "Boot parameters"
        v: flick.missing.length === 0 ? "all applied" : "missing: " + flick.missing.join(", ")
        vColor: flick.missing.length === 0 ? Theme.good : Theme.error
      }
      Text {
        visible: flick.missing.length > 0
        text: "These only take effect at boot. If the list is not empty, the machine has not rebooted since they were declared."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
      KVRow {
        k: "Debugger attachment"
        v: flick.sysctl.ptrace_scope === 1 ? "restricted to child processes" : "value " + flick.sysctl.ptrace_scope
        info: "integrity.sysctl"
        vColor: flick.sysctl.ptrace_scope === 1 ? Theme.text : Theme.warn
      }
      KVRow {
        k: "Unprivileged kernel filters"
        v: flick.sysctl.unprivileged_bpf_disabled === 1 ? "disabled" : "value " + flick.sysctl.unprivileged_bpf_disabled
        vColor: flick.sysctl.unprivileged_bpf_disabled === 1 ? Theme.text : Theme.warn
      }
      KVRow {
        k: "Kernel log"
        v: flick.sysctl.dmesg_restrict === 1 ? "root only" : "world readable"
        vColor: flick.sysctl.dmesg_restrict === 1 ? Theme.text : Theme.warn
      }
    }

    Card {
      width: parent.width
      title: "Store integrity (nix-store --verify)"
      info: "integrity.store"

      KVRow {
        k: "Last run"
        v: SecurityStore.fmtWhen(SecurityStore.timerInfo("nix-store-verify.timer").last)
      }
      KVRow {
        k: "Next run"
        v: SecurityStore.fmtWhen(SecurityStore.timerInfo("nix-store-verify.timer").next)
      }
      KVRow {
        k: "Last result"
        v: SecurityStore.timerInfo("nix-store-verify.timer").result === "exit-code" ? "found a mismatch" : (SecurityStore.timerInfo("nix-store-verify.timer").result || "unknown")
        vColor: SecurityStore.timerInfo("nix-store-verify.timer").result === "exit-code" ? Theme.error : Theme.text
      }
      AButton {
        label: "Verify the store now"
        onClicked: Modals.confirm({
          title: "Re-hash the whole package store",
          body: "Reads and hashes every path in the store against its recorded hash. It is thorough and slow, and it needs elevation. It runs at the lowest priority, so it will not fight your foreground work, but it does hit the disk hard.",
          detail: "sudo systemctl start nix-store-verify.service",
          actionLabel: "Open verification",
          run: () => SecurityStore.term("sudo systemctl start nix-store-verify.service && echo started && journalctl -u nix-store-verify -f")
        })
      }
    }

    Card {
      width: parent.width
      title: "Configuration drift (dotfile-drift-check)"
      info: "integrity.dotfiles"

      KVRow {
        k: "Last run"
        v: SecurityStore.fmtWhen(SecurityStore.timerInfo("dotfile-drift-check.timer").last)
      }
      KVRow {
        k: "Last result"
        v: SecurityStore.timerInfo("dotfile-drift-check.timer").result === "exit-code" ? "drift found" : (SecurityStore.timerInfo("dotfile-drift-check.timer").result || "unknown")
        vColor: SecurityStore.timerInfo("dotfile-drift-check.timer").result === "exit-code" ? Theme.error : Theme.text
      }
      AButton {
        label: "Check for drift now"
        onClicked: {
          SecurityStore.detach(["systemctl", "--user", "start", "dotfile-drift-check.service"]);
        }
      }
    }

    Card {
      width: parent.width
      title: "Tripwire failures"
      constrain: false
      EventList {
        width: parent.width
        rows: SecurityStore.evFiltered("integrity", 20)
        emptyText: "No failures recorded."
      }
    }
  }
}
