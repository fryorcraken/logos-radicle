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

    /// "idle" | "starting". Left by the REPLY, never by the call having been
    /// issued, so a node that never answers stays `starting`.
    property string phase: "idle"

    readonly property bool startPending: phase === "starting"

    /// The last `startNode` refusal, verbatim, or "".
    property string startError: ""

    /// Whether a start issued here was ever answered with a success. It is what
    /// keeps a node this module started from being reported as one in the way,
    /// because `getNodeStatus()` reports the same fields for both. Never
    /// cleared: a node that later stops was still this module's.
    property bool startSucceeded: false

    /// The node may have moved, so its status is worth asking for again.
    signal finished()

    /// `passphrase` is "" for an unencrypted key.
    function start(passphrase) {
        if (!callStart || phase !== "idle") return;
        phase = "starting";
        startError = "";
        callStart(passphrase, function (reply) {
            control.phase = "idle";
            if (reply && reply.error) {
                control.startError = reply.error;
                return;
            }
            // A reply that merely arrived is not a started node.
            if (reply && reply.started === true)
                control.startSucceeded = true;
            else
                control.startError = "the node did not report itself started";
            control.finished();
        });
    }
}
