import QtQuick
import QtTest
import "../src/qml" as Ui

/*
 * Settings › Node, beside the repository list it shares a node with.
 *
 * The control, the panel and the list are the ones that ship; only the node is
 * fake. It keeps state and answers from it, so a stop that never reached it
 * leaves it running. Its replies are held until `settle()`, because half of
 * what is asserted here is what the user sees in between.
 */
Item {
    id: root
    width: 1400
    height: 900

    QtObject {
        id: node

        property bool up: false
        property bool answering: true
        property string passphrase: ""
        property string stopRefusal: ""
        property var calls: []
        property var queue: []

        function start(typed, cb) {
            calls.push("start:" + typed);
            queue.push(function () {
                if (typed !== passphrase) {
                    cb({ error: "the passphrase did not unlock the key" });
                    return;
                }
                up = true;
                answering = true;
                cb({ started: true });
            });
        }
        function stop(cb) {
            calls.push("stop");
            queue.push(function () {
                var was = up;
                up = false;
                if (stopRefusal !== "") cb({ error: stopRefusal });
                else cb({ stopped: was });
            });
        }
        function settle() { while (queue.length) queue.shift()(); }
    }

    /// What the list reads off its host, as Main.qml exposes it.
    QtObject {
        id: app

        property string mode: "embedded"
        readonly property string source: mode === "explore" ? "remote" : "local"
        readonly property bool modeStartable: true
        property string embeddedPathsProblem: ""
        property string embeddedHome: "/basecamp/embedded-home"
        property bool embeddedIdentityExists: true
        property bool embeddedEncrypted: false
        property bool embeddedRunning: false
        property bool embeddedServing: false
        readonly property bool embeddedStartPending: control.startPending
        readonly property string embeddedStartError: control.startError
        readonly property bool embeddedStartSucceeded: control.startSucceeded
        readonly property bool embeddedStopPending: control.stopPending
        readonly property string embeddedStopError: control.stopError
        readonly property bool embeddedHeldStopped: control.heldStopped
        readonly property bool embeddedSetupHosted: true
        readonly property bool embeddedStartHosted: true
        readonly property bool embeddedRestartHosted: true

        function startEmbeddedNode(p) { control.start(p); }
        function restartEmbeddedNode(p) { control.restart(p); }
        function call(method, args, onOk) { onOk({ items: [], hasMore: false }); }

        function readStatus() {
            embeddedRunning = node.up;
            embeddedServing = node.up && node.answering;
        }
    }

    Ui.NodeControl {
        id: control
        callStart: function (p, cb) { node.start(p, cb); }
        callStop: function (cb) { node.stop(cb); }
        encrypted: app.embeddedEncrypted
        onFinished: app.readStatus()
    }

    Ui.RepoList {
        id: list
        width: 700
        height: parent.height
        app: app
    }

    Ui.SettingsPanel {
        id: panel
        x: 700
        width: 640
        height: parent.height
        node.control: control
        node.mode: app.mode
        node.identityExists: app.embeddedIdentityExists
        node.running: app.embeddedRunning
        node.serving: app.embeddedServing
    }

    TestCase {
        name: "NodeSection"
        when: windowShown

        function find(name) {
            var item = findChild(panel, name);
            verify(item !== null, name + " must exist");
            return item;
        }
        function press(name) {
            var item = find(name);
            verify(item.visible && item.enabled, name + " must be offered");
            // A button that has just appeared sits over its neighbour until the
            // row lays out, and the click would land on the wrong one.
            var first = find("nodeStartOrRestart"), second = find("nodeStop");
            tryVerify(function () {
                return !first.visible || !second.visible
                    || second.x >= first.width;
            });
            mouseClick(item);
        }
        function sentence() { return find("nodeSentence").text; }

        /// A running node, whatever the last test left, and an empty call log.
        function init() {
            node.settle();
            node.stopRefusal = "";
            node.passphrase = "";
            node.answering = true;
            app.mode = "embedded";
            app.embeddedIdentityExists = true;
            app.embeddedEncrypted = false;
            if (!node.up) {
                control.start("");
                node.settle();
            }
            app.readStatus();
            compare(panel.node.situation, "running", "precondition");
            node.calls = [];
        }

        /// The list starts an unencrypted node whenever it finds it stopped, so
        /// a stop has to get past it to be one.
        function test_a_stopped_node_stays_stopped() {
            press("nodeStop");
            compare(sentence(), "Stopping the node…");
            verify(!find("nodeStop").enabled && !find("nodeStartOrRestart").enabled);

            node.settle();
            compare(node.calls, ["stop"], "and nothing started it again");
            verify(!node.up);
            compare(panel.node.situation, "stopped");
            verify(!find("nodeStop").visible, "there is nothing left to stop");
            compare(list.embedded.current, "stopped");

            press("nodeStartOrRestart");
            node.settle();
            compare(node.calls, ["stop", "start:"]);
            compare(panel.node.situation, "running");
        }

        function test_a_restart_stops_and_then_starts() {
            compare(find("nodeStartOrRestart").text, "Restart");
            press("nodeStartOrRestart");
            node.settle();
            compare(node.calls, ["stop", "start:"]);
            verify(node.up);
            compare(panel.node.situation, "running");
            verify(!find("nodeRefusal").visible);
        }

        function test_an_encrypted_restart_waits_for_the_passphrase() {
            node.passphrase = "correct horse";
            app.embeddedEncrypted = true;
            verify(!find("nodeStartOrRestart").enabled);
            verify(find("nodeStop").enabled, "a stop needs no secret");

            find("nodePassphrase").text = "correct horse";
            press("nodeStartOrRestart");
            compare(find("nodePassphrase").text, "", "the secret goes with the call");
            node.settle();
            compare(node.calls, ["stop", "start:correct horse"]);
            verify(node.up);
        }

        /// The two refusals leave the user in different places, so the same
        /// restart must not report them alike.
        function test_each_refusal_is_its_own_sentence() {
            node.stopRefusal = "the node did not stop within 10 seconds";
            press("nodeStartOrRestart");
            node.settle();
            var stopRefused = find("nodeRefusal").text;
            verify(stopRefused.indexOf("did not stop cleanly") !== -1
                   && stopRefused.indexOf(node.stopRefusal) !== -1, stopRefused);
            compare(node.calls, ["stop"], "nothing is started over it");

            control.start("");
            node.settle();
            verify(!find("nodeRefusal").visible, "a success clears it");

            node.stopRefusal = "";
            node.passphrase = "correct horse";
            app.embeddedEncrypted = true;
            find("nodePassphrase").text = "wrong";
            press("nodeStartOrRestart");
            node.settle();
            var startRefused = find("nodeRefusal").text;
            verify(startRefused.indexOf("did not start") !== -1
                   && startRefused.indexOf("did not unlock") !== -1, startRefused);
            compare(panel.node.situation, "stopped", "and the node is down");
            verify(find("nodePassphrase").visible, "with a way to try again");
        }

        function test_a_node_that_stopped_answering_can_be_restarted() {
            node.answering = false;
            app.readStatus();
            compare(panel.node.situation, "notServing");
            press("nodeStartOrRestart");
            node.settle();
            compare(node.calls, ["stop", "start:"]);
            compare(panel.node.situation, "running");
        }

        /// A mode switch does not stop the node.
        function test_another_mode_can_stop_the_node_but_not_start_it() {
            app.mode = "local";
            compare(panel.node.situation, "running");
            verify(!find("nodeStartOrRestart").visible);

            press("nodeStop");
            node.settle();
            compare(node.calls, ["stop"]);
            compare(panel.node.situation, "elsewhere");
            verify(!find("nodeStop").visible);
        }

        function test_a_home_with_no_identity_offers_nothing() {
            control.stop();
            node.settle();
            app.embeddedIdentityExists = false;
            compare(panel.node.situation, "noIdentity");
            verify(!find("nodeStartOrRestart").visible);
            verify(!find("nodeStop").visible);
            verify(!find("nodePassphrase").visible);
        }
    }
}
