/* TouchPad - original code, GPL-3.0-or-later (look and touch rules from the touch controls kit, SMO Android Port,
 * GPL-3.0-or-later; structure after the Buckshot Roulette port's TouchPad).
 *
 * On-screen controllers over the game, sent to Godot as joypads, so the game's own per-controller local co-op treats a
 * touch player exactly like a real controller (docs/INPUT.md). Touch player 1 is Godot joypad 14, touch player 2 is 15;
 * real controllers count up from 0.
 *
 * Modes (controls.ini touch_players, chosen in the launcher; default 1 on phones, 2 on tablets):
 *   2            two players share the device: the screen is split down the middle, each half is one controller with a
 *                floating stick (a finger landing on the left part of the half) and its buttons on the right part.
 *   1            one touch player, the whole screen; other players join with controllers.
 *   0            no touch controllers: every player uses a controller.
 * Only the controls the current screen uses are shown and pressable: PortInput (src/input/port_input.gd) calls
 * setControls() with the set for each minigame / menu. Face buttons show the game's own prompt symbol (a diamond of four
 * dots, the button's position filled), so a prompt on screen always matches a button.
 *
 * controls.ini (<external files>/config/, read at start and again when it changes, about once a second):
 *   touch = auto | on | off       auto: with one touch player, the controls hide while a real controller is used
 *   touch_players = 0 | 1 | 2     touch_opacity = 0.1..1 (0.45)   touch_scale = 0.6..1.6 (1.0)   haptics = on | off
 *   dpad = on | off               a d-pad above the stick (Godot's d-pad buttons), shown wherever the stick is
 * The small ring at the top centre hides the controls for this session (touches then do nothing).
 *
 * GodotApp (engine patch 0015) calls attach() in onCreate, connect() once Godot's main loop runs, and controllerUsed()
 * when a real controller sends input. Touches arrive on the UI thread; button and axis changes go to Godot's render
 * thread (GodotLib), as Godot's own input handler does. */
package port.touch;

import android.app.Activity;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.os.Build;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.util.Log;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;

import org.godotengine.godot.Godot;
import org.godotengine.godot.GodotLib;

import java.io.File;
import java.io.FileOutputStream;

public final class TouchPad extends View {
    static final String TAG = "PortTouch";
    static final int[] PAD = {14, 15};

    /* Control bits, shared with PortInput. */
    public static final int MOVE = 1, SOUTH = 2, EAST = 4, WEST = 8, NORTH = 16, LT = 32, RT = 64, LB = 128, RB = 256,
            START = 512, BACK = 1024;
    /* The buttons: their control bit, what they press in Godot (>= 0 a joypad button, < 0 a trigger axis -1-axis), icon. */
    static final int NB = 10;
    static final int[] BIT = {SOUTH, EAST, WEST, NORTH, LT, RT, LB, RB, START, BACK};
    static final int[] JOY = {0, 1, 2, 3, -1 - 4, -1 - 5, 9, 10, 6, 4};   /* A B X Y, axis 4 / 5, LB RB, Start, Back */
    static final int[] ICON = {20, 21, 22, 23, 24, 25, 26, 27, 28, 29};
    static final int B_S = 0, B_E = 1, B_W = 2, B_N = 3;
    /* The d-pad (shown with the stick, above it): directions 1 up 2 down 3 left 4 right, sent as Godot's d-pad buttons
     * (11-14), which the game maps to the same up/down/left/right actions as the stick. Held directions use bits
     * DPAD_BIT.. of the pad's button mask. */
    static final int DPAD_BIT = NB;
    static final int[] DPAD_JOY = {11, 12, 13, 14};

    static volatile TouchPad instance;
    static volatile int controls = MOVE | SOUTH | EAST | START;

    final Activity activity;
    final TouchRenderer draw = new TouchRenderer();
    final Ini ini;
    volatile Godot godot;
    Vibrator vibrator;

    /* settings */
    int touchMode;                                 /* 0 auto, 1 on, 2 off */
    int players = 2;
    float opacity = 0.45f, scale = 1f;
    boolean haptics = true;
    boolean dpad = true;                           /* controls.ini dpad = on | off */
    boolean snapshots;                            /* debug_snapshot = on: draw to <files>/touch_<controls>.png on each change */
    long iniTime = -1, iniCheckedAt;
    boolean hiddenByRing, hiddenByController;
    int connected;                                 /* pads announced to Godot */

    /* layout, pixels: per pad its half of the screen, buttons and the stick's resting place */
    final float[] left = new float[2], width = new float[2];
    final float[][] bx = new float[2][NB], by = new float[2][NB], br = new float[2][NB];
    final float[] sx = new float[2], sy = new float[2], sr = new float[2];
    final float[] dpX = new float[2], dpY = new float[2], dpR = new float[2];   /* the d-pad's centre and radius */
    float W = 1, H = 1;

    /* fingers: kind 1 stick, 3 button, 4 the ring, 5 ignored, 6 d-pad (button = direction 0..4) */
    static final class Finger { int id, kind, pad, button; float x0, y0, x, y; }
    final Finger[] fingers = new Finger[10];
    final int[] sentButtons = new int[2];
    final float[][] sentAxes = new float[2][4];    /* left x, left y, LT, RT */

    /* ------------------------------------------------------------ set up */

    /* Puts the controls over the game unless touch_players = 0; returns null then. */
    /* Our own on-screen boxes over the game (chat, mic: src/net/chat.gd, voice.gd), as fractions of the screen
     * [left, top, right, bottom, ...]: a finger that lands in one goes to the game instead of the pads, and the box
     * handles it. Set from GDScript through JavaClassWrapper. (After the Buckshot port's TouchPad.setPassRects.) */
    static volatile float[] passRects = new float[0];
    public static void setPassRects(float[] rects) { passRects = rects != null ? rects : new float[0]; }

    static boolean inPassRect(float fx, float fy) {
        float[] r = passRects;
        for (int i = 0; i + 3 < r.length; i += 4)
            if (fx >= r[i] && fy >= r[i + 1] && fx <= r[i + 2] && fy <= r[i + 3]) return true;
        return false;
    }

    public static TouchPad attach(Activity a) {
        port.net.NetLock.init(a);   /* the game activity's context for the multiplayer Wi-Fi locks (see NetLock) */
        port.net.MicRoute.init(a);  /* and for picking the voice chat microphone (see MicRoute) */
        port.perf.DeviceStats.init(a);  /* and for the performance overlay's temperature readings (see DeviceStats) */
        File f = new File(new File(a.getExternalFilesDir(null), "config"), "controls.ini");
        TouchPad p = new TouchPad(a, f);
        if (p.players == 0) return null;
        a.addContentView(p, new ViewGroup.LayoutParams(-1, -1));
        instance = p;
        return p;
    }

    TouchPad(Activity a, File controlsIni) {
        super(a);
        activity = a;
        for (int i = 0; i < fingers.length; i++) fingers[i] = new Finger();
        ini = new Ini(controlsIni);
        vibrator = (Vibrator) a.getSystemService(Context.VIBRATOR_SERVICE);
        reload();
    }

    /* Godot is running: announce the touch players' joypads. */
    public void connect(Godot g) {
        godot = g;
        post(this::syncConnections);
    }

    void syncConnections() {
        Godot g = godot;
        if (g == null) return;
        final int want = players, had = connected;
        connected = want;
        if (want == had) return;
        g.runOnRenderThread(() -> {
            for (int i = 0; i < 2; i++) {
                boolean on = i < want, was = i < had;
                if (on != was) GodotLib.joyconnectionchanged(PAD[i], on, "Touch player " + (i + 1));
            }
        });
        Log.i(TAG, "touch players: " + want);
    }

    /* ------------------------------------------------------------ called from the game (PortInput, JavaClassWrapper) */

    /* The controls the current screen uses (bits above). */
    public static void setControls(int c) {
        controls = c;
        TouchPad p = instance;
        if (p != null) p.post(p::controlsChanged);
    }

    /* The game vibrates touch player `pad` (0 or 1): strength 0..1 (0 stops), for ms milliseconds. */
    public static void vibrate(int pad, float strength, int ms) {
        TouchPad p = instance;
        if (p == null || !p.haptics || p.vibrator == null || !p.vibrator.hasVibrator()) return;
        try {
            if (strength <= 0.01f) { p.vibrator.cancel(); return; }
            int amp = Math.max(1, Math.min(255, Math.round(strength * 255)));
            int len = Math.max(10, Math.min(2000, ms));
            if (Build.VERSION.SDK_INT >= 26) p.vibrator.vibrate(VibrationEffect.createOneShot(len, amp));
            else p.vibrator.vibrate(len);
        } catch (Exception e) {
            Log.w(TAG, "vibrate: " + e);
        }
    }

    void controlsChanged() {
        int c = controls;
        for (Finger f : fingers) if (f.kind == 3 && (BIT[f.button] & c) == 0) f.kind = 5;   /* its button went away */
        if ((c & MOVE) == 0) for (Finger f : fingers) if (f.kind == 1 || f.kind == 6) f.kind = 5;
        update();
        Log.i(TAG, "controls " + c);
        if (snapshots) snapshot(c);
    }

    /* Debug (developer tests): the controls as drawn, over grey, to a PNG in the app's external files folder. */
    void snapshot(int c) {
        if (getWidth() <= 0 || getHeight() <= 0) return;
        try {
            Bitmap bm = Bitmap.createBitmap(getWidth(), getHeight(), Bitmap.Config.ARGB_8888);
            Canvas cv = new Canvas(bm);
            cv.drawColor(0xFF404850);
            draw(cv);
            File out = new File(activity.getExternalFilesDir(null), "touch_" + c + ".png");
            try (FileOutputStream o = new FileOutputStream(out)) { bm.compress(Bitmap.CompressFormat.PNG, 100, o); }
            bm.recycle();
        } catch (Exception e) {
            Log.w(TAG, "snapshot: " + e);
        }
    }

    /* ------------------------------------------------------------ settings */
    void reload() {
        String t = ini.get("touch", "auto");
        touchMode = "off".equalsIgnoreCase(t) ? 2 : "on".equalsIgnoreCase(t) ? 1 : 0;
        /* Default: one touch player on a phone (sharing one is cramped), two on a tablet; the launcher sets it. */
        String def = activity.getResources().getConfiguration().smallestScreenWidthDp >= 600 ? "2" : "1";
        players = (int) clamp(num(ini.get("touch_players", def), Float.parseFloat(def)), 0, 2);
        if (touchMode == 2) players = 0;
        opacity = clamp(num(ini.get("touch_opacity", "0.45"), 0.45f), 0.1f, 1f);
        scale = clamp(num(ini.get("touch_scale", "1.0"), 1f), 0.6f, 1.6f);
        haptics = !"off".equalsIgnoreCase(ini.get("haptics", "on"));
        dpad = !"off".equalsIgnoreCase(ini.get("dpad", "on"));
        snapshots = "on".equalsIgnoreCase(ini.get("debug_snapshot", "off"));
        iniTime = ini.file.lastModified();
        layout();
        syncConnections();
        invalidate();
    }
    void reloadIfChanged() {
        long now = System.currentTimeMillis();
        if (now - iniCheckedAt < 1000) return;
        iniCheckedAt = now;
        if (ini.file.lastModified() != iniTime) reload();
    }

    /* A real controller sent input: with one touch player and touch = auto, the controls step aside until the next touch.
     * With two touch players they stay (the other players may be on controllers). */
    public void controllerUsed() {
        if (players == 1 && touchMode == 0 && !hiddenByController) {
            hiddenByController = true;
            post(() -> { release(); invalidate(); });
        }
    }
    public static boolean isController(int source) {
        return (source & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD
                || (source & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK;
    }

    boolean shown() { return players > 0 && !hiddenByRing && !hiddenByController; }

    /* ------------------------------------------------------------ layout */
    @Override protected void onSizeChanged(int w, int h, int ow, int oh) { W = Math.max(1, w); H = Math.max(1, h); layout(); }

    void layout() {
        boolean two = players == 2;
        for (int p = 0; p < 2; p++) {
            left[p] = two ? p * W / 2 : 0;
            width[p] = two ? W / 2 : W;
            float L = left[p], w = width[p], k = scale * H;
            float r = (two ? 0.062f : 0.068f) * k;                   /* face button radius */
            float fx = L + w - 0.24f * k, fy = H - 0.30f * k, d = 1.55f * r;
            set(p, B_S, fx, fy + d, r); set(p, B_E, fx + d, fy, r); set(p, B_W, fx - d, fy, r); set(p, B_N, fx, fy - d, r);
            float tr = (two ? 0.052f : 0.058f) * k;                  /* triggers and bumpers */
            set(p, 4, L + 0.11f * k, 0.08f * k, tr);                 /* LT */
            set(p, 6, L + 0.11f * k, 0.21f * k, tr);                 /* LB */
            set(p, 5, L + w - 0.11f * k, 0.08f * k, tr);             /* RT */
            set(p, 7, L + w - 0.11f * k, 0.21f * k, tr);             /* RB */
            float sm = 0.042f * k, mid = L + w / 2;
            set(p, 8, mid + (two ? 0.06f : 0.12f) * k, 0.07f * k, sm);  /* Start (keeps clear of the ring at the centre) */
            set(p, 9, mid - (two ? 0.06f : 0.12f) * k, 0.07f * k, sm);  /* Back */
            sx[p] = L + 0.17f * w; sy[p] = H - 0.30f * k; sr[p] = (two ? 0.11f : 0.13f) * k;
            dpR[p] = (two ? 0.095f : 0.105f) * k;                     /* d-pad: above the stick's resting place */
            dpX[p] = sx[p]; dpY[p] = sy[p] - sr[p] - 0.05f * k - dpR[p];
        }
    }

    boolean dpadShown() { return dpad && (controls & MOVE) != 0; }

    /* The d-pad direction under (x, y): the dominant axis, nothing in the small centre (1 up 2 down 3 left 4 right). */
    int dpadDir(int p, float x, float y) {
        float ox = x - dpX[p], oy = y - dpY[p];
        if (ox * ox + oy * oy < (0.22f * dpR[p]) * (0.22f * dpR[p])) return 0;
        if (Math.abs(ox) > Math.abs(oy)) return ox < 0 ? 3 : 4;
        return oy < 0 ? 1 : 2;
    }
    void set(int p, int b, float x, float y, float r) { bx[p][b] = x; by[p][b] = y; br[p][b] = r; }

    float ringX() { return W / 2; }
    float ringY() { return 0.06f * H; }
    float ringR() { return 0.032f * scale * H; }

    int padAt(float x) { return players == 2 && x >= W / 2 ? 1 : 0; }
    int hitButton(int p, float x, float y) {
        int c = controls, best = -1;
        float bd = 1e9f;
        for (int b = 0; b < NB; b++) {
            if ((BIT[b] & c) == 0) continue;
            float dx = x - bx[p][b], dy = y - by[p][b], dd = (float) Math.sqrt(dx * dx + dy * dy);
            if (dd < br[p][b] * 1.25f && dd < bd) { bd = dd; best = b; }
        }
        return best;
    }
    static boolean isFace(int b) { return b >= B_S && b <= B_N; }

    /* ------------------------------------------------------------ touches */
    @Override public boolean onTouchEvent(MotionEvent e) {
        reloadIfChanged();
        if (players == 0) return false;
        int kind = e.getActionMasked(), idx = e.getActionIndex();
        if (kind == MotionEvent.ACTION_DOWN && getWidth() > 0 && getHeight() > 0
                && inPassRect(e.getX() / getWidth(), e.getY() / getHeight())) return false;   /* to the game */
        if (kind == MotionEvent.ACTION_DOWN && hiddenByController) { hiddenByController = false; invalidate(); }
        for (int i = 0; i < e.getPointerCount(); i++) {
            int id = e.getPointerId(i);
            float x = e.getX(i), y = e.getY(i);
            boolean down = !(kind == MotionEvent.ACTION_CANCEL
                    || ((kind == MotionEvent.ACTION_UP || kind == MotionEvent.ACTION_POINTER_UP) && i == idx));
            Finger f = null;
            for (Finger g : fingers) if (g.kind != 0 && g.id == id) f = g;
            if (!down) { if (f != null) f.kind = 0; continue; }
            if (f == null) {                                         /* a new finger */
                for (Finger g : fingers) if (g.kind == 0) { f = g; break; }
                if (f == null) continue;
                f.id = id; f.x0 = f.x = x; f.y0 = f.y = y;
                f.pad = padAt(x);
                float dx = x - ringX(), dy = y - ringY();
                if (Math.sqrt(dx * dx + dy * dy) < ringR() * 1.6f) {
                    f.kind = 4;
                    hiddenByRing = !hiddenByRing;
                    if (hiddenByRing) for (Finger g : fingers) if (g != f && g.kind != 0) g.kind = 5;
                    continue;
                }
                if (!shown()) { f.kind = 5; continue; }
                int b = hitButton(f.pad, x, y);
                float ox = x - dpX[f.pad], oy = y - dpY[f.pad];
                if (b >= 0) { f.kind = 3; f.button = b; }
                else if (dpadShown() && ox * ox + oy * oy < (1.2f * dpR[f.pad]) * (1.2f * dpR[f.pad])) {
                    f.kind = 6; f.button = dpadDir(f.pad, x, y);
                }
                else if ((controls & MOVE) != 0 && x < left[f.pad] + width[f.pad] * 0.55f) {
                    boolean busy = false;                            /* one stick finger per player */
                    for (Finger g : fingers) if (g != f && g.kind == 1 && g.pad == f.pad) busy = true;
                    f.kind = busy ? 5 : 1;
                } else f.kind = 5;
            } else {
                f.x = x; f.y = y;
                if (f.kind == 3 && isFace(f.button)) {               /* rolling the thumb across the face buttons */
                    int b = hitButton(f.pad, x, y);
                    if (isFace(b)) f.button = b;
                } else if (f.kind == 6) f.button = dpadDir(f.pad, x, y);   /* sliding to another direction */
            }
        }
        update();
        return true;
    }

    /* Sends what changed to Godot and redraws. */
    void update() {
        int c = controls;
        for (int p = 0; p < Math.min(players, 2); p++) {
            int buttons = 0;
            float lx = 0, ly = 0;
            for (Finger f : fingers) {
                if (f.pad != p) continue;
                if (f.kind == 3 && (BIT[f.button] & c) != 0) buttons |= 1 << f.button;
                else if (f.kind == 6 && f.button > 0 && dpadShown()) buttons |= 1 << (DPAD_BIT + f.button - 1);
                else if (f.kind == 1) {
                    float dx = (f.x - f.x0) / sr[p], dy = (f.y - f.y0) / sr[p], m = (float) Math.sqrt(dx * dx + dy * dy);
                    if (m > 1) { dx /= m; dy /= m; }
                    lx = dx; ly = dy;                                /* Godot: y down is positive */
                }
            }
            float[] axes = {lx, ly, (buttons >> 4 & 1), (buttons >> 5 & 1)};
            send(p, buttons, axes);
        }
        invalidate();
    }

    void send(int p, int buttons, float[] axes) {
        final int changed = buttons ^ sentButtons[p], now = buttons;
        sentButtons[p] = buttons;
        final float[] a = axes.clone(), was = sentAxes[p].clone();
        System.arraycopy(axes, 0, sentAxes[p], 0, 4);
        Godot g = godot;
        if (g == null) return;
        final int dev = PAD[p];
        g.runOnRenderThread(() -> {
            for (int b = 0; b < NB; b++)
                if ((changed >> b & 1) != 0 && JOY[b] >= 0) GodotLib.joybutton(dev, JOY[b], (now >> b & 1) != 0);
            for (int d = 0; d < 4; d++)
                if ((changed >> (DPAD_BIT + d) & 1) != 0) GodotLib.joybutton(dev, DPAD_JOY[d], (now >> (DPAD_BIT + d) & 1) != 0);
            if (a[0] != was[0]) GodotLib.joyaxis(dev, 0, a[0]);
            if (a[1] != was[1]) GodotLib.joyaxis(dev, 1, a[1]);
            if (a[2] != was[2]) GodotLib.joyaxis(dev, 4, a[2]);
            if (a[3] != was[3]) GodotLib.joyaxis(dev, 5, a[3]);
        });
    }

    void release() {
        for (Finger f : fingers) f.kind = 0;
        update();
    }

    /* ------------------------------------------------------------ drawing */
    @Override protected void onDraw(Canvas cv) {
        if (players == 0) return;
        draw.ring(cv, ringX(), ringY(), ringR(), opacity, hiddenByRing ? 0x73 : 0xE6);
        if (!shown()) return;
        int c = controls;
        if (players == 2) draw.line(cv, W / 2, 0.14f * H, W / 2, H, Math.max(1f, 0.003f * H), opacity * 0.5f);
        for (int p = 0; p < players; p++) {
            int held = 0;
            for (Finger f : fingers) if (f.kind == 3 && f.pad == p) held |= 1 << f.button;
            for (int b = 0; b < NB; b++)
                if ((BIT[b] & c) != 0) draw.button(cv, ICON[b], bx[p][b], by[p][b], br[p][b], opacity, (held >> b & 1) != 0);
            if ((c & MOVE) != 0) {
                float x0 = sx[p], y0 = sy[p], kx = x0, ky = y0;
                boolean active = false;
                for (Finger f : fingers) if (f.kind == 1 && f.pad == p) {
                    x0 = f.x0; y0 = f.y0;
                    float dx = f.x - x0, dy = f.y - y0, m = (float) Math.sqrt(dx * dx + dy * dy);
                    if (m > sr[p]) { dx *= sr[p] / m; dy *= sr[p] / m; }
                    kx = x0 + dx; ky = y0 + dy; active = true;
                }
                draw.ring(cv, x0, y0, sr[p], opacity, TouchRenderer.BASE_GREY);
                draw.button(cv, 30, kx, ky, sr[p] * 0.46f, opacity, active);
            }
            if (dpadShown()) {
                int dir = 0;
                for (Finger f : fingers) if (f.kind == 6 && f.pad == p && f.button > 0) dir = f.button;
                draw.dpad(cv, dpX[p], dpY[p], dpR[p], opacity, dir);
            }
        }
    }

    static float num(String s, float def) { try { return Float.parseFloat(s.trim()); } catch (Exception e) { return def; } }
    static float clamp(float v, float a, float b) { return v < a ? a : v > b ? b : v; }
}
