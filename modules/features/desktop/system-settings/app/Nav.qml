// Which page is current. The string is a section-qualified KEY, not a filename:
// "overview", or section colon page like "security:updates"; sections with dynamic
// pages qualify further, like "workspaces:desktop:3". shell.qml resolves keys to
// files. A singleton so the sidebar, the Overview rows and the IPC handler share one
// source of truth.
pragma Singleton
import Quickshell

Singleton {
  property string current: "overview"
}
