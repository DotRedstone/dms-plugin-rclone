import { createServer } from "node:http";
import { execFile } from "node:child_process";
import { mkdtempSync, copyFileSync, symlinkSync, rmSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { promisify } from "node:util";
import assert from "node:assert/strict";

const plugin = fileURLToPath(new URL("..", import.meta.url));
const shell = resolve(process.argv[2] || ".");
assert.ok(existsSync(join(shell, "Modules/Plugins/PluginComponent.qml")), "Pass the DMS shell source directory");
const root = mkdtempSync(join(tmpdir(), "rclone-test-"));
const actions = [];
let rate = "off";
const server = createServer(async (req, res) => {
    let data = "";
    for await (const chunk of req)
        data += chunk;
    assert.equal(req.method, "POST");
    if (req.url.includes("/offline/"))
        return res.writeHead(503).end();
    if (req.headers.authorization !== "Basic " + Buffer.from("example:synthetic").toString("base64"))
        return res.writeHead(401).end();
    const path = req.url.slice("/mock/".length);
    const body = JSON.parse(data);
    if (path === "core/bwlimit" && body.rate) {
        rate = body.rate;
        actions.push(rate);
    }
    if (path === "vfs/forget")
        actions.push("forget");
    const payload = {
        "core/stats": { bytes: 1024, transferring: [
            { name: "inbox/a", bytes: 512, size: 1024, speedAvg: 128 },
            { name: "archive/b", bytes: 512, size: 1024, speedAvg: 100, srcFs: "mock:" }
        ] },
        "vfs/queue": { queue: [
            { name: "inbox/a", uploading: true, size: 1024 },
            { name: "inbox/c", uploading: false, size: 4096, expiry: 6 }
        ] },
        "core/transferred": { transferred: [
            { name: "one", size: 1, error: "" }, { name: "two", size: 2, error: "mock failure" }
        ] },
        "core/bwlimit": { rate },
        "vfs/forget": { forgotten: ["/"] }
    };
    res.end(JSON.stringify(payload[path]));
});

try {
    for (const dir of ["Common", "DCommon", "Modules", "Services", "Widgets", "Modals", "assets", "translations", "Shaders"])
        symlinkSync(join(shell, dir), join(root, dir));
    copyFileSync(join(plugin, "tests/Smoke.qml"), join(root, "shell.qml"));
    await new Promise(done => server.listen(0, "127.0.0.1", done));
    const env = process.env;
    const display = env.WAYLAND_DISPLAY || "wayland-0";
    const { stdout, stderr } = await promisify(execFile)("qs", ["--no-color", "-p", root], {
        timeout: 15000,
        env: {
            ...env, PLUGIN_ROOT: plugin, MOCK_URL: "http://127.0.0.1:" + server.address().port,
            XDG_CONFIG_HOME: join(root, "config"), XDG_CACHE_HOME: join(root, "cache"),
            XDG_STATE_HOME: join(root, "state"), XDG_DATA_HOME: join(root, "data"), HOME: join(root, "home"),
            DBUS_SESSION_BUS_ADDRESS: "unix:path=" + join(root, "absent"), DMS_SOCKET: "", NIRI_SOCKET: "",
            WAYLAND_DISPLAY: resolve(env.XDG_RUNTIME_DIR, display), XDG_RUNTIME_DIR: root,
            PIPEWIRE_RUNTIME_DIR: env.XDG_RUNTIME_DIR
        }
    });
    const logs = stdout + stderr;
    assert.match(logs, /SMOKE PASS/);
    assert.doesNotMatch(logs, /(?:WARN|ERROR).*(?:Rclone|MonitorPanel|SectionCard|TransferRow|ProgressTrack|shell\.qml|TypeError|ReferenceError)/);
    assert.deepEqual(actions, ["5M", "off", "forget"]);
    console.log(logs.split("\n").filter(line => line.includes("SMOKE")).join("\n"));
} finally {
    server.close();
    rmSync(root, { recursive: true, force: true });
}
