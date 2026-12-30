#!/usr/bin/env node
// Drive the Radicle app inside a real, isolated Basecamp. Linux only.
// Usage and the reasons behind the workflow are in SKILL.md beside this file.
import { spawn, execFileSync } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import fs from "node:fs";
import net from "node:net";
import path from "node:path";
import { fileURLToPath } from "node:url";

const USAGE = `usage: node .claude/skills/verify-radicle/drive.mjs COMMAND [--run NAME]
  start [--seeded]            launch an isolated Basecamp and open Radicle;
                              --seeded gives Local mode a throwaway profile
  doctor                      read-only: is this instance worth driving?
  state [EXPR]                print the app's state, or one QML expression on root
  wait EXPR [SECS]            wait until EXPR is true (default 30 s)
  list                        objectNames on screen now, in reading order
  click NAME [--nth N] [--text T]
                              real mouse click on the Nth visible NAME (from 0)
  click --text T [--nth N]    the same, for a label with no objectName
  reveal NAME [--nth N] [--text T]
                              scroll it into view (stands in for the wheel)
  type TEXT                   real key presses into the focused field
  enter                       submit the focused field (stands in for Enter)
  shot LABEL                  screenshot and state into the evidence folder
  cobs                        issues in the seeded storage, read with git
  log [N]                     last N lines of Basecamp's output (default 40)
  stop                        stop it, delete its scratch, keep the evidence`;

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../..");
const BASECAMP = path.join(ROOT, "result-basecamp/bin/LogosBasecamp");
const LGX_DIR = path.join(ROOT, ".scaffold/basecamp/lgx");
const MODULES = [
  { name: "radicle", slot: "modules", lgx: "01-radicle.lgx" },
  { name: "radicle_ui", slot: "plugins", lgx: "02-radicle_ui.lgx" },
];
const SUMMARY = ["ready", "mode", "source", "navView", "navBusy", "navError", "localAvailable",
  "canWrite", "writeUnavailableReason", "repoCount", "repoTab", "treeCount", "treePath",
  "selectedFile", "repoBranch", "branchCount", "commitCount", "issueCount", "patchCount",
  "openThread", "threadCommentCount", "openCommit", "composerVisible", "newIssueOpen",
  "syncLabel", "syncing", "settingsShown", "setupShown", "reposEmbeddedState"];

// Basecamp logs these and shows the user nothing.
const qmlErrors = (log) => log.split("\n").filter((l) =>
  /^Failed to (compile|load) .*radicle_ui/.test(l)
  || /^file:.*\/radicle_ui\/.*\.qml:\d+.*(Error|Cannot|Unable|is not|loop)/.test(l)).slice(0, 5);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
class Failure extends Error {}
const fail = (msg) => { throw new Failure(msg); };

function parseArgs(argv) {
  const words = [];
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--seeded") flags.seeded = true;
    else if (["--run", "--nth", "--text"].includes(argv[i])) {
      const key = argv[i].slice(2);
      if (argv[i + 1] === undefined) fail(`${argv[i]} needs a value`);
      flags[key] = argv[++i];
    } else words.push(argv[i]);
  }
  return { words, flags };
}

// ---- the run's files ------------------------------------------------------

function pathsFor(run) {
  if (!/^[a-z0-9-]{1,32}$/.test(run)) fail(`--run must match [a-z0-9-]{1,32}, got "${run}"`);
  const dir = path.join(ROOT, "tmp/verify-radicle", run);
  return {
    scratch: path.join(dir, "scratch"),
    evidence: path.join(dir, "evidence"),
    state: path.join(dir, "scratch/instance.json"),
    log: path.join(dir, "evidence/basecamp.log"),
    transcript: path.join(dir, "evidence/transcript.log"),
  };
}
const loadInstance = (paths) => {
  if (!fs.existsSync(paths.state)) fail("nothing is running under this name; use: start");
  return JSON.parse(fs.readFileSync(paths.state, "utf8"));
};
const sha = (file) => createHash("sha256").update(fs.readFileSync(file)).digest("hex").slice(0, 16);

// ---- processes: only ever those carrying this run's user dir --------------

function processesOf(userDir) {
  const needle = `LOGOS_USER_DIR=${userDir}`;
  return fs.readdirSync("/proc").filter((d) => /^\d+$/.test(d)).filter((pid) => {
    try {
      const stat = fs.readFileSync(`/proc/${pid}/stat`, "utf8");
      if (stat.slice(stat.lastIndexOf(")") + 2)[0] === "Z") return false;
      return fs.readFileSync(`/proc/${pid}/environ`, "utf8").split("\0").includes(needle);
    } catch { return false; }
  }).map(Number);
}

function ownsPort(pids, port) {
  const hex = port.toString(16).toUpperCase().padStart(4, "0");
  const inodes = ["tcp", "tcp6"].flatMap((f) => {
    try { return fs.readFileSync(`/proc/net/${f}`, "utf8").split("\n").slice(1); } catch { return []; }
  }).map((l) => l.trim().split(/\s+/))
    .filter((c) => c[1]?.endsWith(`:${hex}`) && c[3] === "0A").map((c) => `socket:[${c[9]}]`);
  return pids.some((pid) => {
    try {
      return fs.readdirSync(`/proc/${pid}/fd`).some((fd) => {
        try { return inodes.includes(fs.readlinkSync(`/proc/${pid}/fd/${fd}`)); } catch { return false; }
      });
    } catch { return false; }
  });
}

async function terminate(userDir) {
  for (const signal of ["SIGTERM", "SIGKILL"]) {
    for (const pid of processesOf(userDir)) {
      try { process.kill(pid, signal); } catch { /* it exited between the scan and the signal */ }
    }
    for (let i = 0; i < 20 && processesOf(userDir).length; i++) await sleep(250);
  }
  const left = processesOf(userDir);
  if (left.length) fail(`still running after SIGKILL: ${left.join(", ")}`);
}

// ---- the QML inspector ----------------------------------------------------

function inspector(port) {
  const send = (command, params = {}) => new Promise((resolve, reject) => {
    const sock = net.createConnection({ host: "127.0.0.1", port });
    const chunks = [];
    sock.setTimeout(30000, () => sock.destroy(new Failure(`${command}: no answer in 30 s`)));
    sock.on("connect", () => sock.write(JSON.stringify({ id: 1, command, params }) + "\n"));
    sock.on("data", (d) => {
      chunks.push(d);
      if (!d.includes(10)) return;
      sock.destroy();
      const reply = JSON.parse(Buffer.concat(chunks).toString("utf8").split("\n")[0]);
      if (reply.error) reject(new Failure(`${command}: ${reply.error}`)); else resolve(reply);
    });
    sock.on("error", reject);
    sock.on("close", () => reject(new Failure(`${command}: the inspector closed the connection`)));
  });
  const find = async (property, value) => (await send("findByProperty", { property, value })).matches;
  const evalOn = async (objectId, js) => {
    const reply = await send("evaluate", { objectId, expression: `JSON.stringify((${js}))` });
    return typeof reply.result === "string" ? JSON.parse(reply.result) : undefined;
  };
  const appRoot = async () => {
    const all = (await send("findByProperty", { property: "reposSayingNothing" })).matches;
    return all.find((m) => /^Main_QMLTYPE/.test(m.type))?.id;
  };
  return { send, find, evalOn, appRoot };
}

const requireRoot = async (qml) => (await qml.appRoot()) ?? fail("Radicle's view is not loaded; run: doctor, then log");
const summary = async (qml, root) =>
  qml.evalOn(root, `({${SUMMARY.map((k) => `${k}: root.${k}`).join(", ")}})`);

// Whether a user can see and hit the item's centre: inside the window and every
// clipping ancestor, with no opaque rectangle painted over it. The inspector
// itself reports success for a row that is scrolled away or under a panel.
const PLACE = `(function (me) {
  var c = me.mapToItem(null, me.width / 2, me.height / 2), shown = me.visible, top = me;
  function paintsOver(i) {
    if (!i.visible || i.opacity === 0) return false;
    var q = me.mapToItem(i, me.width / 2, me.height / 2);
    var hit = q.x >= 0 && q.y >= 0 && q.x <= i.width && q.y <= i.height;
    if (hit && i.border !== undefined && i.color !== undefined && i.color.a === 1) return true;
    if (!hit && i.clip) return false;
    for (var k = 0; k < i.children.length; k++) if (paintsOver(i.children[k])) return true;
    return false;
  }
  for (var p = me.parent; p; p = p.parent) {
    for (var k = 0, after = false; k < p.children.length; k++) {
      var s = p.children[k];
      if (s === top) after = true;
      else if ((s.z > top.z || (s.z === top.z && after)) && paintsOver(s)) shown = false;
    }
    if (p.clip) { var q = me.mapToItem(p, me.width / 2, me.height / 2);
      if (q.x < 0 || q.y < 0 || q.x > p.width || q.y > p.height) shown = false; }
    top = p;
  }
  var inside = c.x >= 0 && c.y >= 0 && c.x <= top.width && c.y <= top.height;
  // A MouseArea has no text of its own; its label is a sibling.
  var texts = [], labelled = /MouseArea/.test(String(me)) ? me.parent : me;
  (function walk(i) { if (!i || !i.visible) return; if (typeof i.text === "string" && i.text && texts[texts.length - 1] !== i.text) texts.push(i.text);
    for (var k = 0; i.children && k < i.children.length; k++) walk(i.children[k]); })(labelled);
  return { x: c.x, y: c.y, visible: me.visible, enabled: me.enabled, reachable: shown && inside && me.width > 0 && me.height > 0,
           text: texts.join(" ").slice(0, 200) };
})(this)`;

// Offscreen there is no window manager to hand keyboard focus to the widget
// hosting the view, so key events go to Basecamp's sidebar instead.
async function focusHost(qml, root) {
  const holds = (node) => node.id === root || (node.children ?? []).some(holds);
  for (const w of (await qml.send("findByType", { typeName: "QQuickWidget" })).matches) {
    if (!holds((await qml.send("getTree", { objectId: w.id, depth: 6 })).tree)) continue;
    await qml.send("callMethod", { objectId: w.id, method: "setFocus" });
    return;
  }
  fail("found no widget hosting Radicle's view");
}

async function placed(qml, matches) {
  const out = [];
  for (const m of matches) {
    const at = await qml.evalOn(m.id, PLACE).catch((e) => { if (e instanceof Failure) return null; throw e; });
    if (at?.visible) out.push({ id: m.id, name: m.objectName, ...at });
  }
  return out.sort((a, b) => a.y - b.y || a.x - b.x);
}

async function pick(qml, name, flags) {
  if (!name && !flags.text) fail("name a control by objectName, or by --text");
  let items = await placed(qml, name ? await qml.find("objectName", name)
    : [...await qml.find("text", flags.text), ...await qml.find("placeholderText", flags.text)]);
  if (name && flags.text) items = items.filter((i) => i.text.includes(flags.text));
  const nth = Number(flags.nth ?? 0);
  return items[nth] ?? fail(`no visible "${name ?? "label"}"${flags.text ? ` with text "${flags.text}"` : ""} at --nth ${nth} (${items.length} visible); use: list`);
}

// ---- start ----------------------------------------------------------------

function stage(userDir) {
  for (const m of MODULES) {
    const lgx = path.join(LGX_DIR, m.lgx);
    const dest = path.join(userDir, m.slot, m.name);
    const variant = `linux-${{ x64: "amd64", arm64: "arm64" }[process.arch]}-dev`;
    fs.mkdirSync(dest, { recursive: true });
    const tar = (...args) => execFileSync("tar", ["-xzf", fs.realpathSync(lgx), "-C", dest, "--no-same-owner", "--mode=u+w", ...args]);
    const names = execFileSync("tar", ["-tzf", fs.realpathSync(lgx)], { encoding: "utf8", maxBuffer: 1 << 26 }).split("\n");
    const dot = names.some((n) => n.startsWith("./")) ? "./" : "";
    if (!names.some((n) => n.startsWith(`${dot}variants/${variant}/`))) {
      fail(`${m.lgx} has no ${variant} variant; build with: lgs basecamp build --variant lgx`);
    }
    tar(`${dot}manifest.json`);
    tar(`--strip-components=${dot ? 3 : 2}`, `${dot}variants/${variant}`);
    fs.writeFileSync(path.join(dest, "variant"), `${variant}\n`);
  }
}

function seedProfile(scratch) {
  const out = execFileSync("cargo", ["run", "--quiet", "--manifest-path",
    path.join(ROOT, "radicle/rust-ffi/Cargo.toml"), "--example", "seed_write_profile", "--",
    path.join(scratch, "profile")], { encoding: "utf8" }).trim().split("\n");
  return { home: out[0], rid: out[1], issue: out[2] };
}

function launchEnv(dirs, port, profile) {
  const env = {};
  // The developer's own node, keys, agent and desktop session never reach the app.
  const drop = /^(RAD_|XDG_|LOGOS_|QT_|QML|SSH_|GIT_|WAYLAND_DISPLAY$|DISPLAY$|DBUS_)/;
  for (const [k, v] of Object.entries(process.env)) if (!drop.test(k)) env[k] = v;
  Object.assign(env, {
    HOME: dirs.home, XDG_DATA_HOME: path.join(dirs.home, ".local/share"),
    XDG_CONFIG_HOME: path.join(dirs.home, ".config"), XDG_CACHE_HOME: path.join(dirs.home, ".cache"),
    XDG_RUNTIME_DIR: dirs.runtime, TMPDIR: dirs.runtime, LOGOS_USER_DIR: dirs.user,
    QML_INSPECTOR_PORT: String(port), QT_QPA_PLATFORM: "offscreen", QT_FORCE_STDERR_LOGGING: "1",
    QT_LOGGING_RULES: "logos.viewhost.debug=true;qt.qml.import.debug=true",
  });
  if (profile) env.RAD_HOME = profile.home;
  return env;
}

const freePort = () => new Promise((resolve, reject) => {
  const srv = net.createServer().once("error", reject);
  srv.listen(0, "127.0.0.1", () => { const { port } = srv.address(); srv.close(() => resolve(port)); });
});

async function until(what, secs, probe) {
  let last;
  for (const t0 = Date.now(); Date.now() - t0 < secs * 1000; await sleep(300)) {
    last = await probe().catch((e) => { if (e instanceof Failure || e.code === "ECONNREFUSED") return false; throw e; });
    if (last) return last;
  }
  return fail(`timed out after ${secs} s waiting for ${what}`);
}

async function start(paths, flags) {
  if (process.platform !== "linux") fail("this driver supports Linux only");
  if (fs.existsSync(paths.state)) fail("this run already exists; use: stop, or another --run NAME");
  if (!fs.existsSync(BASECAMP)) fail(`no ${BASECAMP}; build it as SKILL.md "Launch" says`);
  for (const m of MODULES) if (!fs.existsSync(path.join(LGX_DIR, m.lgx))) fail(`no ${m.lgx}; run: lgs basecamp build --variant lgx`);

  fs.rmSync(paths.scratch, { recursive: true, force: true });
  fs.rmSync(paths.evidence, { recursive: true, force: true });
  fs.mkdirSync(paths.evidence, { recursive: true });
  const dirs = {
    user: path.join(paths.scratch, "user"), home: path.join(paths.scratch, "home"),
    // Unix socket paths are capped at 108 bytes, so this one directory is in /tmp.
    runtime: `/tmp/vr-${randomBytes(4).toString("hex")}`,
  };
  for (const d of [dirs.user, dirs.home]) fs.mkdirSync(d, { recursive: true });
  fs.mkdirSync(dirs.runtime, { mode: 0o700 });
  const port = await freePort();
  const instance = { dirs, port, built: Object.fromEntries(MODULES.map((m) => [m.lgx, sha(path.join(LGX_DIR, m.lgx))])) };
  const save = () => fs.writeFileSync(paths.state, JSON.stringify(instance, null, 1));
  save(); // before anything can fail, so `stop` always knows what to clean

  stage(dirs.user);
  if (flags.seeded) { instance.profile = seedProfile(paths.scratch); save(); }

  const out = fs.openSync(paths.log, "w");
  const child = spawn(BASECAMP, ["--user-dir", dirs.user, "-platform", "offscreen"],
    { detached: true, stdio: ["ignore", out, out], cwd: dirs.home, env: launchEnv(dirs, port, instance.profile) });
  await new Promise((resolve, reject) => { child.once("spawn", resolve); child.once("error", reject); });
  child.unref();
  let exited = false;
  child.once("exit", () => { exited = true; });
  const alive = () => {
    if (exited) throw new Error("Basecamp exited during startup; run: log");
    const broken = qmlErrors(fs.readFileSync(paths.log, "utf8")).filter((l) => l.startsWith("Failed"));
    if (broken.length) throw new Error(`Radicle's view does not compile:\n${broken[0]}`);
  };

  const qml = inspector(port);
  await until("Basecamp's sidebar to offer Radicle", 90, async () => {
    alive();
    const entry = (await qml.find("objectName", "sidebar.app.radicle_ui"))[0];
    if (entry) await qml.send("click", { objectId: entry.id });
    return entry && await qml.appRoot();
  });
  const root = await qml.appRoot();
  await until("root.ready", 60, () => { alive(); return qml.evalOn(root, "root.ready"); });
  return { message: `ready on inspector port ${port}\nevidence: ${path.relative(ROOT, paths.evidence)}`
    + (instance.profile ? `\nseeded repository ${instance.profile.rid}, issue ${instance.profile.issue}` : "") };
}

// ---- the other commands ---------------------------------------------------

async function doctor(paths) {
  const instance = loadInstance(paths);
  const qml = inspector(instance.port);
  const pids = processesOf(instance.dirs.user);
  const log = fs.existsSync(paths.log) ? fs.readFileSync(paths.log, "utf8") : "";
  const root = pids.length ? await qml.appRoot().catch(() => undefined) : undefined;
  const checks = [
    ["Basecamp is running", pids.length > 0],
    [`port ${instance.port} belongs to this run`, ownsPort(pids, instance.port)],
    ["the staged modules are the ones built now",
      MODULES.every((m) => { const f = path.join(LGX_DIR, m.lgx); return fs.existsSync(f) && sha(f) === instance.built[m.lgx]; })],
    ["Basecamp accepted both module variants", !/will not be loadable/.test(log)],
    ["Radicle's view is loaded and ready", !!root && await qml.evalOn(root, "root.ready") === true],
    ["no QML error from Radicle in the log", qmlErrors(log).length === 0],
  ];
  const bad = checks.filter(([, ok]) => !ok);
  const message = checks.map(([what, ok]) => `${ok ? "ok  " : "FAIL"} ${what}`).concat(qmlErrors(log)).join("\n");
  if (bad.length) fail(message);
  return { message };
}

function cobs(paths) {
  const { profile } = loadInstance(paths);
  if (!profile) fail("no seeded profile; start with --seeded");
  const repo = path.join(profile.home, "storage", profile.rid.replace(/^rad:/, ""));
  const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
  const refs = git("for-each-ref", "--format=%(refname)").split("\n").filter((r) => r.includes("/refs/cobs/xyz.radicle.issue/"));
  return { message: refs.map((r) => `issue ${r.split("/").pop()}  ${git("rev-list", "--count", r).trim()} stored changes`).join("\n") };
}

async function stop(paths) {
  const { dirs } = loadInstance(paths);
  await terminate(dirs.user);
  if (!/^\/tmp\/vr-[0-9a-f]{8}$/.test(dirs.runtime)) fail(`refusing to delete ${dirs.runtime}`);
  fs.rmSync(dirs.runtime, { recursive: true, force: true });
  fs.rmSync(paths.scratch, { recursive: true, force: true });
  return { message: `stopped; evidence kept in ${path.relative(ROOT, paths.evidence)}` };
}

const commands = {
  start: (paths, _w, flags) => start(paths, flags),
  doctor, cobs, stop,
  async state(paths, [expr]) {
    const qml = inspector(loadInstance(paths).port);
    const root = await requireRoot(qml);
    return { message: JSON.stringify(expr ? await qml.evalOn(root, expr) : await summary(qml, root), null, 1) };
  },
  async wait(paths, [expr, secs]) {
    if (!expr) fail("wait needs an expression");
    const qml = inspector(loadInstance(paths).port);
    const root = await requireRoot(qml);
    await until(expr, Number(secs ?? 30), async () => await qml.evalOn(root, expr) === true)
      .catch(async (e) => fail(`${e.message}\n${JSON.stringify(await summary(qml, root), null, 1)}`));
    return { message: `true: ${expr}` };
  },
  async list(paths) {
    const qml = inspector(loadInstance(paths).port);
    const root = await requireRoot(qml);
    const names = await qml.evalOn(root, `(function () { var out = {};
      (function walk(i) { if (!i || !i.visible) return; if (i.objectName) out[i.objectName] = 1;
        for (var k = 0; i.children && k < i.children.length; k++) walk(i.children[k]); })(root);
      return Object.keys(out); })()`);
    const items = [];
    for (const n of names) items.push(...await placed(qml, await qml.find("objectName", n)));
    items.sort((a, b) => a.y - b.y || a.x - b.x);
    return { message: items.map((i) => `${i.name}${i.reachable ? "" : "  [out of reach]"}${i.enabled ? "" : "  [disabled]"}  ${JSON.stringify(i.text.slice(0, 80))}`).join("\n") };
  },
  async click(paths, [name], flags) {
    const qml = inspector(loadInstance(paths).port);
    const item = await pick(qml, name, flags);
    if (!item.reachable) fail(`"${name ?? flags.text}" is off screen or covered, so a user could not click it; look at a shot, or use: reveal`);
    if (!item.enabled) fail(`"${name ?? flags.text}" is disabled`);
    await qml.send("click", { objectId: item.id });
    return { message: `clicked ${name ?? "label"} ${JSON.stringify(item.text.slice(0, 80))}` };
  },
  async reveal(paths, [name], flags) {
    const qml = inspector(loadInstance(paths).port);
    const item = await pick(qml, name, flags);
    const moved = await qml.evalOn(item.id, `(function (me) {
      for (var p = me.parent; p; p = p.parent) if (p.contentY !== undefined && p.contentHeight > p.height) {
        var y = me.mapToItem(p.contentItem, 0, me.height / 2).y;
        p.contentY = Math.max(p.originY, Math.min(y - p.height / 2, p.originY + p.contentHeight - p.height));
        return true; }
      return false; })(this)`);
    if (!moved && !item.reachable) fail(`"${name ?? flags.text}" is off screen and nothing around it scrolls`);
    return { message: `revealed ${name ?? flags.text}` };
  },
  async type(paths, words) {
    const text = words.join(" ");
    if (!text) fail("type needs text");
    const qml = inspector(loadInstance(paths).port);
    const root = await requireRoot(qml);
    const field = () => qml.evalOn(root, `(function (f) {
      return f && typeof f.text === "string" ? { name: f.objectName, text: f.text } : null; })(root.Window.activeFocusItem)`);
    const before = await field() ?? fail("no text field has the cursor; click one first");
    await focusHost(qml, root);
    await qml.send("sendKeys", { text });
    const after = await field();
    if (after?.text.length !== before.text.length + text.length || !after.text.includes(text)) {
      fail(`the keys did not reach ${before.name || "the field"}: it holds ${JSON.stringify(after?.text)}`);
    }
    return { message: `typed ${JSON.stringify(text)} into ${before.name || "the focused field"}` };
  },
  // The inspector cannot express the Enter key, so this emits what it triggers.
  async enter(paths) {
    const qml = inspector(loadInstance(paths).port);
    const sent = await qml.evalOn(await requireRoot(qml), `(function (f) {
      if (!f || typeof f.accepted !== "function") return false; f.accepted(); return true; })(root.Window.activeFocusItem)`);
    if (!sent) fail("the focused control does not take Enter");
    return { message: "submitted the focused field" };
  },
  async shot(paths, [label]) {
    if (!/^[a-z0-9-]+$/.test(label ?? "")) fail("shot needs a label matching [a-z0-9-]+");
    const qml = inspector(loadInstance(paths).port);
    const { image, width, height } = await qml.send("screenshot");
    const base = path.join(paths.evidence, label);
    fs.writeFileSync(`${base}.png`, Buffer.from(image, "base64"));
    fs.writeFileSync(`${base}.json`, JSON.stringify(await summary(qml, await requireRoot(qml)), null, 1));
    return { message: `${path.relative(ROOT, base)}.png ${width}x${height}, and ${label}.json` };
  },
  async log(paths, [n]) {
    loadInstance(paths);
    return { message: fs.readFileSync(paths.log, "utf8").trimEnd().split("\n").slice(-Number(n ?? 40)).join("\n"), quiet: true };
  },
};

async function main() {
  const { words, flags } = parseArgs(process.argv.slice(2));
  const [name, ...rest] = words;
  if (!Object.hasOwn(commands, name ?? "")) { console.error(USAGE); return 2; }
  const paths = pathsFor(flags.run ?? "default");
  const record = (outcome) => {
    if (fs.existsSync(paths.evidence)) fs.appendFileSync(paths.transcript, `$ ${process.argv.slice(2).join(" ")}\n${outcome}\n\n`);
  };
  try {
    const { message, quiet } = await commands[name](paths, rest, flags);
    console.log(message);
    if (!quiet) record(message);
    return 0;
  } catch (e) {
    const message = `FAILED ${e instanceof Failure ? e.message : e.stack}`;
    console.error(message);
    record(message);
    return 1;
  }
}
process.exit(await main());
