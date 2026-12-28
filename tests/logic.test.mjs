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

test("only a later complete transfer on the same route can resolve a failed attempt", () => {
    const failure = { name: "dir/a", srcFs: "/tmp", dstFs: "demo:", size: 50, bytes: 12,
        error: "cancelled", completed_at: "2025-01-01T01:00:00.123456789+08:00" };
    const success = { ...failure, bytes: 50, error: "", completed_at: "2025-01-01T01:00:01.123456789+08:00" };
    const attempt = changes => logic.history({ transferred: [{ ...success, ...changes }, failure] })
        .find(row => row.error === "cancelled");
    assert.equal(attempt({}).recovered, true);
    assert.equal(attempt({}).failureId, "");
    for (const changes of [{ name: "other/a" }, { dstFs: "other:" }, { srcFs: "demo:", dstFs: "/tmp" },
        { checked: true }, { size: 49 }, { bytes: 1 }, { bytes: undefined }, { error: "failed again" },
        { completed_at: failure.completed_at }, { completed_at: "2024-01-01T00:00:00Z" }]) {
        assert.ok(attempt(changes).failureId);
        assert.equal(attempt(changes).recovered, false);
    }
});

test("live issues do not inherit cumulative retry flags", () => {
    const stats = { errors: 1, retryError: true };
    assert.equal(logic.currentIssue(stats, { queue: [] }, { erroredFiles: 0 }), "");
    assert.equal(logic.currentIssue(stats, { queue: [{ name: "x", tries: 0 }] }), "");
    assert.equal(logic.currentIssue(stats, { queue: [{ name: "x", tries: 1 }] }), "retrying");
    assert.equal(logic.currentIssue(stats, null, { erroredFiles: 1 }), "stageError");
    assert.equal(logic.currentIssue(stats, null, { outOfSpace: true }), "stageFull");
    assert.equal(logic.currentIssue({ fatalError: true }), "fatal");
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
    assert.equal(data.split("\nnext\n").length, 5);
    assert.ok(!data.includes("rate"));
    assert.ok(!data.includes("forget"));
});

test("both translations cover all keys", () => {
    assert.equal(ui.language("auto", "zh_CN"), "zh_CN");
    assert.equal(ui.language("en", "zh_CN"), "en");
    for (const pair of Object.values(ui.messages))
        assert.ok(pair.length === 2 && pair.every(text => !!text));
});

test("gateway identity, stale snapshots, queue and quota are independent", () => {
    const mount = "/example/cloud";
    const url = "http://localhost:8080/example";
    const data = { mount, endpoint: url, at: 5000, available: true, waiting: 5, active: 1, temporary: 3,
        retries: 9, bytes: 100, alarm: "retry", quota: { at: 3000, total: 64, used: 32, free: 32 } };
    const read = (values, at = 5100) => logic.gateway({ ...data, ...values }, mount, url + "/", at);
    assert.equal(read({ mount: mount + "/other" }), null);
    assert.equal(read({ endpoint: url + "/other" }), null);
    assert.equal(read({}).pending, 6);
    assert.equal(read({}).quota.fraction, 0.5);
    assert.equal(read({ at: 7000 }, 7000).quota, null);
    assert.equal(read({ available: false }).alarm, "unknown");
    assert.equal(read({}, 5241).alarm, "unknown");
    assert.equal(read({ active: -1 }).alarm, "unknown");
    assert.equal(read({ at: 9000 }).alarm, "unknown");
    assert.equal(read({ quota: null }).alarm, "retry");
});

test("private socket is selected only for the matching direct mount", () => {
    const profile = { direct: true, mount: "/example/drive", endpoint: "https://invalid.example" };
    const c = remote.defaultConnection(profile, profile.mount, "/example/run");
    assert.equal(c.url, "unix:///example/run/rclone-monitor/rc.sock");
    assert.equal(remote.defaultConnection(profile, "/other", "/example/run").url, remote.defaultUrl);
    assert.equal(remote.defaultConnection(null, profile.mount, "/example/run").url, remote.defaultUrl);
    assert.equal(remote.valid({ ...c, user: "example" }), false);
    assert.equal(remote.valid({ url: "unix:///example/../s" }), false);
    assert.equal(remote.valid({ url: "unix:///example/s\nnext" }), false);
    for (const block of remote.batch(c).trim().split("\nnext\n")) {
        assert.match(block, /unix-socket = "\/example\/run\/rclone-monitor\/rc.sock"/);
        assert.match(block, /url = "http:\/\/localhost\//);
    }
});

test("folder tasks are local, expire, and preserve transfer counts", () => {
    const s = {at:1000, folders:[null, {name:"Demo", mode:"sync", stage:"seed", transfers:3, totalTransfers:7},
        {name:"Copy", mode:"backup", stage:"error"}, {name:"Mount", mode:"mount", stage:"writing", waiting:2}]};
    assert.equal(logic.folderRows(s, false, 1010).length, 0);
    const rows = logic.folderRows(s, true, 1010);
    assert.equal(rows.length, 3);
    assert.equal(rows[0].done, 3);
    assert.equal(rows[1].active, false);
    assert.equal(rows[2].waiting, 2);
    assert.ok(logic.folderRows(s, true, 1240).every(row => row.stage === "unknown" && !row.active));
});

test("deferred backup is waiting, not a successful upload", () => {
    const [row] = logic.folderRows({at:501, folders:[
        {name:"Samples", mode:"backup", stage:"deferred", waiting:2}
    ]}, true, 503);
    assert.equal(row.stage, "deferred");
    assert.equal(row.waiting, 2);
    assert.equal(row.active, false);
});

test("directory progress uses bytes, clamps overshoot and clears stale speed", () => {
    const s = {at:100, folders:[{name:"Folder", mode:"sync", stage:"seed", bytes:25, totalBytes:100,
        transfers:2, totalTransfers:3, speed:1024}]};
    const row = logic.folderRows(s, true, 110)[0];
    assert.equal(row.fraction, 0.25);
    assert.equal(row.done, 2);
    assert.equal(row.speed, 1024);
    s.folders[0].bytes = 150;
    assert.equal(logic.folderRows(s, true, 110)[0].fraction, 1);
    assert.equal(logic.folderRows(s, true, 400)[0].speed, 0);
    assert.equal(logic.folderRows(s, true, 400)[0].size, 0);
});

test("combined activity scopes records, separates directions and avoids replay", () => {
    const now = Date.now() / 1000;
    const row = { name: "a.pdf", folder: "Docs", kind: "upload", size: 100, bytes: 25, speed: 12 };
    const error = { ...row, failed: true, id: "a", target: "same", time: now * 1000 - 1000 };
    const success = { ...error, id: "b", failed: false, time: now * 1000 };
    const raw = { mount: "/example", at: now, today: { upload: 100, count: 1 },
        live: [row, { ...row, kind: "download" }], recent: [error, success, success] };
    const result = logic.activity(raw, true, "/example", now);
    assert.equal(result.recent.length, 2);
    assert.ok(result.recent[1].recovered);
    assert.equal(result.recent[1].failureId, "");
    assert.equal(result.count, 1);
    const merged = logic.transfers(null, { transferring: [{ name: "x", size: 100, bytes: 25 }] }, result.live);
    assert.equal(merged.active, 3);
    assert.equal(merged.percent, 25);
    assert.equal(merged.up, 12);
    assert.equal(merged.down, 12);
    assert.equal(logic.activity(raw, false, "/example", now), null);
    assert.equal(logic.activity(raw, true, "/other", now), null);
    assert.equal(logic.activity(raw, true, "/example", now + 30), null);
    raw.recent = [error, { ...success, kind: "download" }];
    assert.equal(logic.activity(raw, true, "/example", now).recent[1].failureId, "a");
});

test("older failures survive a full page of successes and respect recovery", () => {
    const row = { name: "x", folder: "Test", id: "old", kind: "upload", time: 1000, failed: true };
    const raw = { mount: "/test", at: 100, live: [], today: {}, failures: [row, row],
        recent: Array.from({length:30}, (_,i) => ({...row, failed:false, time:2000+i, id:String(i)})) };
    const result = logic.activity(raw, true, "/test", 100);
    assert.equal(result.failures.length, 1);
    assert.equal(result.failures[0].failureId, "old");
    row.recovered = true;
    assert.equal(logic.activity(raw, true, "/test", 100).failures[0].failureId, "");
});

test("connection migration, address isolation and mount suggestions", () => {
    const old = remote.profiles({url:"https://example.invalid", user:"demo", password:"fixture"}, "~/Cloud");
    const clean = remote.cleanBook(old.items, 0);
    assert.ok(!JSON.stringify(clean).includes("fixture"));
    const profile = clean.items[0];
    assert.equal(remote.cleanBook(clean.items, 0).items[0].needsPassword, true);
    const secrets = {[remote.secretKey(profile)]:"fixture"};
    assert.equal(remote.resolve(profile, {}, secrets).password, "fixture");
    for (const changed of [{user:"another"}, {url:"https://sample.invalid"}, {mount:"~/Share"}, {label:"Work"}])
        assert.equal(remote.resolve({...profile,...changed}, {}, secrets).password, "");
    assert.equal(remote.resolve({...profile,url:""}, {url:remote.defaultUrl}, secrets).password, undefined);
    const list = [{target:"/example/Cloud"}, {target:"/example/Cloud"}, {target:"relative"}];
    assert.deepEqual([...remote.mountChoices(JSON.stringify({filesystems:list}))], ["/example/Cloud"]);
    assert.equal(remote.mountChoices("invalid").length, 0);
});

test("calendar rollups count successful bytes once and ignore checks and stale samples", () => {
    const now = +new Date(2026, 1, 2, 12);
    const row = {name:"sample", bytes:100, size:200, srcFs:"/example", dstFs:"remote:",completed_at:new Date(now-10).toISOString()};
    const response = {transferred:[row, {...row, name:"other", srcFs:"remote:", dstFs:"/example"},
        {...row, checked:true}, {...row, error:"failure"}, {...row, bytes:-1}, {...row, what:"checking"},
        {...row, completed_at:new Date(2026, 1, 1, 3).toISOString()},
        {...row, completed_at:new Date(2026, 0, 31, 23).toISOString()}]};
    const first = logic.accumulate({}, response, null, now);
    assert.deepEqual(logic.accumulate(first, response, null, now), first);
    assert.equal(logic.totals(first.days, "today", now).count, 2);
    assert.equal(logic.totals(first.days, "week", now).upload, 100);
    assert.equal(logic.totals(first.days, "month", now).upload, 200);
    assert.equal(logic.totals(first.days, "month", now).download, 100);
    assert.ok(!JSON.stringify(first).match(/sample|example|remote|failure/));
    assert.equal(Object.keys(logic.accumulate(first, response, null, now + 36 * 86400000).days).length, 0);
    const summary = {upload:10, download:11, count:3, live:[row]};
    const current = logic.accumulate({}, response, summary, now);
    assert.equal(logic.totals(logic.accumulate(current, response, summary, now).days, "today", now).count, 3);
});

test("only identified waiting retries are eligible", () => {
    const row = {name:"demo", uploading:false, tries:1, id:42};
    assert.equal(logic.item(null,row).retryId, 42);
    for (const change of [{id:-1},{id:"42"},{tries:0},{uploading:true},{uploading:undefined}])
        assert.equal(logic.item(null,{...row,...change}).retryId, null);
    const endpoint = {url:remote.defaultUrl};
    assert.match(remote.batch(endpoint,"retry:42"), /queue-set-expiry/);
    assert.equal(remote.batch(endpoint,"retry:-1"), "");
    assert.equal(remote.batch(endpoint,"retry:42\nurl"), "");
});
