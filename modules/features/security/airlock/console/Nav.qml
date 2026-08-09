// Navigation state: which surface page the console shows. A singleton so the sidebar
// and in-page cards (Overview's click-through tiles) share one source of truth.
pragma Singleton
import Quickshell

Singleton {
  property string current: "overview"
}
