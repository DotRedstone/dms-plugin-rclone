var defaultUrl = "http://127.0.0.1:5572";

function defaultConnection(snapshot, mount, runtime) {
    // 只能选择约定的私有套接字。快照不能指定任意地址或承接已保存的认证信息。
    if (runtime && mount && snapshot?.direct === true && snapshot.mount === mount)
        return { url: "unix://" + runtime + "/rclone-monitor/rc.sock" };
    return { url: defaultUrl };
}

function valid(connection) {
    const url = connection.url || "";
    const user = connection.user || "";
    const pass = connection.password || "";
    if (url.startsWith("unix://"))
        return /^unix:\/\/\/(?:[a-zA-Z0-9._-]+\/)*[a-zA-Z0-9._-]+$/.test(url)
            && !url.split("/").includes("..") && !user && !pass;
    return /^https?:\/\/(?:[a-zA-Z0-9._-]+|\[[0-9a-fA-F:]+\])(?::\d{1,5})?(?:\/[a-zA-Z0-9._~%-]*)*$/.test(url)
        && !/[:\x00-\x1f]/.test(user) && !/[\x00-\x1f]/.test(pass) && (!pass || !!user);
}

// curl 从标准输入读取整个批次。认证信息不进入命令行，也不跟随重定向。
function batch(connection, action, preset) {
    if (!valid(connection))
        return "";
    const retry = /^retry:[0-9]+$/.test(action) && Number.isSafeInteger(Number(action.slice(6)));
    if (action && !retry && action !== "limit" && action !== "forget") return "";
    const paths = retry ? ["vfs/queue-set-expiry"] : action === "forget" ? ["vfs/forget"] : action === "limit" ? ["core/bwlimit"]
        : ["core/stats", "vfs/queue", "core/transferred", "core/bwlimit", "vfs/stats"];
    const socket = connection.url.startsWith("unix://") ? connection.url.slice(7) : "";
    const base = socket ? "http://localhost" : connection.url.replace(/\/+$/, "");
    const data = retry ? {id:Number(action.slice(6)), expiry:-1000000000} : action === "limit" ? { rate: preset } : {};
    return paths.map(path => {
        const lines = [
            "silent", "globoff", "noproxy = \"*\"", "max-time = 3", "max-filesize = 8388608",
            "url = " + JSON.stringify(base + "/" + path),
            "header = \"Content-Type: application/json\"",
            "data = " + JSON.stringify(JSON.stringify(data)),
            "write-out = \"\\n#rc:%{response_code}\\n\""
        ];
        if (socket)
            lines.push("unix-socket = " + JSON.stringify(socket));
        if (connection.user)
            lines.push("user = " + JSON.stringify(connection.user + ":" + (connection.password || "")));
        return lines.join("\n");
    }).join("\nnext\n") + "\n";
}

function parse(output) {
    const chunks = String(output || "").split(/\n#rc:(\d{3})\n/);
    const results = [];
    for (let i = 0; i + 1 < chunks.length; i += 2) {
        const status = Number(chunks[i + 1]);
        let body = null;
        if (status === 200) {
            try {
                const obj = JSON.parse(chunks[i]);
                if (obj && typeof obj === "object" && !Array.isArray(obj) && !obj.error)
                    body = obj;
            } catch (_) {}
        }
        results.push({ status: status, body: body });
    }
    return results;
}

// 旧版单连接只在显式应用时迁移。自动地址永不接收手工配置的认证信息。
function profiles(connection, mount) {
    if (Array.isArray(connection?.items) && connection.items.length) {
        const index = Number.isInteger(connection.index) && connection.items[connection.index] ? connection.index : 0;
        return {index, items: connection.items};
    }
    return {index: 0, items: [{label:"", mount:mount || "~/Cloud", url:connection?.url || "",
        user:connection?.user || "", password:connection?.password || ""}]};
}

function secretKey(entry) {
    return JSON.stringify([entry.label, entry.url, entry.user, entry.mount]);
}

function resolve(entry, suggested, secrets) {
    if (!entry.url) return suggested;
    return {url:entry.url, user:entry.user, password:secrets[secretKey(entry)] ?? entry.password ?? ""};
}

function cleanBook(items, index) {
    return {index, items:items.map(e => ({label:e.label, mount:e.mount, url:e.url, user:e.user,
        needsPassword: !!(e.password ?? e.needsPassword)}))};
}

function mountChoices(json) {
    try {
        const targets = JSON.parse(json).filesystems.map(r => r.target);
        return targets.filter((path, i) => typeof path === "string" && /^\/[^\r\n]+$/.test(path)
            && targets.indexOf(path) === i);
    } catch (_) { return []; }
}
