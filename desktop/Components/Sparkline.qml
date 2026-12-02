// A small history graph: primary series as a stroked line over a soft
// area fill, optional dashed secondary series (the NET up/down pair).
// Values are 0..1; the caller reassigns whole arrays (ring-buffer style),
// which is the repaint trigger.
import QtQuick
import "lib/sparkline.js" as Runs

Canvas {
    id: root

    // 0..1, oldest first. NaN means no reading was taken at that step; it is
    // never drawn, never joined across and never counted in the peak.
    property list<real> values: []
    property list<real> secondary: []    // optional second series, dashed
    required property color lineColor
    required property color secondaryColor
    property real fillAlpha: 0.14

    onValuesChanged: requestPaint()
    onSecondaryChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function plot(ctx, series, color, dashed, fill) {
        const n = series.length;
        if (n < 2)
            return;
        const dx = width / (n - 1);
        // Plot into 80% of the height so peaks never kiss the frame.
        const y = v => height - Math.min(1, Math.max(0, v)) * height * 0.8 - height * 0.1;
        for (const run of Runs.runs(series)) {
            const x = i => (run.first + i) * dx;
            ctx.beginPath();
            ctx.moveTo(x(0), y(run.values[0]));
            for (let i = 1; i < run.values.length; i++)
                ctx.lineTo(x(i), y(run.values[i]));
            ctx.strokeStyle = color;
            ctx.lineWidth = 1;
            ctx.setLineDash(dashed ? [4, 4] : []);
            ctx.stroke();
            ctx.setLineDash([]);
            if (fill && run.values.length > 1) {
                ctx.lineTo(x(run.values.length - 1), height);
                ctx.lineTo(x(0), height);
                ctx.closePath();
                ctx.fillStyle = Qt.alpha(color, root.fillAlpha);
                ctx.fill();
            }
        }
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        plot(ctx, root.values, root.lineColor, false, true);
        if (root.secondary.length > 1)
            plot(ctx, root.secondary, root.secondaryColor, true, false);
    }
}
