// Every explanation string in the app, one map of topic to title and body. Pages
// carry a topic key, never a sentence, so wording stays consistent and the reasoning
// from subsystems/device-management lives inside the tool.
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
        body: "Green means something was actually checked and is what the configuration expects. A surface with no data shows grey, never green.\n\nAmber means the situation wants a decision eventually: an output this machine does not recognize, a stream connector sitting at its fallback mode, the clamp switched off, a font landing somewhere other than where the configuration places it. Red means something is failing right now: the streaming service dead, capture errors in the log.\n\nOne amber is unlike the rest, because its repair is not on the page you land on. When Typography reports that this session predates the configuration, nothing is broken and nothing needs rebuilding again: a setting was applied that only a fresh login picks up. Log out and back in.\n\nThe dot beside the wordmark is the worst of all surfaces. When it is green the window can be closed."
      },
      "outputs.roles": {
        title: "Known outputs and their roles",
        body: "The configuration declares what each connector is for. DP-3 is the primary, the LG on the desk. DP-1 is the parking output, an invisible 1024x768 desktop the window-management plugin parks windows on. DP-2 is the stream output, a Mac-shaped desktop that exists for Moonlight sessions, a dummy plug behind a DP-to-HDMI adapter. HDMI-A-2 is the tv, the VIZIO right of the desk.\n\nAn output not in that list is 'unknown' and grades amber. That is deliberate: the founding case was a TV powering on and silently becoming a fourth desktop, with a bar and empty workspace, unreachable by the pointer. Unknown does not mean broken; it means this machine has a display nobody decided about."
      },
      "outputs.fallback": {
        title: "Why an output sits at 1024x768",
        body: "1024x768 is the mode the NVIDIA driver grants a forced connector with nothing plugged into it - DP-1, the parking output, runs there by design. Anything higher requires a real sink: link training and an EDID both need a device that answers, and a bare connector answers nothing.\n\nFor DP-2, the stream output, the Mac-shaped modes live in the dummy plug's EDID behind its DP-to-HDMI adapter. With the plug missing or unflashed the connector disappears or sits at 1920x1080, the adapter's synthesized preferred - either way the fallback flag raises and a session on it is wrong-sized on the client. Streaming should then use the DP-3 mirror; the Streaming page has the switch."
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
      "color.stack": {
        title: "Three layers, bottom to top",
        body: "The panel decides how much light there is. It lives in the monitor, is set over DDC, and survives reboots because nothing on this machine holds it - the number is in the display's own memory.\n\nThe calibration decides whether colour is correct. A patched niri programs the KMS pipeline: decode, a gamut matrix measured against the MacBook, then the encode ramp. It is not a preference and there is nothing to taste-test; switching it off does not give a neutral screen, it gives an uncorrected one.\n\nThe warm layer decides where the white sits. It rides on the output gamma ramps above everything else, and it is the only one of the three that is purely preference. Turning it off is the honest 'no modification' position for looking at a photo.\n\nThey are separate pages and separate switches on purpose. When the screen looks wrong, knowing which of the three moved is most of the diagnosis.\n\nThe diagram draws that pipeline for every output actually plugged in: app buffer, then the clamp (every CRTC niri drives gets the matrix, which was measured on the primary), then the warm layer (per-output when overridden), then the panel's own brightness, then glass. Captures and streams tap the app buffer at the far left, which is why a screenshot never shows the clamp or the warmth."
      },
      "color.warmthLevel": {
        title: "One dial, the measured curve",
        body: "The level slides every channel along the same curve: each reference multiplier raised to level/100. The exponent passes cleanly through the ramp encoding, so the hue at every level is the lived white's own hue - 60% is a gentler version of exactly the same warm, never a different color. 100% is the meter-verified lived white; above it extrapolates warmer along the same path, capped at 125 where the validated range ends.\n\nThis is the f.lux-speed control. The per-channel dials below still exist for deliberate tint work, and the moment they leave the curve this dial honestly reads 'custom' rather than pretending a single number describes a hand-tuned white."
      },
      "color.warmth": {
        title: "The warm layer",
        body: "Per-channel multipliers applied to the output gamma ramps, held by a resident process. The measured set - red 1.0000, green 0.7013, blue 0.4337 - matches this desk's evening white to the MacBook's lived look, meaning True Tone and f.lux both on, to within instrument noise on both colour axes and one percent in brightness. One colorimeter measured both panels a minute apart to confirm it.\n\nRed stays at unity because it is the anchor: warming means holding red and pulling the other two down, and scaling all three would only dim the screen.\n\nThe choice is written to a state file that the login units read, so a relogin reproduces it rather than resetting to a default. That file is also why the bounds are strict: a value that makes the screen unusable would come back at every login.\n\nThe meter has been returned. Values moved off the measured set cannot be verified against anything again on this hardware, which is why the measured set stays one click away."
      },
      "color.engines": {
        title: "Why only one engine at a time",
        body: "The Wayland protocol that sets gamma ramps admits exactly one client per output. So gamma-hold and wlsunset can never both run, and every switch here is a handover: stop the one holding the ramps, wait for it to actually let go, start the other.\n\ngamma-hold moves each channel independently. That is two axes, which is what it takes to be both warm and untinted.\n\nThe night light moves along a single temperature curve, and tint is perpendicular to that curve. Its closest approach to the measured white matched the horizontal axis exactly and missed the vertical by enough to read green in a side-by-side of whites. It is kept because temperature is what every other machine, and every other person, means by warmth - and because it is what runs if the other engine ever cannot.\n\nWhen the page says one engine is holding the ramps but another was asked for, the handover did not complete: something else grabbed the gamma control first. That is amber, not red, and switching again usually resolves it."
      },
      "color.clamp": {
        title: "The sRGB clamp (niri patch)",
        body: "The LG is a wide-gamut panel, so untagged sRGB content oversaturates unless the scanout pipeline clamps it. A patched niri programs the KMS color pipeline: degamma, a gamut matrix, then the gamma ramp, measured at mean delta E 1.13 with a spectral correction loaded (the MacBook reference reads 0.73).\n\nThis page reads the runtime mode file and the module state. The measurement pipeline that produced the matrix lives in subsystems/color-management and is deliberately not in this app: this is a control panel, not an instrument."
      },
      "color.mode": {
        title: "Mode changes need a modeset",
        body: "The mode file is read when niri applies output state, not continuously. Writing it changes nothing visible until a real modeset happens, and a mode file that says one thing while scanout does another is exactly the failure that once made a calibration look like it had zero effect.\n\nSwitching modes here therefore also restarts the revive unit, which off-and-on cycles each physical output. The short blink is the modeset landing. The probe modes in the CLI are diagnostics for the results doc, not daily settings."
      },
      "typography.rasterisation": {
        title: "How text is drawn",
        body: "Two settings decide how a glyph outline becomes pixels, and both are read here from the live system rather than from the configuration, because the interesting failure is the two disagreeing.\n\nAntialiasing and hinting come from fontconfig, which every app resolves when it starts. Stem darkening comes from a FreeType environment variable, which every app resolves once when it loads the library. So neither one changes under a running program: a rebuild moves the configuration and the screen keeps drawing text the old way until the app, or the session, restarts.\n\nThat is the state this card exists to name. The values shown are what a program started right now would get, and the amber line appears when this session is not one of them."
      },
      "typography.subpixel": {
        title: "Grayscale versus subpixel",
        body: "Grayscale antialiasing shades a glyph's edge pixels in gray. Subpixel antialiasing shades the red, green and blue stripes inside each pixel separately, which buys roughly three times the horizontal precision and pays for it in colour fringing along every stroke.\n\nAt this panel's density grayscale is the right default and it is the same choice macOS makes. Subpixel is available as a toggle, and what it reaches was measured rather than reasoned about. The browser honours it: the same page rendered both ways went from 5 percent to 31 percent coloured pixels along glyph edges, and zoomed in every stem picks up an orange and cyan edge.\n\nAlmost nothing else moves. GTK takes antialiasing from its own setting rather than from fontconfig. The terminal rasterises through its own settings and has no subpixel option. And this window does not change either, nor does the bar, because Qt Quick draws its text a way that cannot carry subpixel colour. So the toggle sharpens the browser and leaves the desktop around it exactly as it was, which is the trade to judge, not \"sharper text\".\n\nOne hard rule: it must not be switched during a colour measurement run. It puts real colour into edges that are supposed to be neutral, and the sRGB clamp then transforms that colour along with everything else."
      },
      "typography.stemDarkening": {
        title: "Stem darkening",
        body: "Screens and gamma correction conspire to thin out glyph stems at small sizes. macOS counters it by emboldening the outline slightly in proportion to the pixel size, and FreeType can do the same, but ships it off.\n\nWhat it actually reaches was measured, and it is narrow: the terminal, and as far as anything here could measure, nothing else. Ghostty gets visibly heavier text. The browser does not change by a single pixel, and neither does this window or the bar, because those programs set this option themselves and never read the setting the system passes them.\n\nSo the two toggles on this page are mirror images. Subpixel changes the browser and leaves the desktop alone. Stem darkening changes the terminal and leaves everything else alone. Neither one is the desktop-wide switch it sounds like.\n\nHow much heavier depends on the typeface, and the terminal draws the worst case: the interface font gains about nine percent more ink, the terminal font about nineteen. In practice this toggle means make terminal text noticeably heavier.\n\nTwo warnings from the people who wrote it. The implementation that acts here is still marked experimental and is weakest at the smallest sizes, which is the opposite of where you want it. And it assumes the program blends text in a particular colour space, without which its authors say glyphs look heavy and fuzzy. The terminal happens to blend that way by default, so the one surface it reaches is also the one rendering it as designed."
      },
      "typography.density": {
        title: "Why density decides the defaults",
        body: "Pixel density is the number every rendering choice on this page rests on. The scale factor does not change it: the compositor asks for text at a larger point size and the rasteriser still works in the panel's real pixels.\n\nAt low density every trick matters, because a stem is one or two pixels wide and rounding it wrong is visible. High up, the tricks start costing more than they buy: hinting distorts shapes to hit a grid nobody can see, and subpixel filtering adds colour to solve a precision problem that is already solved. This panel sits high enough that the plain answer, grayscale with light hinting, is the good one."
      },
      "typography.substitution": {
        title: "What a page actually gets",
        body: "Web pages and applications name fonts that do not exist on Linux, and fontconfig quietly substitutes something. Which something is decided by a global ordering, and the ordering is the problem: installing one font for coverage can change what completely unrelated names fall back to, with no error and nothing to notice.\n\nSo this configuration places the important names explicitly, and this card checks each of those placements against what fontconfig hands over right now. It covers the generics as well as the named families. A generic is nothing but a fallback, so it is the most exposed of all to an ordering change, and it is what every unstyled page and every unspecified interface string lands on.\n\nAmber means a name this machine claims to place is landing somewhere else, which is the failure that is otherwise invisible until a page looks subtly wrong. Green means the rule is winning, which is not the same as the rule being the one you want: a generic resolving exactly as declared is green even while the declaration itself is an open question.\n\nThe list is read from the two generated fontconfig files that do the placing, not written out again here, so a family added to the configuration is checked automatically and there is no second copy to fall out of date."
      },
      "typography.undeclared": {
        title: "Names nobody declared",
        body: "These are names this configuration declares nothing for, shown without a verdict because there is no rule for them to break. Where they land is whatever fontconfig's own ordering decides.\n\nThey are here because that is still worth seeing. Several of them are known to land somewhere poor, and the open items about them live in the typography record. Grading them would make the sidebar permanently amber for work that is queued rather than broken, which would teach the dot to mean nothing.\n\nOne of them is not a gap at all. Arial resolves to Liberation Sans, and that is deliberate: the two are metric-compatible, so a page that positions text against Arial's measurements still lays out correctly. Retargeting it at a nicer-looking face would spend that for nothing. It is listed here because seeing it move would matter, not because it is wrong."
      },
      "typography.declarative": {
        title: "Why there are no switches here",
        body: "Text rendering on this machine is declarative: the settings live in the NixOS configuration, are applied by a rebuild, and stem darkening additionally needs a fresh login before any program picks it up.\n\nA switch on this page could not honour that. It would either lie, by appearing to change something that does not change until a rebuild, or it would write a second copy of the setting somewhere that then silently fights the declared one. A greyed-out switch would be no better: a control that never works is furniture.\n\nSo this page reads instead. It tells you what the machine is doing, and whether that still matches what it was told, which is the part a configuration file cannot tell you."
      },
      "brightness.ddc": {
        title: "Brightness over DDC",
        body: "The LG has no backlight device the kernel knows about; brightness rides DDC, the I2C channel inside the video cable. A read or write is a real bus transaction measured in hundreds of milliseconds, which is why this page reads on open and after a set rather than polling.\n\nOnly brightness and contrast are exposed, by construction. DDC color controls on this panel do not commit cleanly and corrupt its state until the next modeset, so the CLI simply has no command for them. The TV does not answer DDC at all and is listed as unsupported rather than probed."
      },
      "brightness.presets": {
        title: "The two measured values",
        body: "These are not modes and clicking one changes nothing but brightness. They are the two panel settings that were on the meter: 21 reads 80.2 candela per square metre on its own and 41.8 through the warm layer, which is exactly where the MacBook's lived brightness sits; 16 reads 68.6, the value that matches the Mac with no warm layer in the way.\n\nChromaticity held within a thousandth across the whole brightness ladder, so moving this dial is calibration-safe - brightness does not drag the white with it, in either direction. That is exactly why the warmth controls and these are on separate pages and neither moves the other.\n\nBoth values dropped when the ladder was re-measured on 2026-08-26: the panel reads about 5 percent brighter at a given setting since it was put in Custom picture mode, so the old 21 and 18 had drifted above the luminances they were picked to match."
      },
      "brightness.buses": {
        title: "Why the bus is discovered, not configured",
        body: "DDC rides an I2C side channel inside the video cable, and the driver exposes one bus device per output. Those bus numbers are assigned in enumeration order and that order is not stable: the LG answered on bus 8 when this tool was written and answers on bus 9 now.\n\nA pinned number does not fail loudly when it goes stale. It keeps working, against a different monitor - which here meant reading the VIZIO, getting nothing, and reporting the LG as a display that does not answer DDC. Everything on the page was then true about the wrong panel.\n\nSo the configuration names connectors, which are stable, and the bus behind each one is found once per session by asking ddcutil to probe. That probe costs about nine seconds because it tries buses that will never reply, which is why it is cached and why a failed read rescans once before concluding anything."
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
      },
      "streaming.audio": {
        title: "How stream audio works",
        body: "Each session, Sunshine creates virtual sinks (stereo, 5.1, 7.1), flips the default sink to the one the client negotiated, and captures that sink by name; when the last session ends it removes them and restores the previous default. So the Mac is just another output lane: connect and sound follows automatically, pick a hardware lane on the Sound page and the Mac goes silent, pick the stream lane and the room does.\n\nThat isolation holds only while the capture stays pinned. A per-stream move in a mixer re-targets it onto 'follow the default', and from then on every lane also plays to the Mac - the leak this card watches for. Repin clears the move; a reconnect does too.\n\nMoonlight's own 'Play audio on host PC' setting disables the sink flip entirely and captures whatever is default - both ends hear everything and lane selection stops isolating. Leave it off; the Sound page's second lane covers the both-at-once case deliberately."
      },
      "sound.lanes": {
        title: "Output lanes",
        body: "Every sink is a lane, labeled here from the declared configuration (node names, stable across driver updates). The default sink is the selected lane: streams that have not been hand-routed follow it, so selecting a lane moves the session's sound and nothing else.\n\nThe Moonlight stream is a lane too - Sunshine's per-session stereo sink, captured by name. Its two surround siblings (5.1/7.1) are buckets for channel layouts this client never negotiates; they carry nothing and are hidden on this page only. They must not be removed at the PipeWire level: Sunshine engages its default-flip mechanic only when all three of its sinks created cleanly, and without it the capture follows the default - the exact leak the Capture row warns about."
      },
      "sound.duo": {
        title: "The second lane",
        body: "Two lanes at once, as a manual act: a loopback taps the default sink's monitor and plays it into one chosen other sink. The tap follows later lane changes, sits upstream of sink volume - so each lane keeps its own dial - and refuses to fall back if its target vanishes, because falling back to the default would double it.\n\nOne second lane at a time; picking another replaces it. It is a transient unit: gone at Stop, gone at logout, never remembered. Nothing here is automatic by design - when both the room and the stream should carry sound, that is a decision made each time, not a mode the machine re-enters on its own."
      },
      "sound.wpctl": {
        title: "Audio through WirePlumber",
        body: "Every sink and source here comes from one wpctl status read, and every set goes back through wpctl - the CLI that owns PipeWire's session policy. The asterisk WirePlumber shows as the default is what the green dot means: the device streams play to, or record from, unless an app picks its own.\n\nSteppers instead of a slider, deliberately: a slider drag would fire a wpctl call per pixel of travel. Volume stops at 100 percent here; amplifying past unity clips and belongs in the mixer, which shows the headroom while you do it."
      },
      "sound.mixer": {
        title: "Where pavucontrol begins",
        body: "This page carries the everyday actions: volume, mute, which device is default. The moment a task is per-application - moving one stream to another output, a program's own volume, ports and profiles, anything above 100 percent - it belongs in pavucontrol, the canonical PipeWire mixer.\n\nLaunched, never absorbed: rebuilding a mixer inside this app would trail the real one forever."
      },
      "mic.capture": {
        title: "Who is listening",
        body: "This reads privacy-status, the same collector behind the bar's privacy dot, so the two can never disagree. It walks the PipeWire graph for live capture streams and names the applications holding them.\n\nAmber means awareness, not alarm: dictation, a call, a recording you started - something is supposed to be listening most of the time it fires. The dot exists for the time it is not."
      },
      "mic.voxtype": {
        title: "The dictation stack",
        body: "Voxtype is three user units: the daemon that transcribes, the watcher that turns hold-to-talk triggers (middle mouse, Alt+Grave) into recordings, and the ducking service that lowers other audio while you speak. Right Ctrl is the modmapped push-to-talk key and the only trigger that works in fullscreen games.\n\nAll three have to be active for dictation to work end to end, which is why any of them being down grades the surface amber. Model and device settings live in voxtype's own TUI, not here."
      },
      "bluetooth.power": {
        title: "The radio, on and off",
        body: "Powering off drops every connected Bluetooth device immediately. The mouse survives only if it is talking to its USB receiver rather than Bluetooth - this machine pairs it both ways.\n\nAn adapter deliberately off shows grey, not amber: a radio you turned off is a posture, not a degradation."
      },
      "bluetooth.blueman": {
        title: "Where blueman begins",
        body: "Connect and disconnect for known devices live here. Scanning, pairing, trust, audio profiles and file transfer live in blueman-manager, the canonical BlueZ front end, one button away.\n\nSame rule as the mixer: the real tool is launched, never rebuilt in miniature."
      }
    })
}
