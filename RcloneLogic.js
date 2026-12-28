// 仅处理 RC 和 df 数据，保持可在 Qt 与 Node 中运行。
function number(value, fallback) {
    return typeof value === "number" && isFinite(value) && value >= 0 ? value : fallback;
}

function bytes(value, compact) {
    if (number(value, -1) < 0)
        return "—";
    const units = compact ? ["B", "K", "M", "G", "T", "P", "E"] : [" B", " KiB", " MiB", " GiB", " TiB", " PiB", " EiB"];
    let i = 0;
    while (value >= 1024 && i < units.length - 1) {
        value /= 1024;
        i++;
    }
    return Number(value.toFixed(!i || value >= 100 ? 0 : 1)) + units[i];
}

function rate(value, compact) {
    return number(value, -1) < 0 ? "—" : bytes(value, compact) + "/s";
}

function eta(seconds) {
    if (number(seconds, -1) < 0)
        return "—";
    const n = Math.ceil(seconds);
    const pad = value => ("0" + value).slice(-2);
    return (n >= 3600 ? Math.floor(n / 3600) + ":" : "") + pad(Math.floor(n / 60) % 60) + ":" + pad(n % 60);
}

function capacity(output, mount) {
    const match = String(output || "").trim().split("\n").pop().match(/^\s*(\d+)\s+(\d+)\s+(\d+)\s+(.+)$/);
    // 普通目录也能执行 df，需排除挂载失效后返回的上级文件系统。
    if (!match || match[4] !== mount || Number(match[1]) <= 0)
        return null;
    const total = Number(match[1]);
    if (total >= 500 * Math.pow(1024, 4))
        return { unmetered: true };
    return { unmetered: false, total: total, used: Number(match[2]), free: Number(match[3]),
        fraction: Math.min(1, Number(match[2]) / total) };
}

function records(items) {
    return Array.isArray(items) ? items.filter(x => x && typeof x.name === "string" && x.name.length) : [];
}

function local(fs) {
    return typeof fs === "string" && /^(\/|:local(?:[:{,]|$)|local:)/i.test(fs);
}

function direction(row) {
    if (local(row.srcFs) && !local(row.dstFs))
        return "upload";
    if (local(row.dstFs) && !local(row.srcFs))
        return "download";
    // VFS 流式读取通常省略 dstFs，直接写入可能省略 srcFs。
    if (!row.srcFs && row.dstFs)
        return "upload";
    if (row.srcFs && row.dstFs)
        return "other";
    return "download";
}

function item(row, queued) {
    const waiting = !row && !queued.uploading;
    const data = row || {};
    const done = number(data.bytes, 0);
    const size = number(data.size, number(queued && queued.size, -1));
    const speed = number(data.speedAvg, number(data.speed, 0));
    const fraction = size > 0 ? done / size : number(data.percentage, 0) / 100;
    return {
        name: (row || queued).name,
        kind: queued ? "upload" : direction(row),
        waiting: waiting,
        retryId: waiting && queued.uploading === false && queued.tries > 0
            && Number.isSafeInteger(queued.id) && queued.id >= 0 ? queued.id : null,
        done: done,
        size: size,
        fraction: Math.min(1, fraction),
        speed: speed,
        eta: waiting ? number(queued.expiry, 0) : number(data.eta, speed && size > done ? (size - done) / speed : -1)
    };
}

function transfers(queue, stats, extra) {
    const pending = records(queue && queue.queue);
    const live = records(stats && stats.transferring);
    const byName = new Map();
    for (const entry of pending) {
        if (!byName.has(entry.name) || entry.uploading)
            byName.set(entry.name, entry);
    }
    const result = { upload: [], download: [], other: [], up: 0, down: 0, speed: 0, done: 0,
        size: 0, active: 0, waiting: 0, percent: -1 };
    function add(entry) {
        result[entry.kind].push(entry);
        if (entry.waiting) {
            result.waiting++;
            return;
        }
        result.active++;
        result.speed += entry.speed;
        if (entry.kind === "upload")
            result.up += entry.speed;
        if (entry.kind === "download")
            result.down += entry.speed;
        if (entry.size > 0) {
            result.done += Math.min(entry.done, entry.size);
            result.size += entry.size;
        }
    }
    for (const row of live) {
        const candidate = byName.get(row.name);
        // 同名下载可与等待写回的文件并存。只消耗一个匹配的上传条目。
        const match = candidate && (candidate.uploading || direction(row) === "upload")
            && !local(row.dstFs) && !(row.srcFs && !local(row.srcFs) && !row.dstFs);
        add(item(row, match ? candidate : null));
        if (match)
            byName.delete(row.name);
    }
    for (const entry of byName.values())
        add(item(null, entry));
    for (const entry of extra || [])
        add(entry);
    if (result.size > 0)
        result.percent = Math.round(100 * result.done / result.size);
    return result;
}

function completionTime(row) {
    // rclone 的 RFC 3339 时间可带纳秒，Qt 只需要毫秒。
    return Date.parse(String(row.completed_at || "").replace(/(\.\d{3})\d+/, "$1")) || 0;
}

function history(response) {
    const rows = records(response && response.transferred)
        .filter(row => !row.checked && (!row.what || row.what === "transferring"))
        .reverse()
        .sort((a, b) => completionTime(b) - completionTime(a))
        .slice(0, 15);
    return rows.map((row, index) => {
        const time = completionTime(row);
        // 同名的反向传输、部分读取或其他远端的成功记录都不能证明本次失败已恢复。
        const recovered = !!row.error && time > 0 && !!(row.srcFs || row.dstFs)
            && number(row.size, -1) >= 0 && rows.slice(0, index).some(next =>
                !next.error && completionTime(next) > time && next.name === row.name
                && next.srcFs === row.srcFs && next.dstFs === row.dstFs
                && next.size === row.size && next.bytes === row.size);
        return {
            name: row.name,
            kind: direction(row),
            failed: !!row.error,
            size: number(row.size, number(row.bytes, -1)),
            time,
            recovered,
            failureId: row.error && !recovered ? JSON.stringify([row.name, row.srcFs, row.dstFs,
                row.started_at, row.completed_at, row.size, row.bytes]) : "",
            error: String(row.error || "").replace(/[\r\n]+/g, " ").slice(0, 180)
        };
    });
}

function currentIssue(stats, queue, disk) {
    // retryError 和 errors 会在成功后保留，不能用来判断当前写回状态。
    if (disk?.outOfSpace)
        return "stageFull";
    if (disk?.erroredFiles > 0)
        return "stageError";
    if (stats?.fatalError)
        return "fatal";
    if (records(queue?.queue).some(entry => entry.tries > 0))
        return "retrying";
    return "";
}

function limit(response) {
    if (!response || typeof response.rate !== "string")
        return null;
    return { active: response.bytesPerSecondTx > 0 || response.bytesPerSecondRx > 0 ||
        response.bytesPerSecond > 0 || response.rate !== "off", rate: response.rate };
}

function interval(seconds, fallback) {
    return Math.max(1, Math.min(60, Math.round(Number(seconds) || fallback))) * 1000;
}

function mountPath(path, home) {
    const raw = String(path || "~/Cloud").trim().replace(/\/+$/, "");
    const expanded = raw.startsWith("~/") ? home + raw.slice(1) : raw;
    return /^\/[^\r\n]+$/.test(expanded) ? expanded : "";
}

// 可选的上游状态必须同时匹配挂载目录和 RC，避免跨实例串用配额。
function gateway(raw, mount, url, now) {
    if (!raw || !mount || !url || raw.mount !== mount || raw.endpoint !== url.replace(/\/+$/, ""))
        return null;
    const drive = raw.provider === "google-drive";
    const valid = n => Number.isSafeInteger(n) && n >= 0;
    const fresh = (stamp, age) => valid(stamp) && now >= stamp && now - stamp <= age;
    if (raw.available !== true || !fresh(raw.at, 240)
        || ![raw.active, raw.waiting, raw.retries, raw.temporary, raw.bytes].every(valid))
        return { drive, alarm: "unknown", pending: 0, quota: null };
    const q = raw.quota;
    const quota = q && fresh(q.at, 3600) && [q.total, q.used, q.free].every(valid) && q.total > 0
        ? { total: q.total, used: q.used, free: q.free, at: q.at, fraction: Math.min(1, q.used / q.total) } : null;
    const alarm = ["rate", "retry", "full", "error", ""].includes(raw.alarm) ? raw.alarm : "unknown";
    return { drive, alarm, quota, at: raw.at, active: raw.active, waiting: raw.waiting,
        pending: raw.active + raw.waiting, retries: raw.retries, temporary: raw.temporary, bytes: raw.bytes };
}

// 仅使用本机直连的汇总数据。目录名用于显示，不能作为文件操作参数。
function folderRows(snapshot, direct, now) {
    if (!direct || !Array.isArray(snapshot?.folders))
        return [];
    const age = now - number(snapshot.at, 0);
    const stages = ["pending", "seed", "verify", "sync", "backup", "ok", "error", "mounted", "writing", "deferred"];
    return snapshot.folders.slice(0, 32).filter(row =>
        typeof row?.name === "string" && row.name && ["sync", "backup", "mount"].includes(row.mode)
    ).map(row => {
        const stage = age >= 0 && age < 240 && stages.includes(row.stage) ? row.stage : "unknown";
        const active = ["seed", "sync", "backup", "verify", "writing"].includes(stage);
        const total = number(row.totalTransfers, 0);
        const size = active ? number(row.totalBytes, 0) : 0;
        const sent = Math.min(size, number(row.bytes, 0));
        return { name: row.name.slice(0, 80), mode: row.mode, stage, active,
            done: Math.min(total, number(row.transfers, 0)), total,
            size, sent, fraction: size ? sent / size : 0,
            speed: active ? number(row.speed, 0) : 0,
            waiting: number(row.waiting, 0), last: number(row.last, 0) };
    });
}

// 只有与当前直挂匹配的本机采集器能补充另外的挂载和定时任务。
function activity(raw, direct, mount, now) {
    if (!direct || !mount || raw?.mount !== mount || !Number.isFinite(raw.at)
        || now < raw.at || now - raw.at >= 20 || !Array.isArray(raw.live)
        || !Array.isArray(raw.recent) || !raw.today)
        return null;
    const valid = row => row && typeof row.folder === "string" && row.folder
        && ["upload", "download", "other"].includes(row.kind) && typeof row.name === "string";
    const live = raw.live.filter(r => valid(r) && r.name).slice(0, 256).map(r => {
        const entry = item(r, null);
        return Object.assign(entry, { name: r.folder + "/" + r.name,
            kind: r.kind, waiting: !!r.waiting, folder: r.folder });
    });
    function normalize(rows) {
        const seen = new Set();
        return rows.slice(0, 30).filter(r => {
            if (!valid(r) || typeof r.id !== "string" || !r.id || seen.has(r.id) || !Number.isFinite(r.time))
                return false;
            seen.add(r.id);
            return true;
        }).sort((a, b) => b.time - a.time).map((r, i, rows) => {
            const recovered = r.failed && (r.recovered || rows.slice(0, i).some(next =>
                !next.failed && r.target && r.target === next.target && r.kind === next.kind
                && r.folder === next.folder && next.time > r.time && next.size === r.size));
            return {
                name: r.name ? r.folder + "/" + r.name : r.folder, time: r.time, kind: r.kind,
                size: number(r.size, -1), recovered: !!recovered, failed: !!r.failed,
                failureId: r.failed && !recovered ? r.id : "", error: ""
            };
        });
    }
    const recent = normalize(raw.recent);
    const failures = (Array.isArray(raw.failures) ? normalize(raw.failures) : recent).filter(r => r.failed);
    const day = new Date(now * 1000).toDateString();
    const today = new Date(raw.at * 1000).toDateString() === day ? raw.today : {};
    return { live, recent, failures, since: number(raw.since, 0), partial: !!raw.missing?.length,
        upload: number(today.upload, 0), download: number(today.download, 0), count: number(today.count, 0) };
}

// 本地日历边界使用本地日期，夏令时切换时一天不一定有 24 小时。
function dayKey(date) {
    return date.getFullYear() * 10000 + (date.getMonth() + 1) * 100 + date.getDate();
}

function totals(days, period, now) {
    const start = new Date(now);
    if (period === "week") start.setDate(start.getDate() - (start.getDay() + 6) % 7);
    if (period === "month") start.setDate(1);
    const result = {upload:0, download:0, count:0, days:0};
    for (const key of Object.keys(days)) {
        if (+key < dayKey(start) || +key > dayKey(new Date(now))) continue;
        for (const field of ["upload", "download", "count"]) result[field] += days[key][field];
        result.days++;
    }
    return result;
}

function accumulate(previous, response, activity, now) {
    const days = Object.assign({}, previous.days || {});
    const cutoff = new Date(now);
    cutoff.setDate(cutoff.getDate() - 34);
    for (const key of Object.keys(days)) if (+key < dayKey(cutoff)) delete days[key];
    const today = dayKey(new Date(now));
    // 汇总采集器包含挂载本身，使用其当日值覆盖，避免叠加同一笔 RC 传输。
    if (activity) {
        days[today] = {upload:activity.upload, download:activity.download, count:activity.count};
        return {days};
    }
    const cursor = previous.cursor || 0;
    let last = cursor;
    let seen = previous.seen || 0;
    let equals = 0;
    // 只保留完成时间和同毫秒的记录数，不保存文件名、远端标识或错误信息。
    for (const row of records(response?.transferred)) {
        if (row.checked || row.error || (row.what && row.what !== "transferring")
                || !Number.isSafeInteger(row.bytes) || row.bytes < 0) continue;
        const kind = direction(row);
        if (kind === "other") continue;
        const time = completionTime(row);
        if (!time || time < cursor || time > now || (time === cursor && ++equals <= previous.seen)) continue;
        const day = dayKey(new Date(time));
        if (day < dayKey(cutoff)) continue;
        const value = Object.assign({upload:0, download:0, count:0}, days[day]);
        value[kind] += row.bytes;
        value.count++;
        days[day] = value;
        if (time > last) {
            seen = 1;
            last = time;
        } else if (time === last) seen++;
    }
    return {days, cursor:last, seen};
}
