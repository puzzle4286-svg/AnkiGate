// AnkiGate window tracking.
//
// On Wayland only the compositor knows which window is focused and can minimize
// windows, so the AnkiGate gate asks GNOME Shell through this small D-Bus service.
// It never acts on its own: it lists windows, minimizes, shows or maximizes the
// windows the gate names, and shows the gate's progress banner.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import St from 'gi://St';
import Clutter from 'gi://Clutter';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const PATH = '/io/github/puzzle4286svg/AnkiGate';
const IFACE = `<node>
  <interface name="io.github.puzzle4286svg.AnkiGate">
    <method name="GetWindows"><arg type="s" direction="out" name="json"/></method>
    <method name="Minimize"><arg type="at" direction="in" name="ids"/></method>
    <method name="Show">
      <arg type="at" direction="in" name="ids"/>
      <arg type="b" direction="in" name="maximize"/>
      <arg type="b" direction="out" name="shown"/>
    </method>
    <method name="Banner"><arg type="s" direction="in" name="text"/></method>
    <method name="ShowBanner">
      <arg type="s" direction="in" name="text"/>
      <arg type="a{sv}" direction="in" name="options"/>
    </method>
    <method name="BannerStyled">
      <arg type="s" direction="in" name="text"/>
      <arg type="s" direction="in" name="background"/>
      <arg type="s" direction="in" name="color"/>
    </method>
    <signal name="Changed"/>
  </interface>
</node>`;

const TYPES = [Meta.WindowType.NORMAL, Meta.WindowType.DIALOG, Meta.WindowType.MODAL_DIALOG];

function maximizeWindow(w) {
    if (w.is_fullscreen())
        w.unmake_fullscreen();
    const maximized = w.is_maximized
        ? w.is_maximized()
        : w.get_maximized() === Meta.MaximizeFlags.BOTH;
    if (maximized)
        return;
    // GNOME 49+ takes no flags; older versions need them.
    if (w.maximize.length === 0)
        w.maximize();
    else
        w.maximize(Meta.MaximizeFlags.BOTH);
}

const BANNER_MS = 3500;
const MARGIN = 16;
const DEFAULT_BACKGROUND = 'rgba(0, 121, 107, 0.96)';
const DEFAULT_COLOR = 'white';

/**
 * A large one-line message pill near the top of the screen, as on Android, in the
 * colours of AnkiGate's theme. It never takes clicks, so it can't get in the way of
 * answering.
 */
class Banner {
    constructor() {
        this._label = null;
        this._hide = 0;
    }

    /**
     * Shows [text]. [x] and [y] place the banner's centre as fractions of the primary
     * monitor; without them it sits centred near the top.
     */
    show(text, background = DEFAULT_BACKGROUND, color = DEFAULT_COLOR, x = null, y = null) {
        if (!this._label) {
            this._label = new St.Label({
                reactive: false,
                opacity: 0,
            });
            this._label.clutter_text.set_ellipsize(3); // Pango.EllipsizeMode.END
            // Above windows, below nothing that takes input: it never catches clicks.
            Main.uiGroup.add_child(this._label);
        }
        const label = this._label;
        label.style = `background-color: ${background}; color: ${color}; ` +
            'border-radius: 28px; padding: 18px 40px; font-size: 20pt; font-weight: bold; ' +
            'box-shadow: 0 4px 16px rgba(0, 0, 0, 0.35);';
        label.text = text;
        const monitor = Main.layoutManager.primaryMonitor;
        label.set_width(-1);
        const [, natural] = label.get_preferred_width(-1);
        const width = Math.min(natural, monitor.width - 2 * MARGIN);
        label.set_width(width);
        const [, height] = label.get_preferred_height(width);
        // The centre at the fraction, keeping the whole banner on the monitor.
        const place = (fraction, size, length) => {
            const max = length - size - MARGIN;
            if (max < MARGIN)
                return (length - size) / 2;
            return Math.min(Math.max(fraction * length - size / 2, MARGIN), max);
        };
        const left = x === null ? (monitor.width - width) / 2 : place(x, width, monitor.width);
        const top = y === null ? Main.panel.height + 96 : place(y, height, monitor.height);
        label.set_position(Math.round(monitor.x + left), Math.round(monitor.y + top));
        label.remove_all_transitions();
        label.ease({opacity: 255, duration: 150, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        if (this._hide)
            GLib.source_remove(this._hide);
        this._hide = GLib.timeout_add(GLib.PRIORITY_DEFAULT, BANNER_MS, () => {
            this._hide = 0;
            label.ease({opacity: 0, duration: 300, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
            return GLib.SOURCE_REMOVE;
        });
    }

    destroy() {
        if (this._hide)
            GLib.source_remove(this._hide);
        this._label?.destroy();
        this._label = null;
    }
}

class Service {
    constructor() {
        this._dbus = Gio.DBusExportedObject.wrapJSObject(IFACE, this);
        this._dbus.export(Gio.DBus.session, PATH);
        this._ids = [];
        this._pending = 0;
        this._banner = new Banner();
        const changed = () => this._changed();
        this._ids.push([global.display, global.display.connect('notify::focus-window', changed)]);
        this._ids.push([global.display, global.display.connect('window-created', changed)]);
        for (const s of ['minimize', 'unminimize', 'destroy'])
            this._ids.push([global.window_manager, global.window_manager.connect(s, changed)]);
    }

    destroy() {
        for (const [obj, id] of this._ids)
            obj.disconnect(id);
        if (this._pending)
            GLib.source_remove(this._pending);
        this._banner.destroy();
        this._dbus.unexport();
    }

    _changed() {
        if (this._pending)
            return;
        this._pending = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
            this._pending = 0;
            this._dbus.emit_signal('Changed', null);
            return GLib.SOURCE_REMOVE;
        });
    }

    _windows() {
        return global.display.list_all_windows().filter(w => TYPES.includes(w.get_window_type()));
    }

    _byIds(ids) {
        const want = new Set(ids.map(String));
        return this._windows().filter(w => want.has(String(w.get_id())));
    }

    GetWindows() {
        const tracker = Shell.WindowTracker.get_default();
        const focus = global.display.focus_window;
        return JSON.stringify(this._windows().map(w => ({
            id: String(w.get_id()),
            pid: w.get_pid(),
            app: tracker.get_window_app(w)?.get_id() ?? '',
            wmClass: w.get_wm_class() ?? '',
            minimized: w.minimized,
            focused: w === focus,
            title: w.get_title() ?? '',
        })));
    }

    Banner(text) {
        this._banner.show(text);
    }

    ShowBanner(text, options) {
        const get = (key, type) => {
            const v = options[key];
            if (!v)
                return null;
            const value = v.deepUnpack ? v.deepUnpack() : v;
            return typeof value === type ? value : null;
        };
        const ok = v => v !== null && /^(rgba?\([\d.,\s]+\)|[a-z]+)$/.test(v);
        const fraction = v => v !== null && Number.isFinite(v) ? Math.min(Math.max(v, 0), 1) : null;
        const background = get('background', 'string');
        const color = get('color', 'string');
        this._banner.show(text,
            ok(background) ? background : DEFAULT_BACKGROUND,
            ok(color) ? color : DEFAULT_COLOR,
            fraction(get('x', 'number')),
            fraction(get('y', 'number')));
    }

    BannerStyled(text, background, color) {
        // Only colours the gate made itself (rgba(...) or a name) reach the style.
        const ok = v => /^(rgba?\([\d.,\s]+\)|[a-z]+)$/.test(v);
        this._banner.show(text, ok(background) ? background : DEFAULT_BACKGROUND,
            ok(color) ? color : DEFAULT_COLOR);
    }

    Minimize(ids) {
        for (const w of this._byIds(ids))
            w.minimize();
    }

    Show(ids, maximize) {
        const windows = this._byIds(ids);
        const time = global.get_current_time();
        for (const w of windows) {
            if (w.minimized)
                w.unminimize();
        }
        const main = windows.find(w => w.get_window_type() === Meta.WindowType.NORMAL) ?? windows[0];
        if (!main)
            return false;
        main.activate(time);
        if (maximize)
            maximizeWindow(main);
        return true;
    }

}

export default class AnkiGateExtension extends Extension {
    enable() {
        this._service = new Service();
    }

    disable() {
        this._service?.destroy();
        this._service = null;
    }
}
