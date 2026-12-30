import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

/*
 * Settings › Node: what the module's own node is doing, and stopping, starting
 * and restarting it.
 *
 * Shown in every mode, because a mode switch does not stop the node: one
 * started in Embedded is still running in Local, and this is the only place
 * that says so. Only a stop is offered there, since the backend refuses a start
 * outside Embedded.
 */
ColumnLayout {
    id: section

    /// The module's NodeControl. It performs the acts and holds their refusals.
    property NodeControl control: null

    /// The mode in force, from capabilities.
    property string mode: "explore"
    /// `getEmbeddedIdentity().exists`.
    property bool identityExists: false
    /// `getNodeStatus()`'s two fields.
    property bool running: false
    property bool serving: false

    readonly property bool busy: !!control && control.phase !== "idle"

    /// "stopping" | "starting" | "running" | "notServing" | "elsewhere" |
    /// "noIdentity" | "stopped". `elsewhere` is a mode that runs no node of this
    /// module's.
    readonly property string situation: {
        if (busy) return control.phase;
        if (running) return serving ? "running" : "notServing";
        if (mode !== "embedded") return "elsewhere";
        return identityExists ? "stopped" : "noIdentity";
    }

    readonly property string sentence: {
        switch (situation) {
        case "stopping":   return "Stopping the node…";
        case "starting":   return "Starting the node…";
        case "running":
            return mode === "embedded"
                 ? "The embedded node is running."
                 : "The embedded node is still running, although this mode "
                 + "does not use it.";
        case "notServing":
            return "The embedded node is loaded but has stopped answering.";
        case "elsewhere":
            return mode === "local"
                 ? "Local uses a node you run yourself, so there is nothing to "
                 + "control here."
                 : "Explore reads from a seed and runs no node.";
        case "noIdentity":
            return "The embedded node is not set up yet.";
        default:
            return "The embedded node is stopped.";
        }
    }

    /// The refusal of the last act. The two are worded apart because they leave
    /// the user in different places; see NodeControl.
    readonly property string refusal: {
        if (!control) return "";
        if (control.stopError !== "")
            return "The node did not stop cleanly: " + control.stopError;
        if (control.startError !== "")
            return "The node did not start: " + control.startError;
        return "";
    }

    /// Whether a start could be accepted: on its own, or as a restart's half.
    readonly property bool canStartHere: mode === "embedded" && identityExists
    readonly property bool wantsPassphrase:
        canStartHere && !busy && !!control && control.encrypted

    function startOrRestart() {
        if (!startButton.enabled) return;
        var typed = passphraseField.text;
        // Emptied as the call is issued: the call holds the value it needs.
        passphraseField.text = "";
        if (running) control.restart(typed);
        else control.start(typed);
    }

    spacing: Theme.gap

    // Named with "Button" in it because sitometres finds a control by its type
    // name: as `Act`, a click on Stop landed on a neighbour instead.
    component ActButton: Button {
        id: act
        opacity: enabled ? 1.0 : 0.5
        contentItem: Text {
            text: act.text
            color: Theme.text
            font.pixelSize: Theme.fontMd
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            implicitWidth: 120
            implicitHeight: 30
            radius: Theme.radius
            color: act.down || act.hovered ? Theme.surfaceAlt : Theme.surface
            border.width: 1
            border.color: Theme.border
        }
    }

    Text {
        text: "Node"
        color: Theme.text
        font.pixelSize: Theme.fontLg
        font.bold: true
    }

    Text {
        objectName: "nodeSentence"
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: section.situation === "notServing" ? Theme.warn : Theme.textDim
        font.pixelSize: Theme.fontSm
        text: section.sentence
    }

    Text {
        objectName: "nodeRefusal"
        visible: text !== ""
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: Theme.bad
        font.pixelSize: Theme.fontSm
        text: section.refusal
    }

    TextField {
        id: passphraseField
        objectName: "nodePassphrase"
        visible: section.wantsPassphrase
        Layout.preferredWidth: 280
        echoMode: TextInput.Password
        placeholderText: section.running ? "Passphrase, to restart"
                                         : "Passphrase, to start"
        placeholderTextColor: Theme.textDim
        color: Theme.text
        font.pixelSize: Theme.fontMd
        background: Rectangle {
            radius: Theme.radius
            color: Theme.bg
            border.width: 1
            border.color: passphraseField.activeFocus ? Theme.accent
                                                      : Theme.border
        }
        onAccepted: section.startOrRestart()
        // A typed secret does not outlive the showing it was typed for; see
        // RepoList's field.
        onVisibleChanged: if (!visible) text = "";
    }

    RowLayout {
        visible: section.canStartHere || section.running
        spacing: Theme.gapSm

        ActButton {
            id: startButton
            objectName: "nodeStartOrRestart"
            visible: section.canStartHere
            enabled: !!section.control && !section.busy
                     && section.control.canRestart(passphraseField.text)
            text: section.running ? "Restart" : "Start"
            onClicked: section.startOrRestart()
        }

        ActButton {
            objectName: "nodeStop"
            visible: section.running
            enabled: !!section.control && !section.busy
            text: "Stop"
            onClicked: section.control.stop()
        }
    }

    // No error message suggests a restart for this, so the button has to.
    Text {
        objectName: "nodeRestartHint"
        visible: section.running && section.canStartHere
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: Theme.textDim
        font.pixelSize: Theme.fontXs
        text: "Restart the node if it keeps failing to reach a peer. It can go "
            + "on dialling an address that no longer works until then."
    }
}
