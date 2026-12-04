/* TouchRenderer - draws one on-screen control on an Android Canvas: the touch controls kit's look (SMO Android Port,
 * GPL-3.0-or-later), with the symbols of this game's own button prompts added.
 *
 * The look (from the kit): a dark fill (7% grey) at the player's opacity, a white outline and a white icon, strokes 0.15
 * of the radius wide with round ends; the outline and icon twice as opaque as the fill. Pressed: white fill, dark ink.
 * Shapes: circles; rounded tabs for the bumpers (LB RB) and tabs with a rounder outer corner for the triggers (LT RT).
 *
 * Icons, by number (units: the control's radius is 1, y down):
 *   20-23  face buttons as the game's prompts draw them: a diamond of four dots, the pressed position filled
 *          (20 south, 21 east, 22 west, 23 north) - the game shows face buttons by position, not by letter
 *   24-27  LT RT LB RB (letters)
 *   28     Start (three lines)        29  Back (two overlapping squares)
 *   30     a stick's knob (a plain inner ring)
 * Adapted from the touch controls kit's TouchRenderer, 2026-12. */
package port.touch;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;

public final class TouchRenderer {
    /* Letter strokes: x0 y0 x1 y1 in a control of radius 1 (y down), then each letter's first stroke and count. */
    static final float[][] STROKES = {
        {-0.2f, -0.42f, -0.2f, 0.42f}, {-0.2f, 0.42f, 0.26f, 0.42f},                                                       /* L */
        {-0.24f, -0.42f, -0.24f, 0.42f}, {-0.24f, -0.42f, 0.1f, -0.42f}, {0.1f, -0.42f, 0.26f, -0.28f}, {0.26f, -0.28f, 0.26f, -0.12f},
        {0.26f, -0.12f, 0.1f, 0.0f}, {0.1f, 0.0f, -0.24f, 0.0f}, {0.02f, 0.0f, 0.28f, 0.42f},                             /* R */
        {-0.28f, -0.42f, 0.28f, -0.42f}, {0.0f, -0.42f, 0.0f, 0.42f},                                                       /* T */
        {-0.24f, -0.42f, -0.24f, 0.42f}, {-0.24f, -0.42f, 0.1f, -0.42f}, {0.1f, -0.42f, 0.24f, -0.3f}, {0.24f, -0.3f, 0.24f, -0.12f},
        {0.24f, -0.12f, 0.1f, 0.0f}, {-0.24f, 0.0f, 0.12f, 0.0f}, {0.12f, 0.0f, 0.28f, 0.13f}, {0.28f, 0.13f, 0.28f, 0.29f},
        {0.28f, 0.29f, 0.12f, 0.42f}, {0.12f, 0.42f, -0.24f, 0.42f},                                                       /* B */
    };
    static final int[][] LETTER = {{0, 2}, {2, 7}, {9, 2}, {11, 10}};   /* L R T B */
    static final int L_L = 0, L_R = 1, L_T = 2, L_B = 3;

    static final int FILL = 0x12, INK_PRESSED = 0x1A, BASE_GREY = 0xBF;
    static final float STROKE = 0.15f;

    final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG), ink = new Paint(Paint.ANTI_ALIAS_FLAG), inkFill = new Paint(Paint.ANTI_ALIAS_FLAG);
    final Path path = new Path();
    final RectF rect = new RectF();

    public TouchRenderer() {
        fill.setStyle(Paint.Style.FILL);
        ink.setStyle(Paint.Style.STROKE);
        ink.setStrokeCap(Paint.Cap.ROUND);
        ink.setStrokeJoin(Paint.Join.ROUND);
        inkFill.setStyle(Paint.Style.FILL);
    }

    static int alpha(float a) { return Math.max(0, Math.min(255, Math.round(a * 255))); }
    static int grey(int a, int g) { return (a << 24) | (g << 16) | (g << 8) | g; }

    /* A control with icon `icon` at (cx, cy), radius R pixels, opacity op (0..1). */
    public void button(Canvas c, int icon, float cx, float cy, float R, float op, boolean pressed) {
        float io = Math.min(1f, op * 2f);
        int inkCol = pressed ? grey(alpha(io), INK_PRESSED) : grey(alpha(io), 0xFF);
        body(icon, cx, cy, R);
        fill.setColor(pressed ? grey(alpha(Math.min(1f, op * 1.6f)), 0xFF) : grey(alpha(op), FILL));
        c.drawPath(path, fill);
        ink.setStrokeWidth(STROKE * R);
        ink.setColor(inkCol);
        c.drawPath(path, ink);
        inkFill.setColor(inkCol);
        icon(c, icon, cx, cy, R);
    }

    /* A d-pad: a cross of four arms with an arrow in each, centre (cx, cy), arm reach R; held = 1 up 2 down 3 left
     * 4 right (0 none) shows that arm pressed (white fill, dark arrow), like a pressed button. */
    final Path arm = new Path();
    public void dpad(Canvas c, float cx, float cy, float R, float op, int held) {
        float a = 0.34f * R, rad = 0.12f * R;
        path.reset();
        rect.set(cx - R, cy - a, cx + R, cy + a);
        path.addRoundRect(rect, rad, rad, Path.Direction.CW);
        arm.reset();
        rect.set(cx - a, cy - R, cx + a, cy + R);
        arm.addRoundRect(rect, rad, rad, Path.Direction.CW);
        path.op(arm, Path.Op.UNION);
        fill.setColor(grey(alpha(op), FILL));
        c.drawPath(path, fill);
        float io = Math.min(1f, op * 2f);
        if (held > 0) {                                             /* the held arm, clipped out of the cross */
            int s = c.save();
            if (held == 1) c.clipRect(cx - a, cy - R, cx + a, cy - a);
            else if (held == 2) c.clipRect(cx - a, cy + a, cx + a, cy + R);
            else if (held == 3) c.clipRect(cx - R, cy - a, cx - a, cy + a);
            else c.clipRect(cx + a, cy - a, cx + R, cy + a);
            fill.setColor(grey(alpha(Math.min(1f, op * 1.6f)), 0xFF));
            c.drawPath(path, fill);
            c.restoreToCount(s);
        }
        ink.setStrokeWidth(0.09f * R);
        ink.setColor(grey(alpha(io), 0xFF));
        c.drawPath(path, ink);
        float d = 0.64f * R, t = 0.17f * R;                         /* arrows: tip outward */
        float[][] dir = {{0, -1}, {0, 1}, {-1, 0}, {1, 0}};
        for (int i = 0; i < 4; i++) {
            float ux = dir[i][0], uy = dir[i][1], px = cx + ux * d, py = cy + uy * d;
            arm.reset();
            arm.moveTo(px + ux * t, py + uy * t);
            arm.lineTo(px - ux * t * 0.6f - uy * t, py - uy * t * 0.6f + ux * t);
            arm.lineTo(px - ux * t * 0.6f + uy * t, py - uy * t * 0.6f - ux * t);
            arm.close();
            inkFill.setColor(held == i + 1 ? grey(alpha(io), INK_PRESSED) : grey(alpha(io), 0xFF));
            c.drawPath(arm, inkFill);
        }
    }

    /* A thin ring: a stick's base or the on/off ring. */
    public void ring(Canvas c, float cx, float cy, float R, float op, int greyLevel) {
        ink.setStrokeWidth(0.12f * R);
        ink.setColor(grey(alpha(op), greyLevel));
        c.drawCircle(cx, cy, 0.94f * R, ink);
    }

    /* A thin line (the split between the two players' halves). */
    public void line(Canvas c, float x0, float y0, float x1, float y1, float width, float op) {
        ink.setStrokeWidth(width);
        ink.setColor(grey(alpha(op), BASE_GREY));
        c.drawLine(x0, y0, x1, y1, ink);
    }

    void body(int g, float cx, float cy, float R) {
        path.reset();
        switch (g) {
            case 26: case 27: rbox(cx, cy, R, 0.9f, 0.62f, 0.22f, 0.22f, 0.22f, 0.22f); break;     /* LB RB */
            case 24: rbox(cx, cy, R, 0.9f, 0.62f, 0.55f, 0.18f, 0.18f, 0.18f); break;              /* LT: round top left */
            case 25: rbox(cx, cy, R, 0.9f, 0.62f, 0.18f, 0.55f, 0.18f, 0.18f); break;              /* RT: round top right */
            default: path.addCircle(cx, cy, 0.86f * R, Path.Direction.CW);
        }
    }

    void rbox(float cx, float cy, float R, float hx, float hy, float tl, float tr, float bl, float br) {
        rect.set(cx - hx * R, cy - hy * R, cx + hx * R, cy + hy * R);
        path.addRoundRect(rect, new float[]{tl * R, tl * R, tr * R, tr * R, br * R, br * R, bl * R, bl * R}, Path.Direction.CW);
    }

    void icon(Canvas c, int g, float cx, float cy, float R) {
        if (g >= 20 && g <= 23) diamond(c, g - 20, cx, cy, R);
        else if (g >= 24 && g <= 27) {
            letter(c, g == 24 || g == 26 ? L_L : L_R, cx - 0.27f * R, cy, R, 0.75f);
            letter(c, g <= 25 ? L_T : L_B, cx + 0.29f * R, cy, R, 0.75f);
        } else if (g == 28) {                                       /* Start: three lines */
            for (int i = -1; i <= 1; i++) c.drawLine(cx - 0.36f * R, cy + i * 0.26f * R, cx + 0.36f * R, cy + i * 0.26f * R, ink);
        } else if (g == 29) {                                       /* Back: two overlapping squares */
            float s = 0.26f * R;
            c.drawRect(cx - 0.36f * R, cy - 0.36f * R, cx - 0.36f * R + 2 * s, cy - 0.36f * R + 2 * s, ink);
            c.drawRect(cx + 0.36f * R - 2 * s, cy + 0.36f * R - 2 * s, cx + 0.36f * R, cy + 0.36f * R, ink);
        } else if (g == 30) c.drawCircle(cx, cy, 0.56f * R, ink);
    }

    /* The game's face-button prompt: four dots in a diamond (south, east, west, north), the one at `which` filled. */
    void diamond(Canvas c, int which, float cx, float cy, float R) {
        float d = 0.38f * R, r = 0.15f * R;
        float[][] at = {{0, d}, {d, 0}, {-d, 0}, {0, -d}};
        float w = ink.getStrokeWidth();
        ink.setStrokeWidth(0.08f * R);
        for (int i = 0; i < 4; i++) {
            if (i == which) c.drawCircle(cx + at[i][0], cy + at[i][1], r * 1.25f, inkFill);
            else c.drawCircle(cx + at[i][0], cy + at[i][1], r, ink);
        }
        ink.setStrokeWidth(w);
    }

    void letter(Canvas c, int k, float ox, float oy, float R, float sc) {
        for (int j = 0; j < LETTER[k][1]; j++) {
            float[] s = STROKES[LETTER[k][0] + j];
            c.drawLine(ox + s[0] * sc * R, oy + s[1] * sc * R, ox + s[2] * sc * R, oy + s[3] * sc * R, ink);
        }
    }
}
