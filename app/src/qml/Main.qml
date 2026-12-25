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
        root.status = state.game;
        root.network = state.hunt ? `Network ${state.hunt.link}, ${state.hunt.peers} other players, ${state.hunt.worked} items worked` : "";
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

    ColumnLayout {
        anchors.centerIn: parent
        spacing: Theme.spacing.large

        LogosText {
            Layout.alignment: Qt.AlignHCenter
            text: "Glassworks"
            font.pixelSize: 40
        }
        LogosButton {
            objectName: "play"
            Layout.alignment: Qt.AlignHCenter
            text: "Play"
            variant: LogosButton.Variant.Primary
            enabled: root.ready
            onClicked: logos.watch(root.backend.play(), value => root.status = value, error => root.status = error)
        }
        LogosText {
            objectName: "status"
            Layout.alignment: Qt.AlignHCenter
            text: root.status
        }
        LogosText {
            objectName: "network"
            Layout.alignment: Qt.AlignHCenter
            text: root.network
        }
    }
}
