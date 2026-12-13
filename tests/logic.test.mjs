import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

function load(file) {
    const api = {};
    runInNewContext(readFileSync(new URL("../" + file, import.meta.url), "utf8"), api);
    return api;
}

const logic = load("RcloneLogic.js");
const remote = load("Remote.js");
const ui = load("UiText.js");

test("IEC sizes, compact speeds and ETA", () => {
    assert.equal(logic.bytes(0), "0 B");
    assert.equal(logic.bytes(1536), "1.5 KiB");
    assert.equal(logic.bytes(-1), "—");
    assert.equal(logic.rate(8.2 * 1024 ** 2, true), "8.2M/s");
    assert.equal(logic.rate(Infinity), "—");
    assert.equal(logic.eta(59.1), "01:00");
    assert.equal(logic.eta(3661), "1:01:01");
    assert.equal(logic.eta(null), "—");
});

test("write-back, current throughput and weighted progress", () => {
    const queue = { queue: [
        { name: "a/one", uploading: true, size: 300 },
        { name: "b/one", uploading: false, size: 600, expiry: -1 },
        { name: "new", uploading: true, size: 100 }
    ] };
    const stats = { transferring: [
        { name: "a/one", bytes: 150, speed: 8, speedAvg: 5, srcFs: ":local{abc}:/cache/vfs/mock", dstFs: "sample:" },
        { name: "b/one", bytes: 50, size: 100, speed: 10, srcFs: "sample:" }
    ] };
    const live = logic.transfers(queue, stats);
    assert.equal(live.upload.length, 3);
    assert.equal(live.download.length, 1);
    assert.equal(live.waiting, 1);
    assert.equal(live.active, 3);
    assert.equal(live.percent, 40);
    assert.equal(live.up, 5);
    assert.equal(live.down, 10);
    assert.equal(live.upload[0].eta, 30);
    assert.equal(live.upload[1].eta, 0);
});

test("direction hints and unknown lengths", () => {
    const live = logic.transfers(null, { transferring: [
        { name: "a", srcFs: "/tmp", dstFs: "sample:", size: -1 },
        { name: "b", srcFs: "sample:", dstFs: ":local:/tmp", percentage: 30 },
        { name: "c", srcFs: "sample:", dstFs: "other:" }
    ] });
    assert.equal(live.upload.length, 1);
    assert.equal(live.download[0].fraction, 0.3);
    assert.equal(live.other.length, 1);
    assert.equal(live.percent, -1);
});

test("df mount identity, real and synthetic quotas", () => {
    const mount = logic.mountPath("~/Cloud Files/", "/example");
    const df = n => logic.capacity("header\n " + n + " 100 200 /example/Cloud Files\n", mount);
    assert.equal(df(400).free, 200);
    assert.equal(df(400).fraction, 0.25);
    assert.equal(df(500 * 2 ** 40 - 1).unmetered, false);
    assert.equal(df(500 * 2 ** 40).unmetered, true);
    assert.equal(df(2 ** 50).unmetered, true);
    assert.equal(logic.capacity("400 100 200 /", mount), null);
    assert.equal(logic.capacity("unavailable", mount), null);
    assert.equal(logic.mountPath("-bad", "/example"), "");
});

test("history ignores checks, retains failed transfers and sorts by completion", () => {
    const rows = logic.history({ transferred: [
        { name: "two", error: "read\nfailed", bytes: 20, completed_at: "2025-01-01T01:00:00Z" },
        { name: "ignored", checked: true },
        { name: "one", error: "", size: 100, completed_at: "2025-01-01T00:00:00Z" }
    ] });
    assert.equal(rows.length, 2);
    assert.equal(rows[0].error, "read failed");
    assert.equal(rows[0].size, 20);
    assert.equal(rows[1].error, "");
});

test("partial and offline responses never become successful actions", () => {
    const replies = remote.parse("oops\n#rc:200\n{}\n#rc:401\n\n#rc:000\n{\"error\":\"bad\"}\n#rc:200\n");
    assert.equal(replies.length, 4);
    assert.ok(replies.every(reply => reply.body === null));
    assert.equal(remote.parse("").length, 0);
    assert.equal(logic.history(null).length, 0);
    assert.equal(logic.transfers({ queue: [null] }, { transferring: {} }).active, 0);
    assert.equal(logic.limit(null), null);
    assert.equal(logic.limit({ rate: "off", bytesPerSecondRx: 400 }).active, true);
    assert.equal(logic.limit({ rate: "off", bytesPerSecond: -1 }).active, false);
    assert.equal(logic.interval(-3, 4), 1000);
});

test("RC requests reject embedded userinfo and config injection", () => {
    assert.equal(remote.batch({ url: "http://user@localhost" }), "");
    assert.equal(remote.batch({ url: remote.defaultUrl, user: "a\nnext" }), "");
    assert.equal(remote.batch({ url: remote.defaultUrl, password: "x" }), "");
    assert.ok(remote.valid({ url: "https://[::1]:5572/rc" }));
    const data = remote.batch({ url: remote.defaultUrl });
    assert.equal(data.split("\nnext\n").length, 4);
    assert.ok(!data.includes("rate"));
    assert.ok(!data.includes("forget"));
});

test("both translations cover all keys", () => {
    assert.equal(ui.language("auto", "zh_CN"), "zh_CN");
    assert.equal(ui.language("en", "zh_CN"), "en");
    for (const pair of Object.values(ui.messages))
        assert.ok(pair.length === 2 && pair.every(text => !!text));
});
