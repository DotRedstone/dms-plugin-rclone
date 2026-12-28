import { createServer } from "node:http";
import { execFile } from "node:child_process";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync, symlinkSync, rmSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { promisify } from "node:util";
import assert from "node:assert/strict";

const plugin = fileURLToPath(new URL("..", import.meta.url));
const shell = resolve(process.argv[2] || ".");
assert.ok(existsSync(join(shell, "Modules/Plugins/PluginComponent.qml")), "Pass the DMS shell source directory");
const root = mkdtempSync(join(tmpdir(), "rclone-test-"));
const socketMode = process.argv.includes("--socket");
const socket = join(root, "rclone-monitor", "rc.sock");
const actions = [];
let rate = "off";
const server = createServer(async (req, res) => {
    let data = "";
    for await (const chunk of req)
        data += chunk;
    assert.equal(req.method, "POST");
    if (req.url.includes("/offline/"))
        return res.writeHead(503).end();
    if (!socketMode && req.headers.authorization !== "Basic " + Buffer.from("example:synthetic").toString("base64"))
        return res.writeHead(401).end();
    const path = req.url.slice(socketMode ? 1 : "/mock/".length);
    const body = JSON.parse(data);
    if (path === "core/bwlimit" && body.rate) {
        rate = body.rate;
        actions.push(rate);
    }
    if (path === "vfs/forget")
        actions.push("forget");
    if (path === "vfs/queue-set-expiry") {
        assert.deepEqual(body, {id:42, expiry:-1000000000});
        actions.push("retry");
    }
    const payload = {
        "vfs/queue-set-expiry": {},
        "core/stats": { bytes: 1024, transferring: [
            { name: "inbox/a", bytes: 512, size: 1024, speedAvg: 128 },
            { name: "archive/b", bytes: 512, size: 1024, speedAvg: 100, srcFs: "mock:" }
        ] },
        "vfs/stats": { diskCache: { bytesUsed: 123 } },
        "vfs/queue": { queue: [
            { name: "inbox/a", uploading: true, size: 1024 },
            { name: "inbox/c", uploading: false, size: 4096, expiry: 6, tries: 1, id: 42 }
        ] },
        "core/transferred": { transferred: [
            { name: "one", size: 1, bytes:1, completed_at:new Date(Date.now()-5000).toISOString(), error: "" }, { name: "two", size: 2, error: "mock failure" }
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
    mkdirSync(join(root, "rclone-monitor"));
    await new Promise(done => socketMode ? server.listen(socket, done) : server.listen(0, "127.0.0.1", done));
    const url = socketMode ? "unix://" + socket : "http://127.0.0.1:" + server.address().port;
    const now = Math.floor(Date.now() / 1000);
    writeFileSync(join(root, "rclone-monitor.json"), JSON.stringify({
        folders: [{name:"Sample", mode:"sync", stage:"seed", transfers:2, totalTransfers:8, bytes:3072, totalBytes:4096, speed:1500}, {name:"Demo", mode:"mount", stage:"mounted"}],
        direct: socketMode, endpoint: url + "/mock", mount: join(root, "home", "Cloud"),
        at: now, available: true, active: 0, waiting: 2, temporary: 1, bytes: 500, retries: 4, alarm: "rate",
        provider: "google-drive", quota: { at: now, total: 1000, used: 250, free: 750 }
    }));
    if (socketMode)
        writeFileSync(join(root, "rclone-activity.json"), JSON.stringify({
            mount: join(root, "home", "Cloud"), at: now, since: now - 60,
            today: {upload: 300, download: 500, count: 2},
            live: [{folder:"Sample", name:"extra.txt", kind:"upload", size:100, bytes:40, speed:10}],
            recent: [{id:"test", folder:"Sample", name:"issue.txt", kind:"download", time:1000, failed:true}]
        }));
    const env = process.env;
    const display = env.WAYLAND_DISPLAY || "wayland-0";
    const { stdout, stderr } = await promisify(execFile)("qs", ["--no-color", "-p", root], {
        timeout: 15000,
        env: {
            ...env, PLUGIN_ROOT: plugin, MOCK_URL: url,
            XDG_CONFIG_HOME: join(root, "config"), XDG_CACHE_HOME: join(root, "cache"),
            XDG_STATE_HOME: join(root, "state"), XDG_DATA_HOME: join(root, "data"), HOME: join(root, "home"),
            DBUS_SESSION_BUS_ADDRESS: "unix:path=" + join(root, "absent"), DMS_SOCKET: "", NIRI_SOCKET: "",
            WAYLAND_DISPLAY: resolve(env.XDG_RUNTIME_DIR, display), XDG_RUNTIME_DIR: root,
            PIPEWIRE_RUNTIME_DIR: env.XDG_RUNTIME_DIR
        }
    });
    const logs = stdout + stderr;
    assert.match(logs, /SMOKE PASS/);
    assert.doesNotMatch(logs, /(?:WARN|ERROR).*(?:Rclone|MonitorPanel|SectionCard|SpeedGraph|TransferRow|ProgressTrack|shell\.qml|TypeError|ReferenceError)/);
    assert.deepEqual(actions, ["5M", "off", "forget", "retry"]);
    console.log(logs.split("\n").filter(line => line.includes("SMOKE")).join("\n"));
} finally {
    server.close();
    rmSync(root, { recursive: true, force: true });
}
