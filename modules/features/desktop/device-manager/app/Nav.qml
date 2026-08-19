// Navigation state: which surface page the app shows. A singleton so the sidebar
// and in-page cards share one source of truth.
pragma Singleton
import Quickshell

Singleton {
  property string current: "overview"
}
