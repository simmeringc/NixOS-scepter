// The candidate review, in the app instead of a pager. The report is one long
// markdown document (2000 lines and 200 KB is typical, most of it the recipe diff),
// so it is split on its own headings and only the selected section is rendered. That
// keeps the window responsive and, more importantly, makes the document navigable:
// the section you actually have to read is the recipe diff, and in a pager it is
// buried a thousand lines down.
import QtQuick
import Quickshell.Io
import qs

Item {
  id: root
  property string date: ""

  property string raw: ""
  property bool loading: true
  property string error: ""
  property var sections: []
  property int current: 0

  // Rendering a 1500-line diff as one text item is slow and unreadable anyway; past
  // this the terminal is the better tool and the button below hands you to it.
  readonly property int lineCap: 900

  function parse(txt) {
    var lines = txt.split("\n");
    var out = [];
    var head = {
      title: "Summary",
      lines: []
    };
    for (var i = 0; i < lines.length; i++) {
      var l = lines[i];
      if (l.indexOf("## ") === 0) {
        out.push(head);
        head = {
          title: l.substring(3).trim(),
          lines: []
        };
      } else if (l.indexOf("# ") === 0) {
        continue; // the document title is already in the modal header
      } else {
        // Fences carry no meaning once the whole body is monospace.
        if (l.indexOf("```") === 0)
          continue;
        head.lines.push(l);
      }
    }
    out.push(head);
    // Drop sections that are empty once trimmed.
    sections = out.filter(s => s.lines.join("").trim().length > 0);
    current = 0;
  }

  // Keep the program named in the parenthetical, drop the editorial tail after it.
  // "Recipe diff (nix-diff, capped at 150 KB)" becomes "Recipe diff (nix-diff)":
  // which tool produced the section is worth carrying in a navigation label, how it
  // was bounded is not.
  function shortTitle(t) {
    var open = t.indexOf("(");
    if (open < 0)
      return t.trim();
    var close = t.indexOf(")", open);
    var inner = t.substring(open + 1, close < 0 ? t.length : close);
    var cut = inner.search(/[,:]/);
    if (cut >= 0)
      inner = inner.substring(0, cut);
    return (t.substring(0, open) + "(" + inner.trim() + ")").trim();
  }

  function bodyOf(idx) {
    if (idx < 0 || idx >= sections.length)
      return "";
    var l = sections[idx].lines;
    var clipped = l.length > lineCap;
    var text = (clipped ? l.slice(0, lineCap) : l).join("\n").trim();
    if (clipped)
      text += "\n\n… " + (l.length - lineCap) + " more lines. Open the full report in a terminal to read the rest.";
    return text;
  }

  Process {
    id: fetch
    running: true
    command: ["sh", "-c", "security-manager report " + (root.date !== "" ? root.date : "") + " 2>&1"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.loading = false;
        if (this.text.trim().length === 0) {
          root.error = "the report came back empty";
          return;
        }
        if (this.text.indexOf("security-manager: ") === 0 && this.text.indexOf("\n") < 60) {
          root.error = this.text.trim();
          return;
        }
        root.raw = this.text;
        root.parse(this.text);
      }
    }
  }

  Text {
    anchors.centerIn: parent
    visible: root.loading || root.error !== ""
    text: root.error !== "" ? root.error : "loading the report…"
    color: root.error !== "" ? Theme.error : Theme.subtext
    font.pointSize: Theme.fontM
  }

  Row {
    anchors.fill: parent
    visible: !root.loading && root.error === ""
    spacing: Theme.pad

    // Section navigation. The report always has the same shape, so this doubles as a
    // reminder of what evidence was gathered.
    Rectangle {
      width: 252
      height: parent.height
      color: "transparent"

      Column {
        width: parent.width
        spacing: 2

        Repeater {
          model: root.sections
          delegate: Rectangle {
            required property var modelData
            required property int index
            width: parent.width
            height: st.implicitHeight + Theme.padS * 1.6
            radius: Theme.radius - 3
            color: root.current === index ? Theme.selection : (sa.containsMouse ? Theme.cardHi : "transparent")

            Text {
              id: st
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: Theme.padS
              anchors.right: parent.right
              anchors.rightMargin: Theme.padS
              text: root.shortTitle(modelData.title)
              color: root.current === index ? Theme.text : Theme.subtext
              font.pointSize: Theme.fontM
              elide: Text.ElideRight
            }

            MouseArea {
              id: sa
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.current = index
            }
          }
        }
      }
    }

    Rectangle {
      width: parent.width - 252 - Theme.pad
      height: parent.height
      radius: Theme.radius - 2
      color: Theme.bgDeep
      clip: true

      Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: Theme.padS
        contentWidth: width
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Text {
          id: body
          width: flick.width
          text: root.bodyOf(root.current)
          color: Theme.text
          font.family: "monospace"
          font.pointSize: Theme.fontS
          wrapMode: Text.WrapAtWordBoundaryOrAnywhere
          textFormat: Text.PlainText
        }
      }
    }
  }
}
