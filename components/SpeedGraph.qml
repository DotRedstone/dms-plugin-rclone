import QtQuick
import qs.Common

Canvas {
    id: graph
    required property var samples
    readonly property color upload: Theme.primary
    readonly property color download: Theme.tertiary
    implicitHeight: 54
    onSamplesChanged: requestPaint()
    onUploadChanged: requestPaint()
    onDownloadChanged: requestPaint()
    onWidthChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        if (!samples.length || width <= 0) return;
        const end = samples[samples.length - 1].at;
        const peak = Math.max(1, ...samples.map(row => Math.max(row.up, row.down)));
        // 按实际采样时间绘制，空闲和传输状态的轮询间隔不同。
        for (const key of ["up", "down"]) {
            ctx.strokeStyle = key === "up" ? upload : download;
            ctx.lineWidth = 2;
            ctx.lineJoin = "round";
            ctx.beginPath();
            for (let i = 0; i < samples.length; i++) {
                const x = 2 + (width - 4) * (1 - (end - samples[i].at) / 60);
                const y = height - 3 - (height - 6) * samples[i][key] / peak;
                if (i === 0) ctx.moveTo(x - 2, y);
                ctx.lineTo(x, y);
            }
            ctx.stroke();
        }
    }
}
