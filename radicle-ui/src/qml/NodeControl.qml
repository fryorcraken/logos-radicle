import QtQuick

/*
 * The acts this module performs on its own node, and what came of them.
 *
 * The node cannot report whether a call is outstanding, who started it, or why
 * it last refused, so that knowledge lives here. What the node IS doing is
 * `getNodeStatus()`'s to say; `finished()` tells the host to ask again.
 *
 * The backend calls are injected, so the sequencing is tested as it ships.
 * Nothing instantiates `Main.qml` under qmltestrunner.
 */
QtObject {
    id: control

    /// Injected: callStart(passphrase, cb) -> cb(startNode reply or {error}).
    property var callStart: null
    /// Injected: callStop(cb) -> cb(stopNode reply or {error}).
    property var callStop: null

    /// Whether the node's key needs a passphrase to start.
    property bool encrypted: true

    /// "idle" | "stopping" | "starting". A restart passes through both. Left by
    /// the REPLY, never by the call having been issued, so a node that never
    /// answers stays `starting`.
    property string phase: "idle"

    readonly property bool startPending: phase === "starting"
    readonly property bool stopPending: phase === "stopping"

    /// The last refusal, verbatim, or "". Two properties because they mean
    /// different things: a node that did not stop may still hold its socket and
    /// storage, a node that did not start holds nothing. Issuing any act drops
    /// both.
    property string startError: ""
    property string stopError: ""

    /// Whether a start issued here was ever answered with a success. It is what
    /// keeps a node this module started from being reported as one in the way,
    /// because `getNodeStatus()` reports the same fields for both. Never
    /// cleared: a node that later stops was still this module's.
    property bool startSucceeded: false

    /// The user asked for the node to stop and nothing has started it since.
    ///
    /// An unencrypted node starts by itself whenever it is found stopped, so
    /// without this a stop would be undone as soon as its status came back.
    /// Set when the stop is ISSUED: a status read can land before the reply.
    property bool heldStopped: false

    /// The node may have moved, so its status is worth asking for again.
    signal finished()

    /// `passphrase` is "" for an unencrypted key.
    function start(passphrase) {
        if (phase === "idle") issueStart(passphrase);
    }

    function stop() {
        if (phase === "idle") issueStop(finished);
    }

    /// Stop, then start. A refused stop ends it there: starting over a node that
    /// may still hold its socket and storage would only add a second refusal.
    function restart(passphrase) {
        if (phase !== "idle" || !canRestart(passphrase)) return;
        issueStop(function () { control.issueStart(passphrase); });
    }

    /// Whether a restart with this passphrase could bring the node back. An
    /// encrypted key with none cannot, and finding out by trying would stop a
    /// working node.
    function canRestart(passphrase) {
        return !encrypted || passphrase !== "";
    }

    function issueStart(passphrase) {
        phase = "starting";
        startError = "";
        stopError = "";
        heldStopped = false;
        callStart(passphrase, function (reply) {
            control.phase = "idle";
            // A reply that merely arrived is not a started node.
            if (reply && reply.started === true)
                control.startSucceeded = true;
            else
                control.startError = (reply && reply.error)
                    || "the node did not report itself started";
            control.finished();
        });
    }

    function issueStop(onStopped) {
        phase = "stopping";
        startError = "";
        stopError = "";
        heldStopped = true;
        callStop(function (reply) {
            control.phase = "idle";
            // `stopped:false` is an answer, not a refusal: nothing was running,
            // which is what was asked for.
            if (reply && typeof reply.stopped === "boolean") {
                onStopped();
                return;
            }
            control.stopError = (reply && reply.error)
                || "the node did not report itself stopped";
            control.finished();
        });
    }
}
