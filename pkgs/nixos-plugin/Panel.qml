import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Summonable NixOS status and action panel (`omarchy-shell shell summon nixos.system`).
// Follows Omarchy's OverlayWindow + BorderSurface conventions and keeps every
// Text sink in Text.PlainText.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  property var statusData: Model.emptyStatus()
  property bool refreshQueued: false

  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/nixos"
  readonly property bool rebootRequired: statusData.rebootRequired === true
  readonly property bool deploying: statusData.deploying === true
  readonly property var lastRun: statusData.lastRun || ({ state: "idle", action: "apply", exitCode: 0, finishedEpochMs: 0, logTail: [] })
  readonly property string logText: (lastRun.logTail && lastRun.logTail.length > 0) ? lastRun.logTail.join("\n") : ""

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function open(payloadJson) {
    root.opened = true
    root.refresh()
    Qt.callLater(function() {
      if (root.opened) keyCatcher.forceActiveFocus()
    })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "nixos.system")
    else
      close()
  }

  function refresh() {
    if (statusProc.running) {
      refreshQueued = true
      return
    }
    statusProc.running = true
  }

  function acknowledgeIfSettled(st) {
    if (!root.opened || !st || !st.lastRun) return
    var lr = st.lastRun
    if ((lr.state === "succeeded" || lr.state === "failed")
        && lr.finishedEpochMs > 0
        && lr.finishedEpochMs > (st.acknowledgedEpochMs || 0)) {
      Quickshell.execDetached(["omarchy-nixos", "ack", String(Math.floor(lr.finishedEpochMs))])
    }
  }

  function runAction(subcmd, keepOpen) {
    Quickshell.execDetached(["omarchy-nixos", subcmd])
    if (!keepOpen) dismiss()
  }

  function triggerReboot() {
    Quickshell.execDetached(["omarchy-system", "reboot"])
    dismiss()
  }

  WatchedFile {
    path: root.opened ? (root.stateDir + "/last-run.json") : ""
    onTextChanged: if (root.opened) root.refresh()
  }

  Process {
    id: statusProc
    command: ["omarchy-nixos", "status", "--json"]
    stdout: StdioCollector {
      id: statusStdout
    }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        var parsed = Model.parseStatus(statusStdout.text)
        root.statusData = parsed
        root.acknowledgeIfSettled(parsed)
      }
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
  }

  Timer {
    interval: 3000
    running: root.opened && root.deploying
    repeat: true
    onTriggered: root.refresh()
  }

  readonly property string rebootBannerMessage: {
    if (!root.rebootRequired) return ""
    if (root.statusData.rebootReason === "kernel")
      return strings.t("panel.rebootKernel")
    if (root.statusData.rebootReason === "staged" && root.statusData.profileGeneration > 0)
      return strings.t("panel.rebootStaged").arg(Commons.I18n.formatNumber(root.statusData.profileGeneration))
    if (root.statusData.rebootReason === "staged")
      return strings.t("panel.rebootStagedGeneric")
    return strings.t("panel.rebootFlag")
  }

  readonly property string runBannerMessage: {
    if (root.deploying) {
      return root.statusData.cominDeploying
        ? strings.t("panel.cominDeploying")
        : strings.t("panel.deploying")
    }
    if (root.lastRun.state === "failed") {
      return strings.t("panel.runFailed")
        .arg(root.lastRun.action || "apply")
        .arg(Commons.I18n.formatNumber(root.lastRun.exitCode || 1))
    }
    return ""
  }

  readonly property color runBannerColor: root.lastRun.state === "failed" && !root.deploying
    ? Commons.Color.urgent
    : Commons.Color.accent

  OverlayWindow {
    id: overlay
    shown: root.opened

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim

      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: root.opened

      Keys.onEscapePressed: root.dismiss()
      Keys.onPressed: function(event) {
        var ctrl = event.modifiers === Qt.ControlModifier
        if (event.modifiers !== Qt.NoModifier && !ctrl) return
        // Require Ctrl for system-mutating actions so stray typing never starts a switch or rollback.
        if (ctrl && event.key === Qt.Key_A) { event.accepted = true; root.runAction("apply", false) }
        else if (ctrl && event.key === Qt.Key_U) { event.accepted = true; root.runAction("update", false) }
        else if (ctrl && event.key === Qt.Key_B) { event.accepted = true; root.runAction("rollback", false) }
        else if (ctrl) return
        else if (event.key === Qt.Key_P) { event.accepted = true; root.runAction("open-packages", false) }
        else if (event.key === Qt.Key_E && root.statusData.flakeDir !== "") { event.accepted = true; root.runAction("edit-config", false) }
        else if (event.key === Qt.Key_L && root.logText !== "") { event.accepted = true; root.runAction("open-log", false) }
        else if (event.key === Qt.Key_R) { event.accepted = true; root.refresh() }
      }

      BorderSurface {
        id: card
        anchors.centerIn: parent
        width: Math.min(Style.space(520), Math.max(Style.space(320), parent.width - Style.space(48)))
        implicitHeight: cardColumn.implicitHeight + Style.spacing.popupPadding * 2
        radius: Style.cornerRadius
        color: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

        opacity: overlay.contentRevealed ? 1 : 0
        scale: overlay.contentRevealed ? 1 : 0.97
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
        }
        Behavior on scale {
          NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }

        // Swallow clicks inside the card so only clicking the scrim dismisses.
        MouseArea {
          anchors.fill: parent
        }

        Column {
          id: cardColumn
          x: Style.spacing.popupPadding
          y: Style.spacing.popupPadding
          width: card.width - Style.spacing.popupPadding * 2
          spacing: Style.space(10)

          // Header row: snowflake + NixOS version + current generation pill
          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              textFormat: Text.PlainText
              text: "\uf313"
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.title
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: root.statusData.nixosVersion !== ""
                ? strings.t("panel.title").arg(root.statusData.nixosVersion)
                : strings.t("panel.titleFallback")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Rectangle {
              visible: root.statusData.cominActive
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
              implicitWidth: cominLabel.implicitWidth + Style.space(12)
              implicitHeight: cominLabel.implicitHeight + Style.space(4)

              Text {
                id: cominLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("panel.cominActive")
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            Rectangle {
              visible: root.statusData.currentGeneration > 0
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.foreground.r, Commons.Color.foreground.g, Commons.Color.foreground.b, 0.1)
              implicitWidth: genBadge.implicitWidth + Style.space(12)
              implicitHeight: genBadge.implicitHeight + Style.space(4)

              Text {
                id: genBadge
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("panel.generation").arg(Commons.I18n.formatNumber(root.statusData.currentGeneration))
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          // Flake directory subtitle
          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            text: root.statusData.flakeDir !== ""
              ? root.statusData.flakeDir
              : strings.t("panel.noFlake")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          // Pending-reboot banner (kept independent of build/failure banner so a
          // failed later run never hides a staged generation or kernel update).
          Rectangle {
            visible: root.rebootBannerMessage !== ""
            width: parent.width
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.warning.r, Commons.Color.warning.g, Commons.Color.warning.b, 0.14)
            border.width: 1
            border.color: Qt.rgba(Commons.Color.warning.r, Commons.Color.warning.g, Commons.Color.warning.b, 0.45)
            implicitHeight: rebootBannerRow.implicitHeight + Style.space(12)

            RowLayout {
              id: rebootBannerRow
              x: Style.space(10)
              y: Style.space(6)
              width: parent.width - Style.space(20)
              spacing: Style.space(8)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                text: root.rebootBannerMessage
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              Button {
                visible: !root.deploying
                bordered: true
                text: Model.plainSafe(strings.t("panel.action.reboot"), 40)
                onClicked: root.triggerReboot()
              }
            }
          }

          // Build-progress or failure banner
          Rectangle {
            visible: root.runBannerMessage !== ""
            width: parent.width
            radius: Style.cornerRadius
            color: Qt.rgba(root.runBannerColor.r, root.runBannerColor.g, root.runBannerColor.b, 0.14)
            border.width: 1
            border.color: Qt.rgba(root.runBannerColor.r, root.runBannerColor.g, root.runBannerColor.b, 0.45)
            implicitHeight: runBannerRow.implicitHeight + Style.space(12)

            RowLayout {
              id: runBannerRow
              x: Style.space(10)
              y: Style.space(6)
              width: parent.width - Style.space(20)
              spacing: Style.space(8)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                text: root.runBannerMessage
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              Button {
                visible: root.lastRun.state === "failed" && !root.deploying && root.logText !== ""
                bordered: true
                text: Model.plainSafe(strings.t("panel.action.openLog"), 40)
                onClicked: root.runAction("open-log", false)
              }
            }
          }

          PanelSeparator {
            width: parent.width
          }

          PanelSectionHeader {
            width: parent.width
            foreground: Commons.Color.popups.text
            text: strings.t("panel.section.actions")
          }

          Flow {
            width: parent.width
            spacing: Style.space(6)

            Button {
              bordered: true
              iconText: "\uf04b"
              text: Model.plainSafe(strings.t("panel.action.apply"), 48)
              onClicked: root.runAction("apply", false)
            }

            Button {
              bordered: true
              iconText: "\uf021"
              text: Model.plainSafe(strings.t("panel.action.update"), 48)
              onClicked: root.runAction("update", false)
            }

            Button {
              bordered: true
              iconText: "\u{F03D7}"
              text: Model.plainSafe(strings.t("panel.action.packages"), 48)
              onClicked: root.runAction("open-packages", false)
            }

            Button {
              bordered: true
              iconText: "\uf044"
              text: Model.plainSafe(strings.t("panel.action.edit"), 48)
              enabled: root.statusData.flakeDir !== ""
              onClicked: root.runAction("edit-config", false)
            }

            Button {
              bordered: true
              iconText: "\uf0e2"
              text: Model.plainSafe(strings.t("panel.action.rollback"), 48)
              onClicked: root.runAction("rollback", false)
            }

            Button {
              bordered: true
              iconText: "\uf021"
              text: Model.plainSafe(strings.t("panel.action.refresh"), 48)
              onClicked: root.refresh()
            }
          }

          PanelSeparator {
            width: parent.width
          }

          PanelSectionHeader {
            width: parent.width
            foreground: Commons.Color.popups.text
            text: strings.t("panel.section.generations")
          }

          Text {
            visible: !root.statusData.generations || root.statusData.generations.length === 0
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("panel.gen.empty")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Column {
            width: parent.width
            spacing: Style.space(4)

            Repeater {
              model: root.statusData.generations || []

              delegate: RowLayout {
                required property var modelData
                width: parent.width
                spacing: Style.space(8)

                Text {
                  textFormat: Text.PlainText
                  text: "#" + Commons.I18n.formatNumber(modelData.number)
                  color: modelData.isCurrent ? Commons.Color.accent : Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  font.bold: modelData.isCurrent
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData.isoDate
                  color: Commons.Color.muted
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: modelData.nixosVersion
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Text {
                  visible: modelData.isCurrent || modelData.isBooted || modelData.isNextBoot
                  textFormat: Text.PlainText
                  text: {
                    var tags = []
                    if (modelData.isCurrent) tags.push(strings.t("panel.gen.current"))
                    if (modelData.isBooted && !modelData.isCurrent) tags.push(strings.t("panel.gen.booted"))
                    if (modelData.isNextBoot && !modelData.isCurrent) tags.push(strings.t("panel.gen.nextBoot"))
                    return tags.join(" · ")
                  }
                  color: modelData.isNextBoot && !modelData.isCurrent ? Commons.Color.warning : Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }
            }
          }

          // Capped plain-text build log tail when a recorded run exists
          Column {
            visible: root.logText !== ""
            width: parent.width
            spacing: Style.space(6)

            PanelSeparator {
              width: parent.width
            }

            RowLayout {
              width: parent.width

              PanelSectionHeader {
                Layout.fillWidth: true
                foreground: Commons.Color.popups.text
                text: strings.t("panel.section.log")
              }

              Button {
                bordered: true
                fontSize: Style.font.caption
                text: Model.plainSafe(strings.t("panel.action.openLog"), 40)
                onClicked: root.runAction("open-log", false)
              }
            }

            Rectangle {
              width: parent.width
              radius: Style.cornerRadius
              color: Qt.rgba(Commons.Color.foreground.r, Commons.Color.foreground.g, Commons.Color.foreground.b, 0.06)
              implicitHeight: Math.min(Style.space(130), logTailText.implicitHeight + Style.space(12))
              clip: true

              Text {
                id: logTailText
                x: Style.space(8)
                y: Math.min(Style.space(6), parent.height - Style.space(6) - logTailText.implicitHeight)
                width: parent.width - Style.space(16)
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
                text: root.logText
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: strings.t("panel.keysHint")
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
