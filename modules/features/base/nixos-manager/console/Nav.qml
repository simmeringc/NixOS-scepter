// Navigation state: which page the console shows. A singleton so the sidebar and the
// Overview page's click-through tiles share one source of truth.
//
// No opening brace above the pragma. See style-guide.md §12.
pragma Singleton
import Quickshell

Singleton {
  property string current: "overview"
}
