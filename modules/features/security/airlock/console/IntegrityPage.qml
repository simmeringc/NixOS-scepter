// Integrity: are the hardened states actually holding. Kernel params only apply at
// boot, so the cmdline check is the "did the reboot happen" truth; the two tripwire
// timers (store re-hash, dotfile drift) report their last run and result.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var integ: (Store.overview || {}).integrity || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Hardened state"
      dotState: Store.health("integrity")

      KVRow {
        k: "Kernel params (cmdline)"
        v: (integ.cmdline_missing || []).length === 0 ? "all live" : "MISSING: " + (integ.cmdline_missing || []).join(", ")
        vColor: (integ.cmdline_missing || []).length === 0 ? Theme.good : Theme.error
      }
      KVRow {
        k: "ptrace_scope"
        v: String((integ.sysctl || {}).ptrace_scope) + (((integ.sysctl || {}).ptrace_scope === 1) ? " (children only)" : "")
        vColor: (integ.sysctl || {}).ptrace_scope === 1 ? Theme.text : Theme.warn
      }
      KVRow {
        k: "unprivileged_bpf_disabled"
        v: String((integ.sysctl || {}).unprivileged_bpf_disabled)
        vColor: (integ.sysctl || {}).unprivileged_bpf_disabled === 1 ? Theme.text : Theme.warn
      }
      KVRow {
        k: "dmesg_restrict"
        v: String((integ.sysctl || {}).dmesg_restrict)
        vColor: (integ.sysctl || {}).dmesg_restrict === 1 ? Theme.text : Theme.warn
      }
    }

    Card {
      width: parent.width
      title: "Store integrity (weekly re-hash)"

      KVRow {
        k: "Last run"
        v: Store.fmtWhen(Store.timerInfo("nix-store-verify.timer").last)
      }
      KVRow {
        k: "Next run"
        v: Store.fmtWhen(Store.timerInfo("nix-store-verify.timer").next)
      }
      KVRow {
        k: "Last result"
        v: Store.timerInfo("nix-store-verify.timer").result || "?"
        vColor: Store.timerInfo("nix-store-verify.timer").result === "exit-code" ? Theme.error : Theme.text
      }
      AButton {
        label: "Verify store now (sudo, slow)"
        onClicked: Store.term("sudo systemctl start nix-store-verify.service && echo started && journalctl -u nix-store-verify -f")
      }
    }

    Card {
      width: parent.width
      title: "Dotfile drift (managed symlinks)"

      KVRow {
        k: "Last run"
        v: Store.fmtWhen(Store.timerInfo("dotfile-drift-check.timer").last)
      }
      KVRow {
        k: "Last result"
        v: Store.timerInfo("dotfile-drift-check.timer").result || "?"
        vColor: Store.timerInfo("dotfile-drift-check.timer").result === "exit-code" ? Theme.error : Theme.text
      }
      AButton {
        label: "Check drift now"
        onClicked: {
          Store.detach(["systemctl", "--user", "start", "dotfile-drift-check.service"]);
          Store.refresh();
        }
      }
    }

    Card {
      width: parent.width
      title: "Integrity events"
      EventList {
        width: parent.width
        rows: Store.evFiltered("integrity", 20)
        emptyText: "no failures recorded"
      }
    }
  }
}
