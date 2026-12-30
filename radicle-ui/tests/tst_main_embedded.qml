import QtQuick
import QtTest
import "../src/qml" as Ui

/*
 * What the REAL Main.qml does with a `getEmbeddedIdentity()` reply.
 *
 * `RepoList` starts an unencrypted node by itself, and `tst_embedded_panel.qml`
 * covers that decision by assigning the host's two fields directly. It cannot
 * see the ORDER Main.qml assigns them in, and the order was the defect: a
 * reply saying an encrypted identity now exists was applied as "exists" first
 * and "encrypted" second, and between the two the surface read an unencrypted
 * identity and sent `startNode("")`. So this file loads Main.qml itself.
 *
 * Main.qml looks `logos` up as a context name, which resolves through the
 * component that instantiates it. The `logos` property below is that name.
 */
Item {
    id: harness

    width: 1000
    height: 700

    /// The key on disk: "none", "encrypted" or "plain".
    property string identity: "none"
    /// Every startNode the view issued, by the passphrase it sent.
    property var starts: []

    readonly property QtObject backend: QtObject {
        property string capabilities: JSON.stringify({
            mode: "embedded", localAvailable: false,
            startableModes: ["explore", "local", "embedded"]
        })

        // `encrypted:false` beside `exists:false` is what the module reports
        // for a home with no key, and it is the value the defect started on.
        function getEmbeddedIdentity() {
            return JSON.stringify({
                exists: harness.identity !== "none",
                encrypted: harness.identity === "encrypted",
                nodeId: harness.identity === "none" ? "" : "did:key:z6MkTEST",
                home: "/basecamp/embedded-home", problem: ""
            });
        }
        function getNodeStatus() {
            return JSON.stringify({ running: false, serving: false,
                                    home: "/basecamp/embedded-home", reason: "" });
        }
        function startNode(passphrase) {
            harness.starts.push(passphrase);
            return JSON.stringify({ started: true });
        }
        function getCapabilities() { return capabilities; }
        function getSettings() { return JSON.stringify({ mode: "embedded" }); }
        function listKnownSeeds() { return JSON.stringify({ items: [] }); }
        function localListRepos() {
            return JSON.stringify({ items: [], hasMore: false });
        }
    }

    readonly property QtObject logos: QtObject {
        signal viewModuleReadyChanged(string name, bool isReady)
        function module(name) { return harness.backend; }
        function isViewModuleReady(name) { return true; }
        // Answered on a later turn, as a QtRO reply is. Answered at once, a
        // start would settle inside the handler that issued it.
        function watch(reply, onOk, onFail) { Qt.callLater(onOk, reply); }
    }

    Component { id: mainComponent; Ui.Main { anchors.fill: parent } }

    TestCase {
        name: "MainEmbedded"
        when: windowShown

        function openOnAHomeWithNoIdentity() {
            harness.identity = "none";
            harness.starts = [];
            var main = createTemporaryObject(mainComponent, harness);
            verify(main, "the real Main.qml must load");
            tryCompare(main, "mode", "embedded");
            tryCompare(main, "embeddedHome", "/basecamp/embedded-home");
            compare(main.embeddedIdentityExists, false);
            compare(JSON.stringify(harness.starts), "[]");
            return main;
        }

        function test_a_new_encrypted_identity_is_not_started_without_its_passphrase() {
            var main = openOnAHomeWithNoIdentity();
            harness.identity = "encrypted";
            main.refreshEmbedded();

            tryCompare(main, "embeddedIdentityExists", true);
            compare(main.embeddedEncrypted, true);
            compare(JSON.stringify(harness.starts), "[]");
            compare(main.embeddedStartError, "");
            var field = findChild(main, "embeddedPassphrase");
            verify(field && field.visible, "the passphrase must be asked for");
        }

        // The control: the same path must still start a key that needs no
        // passphrase, or never starting anything would pass the test above.
        function test_a_new_unencrypted_identity_still_starts_by_itself() {
            var main = openOnAHomeWithNoIdentity();
            harness.identity = "plain";
            main.refreshEmbedded();

            tryCompare(main, "embeddedStartSucceeded", true);
            compare(JSON.stringify(harness.starts), '[""]');
        }
    }
}
