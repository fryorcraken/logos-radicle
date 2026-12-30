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
            callStop: function (cb) {
                root.calls.push("stop");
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
            compare(finished.count, 1, "a refused start is news too: after a "
                    + "restart it means the node is down");
            verify(!control.startPending);
            verify(!control.startSucceeded);
            compare(control.startError, "the passphrase did not unlock the key");

            control.start("better");
            compare(control.startError, "", "a new attempt drops the old refusal");
        }

        function test_a_restart_starts_only_once_the_stop_is_answered() {
            control.restart("secret");
            compare(root.calls, ["stop"]);
            verify(control.stopPending && !control.startPending);

            control.start("other");
            control.stop();
            control.restart("other");
            compare(root.calls, ["stop"], "nothing goes out under a restart");

            root.reply({ stopped: true });
            compare(root.calls, ["stop", "start:secret"]);
            verify(control.startPending && !control.stopPending);
            compare(finished.count, 0, "half a restart is not worth reporting");

            root.reply({ started: true });
            compare(control.phase, "idle");
            compare(control.stopError + control.startError, "");
            verify(!control.heldStopped);
            compare(finished.count, 1);
        }

        function test_a_refused_stop_starts_nothing() {
            control.restart("secret");
            root.reply({ error: "the node did not stop within 10 seconds" });
            compare(root.calls, ["stop"]);
            compare(control.stopError, "the node did not stop within 10 seconds");
            compare(control.startError, "", "nothing was started to refuse");
            compare(control.phase, "idle");
            compare(finished.count, 1);
        }

        function test_a_restart_refused_at_its_start_is_a_refused_start() {
            control.restart("wrong");
            root.reply({ stopped: true });
            root.reply({ error: "the passphrase did not unlock the key" });
            compare(control.startError, "the passphrase did not unlock the key");
            compare(control.stopError, "", "the stop went through");
            compare(finished.count, 1);
        }

        /// Restarting a node that has already gone is still a request for a
        /// running node.
        function test_nothing_to_stop_does_not_end_a_restart() {
            control.restart("secret");
            root.reply({ stopped: false, reason: "no node was running" });
            compare(root.calls, ["stop", "start:secret"]);
            compare(control.stopError, "");
        }

        function test_an_encrypted_restart_needs_its_passphrase_first() {
            control.restart("");
            compare(root.calls, [], "it could only take a working node down");

            control.encrypted = false;
            control.restart("");
            compare(root.calls, ["stop"], "an unencrypted key takes none");
        }

        /// A status read can land before the stop's reply, and an unencrypted
        /// node seen stopped is started unasked unless this already holds.
        function test_a_stop_holds_from_when_it_is_issued() {
            control.stop();
            verify(control.heldStopped);
            root.reply({ stopped: true });
            verify(control.heldStopped);
            compare(root.calls, ["stop"]);
            compare(finished.count, 1);

            control.start("");
            verify(!control.heldStopped, "a start is the end of it");
        }

        function test_a_reply_that_reports_no_stop_is_a_refusal() {
            control.restart("secret");
            root.reply({});
            verify(control.stopError !== "");
            compare(root.calls, ["stop"]);
        }

        function test_a_new_act_drops_the_old_refusal() {
            control.stop();
            root.reply({ error: "busy" });
            control.start("secret");
            compare(control.stopError, "");
            root.reply({ error: "refused" });
            control.stop();
            compare(control.startError, "");
        }

        function test_a_reply_that_reports_no_start_is_a_refusal() {
            control.start("");
            root.reply({});
            verify(!control.startSucceeded);
            verify(control.startError !== "");
        }
    }
}
