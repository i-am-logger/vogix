pragma Singleton
// Live VU state for the default sink and source, from quickshell's native
// PwNodePeakMonitor — no external tap. Monitor peaks arrive
// cbrt-compressed (peak.cpp: visualPeak = cbrt(peak)), so true
// dB = 20·log10(raw³) = 60·log10(raw). The output meter reads the level
// applications send: quickshell divides a virtual sink's peak by the
// sink's volume, and where the sink's monitor never carried that volume
// the division is undone (lib/vu.js). Levels are positions in the
// [floorDb, 0] window, moved by the meter ballistics the spectrum
// shares (qs.Components Ballistics); published values quantize and skip
// unchanged writes. Monitors are ref-counted and capture only while a VU
// widget is on screen — the output one only while something plays — and
// the ballistics tick runs only while a level is moving, so a silent or
// steady meter costs no wakeups of its own.
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.Components
import qs.Vogix
import "lib/vu.js" as Vu

Singleton {
    id: root

    property int outRefs: 0
    property int micRefs: 0

    function acquire(kind: string): void {
        if (kind === "mic")
            micRefs++;
        else
            outRefs++;
    }

    function release(kind: string): void {
        if (kind === "mic")
            micRefs = Math.max(0, micRefs - 1);
        else
            outRefs = Math.max(0, outRefs - 1);
    }

    // With no playback stream the sink's monitor carries only silence.
    readonly property bool outActive: root.outRefs > 0 && Audio.playing
    readonly property bool micActive: root.micRefs > 0

    // off: no visible widget · idle: visible, nothing playing · on.
    function outStatus(): string {
        return root.outRefs === 0 ? "off" : (Audio.playing ? "on" : "idle");
    }

    function micStatus(): string {
        return root.micActive ? "on" : "off";
    }

    readonly property real floorDb: Config.meters.vu.floorDb

    // Public state, 0..1 in the dB window, quantized. The output is
    // STEREO (L/R per channel); outLevel/outCap are the max of the two
    // for mono consumers. Mic is mono.
    property real outL: 0
    property real outR: 0
    property real outCapL: 0
    property real outCapR: 0
    property real outLevel: 0
    property real outCap: 0
    property real micLevel: 0
    property real micCap: 0

    // The dB a window position displays.
    function dbOf(level: real): real {
        return root.floorDb * (1 - level);
    }

    // What the VU cells show, in dB: the output meter's two columns and the
    // mic meter, each null while its monitor is not capturing. `stepDb` is
    // the dB one published step spans, so a reading is a multiple of it.
    function readings(): var {
        const db = level => Math.round(root.dbOf(level) * 100) / 100;
        return {
            out: root.outActive ? [db(root.outL), db(root.outR)] : null,
            mic: root.micActive ? db(root.micLevel) : null,
            stepDb: Math.abs(root.floorDb) / Ballistics.steps
        };
    }

    // Ballistics state, one entry per channel in one order throughout:
    // out L, out R, mic. `_pending` is the highest level each channel
    // reached since the last tick, so a transient between ticks lands.
    property list<real> _pending: [0, 0, 0]
    property list<real> _level: [0, 0, 0]
    property list<real> _cap: [0, 0, 0]
    property list<real> _hold: [0, 0, 0]
    // Nothing will move until a peak differs from the settled state.
    property bool _settled: true

    function _norm(raw: real): real {
        if (raw <= 0)
            return 0;
        const db = 60 * Math.log10(raw);
        return Math.max(0, Math.min(1, 1 - db / root.floorDb));
    }

    // One channel's new position in the window. Peaks below the floor
    // normalize to 0, so sub-floor noise on a settled meter changes
    // nothing and wakes nothing.
    function _heard(channel: int, level: real): void {
        if (level > root._pending[channel])
            root._pending[channel] = level;
        if (level !== root._level[channel] || root._cap[channel] !== root._level[channel])
            root._settled = false;
    }

    function _publish(): void {
        const write = (name, v) => {
            if (v !== root[name])
                root[name] = v;
        };
        write("outL", Ballistics.quantize(root._level[0]));
        write("outR", Ballistics.quantize(root._level[1]));
        write("outCapL", Ballistics.quantize(root._cap[0]));
        write("outCapR", Ballistics.quantize(root._cap[1]));
        write("outLevel", Math.max(root.outL, root.outR));
        write("outCap", Math.max(root.outCapL, root.outCapR));
        write("micLevel", Ballistics.quantize(root._level[2]));
        write("micCap", Ballistics.quantize(root._cap[2]));
    }

    // A monitor that stops leaves its channels at zero, not mid-decay.
    function _zero(channels: var): void {
        for (const i of channels) {
            root._pending[i] = 0;
            root._level[i] = 0;
            root._cap[i] = 0;
            root._hold[i] = 0;
        }
        root._publish();
    }

    // Per output channel, the factor that puts quickshell's peak at the
    // level applications send (lib/vu.js). It follows the default sink,
    // its properties and its volume.
    readonly property list<real> _outGains: {
        const audio = outMon.node?.audio ?? null;
        return Vu.outputGains(outMon.node?.properties ?? {}, Array.from(outMon.channels),
            Array.from(audio?.channels ?? []), Array.from(audio?.volumes ?? []));
    }

    // An output column's peak, in quickshell's cube-rooted scale. A mono
    // stream feeds both columns.
    function _outPeak(column: int): real {
        const i = column < outMon.peaks.length ? column : 0;
        return (outMon.peaks[i] ?? 0) * (root._outGains[i] ?? 1);
    }

    onOutActiveChanged: {
        if (!outActive)
            _zero([0, 1]);
    }

    onMicActiveChanged: {
        if (!micActive)
            _zero([2]);
    }

    PwNodePeakMonitor {
        id: outMon
        node: Pipewire.defaultAudioSink
        enabled: root.outActive
        onPeaksChanged: {
            root._heard(0, root._norm(root._outPeak(0)));
            root._heard(1, root._norm(root._outPeak(1)));
        }
    }

    PwNodePeakMonitor {
        id: micMon
        node: Pipewire.defaultAudioSource
        enabled: root.micActive
        onPeakChanged: root._heard(2, root._norm(peak))
    }

    // Timer (frame): the meters' 30 fps ballistics while audio plays, until they settle
    Timer {
        // The 30 fps ballistics tick (NOT a FrameAnimation: that fires at
        // the display's full refresh rate — 160 Hz here — and the decay
        // math neither needs nor deserves that).
        interval: 33
        repeat: true
        running: (root.outActive || root.micActive) && !root._settled

        onTriggered: {
            const now = [
                root._norm(root._outPeak(0)),
                root._norm(root._outPeak(1)),
                root._norm(micMon.peak)
            ];
            const target = now.map((v, i) => Math.max(v, root._pending[i]));
            root._pending = [0, 0, 0];
            Ballistics.advance(target, root._level, root._cap, root._hold, interval / 1000);
            root._publish();
            root._settled = Ballistics.settled(now, root._level, root._cap);
        }
    }
}
