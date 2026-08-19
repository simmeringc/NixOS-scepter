// Every explanation string in the app, one map of topic to title and body. Pages
// carry a topic key, never a sentence, so wording stays consistent and the reasoning
// from subsystems/display-management lives inside the tool.
//
// Bodies are plain prose, not markdown. Blank lines separate paragraphs. Write them
// the way you would explain it out loud, including the trade-off and the reason.
//
// TRAP, do not reintroduce: never put an opening brace in a comment above the pragma
// line in this file or any singleton. Quickshell scans naively for the pragma and
// stops at the first brace, silently registering the file as an ordinary component;
// every InfoDot then evaluates visible to false and all help becomes unreachable.
// Describe shapes in words here; never quote the punctuation.
pragma Singleton
import Quickshell

Singleton {
  readonly property var topics: ({
      "overview.health": {
        title: "How health is graded",
        body: "Green means something was actually checked and is what the configuration expects. A surface with no data shows grey, never green.\n\nAmber means the situation wants a decision eventually: an output this machine does not recognize, a stream connector sitting at its fallback mode, the clamp switched off. Red means something is failing right now: the streaming service dead, capture errors in the log.\n\nThe dot beside the wordmark is the worst of all surfaces. When it is green the window can be closed."
      },
      "outputs.roles": {
        title: "Known outputs and their roles",
        body: "The configuration declares what each connector is for. DP-3 is the primary, the LG on the desk. DP-1 is the parking output, an invisible 1024x768 desktop the window-management plugin parks windows on. DP-2 is the stream output, a Mac-shaped desktop that exists for Moonlight sessions.\n\nAn output not in that list is 'unknown' and grades amber. That is deliberate: the founding case was a TV powering on and silently becoming a fourth desktop, with a bar and empty workspace, unreachable by the pointer. Unknown does not mean broken; it means this machine has a display nobody decided about."
      },
      "outputs.fallback": {
        title: "Why an output sits at 1024x768",
        body: "1024x768 is the mode the NVIDIA driver grants a forced connector with nothing plugged into it. Anything higher requires a real sink: DisplayPort link training and an EDID both need a device that answers, and a bare connector answers nothing.\n\nFor DP-2, the stream output, this means the 3456x2234 Mac-shaped mode only exists once a 4K dummy plug is seated in the physical port. Until then a session on DP-2 is a tiny desktop smeared across the client, and streaming should use the DP-3 mirror instead. The Streaming page has the switch."
      },
      "layout.plane": {
        title: "The output coordinate plane",
        body: "Every output occupies a rectangle on one shared 2D plane, and the pointer crosses between outputs wherever their edges touch. Placement is therefore adjacency: an output the cursor should reach must share an edge with the desk, and an output it must never reach is parked tens of thousands of pixels away.\n\nThe parked shelf on this page is drawn separately because a literal map would be almost entirely empty space: the parking spots are at 20000-plus on purpose."
      },
      "layout.temporary": {
        title: "Placements do not survive a restart",
        body: "Every move made here is a niri msg call, which changes the session and never the configuration file. A bad arrangement cannot outlive a niri restart, and nothing this app does can change what the machine boots into.\n\nDeclared positions live in the niri configuration and are owned by the window-management subsystem. If an arrangement made here should become permanent, that is a config.kdl edit, made deliberately."
      },
      "layout.parking": {
        title: "Parking an output",
        body: "Parking moves an output to its declared far corner, where it shares an edge with nothing, so the pointer can never wander onto it and no window can be dragged there. The parking spots are declared in the module configuration.\n\nThe desktops plugin needs the parking output to exist but nobody ever needs to see it; the stream output is parked whenever no session needs it adjacent."
      },
      "color.clamp": {
        title: "The sRGB clamp (niri patch)",
        body: "The LG is a wide-gamut panel, so untagged sRGB content oversaturates unless the scanout pipeline clamps it. A patched niri programs the KMS color pipeline: degamma, a gamut matrix, then the gamma ramp, measured at delta E 1.26 against the MacBook reference.\n\nThis page reads the runtime mode file and the module state. The measurement pipeline that produced the matrix lives in subsystems/color-management and is deliberately not in this app: this is a control panel, not an instrument."
      },
      "color.mode": {
        title: "Mode changes need a modeset",
        body: "The mode file is read when niri applies output state, not continuously. Writing it changes nothing visible until a real modeset happens, and a mode file that says one thing while scanout does another is exactly the failure that once made a calibration look like it had zero effect.\n\nSwitching modes here therefore also restarts the revive unit, which off-and-on cycles each physical output. The short blink is the modeset landing. The probe modes in the CLI are diagnostics for the results doc, not daily settings."
      },
      "brightness.ddc": {
        title: "Brightness over DDC",
        body: "The LG has no backlight device the kernel knows about; brightness rides DDC, the I2C channel inside the video cable. A read or write is a real bus transaction measured in hundreds of milliseconds, which is why this page reads on open and after a set rather than polling.\n\nOnly brightness and contrast are exposed, by construction. DDC color controls on this panel do not commit cleanly and corrupt its state until the next modeset, so the CLI simply has no command for them. The TV does not answer DDC at all and is listed as unsupported rather than probed."
      },
      "streaming.mode": {
        title: "Mirror versus dedicated",
        body: "The stream shows whichever output the Sunshine configuration names. DP-3 is the mirror: the Mac sees the LG desktop, letterboxed, and nothing about the desk changes. DP-2 is the dedicated desktop: a Mac-shaped 3456x2234 output the LG never displays, pixel-for-pixel on the client.\n\nDedicated is the destination, but it requires the dummy plug seated in DP-2. Until the plug arrives the mirror is the working interim, which is what this machine has been on since 2026-08-18. Flipping restarts Sunshine and drops any live session, so the switch asks first, twice."
      },
      "streaming.trap": {
        title: "When the host stops answering",
        body: "Quitting Sunshine's tray icon exits cleanly, and a clean exit is exactly what systemd is configured not to restart. The host then silently stops answering Moonlight, which looks like a network problem and is not.\n\nThat is why a stopped service grades amber here rather than grey, and why the restart button exists. Check this page before suspecting the tailnet."
      },
      "streaming.paired": {
        title: "Paired clients",
        body: "Pairing is Moonlight's certificate exchange, done once per client through the web UI PIN page. The list here is read from Sunshine's own state file. Unpairing and everything else about client management stays in Sunshine's web UI, which this app opens but does not replace."
      }
    })
}
