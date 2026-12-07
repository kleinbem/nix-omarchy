# Apply fail-closed multi-monitor screen filtering (`bar.screens`, `dock.screens`),
# bar position/layout locking (`bar.locked`), and missing-`owe` poll termination
# to Omarchy's vendored Quickshell files. Every replacement requires an exact
# single match so an upstream reshape fails the package build immediately.
import pathlib
import sys

shell_dir = pathlib.Path(sys.argv[1])


def patch_exact(rel_path: str, replacements: list[tuple[str, str]]) -> None:
    path = shell_dir / rel_path
    text = path.read_text(encoding="utf-8")
    for old, new in replacements:
        count = text.count(old)
        if count != 1:
            raise SystemExit(
                f"patch-shell-screens: expected 1 match in {rel_path} (got {count}) for:\n{old}"
            )
        text = text.replace(old, new, 1)
    path.write_text(text, encoding="utf-8")


FILTER_SCREENS_FN = """function isScreenSequence(value) {
  return !!value && typeof value !== "string" && typeof value.length === "number"
}

function filterScreens(screens, allowedNames) {
  var all = screens || []
  if (!isScreenSequence(allowedNames) || allowedNames.length === 0) return all
  var names = []
  for (var i = 0; i < allowedNames.length; i++) {
    var entry = String(allowedNames[i] || "").trim()
    if (entry !== "" && names.indexOf(entry) === -1) names.push(entry)
  }
  if (names.length === 0) return all
  var matched = []
  for (var j = 0; j < all.length; j++) {
    var s = all[j]
    if (s && names.indexOf(String(s.name || "")) !== -1) matched.push(s)
  }
  return matched.length > 0 ? matched : all
}"""

patch_exact(
    "plugins/bar/BarModel.js",
    [
        (
            """function barSizeFor(sizes, screenName, fallback) {
  var name = String(screenName || "")
  var size = sizes && Object.prototype.hasOwnProperty.call(sizes, name) ? Number(sizes[name]) : 0
  return size > 0 ? size : fallback
}""",
            FILTER_SCREENS_FN
            + """

function isBarLocked(config) {
  return !!(config && config.locked === true)
}

function barSizeFor(sizes, screenName, fallback) {
  var name = String(screenName || "")
  if (sizes && Object.prototype.hasOwnProperty.call(sizes, name)) {
    var raw = sizes[name]
    var size = (raw === null || raw === "" || typeof raw === "boolean") ? NaN : Number(raw)
    if (isFinite(size) && size >= 0) return size
  }
  return fallback
}""",
        ),
        (
            "    barSizeFor: barSizeFor,",
            "    isScreenSequence: isScreenSequence,\n    filterScreens: filterScreens,\n    isBarLocked: isBarLocked,\n    barSizeFor: barSizeFor,",
        ),
    ],
)

patch_exact(
    "plugins/bar/Bar.qml",
    [
        (
            "  property var layoutConfig: fallbackBarConfig.layout",
            """  property var layoutConfig: fallbackBarConfig.layout
  property bool locked: false
  property var configuredScreens: []
  readonly property var activeScreens: BarModel.filterScreens(Quickshell.screens, root.configuredScreens)""",
        ),
        (
            """  function beginBarMove(window) {
    barMoveWindow = window""",
            """  function beginBarMove(window) {
    if (root.locked) return
    barMoveWindow = window""",
        ),
        (
            """  readonly property var screenBarSizes: {
    var sizes = ({})
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) sizes[screens[i].name] = root.thicknessFor(screens[i])
    return sizes
  }""",
            """  readonly property var screenBarSizes: {
    var sizes = ({})
    var screens = Quickshell.screens
    var active = root.activeScreens
    var activeNames = ({})
    for (var j = 0; j < active.length; j++) {
      if (active[j] && active[j].name) activeNames[active[j].name] = true
    }
    for (var i = 0; i < screens.length; i++) {
      var name = screens[i].name
      if (activeNames[name]) {
        var t = root.thicknessFor(screens[i])
        if (t > 0) sizes[name] = t
      } else {
        sizes[name] = 0
      }
    }
    return sizes
  }""",
        ),
        (
            "    layoutConfig = normalizeLayout(config.layout)\n    barConfigSerial++",
            """    locked = BarModel.isBarLocked(config)
    if (locked) {
      if (barMoveActive) clearBarMove()
      if (barDragSource) clearBarDrag()
    }
    configuredScreens = BarModel.isScreenSequence(config.screens) ? Array.prototype.slice.call(config.screens) : []
    layoutConfig = normalizeLayout(config.layout)
    barConfigSerial++""",
        ),
        (
            """    function startDrag(x, y) {
      if (dragging) return""",
            """    function startDrag(x, y) {
      if (dragging || root.locked) return""",
        ),
        (
            """    onDoubleClicked: function(mouse) {
      if (suppressClick) {""",
            """    onDoubleClicked: function(mouse) {
      if (root.locked) return
      if (suppressClick) {""",
        ),
        (
            '      readonly property bool canReorder: root.shell && typeof root.shell.mutateShellConfig === "function"',
            '      readonly property bool canReorder: !root.locked && !!root.shell && typeof root.shell.mutateShellConfig === "function"',
        ),
        (
            """  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMistPanel {""",
            """  Variants {
    model: root.activeScreens

    delegate: Component {
      BarMistPanel {""",
        ),
        (
            """  Variants {
    id: panels
    model: Quickshell.screens""",
            """  Variants {
    id: panels
    model: root.activeScreens""",
        ),
        (
            """  Variants {
    model: Quickshell.screens

    delegate: Component {
      DragGhostPanel {""",
            """  Variants {
    model: root.activeScreens

    delegate: Component {
      DragGhostPanel {""",
        ),
        (
            """  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMoveGhostPanel {""",
            """  Variants {
    model: root.activeScreens

    delegate: Component {
      BarMoveGhostPanel {""",
        ),
    ],
)

patch_exact(
    "services/PluginBarStateApi.qml",
    [
        (
            """  function barSizeFor(screenName) {
    var name = String(screenName || "")
    var size = barSizes && Object.prototype.hasOwnProperty.call(barSizes, name) ? Number(barSizes[name]) : 0
    return size > 0 ? size : barSize
  }""",
            """  function barSizeFor(screenName) {
    var name = String(screenName || "")
    if (barSizes && Object.prototype.hasOwnProperty.call(barSizes, name)) {
      var raw = barSizes[name]
      var size = (raw === null || raw === "" || typeof raw === "boolean") ? NaN : Number(raw)
      if (isFinite(size) && size >= 0) return size
    }
    return barSize
  }""",
        ),
    ],
)

patch_exact(
    "plugins/notifications/Delivery.js",
    [
        (
            """  var size = Number(typeof bar.barSizeFor === "function" ? bar.barSizeFor(screenName) : bar.barSize)
  if (!isFinite(size) || size <= 0) size = Number(defaultBarSize) || 0""",
            """  var hasBarSizeFor = typeof bar.barSizeFor === "function"
  var size = Number(hasBarSizeFor ? bar.barSizeFor(screenName) : bar.barSize)
  var explicitZero = (bar.barSizes && Object.prototype.hasOwnProperty.call(bar.barSizes, screenName))
    || (bar.screenBarSizes && Object.prototype.hasOwnProperty.call(bar.screenBarSizes, screenName))
  if (hasBarSizeFor && isFinite(size) && size === 0 && (Number(bar.barSize) > 0 || explicitZero)) return 0
  if (!isFinite(size) || size <= 0) size = Number(defaultBarSize) || 0""",
        ),
    ],
)

patch_exact(
    "plugins/dock/DockModel.js",
    [
        (
            'if (typeof module !== "undefined") {\n  module.exports = {',
            FILTER_SCREENS_FN
            + '\n\nif (typeof module !== "undefined") {\n  module.exports = {\n    isScreenSequence: isScreenSequence,\n    filterScreens: filterScreens,',
        ),
    ],
)

patch_exact(
    "plugins/dock/Dock.qml",
    [
        (
            "  readonly property string position: DockModel.normalizePosition(dockConfig.position)",
            """  readonly property var activeScreens: DockModel.filterScreens(Quickshell.screens, dockConfig && DockModel.isScreenSequence(dockConfig.screens) ? dockConfig.screens : (defaultDockConfig && DockModel.isScreenSequence(defaultDockConfig.screens) ? defaultDockConfig.screens : []))
  readonly property string position: DockModel.normalizePosition(dockConfig.position)""",
        ),
        (
            """  Variants {
    id: docks
    model: Quickshell.screens""",
            """  Variants {
    id: docks
    model: root.activeScreens""",
        ),
        (
            """  Variants {
    model: Quickshell.screens

    delegate: Component {
      DockMovePreview {""",
            """  Variants {
    model: root.activeScreens

    delegate: Component {
      DockMovePreview {""",
        ),
    ],
)

# no-link: NixOS consumers can exclude optional `owe` from `omarchy.exclude_packages`
# while upstream assumes `owe` is always installed on Arch.
patch_exact(
    "services/BackgroundIntro.qml",
    [
        (
            """    property string token: ""
    property int consecutiveFailures: 0
    onStarted: token = root.themeToken""",
            """    property string token: ""
    property int consecutiveFailures: 0
    property bool didStart: false
    onStarted: {
      didStart = true
      consecutiveFailures = 0
      token = root.themeToken
    }
    onRunningChanged: {
      if (running) return
      var started = didStart
      didStart = false
      if (!started && (root.themeToken || root.cover)) {
        consecutiveFailures += 1
        if (consecutiveFailures >= 3) {
          framePoll.stop()
          root.revealTheme()
        }
      }
    }""",
        ),
    ],
)
