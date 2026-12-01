//@ pragma UseQApplication
pragma ComponentBehavior: Bound
// vogix desktop shell (v1, quickshell) — the rendering layer over the
// vogix contract: theme.json (colors), desktop.json (layout), current-mode
// (the engine's input mode). Everything here is replaceable by the v2 Rust
// vogix-desktop; the contract files, verbs and unit name are not.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services
import qs.Vogix
import "Background"
import "Bar"
import "Liquid"
import "DevGallery"
import "Idle"
import "Launcher"
import "Notifications"
import "Osd"
import "Polkit"
import "Power"
import qs.Panels

ShellRoot {
    id: root

    // QML singletons are LAZY — they instantiate on first reference. These
    // services must run from startup (the notification server registers on
    // the bus, the idle monitors arm, the lock preflights its PAM check), so
    // reference them eagerly here.
    readonly property list<QtObject> services: [
        Notifs, Audio, Osd, Idle, LockState, Backgrounds, Launcher, Power,
        Battery, Media, SysStat, Weather, Nightlight, StayAwake, Reminders,
        Panels, Brightness, NetworkBackend, Agents, PowerProfile,
    ]

    // The look (VDL2): Liquid draws the frame; classic keeps the bar.
    LazyLoader {
        active: Config.look !== "liquid"
        component: Bar {}
    }

    LazyLoader {
        active: Config.look === "liquid"
        component: LiquidFrame {}
    }

    LazyLoader {
        active: true
        component: DimOverlay {}
    }

    LazyLoader {
        active: Config.background.enable
        component: Wallpaper {}
    }

    LazyLoader {
        active: Config.notifications.enable
        component: Popups {}
    }

    LazyLoader {
        active: Config.osd.enable
        component: OsdWindow {}
    }

    LazyLoader {
        active: Config.polkit.enable
        component: PolkitDialog {}
    }

    LazyLoader {
        active: Config.launcher.enable
        component: LauncherWindow {}
    }

    LazyLoader {
        active: Config.power.enable
        component: PowerMenu {}
    }

    LazyLoader {
        active: true
        component: PanelPopup {}
    }

    LazyLoader {
        active: (Config.idle.screensaver ?? null) !== null
        component: Screensaver {}
    }

    property bool galleryOpen: false

    LazyLoader {
        active: root.galleryOpen
        component: GalleryWindow {
            id: galleryWindow
            open: root.galleryOpen
            onOpenChanged: {
                if (!galleryWindow.open)
                    root.galleryOpen = false;
            }
        }
    }

    // The transport behind the `vogix desktop …` verbs; nothing else may
    // talk to these directly (the verb is the contract, qs the transport).
    IpcHandler {
        target: "theme"

        function reload(): void {
            Theme.reload();
            Config.reload();
            Backgrounds.reload();
        }
    }

    // NOTE: "show" is unusable as an IPC function name — `qs ipc call
    // <target> show` is quickshell's own introspection verb and never
    // reaches the handler. The vogix CLI verbs stay show/hide; only the
    // transport-level names differ.
    IpcHandler {
        target: "bar"

        function unhide(edge: string): string { return BarState.setHidden(edge, false); }
        function hide(edge: string): string { return BarState.setHidden(edge, true); }
        function toggle(edge: string): string { return BarState.toggleEdge(edge); }
        function status(): string { return BarState.statusLine(); }
        function geometry(): string { return BarState.geometry(); }
    }

    IpcHandler {
        target: "notify"

        function dismiss(): void { Notifs.dismissNewest(); }
        // The notification mode's 1, 2 and 3 (decisions/0229).
        function action(which: string): void { Notifs.invokeNewest(["first", "second", "third"].indexOf(which)); }
        function dismissAll(): void { Notifs.dismissAll(); }
        function dndOn(): void { Notifs.setDnd(true); }
        function dndOff(): void { Notifs.setDnd(false); }
        function dndToggle(): string {
            Notifs.setDnd(!Notifs.dnd);
            return Notifs.dnd ? "on" : "off";
        }
        function dndStatus(): string { return Notifs.dnd ? "on" : "off"; }
        function count(): int { return Notifs.popups.length; }
        // Each card's buttons, default action and icon source, as JSON.
        function cards(): string { return Notifs.cards(); }
    }

    IpcHandler {
        target: "shell"

        function restart(): string { return ShellRestart.request(); }
    }

    IpcHandler {
        target: "background"

        function set(path: string): string { return Backgrounds.set(path); }
        function next(): string { return Backgrounds.next(); }
        function clear(): string { return Backgrounds.clear(); }
        function status(): string { return Backgrounds.status(); }
    }

    IpcHandler {
        target: "launcher"

        function open(mode: string, query: string): string { return Launcher.openMode(mode, query); }
        function menu(summon: string): string { return Launcher.openMenu(summon); }
        function select(id: string, prompt: string): string { return Launcher.openSelect(id, prompt, false); }
        function inputText(id: string, prompt: string): string { return Launcher.openSelect(id, prompt, true); }
        function close(): string { return Launcher.close(); }
        function toggle(): string { return Launcher.toggle(); }
        function status(): string { return Launcher.status(); }
    }

    IpcHandler {
        target: "power"

        function open(): string { return Power.show(); }
        function close(): string { return Power.close(); }
        function toggle(): string { return Power.toggle(); }
        function status(): string { return Power.status(); }
    }

    IpcHandler {
        target: "panel"

        function open(name: string): string { return Panels.show(name); }
        function close(): string { return Panels.close(); }
        function toggle(name: string): string { return Panels.toggle(name); }
        function status(): string { return Panels.status(); }
    }

    IpcHandler {
        target: "nightlight"

        function on(): string { return Nightlight.set(true); }
        function off(): string { return Nightlight.set(false); }
        function toggle(): string { return Nightlight.toggle(); }
        function status(): string { return Nightlight.status(); }
    }

    IpcHandler {
        target: "stayawake"

        function on(): string { return StayAwake.set(true); }
        function off(): string { return StayAwake.set(false); }
        function toggle(): string { return StayAwake.toggle(); }
        function status(): string { return StayAwake.status(); }
    }

    IpcHandler {
        target: "reminders"

        function add(text: string, at: real): string { return Reminders.add(text, at); }
        function list(): string { return Reminders.list(); }
        function clear(): string { return Reminders.clear(); }
    }

    IpcHandler {
        target: "custom"

        function refresh(name: string): string { return Custom.refresh(name); }
        function status(name: string): string { return Custom.status(name); }
    }

    IpcHandler {
        target: "keyboard"

        function status(): string { return KbLayout.status() + Fcitx.status(); }
        // What a click on the LANG chip does: "toggle" (fcitx5) or "xkb-next".
        function click(): string { return Fcitx.click(); }
    }

    IpcHandler {
        target: "privacy"

        // What the PRIVACY cell shows: a microphone capture stream and a
        // screen capture session, each on or off.
        function status(): string {
            return "mic:" + (Privacy.micInUse ? "on" : "off")
                + " screencast:" + (Privacy.screencast ? "on" : "off");
        }
    }

    IpcHandler {
        target: "gallery"

        function open(): string {
            root.galleryOpen = true;
            return "open";
        }
        function close(): string {
            root.galleryOpen = false;
            return "closed";
        }
        function status(): string {
            return root.galleryOpen ? "open" : "closed";
        }
    }

    IpcHandler {
        target: "meters"

        // What the HUD samples right now, one word per source: a tap is
        // off, idle (nothing playing) or in an AudioTap state; a VU
        // monitor is off, idle or on; stats lists the running samplers.
        function status(): string {
            return "spectrum:" + Cava.status() + " scope:" + Waveform.status()
                + " vu-out:" + Peaks.outStatus() + " vu-mic:" + Peaks.micStatus()
                + " stats:" + SysStat.status();
        }
    }

    IpcHandler {
        target: "stats"

        // The readings behind the stat cells, one JSON object.
        function status(): string {
            return JSON.stringify(SysStat.readings());
        }
    }

    IpcHandler {
        target: "vu"

        // What the VU cells show, one JSON object.
        function status(): string {
            return JSON.stringify(Peaks.readings());
        }
    }

    IpcHandler {
        target: "osd"

        // value: 0..100 (percent), -1 = no gauge. Named flash, not show —
        // see the bar handler's note.
        function flash(kind: string, value: int, muted: bool, message: string): void {
            Osd.show(kind, value >= 0 ? value / 100.0 : -1, muted, message);
        }
    }
}
