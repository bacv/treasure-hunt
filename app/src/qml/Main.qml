import QtQuick
import QtQuick.Layouts

import Logos.Theme
import Logos.Controls

Rectangle {
    id: root

    readonly property var backend: logos.module("glassworks")
    property bool ready: false
    property string status: ""
    property string network: ""

    function show(value) {
        const state = JSON.parse(value);
        root.status = state.game.startsWith("running on ") ? `Open in its own window, drawn by ${state.game.slice(11)}` : state.game;
        root.network = state.hunt ? `Network: ${state.hunt.link}. Other players: ${state.hunt.peers}. Things worked: ${state.hunt.worked}.` : "";
    }

    color: Theme.palette.background

    Connections {
        target: logos
        function onViewModuleReadyChanged(name, isReady) {
            if (name === "glassworks")
                root.ready = isReady && root.backend !== null;
        }
    }
    Component.onCompleted: root.ready = root.backend !== null && logos.isViewModuleReady("glassworks")

    Timer {
        interval: 1000
        repeat: true
        running: root.ready
        onTriggered: logos.watch(root.backend.refresh(), root.show, error => root.status = error)
    }

    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("cover.jpg")
        fillMode: Image.PreserveAspectCrop
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#e60b0f0c" }
            GradientStop { position: 0.45; color: "#990b0f0c" }
            GradientStop { position: 1.0; color: "#000b0f0c" }
        }
    }

    ColumnLayout {
        anchors.left: parent.left
        anchors.leftMargin: Math.max(32, parent.width * 0.07)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(440, parent.width - 64)
        spacing: Theme.spacing.large

        LogosText {
            text: "Glassworks"
            color: "#f2e6c8"
            font.pixelSize: 52
        }
        LogosText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: "#d8d2bf"
            font.pixelSize: 16
            text: "One thing in this abandoned glass factory hides a treasure. A few of the notes on its walls describe it. Search alone or with everyone else who is inside right now."
        }
        LogosButton {
            objectName: "play"
            Layout.preferredWidth: 180
            text: "Play"
            variant: LogosButton.Variant.Primary
            enabled: root.ready
            onClicked: logos.watch(root.backend.play(), value => root.status = value, error => root.status = error)
        }
        LogosText {
            objectName: "status"
            color: "#d8d2bf"
            text: root.status
        }
        LogosText {
            objectName: "network"
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: "#d8d2bf"
            text: root.network
        }
    }
}
