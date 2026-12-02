/* LauncherActivity - Party Port's launcher. Original code, GPL-3.0-or-later. Built on KitActivity (the user's launcher
 * UI kit, GPL-3.0-or-later); structure after the Buckshot Roulette port's launcher (same author). Design: docs/LAUNCHER.md.
 *
 * The app contains no part of Machine Party. The player copies their own "Machine Party.pck" from their Steam folder to
 * the phone and picks it here; Converter checks it and converts it into game.pck in the app's folder, on a background
 * thread, while the Game page shows its progress in place of the Play button. Play then starts the engine on game.pck
 * (assets/_cl_: --main-pack). Settings live in <external files>/config/graphics.ini and controls.ini, the files the
 * game side reads (src/core/settings.gd, android/java/port/touch/TouchPad.java), so both sides always agree.
 *
 * The engine activity (com.godot.game.GodotApp) runs in its own ":game" process (engine patch 0016): leaving the game
 * ends that process and the launcher stays. */
package port.launcher;

import android.app.AlertDialog;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.nio.charset.StandardCharsets;

import port.touch.Ini;

public class LauncherActivity extends KitActivity {
    static final int REQ_GAME_FILE = 1;
    static final String GAME_ACTIVITY = "com.godot.game.GodotApp";
    static final String STEAM_URL = "https://store.steampowered.com/app/4108000/";

    File root, config, gamePck, statusFile;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private TextView progPhase, progDetail;
    private ProgressBar progBar;

    @Override protected void onCreate(android.os.Bundle b) {
        root = getExternalFilesDir(null);                  /* before super.onCreate: it draws the first page */
        config = new File(root, "config");
        config.mkdirs();
        gamePck = new File(root, "game.pck");
        statusFile = new File(root, "convert_status.json");
        super.onCreate(b);
    }

    @Override protected String title() { return "Party Port"; }
    @Override protected String subtitle() { return "Play your own copy of Machine Party · " + appVersion(); }
    @Override protected String[] tabs() { return new String[]{"Game", "Graphics", "Controls", "About"}; }
    @Override protected void buildPage(int t) {
        switch (t) {
            case 0: gamePage(); break;
            case 1: graphicsPage(); break;
            case 2: controlsPage(); break;
            default: aboutPage(); break;
        }
    }

    Ini graphics() { return new Ini(new File(config, "graphics.ini")); }
    Ini controls() { return new Ini(new File(config, "controls.ini")); }

    /* ------------------------------------------------------------ setup state */
    JSONObject status() {
        try (FileInputStream in = new FileInputStream(statusFile)) {
            return new JSONObject(new String(readAll(in), StandardCharsets.UTF_8));
        } catch (Exception e) { return null; }
    }

    boolean gameReady() {
        JSONObject s = status();
        return gamePck.exists() && s != null && "done".equals(s.optString("state"));
    }

    static boolean converting() { Converter c = Converter.current; return c != null && "running".equals(c.state); }

    /* Whether the converted game carries this app version's scripts (Converter.payloadHash). */
    boolean scriptsCurrent() {
        JSONObject s = status();
        return s != null && Converter.payloadHash(this).equals(s.optString("payload"));
    }

    @Override protected void onResume() {
        super.onResume();
        /* After an app update: give the converted game the new scripts first (no game file needed). */
        if (!converting() && gameReady() && !scriptsCurrent()) {
            Converter.refresh(this, gamePck, statusFile);
            show(0);
        }
        ui.removeCallbacks(tick);
        if (converting()) ui.post(tick);
    }

    @Override protected void onPause() {
        super.onPause();
        ui.removeCallbacks(tick);
    }

    /* While setup runs: refresh the progress views four times a second, redraw the page when it ends. */
    private final Runnable tick = new Runnable() {
        @Override public void run() {
            Converter c = Converter.current;
            if (c == null) return;
            if (!"running".equals(c.state)) {
                getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                if ("done".equals(c.state)) toast("The game is ready.");
                show(tab);
                return;
            }
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            if (progBar != null && progBar.isAttachedToWindow()) {
                progPhase.setText(c.phase);
                progDetail.setText(c.detail);
                progBar.setProgress(Math.round(c.fraction * 1000));
            }
            ui.postDelayed(this, 250);
        }
    };

    /* ------------------------------------------------------------ Game */
    void gamePage() {
        boolean busy = converting();
        boolean ready = !busy && gameReady();
        JSONObject s = status();
        LinearLayout card = card();
        card.addView(text("Machine Party", 20, TEXT, true));
        card.addView(text("Local party games for 1 to 4 players: touch controls and controllers.", 13, DIM, false));
        card.addView(space(12));
        card.addView(statusLine("Game", busy ? "setting up..." : ready ? "ready" : "not set up yet", ready ? OK : busy ? ACCENT2 : WARN));
        card.addView(space(16));
        if (busy) {
            /* The progress takes the Play button's place until the game is ready. */
            Converter c = Converter.current;
            progPhase = text(c.phase, 15, TEXT, true);
            card.addView(progPhase);
            progBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
            progBar.setMax(1000);
            progBar.setProgress(Math.round(c.fraction * 1000));
            progBar.setProgressTintList(ColorStateList.valueOf(ACCENT2));
            progBar.setProgressBackgroundTintList(ColorStateList.valueOf(CARD2));
            card.addView(progBar, fullWidth(20));
            progDetail = text(c.detail, 12, DIM, false);
            card.addView(progDetail);
            card.addView(text("Keep the app open. Everything stays on this phone.", 12, DIM, false));
            content.addView(card);
            ui.removeCallbacks(tick);
            ui.post(tick);
            return;
        }
        Button play = button(ready ? "▶  Play" : "Set up the game first", ready ? ACCENT : CARD2);
        play.setTextSize(18);
        play.setEnabled(ready);
        play.setOnClickListener(v -> startActivity(new Intent().setClassName(this, GAME_ACTIVITY)));
        card.addView(play, fullWidth(56));
        content.addView(card);

        if (s != null && "error".equals(s.optString("state"))) {
            LinearLayout err = card();
            err.addView(header("Last setup failed"));
            err.addView(warning(s.optString("message")));
            content.addView(err);
        }

        LinearLayout imp = card();
        imp.addView(header("Your game file"));
        imp.addView(text("You need your own copy of Machine Party from Steam. On your PC, open the game's folder (Steam: "
                + "right-click the game > Manage > Browse local files), go into \"Machine Party_Windows\", copy "
                + "\"Machine Party.pck\" to this phone, then pick it here. The app checks it and converts it for the "
                + "phone. Nothing is uploaded anywhere.", 13, DIM, false));
        imp.addView(space(8));
        Button pick = button(ready ? "Set up again from a game file…" : "Pick Machine Party.pck…", ready ? CARD2 : ACCENT2);
        pick.setOnClickListener(v -> {
            Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
            startActivityForResult(i, REQ_GAME_FILE);
        });
        imp.addView(pick, fullWidth(48));
        imp.addView(space(6));
        imp.addView(text("Needs about 0.8 GB free while setting up, 0.7 GB afterwards. The picked file is only read; you "
                + "can delete it afterwards.", 11, DIM, false));
        imp.addView(space(8));
        Button buy = button("Get Machine Party on Steam", CARD2);
        buy.setOnClickListener(v -> openSteam());
        imp.addView(buy, fullWidth(44));
        content.addView(imp);

        LinearLayout mp = card();
        mp.addView(header("Multiplayer"));
        mp.addView(text("Local multiplayer: up to 4 players on this device, with touch controls and controllers (see "
                + "Controls). Online play through Steam is not available in this app.", 13, DIM, false));
        content.addView(mp);
    }

    void openSteam() {
        try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(STEAM_URL))); }
        catch (Exception e) { toast(STEAM_URL); }
    }

    @Override protected void onActivityResult(int req, int res, Intent data) {
        super.onActivityResult(req, res, data);
        if (req != REQ_GAME_FILE || res != RESULT_OK || data == null || data.getData() == null) return;
        statusFile.delete();
        Converter.start(this, data.getData(), gamePck, statusFile);
        show(0);
    }

    /* ------------------------------------------------------------ Graphics (src/core/settings.gd, src/render/render_settings.gd)
     * The preset sets every value; each single setting below can override it ("" = as the preset). Picking a preset
     * clears the overrides, so the preset is what you get. */
    static final String[] OVERRIDE_KEYS = {"shadow_distance", "omni_shadows", "shadow_softness", "render_scale",
            "min_render_scale", "fps_cap", "shadow_refresh", "lod_threshold", "lod_bias_cap"};
    static final String P = "Preset";

    void graphicsPage() {
        Ini g = graphics();
        LinearLayout c = card();
        c.addView(header("Graphics preset"));
        String cur = g.get("preset", "auto").toLowerCase(java.util.Locale.ROOT);
        String[] vals = {"auto", "high", "medium", "low"};
        String[] names = {"Auto", "High", "Medium", "Low"};
        LinearLayout seg = new LinearLayout(this);
        seg.setPadding(0, dp(6), 0, 0);
        for (int i = 0; i < vals.length; i++) {
            final String v = vals[i];
            boolean on = v.equals(cur);
            TextView b = text(names[i], 13, on ? android.graphics.Color.WHITE : DIM, true);
            b.setGravity(android.view.Gravity.CENTER);
            b.setPadding(dp(10), dp(8), dp(10), dp(8));
            b.setBackground(round(on ? ACCENT2 : CARD2, 10));
            b.setOnClickListener(x -> {
                g.set("preset", v);
                for (String k : OVERRIDE_KEYS) g.remove(k);
                show(tab);
            });
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -2, 1);
            lp.setMargins(i == 0 ? 0 : dp(4), 0, 0, 0);
            seg.addView(b, lp);
        }
        c.addView(seg);
        c.addView(text(cur.equals("high") ? "High: the PC look. Only for the fastest phones, and not with 4 players."
                : cur.equals("low") ? "Low: shadows only near the camera, hard shadows, simpler distant objects, 30 fps "
                        + "and dynamic resolution. For mid-range and older phones."
                : "Medium: looks practically like the PC; cheaper light shadows, moving shadows every 2nd frame, "
                        + "resolution drops a little only when the phone cannot keep up." + (cur.equals("medium") ? "" : " Auto uses Medium."),
                12, DIM, false));
        content.addView(c);

        LinearLayout p = card();
        p.addView(header("Single settings"));
        p.addView(text("\"Preset\" uses the preset's value. Picking a preset above puts all of these back to \"Preset\".", 12, DIM, false));
        p.addView(choice(g, "shadow_distance", "Shadow distance", new String[]{"", "0", "24", "16", "12"},
                new String[]{P, "All", "24 m", "16 m", "12 m"}, "",
                "Lights keep lighting everywhere; their shadows are drawn only this far from the camera. Never applied in "
                        + "Knife at the Office, where shadows hide players."));
        p.addView(choice(g, "omni_shadows", "Light shadows", new String[]{"", "cube", "paraboloid"},
                new String[]{P, "Exact (PC)", "Fast"}, "",
                "Fast draws each lamp's shadow in 2 passes instead of 6; the difference is hard to see."));
        p.addView(choice(g, "shadow_softness", "Shadow edges", new String[]{"", "0", "1", "2", "3"},
                new String[]{P, "Hard", "1", "2 (PC)", "3"}, "", null));
        p.addView(choice(g, "shadow_refresh", "Moving shadows", new String[]{"", "1", "2", "3", "4"},
                new String[]{P, "Every frame", "2nd", "3rd", "4th"}, "",
                "How often a moving shadow is redrawn. Less often is faster; moving shadows trail a little."));
        p.addView(choice(g, "render_scale", "3D resolution", new String[]{"", "1.00", "0.85", "0.70", "0.50"},
                new String[]{P, "100%", "85%", "70%", "50%"}, "", "Menus and text always stay sharp."));
        p.addView(choice(g, "min_render_scale", "Dynamic resolution down to", new String[]{"", "1.00", "0.75", "0.50"},
                new String[]{P, "Off", "75%", "50%"}, "",
                "When the phone cannot keep up, the 3D resolution drops this far and comes back when there is room."));
        p.addView(choice(g, "lod_bias_cap", "Object detail", new String[]{"", "0", "1"},
                new String[]{P, "As made", "Simpler far away"}, "", null));
        content.addView(p);

        LinearLayout perf = card();
        perf.addView(header("Performance"));
        perf.addView(choice(g, "fps_cap", "Frame rate limit", new String[]{"", "60", "30"}, new String[]{P, "60 fps", "30 fps"}, "",
                "30 fps runs much cooler and saves battery."));
        content.addView(perf);
        content.addView(note("Changes apply the next time the game starts."));
    }

    /* ------------------------------------------------------------ Controls (TouchPad reads controls.ini) */
    boolean tablet() { return getResources().getConfiguration().smallestScreenWidthDp >= 600; }

    void controlsPage() {
        Ini c = controls();
        LinearLayout t = card();
        t.addView(header("Touch controls"));
        t.addView(choice(c, "touch_players", "Touch players", new String[]{"2", "1", "0"},
                new String[]{"2 players", "1 player", "Off"}, tablet() ? "2" : "1",
                "2 players: the screen is split down the middle, one controller per half (best on tablets). 1 player: one "
                        + "controller on the whole screen. Off: every player uses a controller. Everyone else joins with "
                        + "controllers (up to 4 players)."));
        if (!"0".equals(c.get("touch_players", tablet() ? "2" : "1"))) {
            t.addView(choice(c, "touch", "Show touch controls", new String[]{"auto", "on"}, new String[]{"Auto", "Always"}, "auto",
                    "Auto: with one touch player, the controls hide while a controller is used and come back at the next touch."));
            t.addView(slider(c, "touch_opacity", "Opacity", 10, 100, 5, 45, "%", 0.01f, null));
            t.addView(slider(c, "touch_scale", "Size", 60, 160, 5, 100, "%", 0.01f, null));
            t.addView(toggle(c, "haptics", "Vibration", "on", "off", "on", "Short vibrations on button presses and from the game."));
        }
        content.addView(t);

        LinearLayout pad = card();
        pad.addView(header("Controllers"));
        pad.addView(text("Bluetooth and USB controllers work as on the PC: each controller is one player. Connect them "
                + "before or during the game.", 13, DIM, false));
        content.addView(pad);
    }

    /* ------------------------------------------------------------ About */
    void aboutPage() {
        LinearLayout a = card();
        a.addView(header("About"));
        a.addView(text("Party Port lets people who own Machine Party on Steam play their own copy on Android. The app "
                + "contains no part of the game: you provide the game file, and it is converted on this phone. Never "
                + "share or upload converted game data.", 13, TEXT, false));
        a.addView(space(10));
        Button buy = button("Buy Machine Party on Steam", ACCENT2);
        buy.setOnClickListener(v -> openSteam());
        a.addView(buy, fullWidth(48));
        content.addView(a);

        LinearLayout l = card();
        l.addView(header("Not affiliated"));
        l.addView(text("Party Port is an independent fan project. It is not made, endorsed or supported by Mike Klubnika, "
                + "GDeavid, Oro Interactive or Valve. Machine Party is their work and trademark. The app never connects "
                + "to Steam or the game's online services.", 13, DIM, false));
        content.addView(l);

        LinearLayout lic = card();
        lic.addView(header("License"));
        lic.addView(text("The app's own code is free software under the GNU General Public License v3.0 or later. The "
                + "license covers only this project's code, not Machine Party. Built with the Godot Engine (MIT license).",
                13, DIM, false));
        content.addView(lic);

        LinearLayout rep = card();
        rep.addView(header("Report a problem"));
        rep.addView(text("Saves the game's logs, your settings and your phone's model into one zip file in Downloads, "
                + "then opens the share menu so you can send it with your report. It contains no game files.", 13, DIM, false));
        rep.addView(space(10));
        Button export = button("Export logs", CARD2);
        export.setOnClickListener(v -> { toast("Collecting the logs..."); LogExport.run(this); });
        rep.addView(export, fullWidth(48));
        content.addView(rep);

        /* The settings are the ini files in config/ (a missing file or key means the default), so resetting deletes
         * them. The converted game stays. */
        LinearLayout r = card();
        r.addView(header("Reset settings"));
        r.addView(text("Puts every setting back to its default: graphics and controls. The game itself stays set up.", 13, DIM, false));
        r.addView(space(10));
        Button reset = button("Reset all settings", CARD2);
        reset.setOnClickListener(v -> new AlertDialog.Builder(this)
                .setTitle("Reset all settings?")
                .setMessage("Every setting goes back to its default. This cannot be undone.")
                .setNegativeButton("Cancel", null)
                .setPositiveButton("Reset", (d, w) -> {
                    for (String f : new String[]{"graphics.ini", "controls.ini"}) new File(config, f).delete();
                    toast("All settings are back to their defaults.");
                    show(tab);
                })
                .show());
        r.addView(reset, fullWidth(48));
        content.addView(r);
    }
}
