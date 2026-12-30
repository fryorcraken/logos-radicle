import QtQuick
import QtTest
import "../src/qml" as Ui

/*
 * NodeControl against a node that holds its replies.
 *
 * Replies are delivered by hand, because a synchronous fake cannot tell "waits
 * for the reply" from "acts when the call is issued", and most of what
 * NodeControl decides is about the time in between.
 */
Item {
    id: root

    /// The calls that reached the node, in order, and the reply each awaits.
    property var calls: []
    property var pending: null

    function reply(data) {
        var cb = pending;
        pending = null;
        cb(data);
    }

    Component {
        id: fresh

        Ui.NodeControl {
            callStart: function (passphrase, cb) {
                root.calls.push("start:" + passphrase);
                root.pending = cb;
            }
        }
    }

    SignalSpy { id: finished; signalName: "finished" }

    TestCase {
        name: "NodeControl"

        property var control: null

        function init() {
            root.calls = [];
            root.pending = null;
            control = createTemporaryObject(fresh, root);
            finished.target = control;
            finished.clear();
        }

        function test_a_start_is_outstanding_until_its_reply() {
            control.start("secret");
            compare(root.calls, ["start:secret"]);
            verify(control.startPending);
            verify(!control.startSucceeded);

            control.start("again");
            compare(root.calls, ["start:secret"],
                    "no second start goes out under the first");

            root.reply({ started: true });
            verify(!control.startPending);
            verify(control.startSucceeded);
            compare(control.startError, "");
            compare(finished.count, 1);
        }

        function test_a_refused_start_keeps_the_backends_words() {
            control.start("");
            root.reply({ error: "the passphrase did not unlock the key" });
            verify(!control.startPending);
            verify(!control.startSucceeded);
            compare(control.startError, "the passphrase did not unlock the key");

            control.start("better");
            compare(control.startError, "", "a new attempt drops the old refusal");
        }

        function test_a_reply_that_reports_no_start_is_a_refusal() {
            control.start("");
            root.reply({});
            verify(!control.startSucceeded);
            verify(control.startError !== "");
        }
    }
}
