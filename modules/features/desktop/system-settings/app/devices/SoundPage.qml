// Sound: every PipeWire sink, through wpctl (Docs: sound.wpctl), joined with the
// lanes collector (Docs: sound.lanes): declared labels, the Sunshine capture pin, and
// the second-lane mirror. Steppers rather than a live slider, same reasoning as
// Brightness: a drag would fire a wpctl call per pixel of travel. The deep end -
// profiles, ports, per-stream routing, boosting past 100% - is pavucontrol's job,
// launched, never absorbed (Docs: sound.mixer).
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var a: DeviceStore.overview.audio || {}
  readonly property var lanes: DeviceStore.overview.lanes || {}
  readonly property var capture: page.lanes.capture || null
  readonly property var duo: page.lanes.duo || ({ active: false, target: null })

  // id -> lane row from the collector. Rebuilt whenever `lanes` merges, which is what
  // keeps the filter below a real binding rather than a stale function call.
  readonly property var laneMap: {
    var m = {};
    var l = (page.lanes.sinks || []);
    for (var i = 0; i < l.length; i++)
      m[l[i].id] = l[i];
    return m;
  }

  // Sunshine's surround-51/71 sinks are per-layout buckets a stereo client never
  // fills; hidden HERE only (Docs: sound.lanes). The CLI's `audio` stays complete.
  readonly property var visibleSinks: (page.a.sinks || []).filter(function (s) {
    var li = page.laneMap[s.id];
    return !(li && li.kind === "stream-unused");
  })
  readonly property int hiddenCount: (page.lanes.sinks || []).filter(function (s) {
    return s.kind === "stream-unused";
  }).length

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Sound"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "No audio"
      visible: page.a.available === false
      dotState: "bad"
      width: parent.width
      Text {
        width: parent.width
        text: "wpctl did not answer: " + (page.a.reason || "unknown") + ". If PipeWire is down, the whole session's audio is down, not just this page."
        color: Theme.error
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }

    Repeater {
      model: page.visibleSinks
      delegate: Card {
        id: card
        required property var modelData
        readonly property var lane: page.laneMap[modelData.id] || ({})
        readonly property bool isStream: lane.kind === "stream"
        readonly property bool isDuoTarget: page.duo.active && page.duo.target === lane.node
        width: parent.width
        title: lane.label || modelData.name
        dotState: modelData.default ? "ok" : (card.isStream && page.capture && page.capture.isolated === false ? "warn" : "off")
        info: card.isStream ? "sound.lanes" : "sound.wpctl"

        KVRow {
          visible: (card.lane.label || "") !== ""
          k: "Device"
          v: card.modelData.name
          mono: true
        }
        KVRow {
          k: "Role"
          v: card.modelData.default ? "default sink (everything plays here)" : (card.isDuoTarget ? "second lane (mirroring the default sink)" : "available")
          vColor: card.isDuoTarget ? Theme.accent : Theme.text
        }
        // The isolation watchdog, on the stream lane only: pinned means selecting any
        // other lane silences the Mac; a moved capture follows the default and every
        // lane leaks to the stream until repinned.
        KVRow {
          visible: card.isStream && page.capture !== null
          k: "Capture"
          v: page.capture && page.capture.isolated ? "pinned to this lane (other lanes stay off the stream)" : "following the default sink - every lane also plays to the Mac"
          vColor: page.capture && page.capture.isolated ? Theme.good : Theme.warn
          wrap: true
        }

        Row {
          spacing: Theme.pad
          width: parent.width

          Text {
            text: "Volume"
            color: Theme.subtext
            font.pointSize: Theme.fontM
            width: Theme.labelWidth
            anchors.verticalCenter: parent.verticalCenter
          }

          Rectangle {
            width: 220
            height: 10
            radius: 5
            color: Theme.bgDeep
            border.color: Theme.outline
            border.width: 1
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
              width: Math.max(4, parent.width * Math.min(1, card.modelData.volume || 0))
              height: parent.height
              radius: 5
              color: card.modelData.muted ? Theme.off : Theme.accent
            }
          }

          Text {
            text: Math.round((card.modelData.volume || 0) * 100) + "%" + (card.modelData.muted ? " (muted)" : "")
            color: card.modelData.muted ? Theme.subtext : Theme.text
            font.pointSize: Theme.fontM
            font.family: "monospace"
            anchors.verticalCenter: parent.verticalCenter
          }

          Row {
            spacing: 4
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
              model: [-10, -5, 5, 10]
              delegate: AButton {
                required property var modelData
                readonly property int target: Math.round((card.modelData.volume || 0) * 100) + modelData
                label: (modelData > 0 ? "+" : "") + modelData
                enabled_: target >= 0 && target <= 100
                disabledReason: target > 100 ? "Capped at 100% here; louder lives in the mixer, which shows the headroom." : "Already at zero."
                onClicked: DeviceStore.setVolume(target, card.modelData.id)
              }
            }
          }
        }

        Row {
          spacing: Theme.padS
          topPadding: 2

          AButton {
            label: card.modelData.muted ? "Unmute" : "Mute"
            onClicked: DeviceStore.muteSink(card.modelData.id)
          }
          AButton {
            visible: !card.modelData.default
            label: "Make default"
            accent: true
            onClicked: DeviceStore.defaultSink(card.modelData.id)
          }
          // The manual two-lanes-at-once switch (Docs: sound.duo). One target at a
          // time; asking from another card replaces the mirror there.
          AButton {
            visible: !card.modelData.default && !card.isDuoTarget
            label: "Second lane"
            onClicked: DeviceStore.duo(card.modelData.id)
          }
          AButton {
            visible: card.isDuoTarget
            label: "Stop second lane"
            onClicked: DeviceStore.duoOff()
          }
          AButton {
            visible: card.isStream && page.capture !== null && page.capture.isolated === false
            label: "Repin capture"
            accent: true
            onClicked: DeviceStore.streamRepin()
          }
        }
      }
    }

    Text {
      visible: page.hiddenCount > 0
      width: parent.width
      text: page.hiddenCount + " Sunshine layout sink" + (page.hiddenCount === 1 ? "" : "s") + " hidden (surround buckets a stereo client never fills; still listed by `device-manager audio`)."
      color: Theme.subtext
      font.pointSize: Theme.fontS
      wrapMode: Text.Wrap
    }

    Card {
      title: "Second lane"
      info: "sound.duo"
      visible: page.duo.active
      width: parent.width
      KVRow {
        k: "Mirroring"
        v: "default sink -> " + ((page.lanes.labels || {})[page.duo.target] || page.duo.target || "?")
      }
      Row {
        spacing: Theme.pad
        AButton {
          label: "Stop"
          onClicked: DeviceStore.duoOff()
        }
        Text {
          width: Math.min(parent.parent.width - 120, Theme.measure - 120)
          text: "Both lanes carry the sound; each keeps its own volume dial (the tap sits upstream of sink volume). Ends at logout, or here."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }

    Card {
      title: "Mixer (pavucontrol)"
      info: "sound.mixer"
      width: parent.width
      Row {
        spacing: Theme.pad
        AButton {
          label: "Open mixer"
          onClicked: DeviceStore.mixer()
        }
        Text {
          width: Math.min(parent.parent.width - 160, Theme.measure - 160)
          text: "Per-application streams, ports, profiles, and anything above 100% live in the canonical PipeWire mixer."
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.Wrap
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }
  }
}
