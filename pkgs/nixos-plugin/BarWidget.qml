import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "nixos.system"

  // Top-level state properties so `omarchy agent look plugin --set ...` can
  // preview normal, reboot-pending, deploying, and failed states directly.
  property bool rebootRequired: false
  property bool deploying: false
  property string runState: "idle"
  property string lastAction: "apply"
  property int currentGeneration: 0
  property string nixosVersion: ""
  property bool unreadSuccess: false
  property bool unreadFailure: false
  property bool refreshQueued: false

  readonly property bool showGeneration: setting("showGeneration", false) === true
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/nixos"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function refresh() {
    if (statusProc.running) {
      refreshQueued = true
      return
    }
    statusProc.running = true
  }

  function applyStatus(st) {
    rebootRequired = st.rebootRequired
    deploying = st.deploying
    runState = st.lastRun ? st.lastRun.state : "idle"
    lastAction = st.lastRun && st.lastRun.action ? st.lastRun.action : "apply"
    currentGeneration = st.currentGeneration
    nixosVersion = st.nixosVersion
    unreadSuccess = Model.isUnreadSuccess(st)
    unreadFailure = Model.isUnreadFailure(st)
  }

  readonly property string computedTooltip: {
    if (deploying) return strings.t("bar.tooltip.deploying")
    if (unreadFailure) return Model.plainSafe(strings.t("bar.tooltip.failed").arg(lastAction))
    if (rebootRequired) return strings.t("bar.tooltip.reboot")
    if (unreadSuccess && currentGeneration > 0)
      return Model.plainSafe(strings.t("bar.tooltip.unread").arg(lastAction).arg(Commons.I18n.formatNumber(currentGeneration)))
    if (currentGeneration > 0 && nixosVersion !== "")
      return Model.plainSafe(strings.t("bar.tooltip.ok").arg(nixosVersion).arg(Commons.I18n.formatNumber(currentGeneration)))
    return strings.t("bar.tooltip.okFallback")
  }

  readonly property string labelText: {
    var icon = "\uf313"
    if (!vertical && showGeneration && currentGeneration > 0)
      return icon + " " + Commons.I18n.formatNumber(currentGeneration)
    return icon
  }

  Component.onCompleted: root.refresh()

  ShellIpc {
    target: "nixos.system"

    function refresh(): void {
      root.broadcast("refresh")
    }
  }

  WatchedFile {
    id: runWatcher
    path: root.stateDir + "/last-run.json"
    onTextChanged: root.refresh()
  }

  WatchedFile {
    id: ackWatcher
    path: root.stateDir + "/ack.txt"
    onTextChanged: root.refresh()
  }

  Process {
    id: statusProc
    command: ["omarchy-nixos", "status", "--json"]
    stdout: StdioCollector {
      id: statusStdout
    }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.applyStatus(Model.parseStatus(statusStdout.text))
      }
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
  }

  Timer {
    interval: root.deploying ? 4000 : 300000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Model.plainSafe(root.labelText, 32)
    centerFigures: root.showGeneration && root.currentGeneration > 0
    tooltipText: root.computedTooltip
    active: root.rebootRequired || root.unreadFailure || root.deploying || root.unreadSuccess
    activeColor: root.unreadFailure
      ? Commons.Color.urgent
      : (root.rebootRequired ? Commons.Color.warning : Commons.Color.accent)
    onPressed: function(mouseButton) {
      if (!root.bar) return
      if (mouseButton === Qt.RightButton) {
        root.refresh()
      } else if (mouseButton === Qt.MiddleButton) {
        root.bar.run("omarchy-nixos edit-config")
      } else if (!root.bar.shell || typeof root.bar.shell.toggle !== "function" || !root.bar.shell.toggle("nixos.system", "{}")) {
        root.bar.run("omarchy-shell shell toggle nixos.system '{}'")
      }
    }
  }
}
