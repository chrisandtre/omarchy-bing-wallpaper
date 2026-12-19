import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "scene"

// LivingLayer -- one click-through window per screen on WlrLayer.Bottom
// (above Omarchy's wallpaper, below every window) that renders today's Bing
// photograph through the live GPU atmosphere & weather shader (WeatherStage).
//
// Shows only while Omarchy's current wallpaper is today's Bing picture: switch
// to any other wallpaper and this layer fades out and steps aside. Pauses its
// animation clock whenever a fullscreen window hides the monitor, and draws
// zero frames when the sky is calm.
Item {
  id: root

  // Parsed scene.json (Service.qml watches the file).
  property var scene: ({})

  readonly property var conf: scene && scene.layer ? scene.layer : ({})
  readonly property var sun: scene && scene.sun ? scene.sun : ({})
  readonly property var weather: scene && scene.weather ? scene.weather : ({})
  readonly property string background: scene && scene.background ? String(scene.background) : ""
  readonly property string frame: scene && scene.frame ? String(scene.frame) : ""
  readonly property bool wanted: !!scene && scene.enabled === true && background !== "" && frame !== ""

  readonly property string revision: scene && typeof scene.revision === "string" ? scene.revision : ""
  readonly property bool aiPainted: scene && scene.engine === "ai"

  function amount(v) {
    var n = Number(v)
    return isFinite(n) ? Math.max(0, Math.min(1, n)) : 0
  }

  // ---- Is the wallpaper on screen still ours?
  readonly property string stateHome: {
    var xdg = Quickshell.env("XDG_STATE_HOME")
    return xdg && String(xdg) !== "" ? String(xdg) : Quickshell.env("HOME") + "/.local/state"
  }
  readonly property string configHome: {
    var xdg = Quickshell.env("XDG_CONFIG_HOME")
    return xdg && String(xdg) !== "" ? String(xdg) : Quickshell.env("HOME") + "/.config"
  }
  readonly property var links: [root.stateHome + "/omarchy/current/background",
                                root.configHome + "/omarchy/current/background"]

  property string current: ""
  property int misses: 0
  property int probeIndex: 0
  property bool shown: false
  property bool alive: false

  function probe() {
    if (owner.running) return
    root.probeIndex = 0
    runProbe()
  }

  function runProbe() {
    if (owner.running) return
    owner.out = ""
    owner.command = ["/usr/bin/readlink", "-e", "--", root.links[root.probeIndex]]
    owner.running = true
  }

  function probed() {
    var path = owner.out
    if (path === "" && root.probeIndex + 1 < root.links.length) {
      root.probeIndex++
      runProbe()
      return
    }
    root.current = path
    evaluate()
  }

  function evaluate() {
    if (!root.wanted) {
      root.misses = 0
      root.shown = false
      return
    }
    if (root.current !== "" && root.current === root.background) {
      root.misses = 0
      root.shown = true
      return
    }
    root.misses++
    if (!root.shown || root.misses >= 2) root.shown = false
  }

  onWantedChanged: {
    if (wanted) root.current = ""
    evaluate()
    if (wanted) probe()
  }
  onBackgroundChanged: { misses = 0; probe() }
  onShownChanged: {
    if (shown) {
      reap.stop()
      alive = true
    } else {
      reap.restart()
    }
  }

  Process {
    id: owner
    property string out: ""
    clearEnvironment: true
    environment: ({})
    stdout: SplitParser {
      onRead: function(line) { if (owner.out === "") owner.out = String(line).trim() }
    }
    onExited: Qt.callLater(root.probed)
  }

  Timer {
    interval: 5000
    running: root.wanted
    repeat: true
    triggeredOnStart: true
    onTriggered: root.probe()
  }

  Timer {
    id: reap
    interval: 1000
    repeat: false
    onTriggered: if (!root.shown) root.alive = false
  }

  // ---- One click-through Bottom-layer window per screen
  Variants {
    model: root.alive ? Quickshell.screens : []

    PanelWindow {
      id: win
      required property var modelData

      screen: modelData
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      mask: Region {}

      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.namespace: "bing-living"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      // Only pause & disable updates when a fullscreen app hides the monitor.
      // Tiled and floating windows leave gaps and transparency where live
      // rain, snow and mist should keep moving naturally.
      readonly property var monitor: {
        Hyprland.monitors.values.length
        return Hyprland.monitorFor(win.modelData)
      }
      readonly property var workspace: monitor ? monitor.activeWorkspace : null
      readonly property bool hidden: !!workspace && workspace.hasFullscreen === true

      function applyUpdates() {
        if ("updatesEnabled" in win) win.updatesEnabled = !win.hidden
      }
      onHiddenChanged: applyUpdates()
      Component.onCompleted: {
        applyUpdates()
        content.revealed = true
      }

      readonly property real pixelRatio: Number(modelData.devicePixelRatio) > 0 ? Number(modelData.devicePixelRatio) : 1

      Item {
        id: content
        anchors.fill: parent
        property bool revealed: false
        opacity: revealed && root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 800; easing.type: Easing.InOutSine } }

        WeatherStage {
          anchors.fill: parent
          source: root.frame
          revision: root.revision
          aiPainted: root.aiPainted
          rain: root.amount(root.conf.rain)
          snow: root.amount(root.conf.snow)
          fog: root.amount(root.conf.fog)
          cloudCover: root.amount(root.weather.cover)
          storm: root.conf.lightning === true ? Math.max(0.7, root.amount(root.conf.rain)) : 0
          wind: Number(root.conf.wind) || 0
          sunElevation: isFinite(Number(root.sun.elevation)) ? Number(root.sun.elevation) : 30
          morning: root.sun.morning !== false
          heat: root.amount(root.conf.heat)
          stars: root.amount(root.conf.stars)
          paused: win.hidden
          sourceSize: Qt.size(Math.round(win.modelData.width * win.pixelRatio),
                              Math.round(win.modelData.height * win.pixelRatio))
        }
      }
    }
  }
}
