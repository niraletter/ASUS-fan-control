import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "niraletter.fan-control"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  property int fanRpm: -1
  property int cpuTemp: -1
  property int nvmeTemp: -1
  property string activeProfile: "balanced"
  property string ecBackend: "none"
  property bool ecAuto: true
  property int ecTarget: -1
  property int sliderPreview: -1
  property bool profileBusy: false
  property bool ecBusy: false
  property string errorMessage: ""

  readonly property bool ecAvailable: ecBackend === "asus-ec" || ecBackend === "nbfc"
  readonly property bool manualActive: ecAvailable && !ecAuto
  readonly property string scriptPath: {
    var url = String(Qt.resolvedUrl("fan-ctl.sh"))
    return url.indexOf("file://") === 0 ? url.substring(7) : url
  }

  function fanIcon() {
    if (!manualActive) return "󰈐"
    var pct = sliderPreview >= 0 ? sliderPreview : ecTarget
    if (pct <= 0) return "󰠝"
    if (pct <= 20) return "󱑭"
    if (pct <= 40) return "󱑲"
    if (pct <= 60) return "󱑳"
    if (pct <= 80) return "󱑴"
    return "󱑬"
  }

  function close() {
    popupOpen = false
  }

  function profileLabel(profile) {
    if (profile === "quiet") return strings.t("profileQuiet")
    if (profile === "performance") return strings.t("profilePerformance")
    return strings.t("profileBalanced")
  }

  function refreshStatus(queryEc) {
    if (statusProc.running) return
    statusProc.command = queryEc ? [root.scriptPath, "status", "--ec"] : [root.scriptPath, "status"]
    statusProc.running = true
  }

  function setProfile(profile) {
    if (profileBusy || profile === activeProfile) return
    errorMessage = ""
    profileBusy = true
    profileProc.command = [root.scriptPath, "profile", profile]
    profileProc.running = true
  }

  function setEcSpeed(speed) {
    if (ecBusy || !ecAvailable) return
    errorMessage = ""
    ecBusy = true
    if (speed === "auto") {
      sliderPreview = -1
    } else {
      sliderPreview = parseInt(speed, 10)
    }
    ecProc.command = [root.scriptPath, "ec-speed", String(speed)]
    ecProc.running = true
  }

  function parseStatus(raw) {
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      var eq = line.indexOf("=")
      if (eq <= 0) continue
      var key = line.substring(0, eq)
      var val = line.substring(eq + 1).trim()
      if (key === "rpm") {
        var n = parseInt(val, 10)
        fanRpm = isNaN(n) ? -1 : n
      } else if (key === "cpu_temp") {
        var c = parseInt(val, 10)
        cpuTemp = isNaN(c) ? -1 : c
      } else if (key === "nvme_temp") {
        var nv = parseInt(val, 10)
        nvmeTemp = isNaN(nv) ? -1 : nv
      } else if (key === "profile") {
        if (val === "quiet" || val === "balanced" || val === "performance") {
          activeProfile = val
        }
      } else if (key === "ec_backend") {
        ecBackend = val
      } else if (key === "ec_auto") {
        ecAuto = (val === "1")
      } else if (key === "ec_target") {
        var t = parseInt(val, 10)
        ecTarget = isNaN(t) ? -1 : t
      }
    }
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Component.onCompleted: refreshStatus(true)

  onPopupOpenChanged: {
    if (popupOpen) refreshStatus(true)
  }

  Timer {
    id: pollTimer
    interval: 1500
    running: root.popupOpen
    repeat: true
    onTriggered: root.refreshStatus(false)
  }

  Process {
    id: statusProc
    command: [root.scriptPath, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseStatus(text)
    }
  }

  Process {
    id: profileProc
    onExited: function(exitCode) {
      root.profileBusy = false
      if (exitCode !== 0) {
        root.errorMessage = strings.t("errorProfile")
      } else {
        root.errorMessage = ""
      }
      root.refreshStatus()
    }
  }

  Process {
    id: ecProc
    onExited: function(exitCode) {
      root.ecBusy = false
      root.sliderPreview = -1
      if (exitCode !== 0) {
        root.errorMessage = strings.t("errorEc")
      } else {
        root.errorMessage = ""
      }
      root.refreshStatus(true)
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.fanIcon()
    tooltipText: {
      if (root.fanRpm < 0 && root.cpuTemp < 0) return strings.t("tooltipUnavailable")
      var rpmStr = root.fanRpm >= 0 ? Commons.I18n.formatNumber(root.fanRpm) : "--"
      var tempStr = root.cpuTemp >= 0 ? Commons.I18n.formatNumber(root.cpuTemp) : "--"
      return strings.t("tooltip").arg(rpmStr).arg(tempStr)
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refreshStatus(true)
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(380))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      // Header row
      Item {
        width: parent.width
        implicitHeight: Math.max(headerLeft.implicitHeight, titleBadge.implicitHeight)

        Row {
          id: headerLeft
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: root.fanIcon()
            color: root.manualActive ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Rectangle {
          id: titleBadge
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: badgeText.implicitWidth + Style.space(14)
          implicitHeight: badgeText.implicitHeight + Style.space(6)
          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, implicitHeight / 2) : 0
          color: root.manualActive
            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.2)
            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.1)

          Text {
            id: badgeText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.manualActive && root.ecTarget >= 0
              ? strings.t("statusManual").arg(Commons.I18n.formatNumber(root.ecTarget))
              : strings.t("statusAuto")
            color: root.manualActive ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: root.manualActive
          }
        }
      }

      // Live Telemetry Row
      Row {
        width: parent.width
        spacing: Style.space(8)

        Repeater {
          model: [
            {
              label: strings.t("metricFan"),
              value: root.fanRpm >= 0 ? strings.t("rpmUnit").arg(Commons.I18n.formatNumber(root.fanRpm)) : "--"
            },
            {
              label: strings.t("metricCpu"),
              value: root.cpuTemp >= 0 ? strings.t("tempUnit").arg(Commons.I18n.formatNumber(root.cpuTemp)) : "--"
            },
            {
              label: strings.t("metricNvme"),
              value: root.nvmeTemp >= 0 ? strings.t("tempUnit").arg(Commons.I18n.formatNumber(root.nvmeTemp)) : "--"
            }
          ]

          Rectangle {
            required property var modelData
            width: (column.width - Style.space(16)) / 3
            implicitHeight: metricCol.implicitHeight + Style.space(14)
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(8)) : 0
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)

            Column {
              id: metricCol
              anchors.centerIn: parent
              spacing: Style.space(2)

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: modelData.label
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
                font.family: Style.font.family
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: modelData.value
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }
          }
        }
      }

      PanelSeparator {
        width: parent.width
        foreground: Commons.Color.popups.text
      }

      // Thermal Profile Selector
      Text {
        textFormat: Text.PlainText
        text: strings.t("sectionProfile")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.7)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [
            { id: "quiet", icon: "󰌪", label: strings.t("profileQuiet") },
            { id: "balanced", icon: "󰗑", label: strings.t("profileBalanced") },
            { id: "performance", icon: "󰓅", label: strings.t("profilePerformance") }
          ]

          Button {
            required property var modelData
            width: (column.width - Style.space(12)) / 3
            text: modelData.label
            iconText: modelData.icon
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.space(8)
            bordered: true
            selected: root.activeProfile === modelData.id
            enabled: !root.profileBusy
            onClicked: root.setProfile(modelData.id)
          }
        }
      }

      PanelSeparator {
        width: parent.width
        foreground: Commons.Color.popups.text
      }

      // Direct EC Fan Speed Section (auto-activates when nbfc_service is running)
      Text {
        textFormat: Text.PlainText
        text: strings.t("sectionEc")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.7)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }

      Row {
        visible: root.ecAvailable
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [
            { id: "auto", label: strings.t("ecAuto") },
            { id: "20", label: "20%" },
            { id: "40", label: "40%" },
            { id: "60", label: "60%" },
            { id: "80", label: "80%" },
            { id: "100", label: strings.t("ecBoost") }
          ]

          Button {
            required property var modelData
            width: (column.width - Style.space(30)) / 6
            text: modelData.label
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.space(4)
            bordered: true
            selected: modelData.id === "auto"
              ? root.ecAuto
              : (!root.ecAuto && String(root.ecTarget) === modelData.id)
            enabled: !root.ecBusy
            onClicked: root.setEcSpeed(modelData.id)
          }
        }
      }

      Column {
        visible: root.ecAvailable
        width: parent.width
        spacing: Style.space(2)

        Item {
          width: parent.width
          implicitHeight: manualLabel.implicitHeight

          Text {
            id: manualLabel
            anchors.left: parent.left
            textFormat: Text.PlainText
            text: strings.t("ecManualLabel")
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.7)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            anchors.right: parent.right
            textFormat: Text.PlainText
            text: {
              var v = ecSlider.dragging ? Math.round(ecSlider.liveValue)
                : (root.sliderPreview >= 0 ? root.sliderPreview : (!root.ecAuto && root.ecTarget >= 0 ? root.ecTarget : -1))
              return v >= 0 ? strings.t("ecPercent").arg(Commons.I18n.formatNumber(v)) : strings.t("ecAuto")
            }
            color: (ecSlider.dragging || root.manualActive) ? Commons.Color.accent : Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }
        }

        Item {
          width: parent.width
          implicitHeight: ecSlider.implicitHeight

          PanelSlider {
            id: ecSlider
            x: -knobSize / 2
            width: parent.width + knobSize
            bar: root.bar
            minimum: 0
            maximum: 100
            step: 5
            integer: true
            tickCount: 5
            value: (!root.ecAuto && root.ecTarget >= 0) ? root.ecTarget : 0
            fillColor: (dragging || root.manualActive) ? Commons.Color.accent : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.45)
            knobColor: (dragging || root.manualActive) ? Commons.Color.accent : Commons.Color.popups.text
            onMoved: function(v) {
              root.sliderPreview = Math.round(v)
            }
            onReleased: function(v) {
              root.setEcSpeed(Math.round(v))
            }
            onRightClicked: root.setEcSpeed("auto")
          }
        }
      }

      Text {
        visible: !root.ecAvailable
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: strings.t("ecNotConfigured")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      // Error message if any
      Text {
        visible: root.errorMessage !== ""
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.errorMessage
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
  }
}
