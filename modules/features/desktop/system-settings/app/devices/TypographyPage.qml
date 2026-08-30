// Typography: what a font request turns into on the way to the glass. Two questions,
// and neither answers itself anywhere else on the machine. Which family does fontconfig
// actually hand over, given that installing one font silently reorders what unrelated
// names fall back to. And is this session drawing text the way the configuration says,
// given that a rebuild changes the configuration and a session started before it keeps
// the old rendering with nothing reporting a problem.
//
// Read-only by construction, and there is deliberately no control here. Both rasterisation
// toggles are NixOS options in desktop/fonts.nix, applied by a rebuild and a relogin. A
// switch on this page could only lie about that, and a greyed-out one would be furniture.
// The About card says where the real switches are; the reasoning is in
// subsystems/typography/2026-08-15_font-improvements.md.
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  // Reread on open. The store also reads once at section start so the health rollup is
  // not grey until someone visits; this is the manual re-check after a rebuild.
  Component.onCompleted: DeviceStore.refreshTypography()

  readonly property var typo: DeviceStore.overview.typography || null
  // The collector sends rendering as null rather than a block of falses when its probe
  // came back empty, so this is the difference between "off" and "nobody answered" and
  // every row below keys off it rather than off the section merely existing.
  // Every VALUE row below reads `raster` alone, never `raster` and `rasterKnown`
  // together. They are two bindings off one source, so there is a frame where one has
  // updated and the other has not, and a row with no fallback of its own then hands
  // QML an undefined where it wants a string. Only the card dot uses rasterKnown,
  // where a ternary makes a stale frame harmless.
  readonly property bool rasterKnown: !!(typo && typo.rendering)
  readonly property var raster: (typo && typo.rendering) ? typo.rendering : ({})
  readonly property var stem: typo ? (typo.stemDarkening || {}) : {}
  readonly property var aliases: typo ? (typo.aliases || []) : []
  readonly property var observed: typo ? (typo.observed || []) : []
  readonly property var misplaced: aliases.filter(a => !a.ok)

  // The two card dots below are computed here rather than rolled up in the store, unlike
  // the Color page's pair. They can be: DeviceStore.health("typography") returns ok only
  // when there is no drift AND aliases were read AND none of them is misplaced, which is
  // exactly the conjunction of both cards reading ok. So the rollup can never be greener
  // than a card on this page, which is the invariant the app holds everywhere.

  // The primary's pixel density, which is the number every rendering decision here
  // rests on: at this density grayscale antialiasing is the correct default, and that
  // is why both toggles ship off. Physical size can be absent (a dummy plug, a forced
  // connector), in which case there is honestly no density to report.
  readonly property var primary: DeviceStore.outputList().find(o => o.role === "primary") || null
  readonly property real ppi: {
    if (!primary || !primary.mode || !primary.physical || !primary.physical[0])
      return 0;
    return primary.mode.width / (primary.physical[0] / 25.4);
  }

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Typography"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "Rasterisation (fontconfig, FreeType)"
      info: "typography.rasterisation"
      dotState: page.stem.drift ? "warn" : (page.rasterKnown ? "ok" : "off")
      width: parent.width

      Column {
        width: parent.width
        spacing: Theme.padS

        KVRow {
          k: "Antialiasing"
          v: page.raster.antialias === undefined ? "unknown" : (page.raster.antialias ? (page.raster.rgba === "none" ? "grayscale" : "subpixel, " + page.raster.rgba) : "off")
          info: "typography.subpixel"
        }
        KVRow {
          k: "Hinting"
          v: page.raster.hinting === undefined ? "unknown" : (page.raster.hinting ? page.raster.hintstyle : "off") + (page.raster.autohint ? " (autohint forced)" : "")
        }
        KVRow {
          k: "LCD filter"
          v: page.raster.lcdfilter || "unknown"
          // Only does anything with subpixel antialiasing on, so say so rather than
          // showing a value that reads as active when it is inert.
          vColor: page.raster.rgba === "none" ? Theme.subtext : Theme.text
        }
        KVRow {
          k: "Stem darkening"
          v: {
            if (!page.typo)
              return "unknown";
            if (page.stem.drift)
              return page.stem.on ? "on in this session, off in the configuration" : "off in this session, on in the configuration";
            return page.stem.on ? "on" : "off";
          }
          vColor: page.stem.drift ? Theme.warn : Theme.text
          info: "typography.stemDarkening"
          wrap: true
        }
        KVRow {
          visible: page.stem.on || !!page.stem.declared
          // Which of the two values this is depends on the drift state, so the label
          // says which rather than leaving a bare string to be guessed at.
          k: page.stem.on ? "FreeType properties" : "Applies at next login"
          v: page.stem.session || page.stem.declared || ""
          mono: true
          wrap: true
        }
        KVRow {
          visible: page.ppi > 0
          k: "Density"
          v: Math.round(page.ppi) + " ppi" + (page.primary && page.primary.logical ? " at scale " + page.primary.logical.scale : "")
          info: "typography.density"
        }

        Text {
          // !! for the same reason as the Overview card's session row: undefined is not
          // a bool, and this is the row that only ever shows when something is wrong.
          visible: !!page.stem.drift
          width: parent.width
          text: "A rebuild has landed that this session predates. Log out and back in; nothing else is wrong and nothing needs rebuilding again."
          color: Theme.warn
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
        }
        Text {
          visible: !page.typo
          width: parent.width
          text: !DeviceStore.typographyRead ? "Waiting for the first read." : "Nothing came back. Either fontconfig is not on the CLI's path, or this CLI predates the typography section and the rebuild that adds it has not been switched to yet."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
        }
      }
    }

    Card {
      title: "Substitution (fc-match)"
      info: "typography.substitution"
      dotState: page.aliases.length === 0 ? "off" : (page.misplaced.length > 0 ? "warn" : "ok")
      constrain: false
      width: parent.width

      Column {
        width: parent.width
        spacing: Theme.padS

        Text {
          width: parent.width
          text: page.aliases.length === 0 ? "No placements were read." : "Everything this configuration places, by name or as a generic, and what each one resolves to right now."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
        }

        Repeater {
          model: page.aliases
          delegate: Row {
            id: aliasRow
            required property var modelData
            spacing: Theme.padS
            width: parent.width

            StatusDot {
              state_: aliasRow.modelData.ok ? "ok" : "warn"
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              text: aliasRow.modelData.asks
              color: Theme.subtext
              font.pointSize: Theme.fontM
              width: Theme.labelWidth
              elide: Text.ElideRight
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              text: "→"
              color: Theme.subtext
              font.pointSize: Theme.fontM
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              text: aliasRow.modelData.resolves + (aliasRow.modelData.ok ? "" : "  (wanted " + aliasRow.modelData.wants + ")")
              color: aliasRow.modelData.ok ? Theme.text : Theme.warn
              font.pointSize: Theme.fontM
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }
      }
    }

    Card {
      // No health dot, deliberately: these are open items in the record, not a reading
      // of whether this machine is doing what it was told. A dot here would make the
      // rollup permanently amber for work that is queued rather than broken.
      title: "Undeclared families"
      info: "typography.undeclared"
      constrain: false
      width: parent.width
      visible: page.observed.length > 0

      Column {
        width: parent.width
        spacing: Theme.padS

        Text {
          width: parent.width
          text: "Names this configuration declares nothing for. Where they land is whatever fontconfig's own ordering decides, which is worth seeing but is not a verdict: one of these is a deliberate choice and the rest are open items."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
        }

        Repeater {
          model: page.observed
          delegate: Row {
            id: observedRow
            required property var modelData
            spacing: Theme.padS
            width: parent.width

            Text {
              text: observedRow.modelData.asks
              color: Theme.subtext
              font.pointSize: Theme.fontM
              width: Theme.labelWidth
              elide: Text.ElideRight
            }
            Text {
              text: "→"
              color: Theme.subtext
              font.pointSize: Theme.fontM
            }
            Text {
              text: observedRow.modelData.resolves
              color: Theme.text
              font.pointSize: Theme.fontM
            }
          }
        }
      }
    }

    Card {
      title: "About text rendering"
      info: "typography.declarative"
      width: parent.width
      Text {
        width: parent.width
        text: "Nothing on this page is a switch. Both rasterisation toggles are NixOS options in desktop/fonts.nix, so changing one is a rebuild, and stem darkening additionally needs a relogin before any app shows it. What this page does instead is tell you whether the machine is currently doing what those options say."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }
  }
}
