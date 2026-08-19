// Navigation state: which page the app shows. A singleton so the sidebar and the
// Overview page's click-through tiles share one source of truth.
//
// No opening brace above the pragma. See 2026-08-17_style-guide.md.
pragma Singleton
import Quickshell

Singleton {
  property string current: "overview"
}
