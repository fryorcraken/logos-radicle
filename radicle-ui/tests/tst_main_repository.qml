import QtQuick
import QtTest
import "../src/qml" as Ui

/*
 * What the REAL Main.qml shows about a repository and about the mode in force
 * after either one changes.
 *
 * Both used to be copies taken once: the issue count came with the list a
 * repository was opened from, and Settings read the mode when it was built. The
 * wiring that replaces each copy is in Main.qml, so this file loads it.
 *
 * Main.qml looks `logos` up as a context name, which resolves through the
 * component that instantiates it. The `logos` property below is that name.
 */
Item {
    id: harness

    width: 1000
    height: 700

    property var issues: []

    function repoWith(counts) {
        return {
            rid: "rad:zTEST", seeding: 3,
            payloads: { "xyz.radicle.project": {
                data: { name: "demo", description: "", defaultBranch: "main" },
                meta: counts
                      ? { issues: { open: harness.issues.length, closed: 0 },
                          patches: { open: 7 } }
                      : undefined
            } }
        };
    }

    readonly property QtObject backend: QtObject {
        id: fake
        property string mode: "explore"
        property string capabilities: JSON.stringify({
            mode: mode,
            localAvailable: mode === "local",
            canWriteLocal: mode === "local",
            startableModes: ["explore", "local", "embedded"]
        })

        function setSetting(key, value) {
            if (key === "mode") mode = value;
            return getSettings();
        }
        function getSettings() { return JSON.stringify({ mode: mode, gitPath: "" }); }
        function getCapabilities() { return capabilities; }
        function listKnownSeeds() { return JSON.stringify({ items: [] }); }
        function getNodeStatus() { return JSON.stringify({}); }
        function getEmbeddedIdentity() { return JSON.stringify({}); }

        function list(repo) {
            return JSON.stringify({ items: [repo], hasMore: false });
        }
        function localListRepos() { return list(harness.repoWith(true)); }
        // A search result has no counts; a listed repository does.
        function remoteListRepos(query) { return list(harness.repoWith(query === "")); }
        function localGetRepo() { return JSON.stringify(harness.repoWith(true)); }
        function remoteGetRepo() { return JSON.stringify(harness.repoWith(true)); }

        function localListIssues() {
            return JSON.stringify({ items: harness.issues, hasMore: false });
        }
        function localCreateIssue(rid, title) {
            var id = "issue" + (harness.issues.length + 1);
            harness.issues = harness.issues.concat(
                [{ id: id, title: title, state: { status: "open" } }]);
            return JSON.stringify({ id: id, announced: true });
        }
        function localGetIssue(rid, id) {
            return JSON.stringify({ id: id, title: id, discussion: [] });
        }

        readonly property string nothing: JSON.stringify({ items: [], hasMore: false })
        function localListBranches() { return nothing; }
        function remoteListBranches() { return nothing; }
        function localGetTree() { return JSON.stringify({ entries: [] }); }
        function remoteGetTree() { return JSON.stringify({ entries: [] }); }
        function localGetReadme() { return JSON.stringify({ content: "" }); }
        function remoteGetReadme() { return JSON.stringify({ content: "" }); }
    }

    readonly property QtObject logos: QtObject {
        signal viewModuleReadyChanged(string name, bool isReady)
        function module(name) { return harness.backend; }
        function isViewModuleReady(name) { return true; }
        // Answered on a later turn, as a QtRO reply is.
        function watch(reply, onOk, onFail) { Qt.callLater(onOk, reply); }
    }

    Component { id: mainComponent; Ui.Main { anchors.fill: parent } }

    TestCase {
        name: "MainRepository"
        when: windowShown

        function init() {
            harness.issues = [{ id: "issue1", title: "First",
                                state: { status: "open" } }];
            fake.mode = "explore";
        }

        function open(mode) {
            fake.mode = mode;
            var main = createTemporaryObject(mainComponent, harness);
            verify(main, "the real Main.qml must load");
            tryCompare(main, "mode", mode);
            tryCompare(main, "repoCount", 1);
            return main;
        }

        /// The first item on screen that `matches` accepts.
        function shown(node, matches) {
            if (!node.visible) return null;
            if (matches(node)) return node;
            for (var i = 0; i < node.children.length; i++) {
                var hit = shown(node.children[i], matches);
                if (hit) return hit;
            }
            return null;
        }

        function shownText(main, text) {
            return shown(main, function (item) { return item.text === text; });
        }

        function tabCount(main, label) {
            var strip = shown(main, function (item) { return !!item.tabs; });
            if (!strip) return undefined;
            for (var i = 0; i < strip.tabs.length; i++)
                if (strip.tabs[i].label === label) return strip.tabs[i].count;
            return undefined;
        }

        /// Click what a user would: a control that is on screen and laid out.
        function click(main, name) {
            // Rows just replaced and layouts just switched settle on later turns.
            wait(50);
            var control = null;
            tryVerify(function () {
                control = shown(main, function (item) {
                    return item.objectName === name && item.width > 0;
                });
                return control !== null;
            }, 1000, name + " must be on screen");
            mouseClick(control);
        }

        function clickRow(main) {
            click(main, "repoRow");
            tryCompare(main, "navView", "repo");
        }

        function test_a_new_issue_is_counted_on_the_tab_and_in_the_list() {
            var main = open("local");
            verify(shownText(main, "1"), "the row starts at one issue");
            clickRow(main);
            compare(tabCount(main, "Issues"), 1);

            main.newIssueFormItem.created(
                JSON.parse(fake.localCreateIssue("rad:zTEST", "Second")).id);

            tryVerify(function () { return main.openThread === "issue2"; });
            click(main, "threadBackButton");
            tryVerify(function () { return tabCount(main, "Issues") === 2; },
                      1000, "the tab must count the issue just created");

            click(main, "backButton");
            tryCompare(main, "navView", "repos");
            verify(shownText(main, "2"), "and so must the repository's row");
            verify(!shownText(main, "1"));
        }

        function test_a_search_result_gets_its_counts_when_it_is_opened() {
            var main = open("explore");
            var field = shown(main, function (item) {
                return item.placeholder === "Search repositories";
            });
            field.text = "demo";
            field.accepted();
            tryCompare(main, "navBusy", false);
            tryCompare(main, "repoCount", 1);

            clickRow(main);
            tryVerify(function () { return tabCount(main, "Patches") === 7; });
            compare(tabCount(main, "Issues"), 1);
        }

        function test_settings_shows_the_mode_in_force() {
            var main = open("explore");
            var picker = findChild(main, "modePicker");
            compare(picker.current, "explore", "on a first run");

            main.setMode("local");
            tryCompare(picker, "current", "local");

            main.toggleSettings();
            click(main, "modePick_explore");
            tryCompare(main, "mode", "explore");
            compare(picker.current, "explore");
        }
    }
}
