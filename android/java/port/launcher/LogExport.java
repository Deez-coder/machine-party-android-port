/* LogExport - bundles what is needed to look into a reported problem into one zip and hands it to the player.
 * Original code, GPL-3.0-or-later; from the Buckshot Roulette port (same author).
 *
 * The zip holds: the game's own log files (Godot's file log, user://logs), this app's recent system log (Android only
 * lets an app read its own lines: the launcher's and the game process's), the
 * settings (config/*.ini), the conversion status, and the phone's model, Android version and app version. No game
 * files, no passwords or accounts. It may contain the names shown in local multiplayer.
 * Android's save dialog asks where to put the zip; it is written only there. Nothing is sent anywhere by the app. */
package port.launcher;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

final class LogExport {
    private LogExport() { }

    static final int MAX_FILE = 8 * 1024 * 1024;        /* per file in the zip */
    static final int MAX_TELEMETRY_FILES = 5;           /* the newest performance logs */

    static final int REQ_SAVE = 7;

    /* Asks the player where to save the zip (Android's save dialog); LauncherActivity hands the answer to save(). */
    static void run(Activity a) {
        String name = "PartyPort-logs-" + new SimpleDateFormat("yyyy-MM-dd_HH-mm", Locale.US).format(new Date()) + ".zip";
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/zip").putExtra(Intent.EXTRA_TITLE, name);
        try {
            a.startActivityForResult(i, REQ_SAVE);
        } catch (Exception e) {
            ((KitActivity) a).toast("This phone has no save dialog: " + e.getMessage());
        }
    }

    /* Builds the zip on a background thread straight into the file the player picked. */
    static void save(Activity a, Uri uri) {
        ((KitActivity) a).toast("Collecting the logs...");
        new Thread(() -> {
            try {
                File zip = new File(a.getCacheDir(), "logs.zip");
                build(a, zip);
                try (OutputStream o = a.getContentResolver().openOutputStream(uri); InputStream in = new FileInputStream(zip)) {
                    o.write(KitActivity.readAll(in));
                }
                zip.delete();
                a.runOnUiThread(() -> ((KitActivity) a).toast("Logs saved. Send that file with your report."));
            } catch (Exception e) {
                a.runOnUiThread(() -> ((KitActivity) a).toast("Could not export the logs: " + e.getMessage()));
            }
        }, "log-export").start();
    }

    static void build(Activity a, File out) throws Exception {
        File ext = a.getExternalFilesDir(null);
        try (ZipOutputStream z = new ZipOutputStream(new java.io.FileOutputStream(out))) {
            String info = "app " + ((KitActivity) a).appVersion() + "\n"
                    + "device " + Build.MANUFACTURER + " " + Build.MODEL + " (" + Build.DEVICE + ")\n"
                    + "android " + Build.VERSION.RELEASE + " (SDK " + Build.VERSION.SDK_INT + ")\n"
                    + "abi " + Arrays.toString(Build.SUPPORTED_ABIS) + "\n"
                    + "chip " + (Build.VERSION.SDK_INT >= 31 ? Build.SOC_MANUFACTURER + " " + Build.SOC_MODEL : Build.HARDWARE) + "\n"
                    + "exported " + new Date() + "\n";
            put(z, "info.txt", info.getBytes(StandardCharsets.UTF_8));
            put(z, "logcat.txt", logcat());
            /* Godot's file log: user://logs under the app's private folder (searched, the exact folder depends on the
             * engine's user-folder rules). */
            for (File f : findLogs(a.getFilesDir(), 4)) put(z, "game-log/" + f.getName(), read(f));
            if (ext != null) {
                for (File f : findLogs(ext, 3)) put(z, "game-log/" + f.getName(), read(f));
                File cfg = new File(ext, "config");
                File[] inis = cfg.listFiles((d, n) -> n.endsWith(".ini"));
                if (inis != null) for (File f : inis) put(z, "config/" + f.getName(), read(f));
                File status = new File(ext, "convert_status.json");
                if (status.isFile()) put(z, "convert_status.json", read(status));
                File[] tel = new File(ext, "telemetry").listFiles(File::isFile);
                if (tel != null) {
                    Arrays.sort(tel, (x, y) -> Long.compare(y.lastModified(), x.lastModified()));
                    for (int i = 0; i < Math.min(MAX_TELEMETRY_FILES, tel.length); i++) put(z, "telemetry/" + tel[i].getName(), read(tel[i]));
                }
            }
        }
    }

    /* Godot writes logs/godot.log (and older godot*.log copies) in its user folder. */
    static List<File> findLogs(File dir, int depth) {
        List<File> out = new ArrayList<>();
        if (dir == null || depth < 0) return out;
        File[] list = dir.listFiles();
        if (list == null) return out;
        for (File f : list) {
            if (f.isDirectory()) {
                if (!f.getName().equals("payload") && !f.getName().equals("telemetry")) out.addAll(findLogs(f, depth - 1));
            } else if (f.getName().endsWith(".log") && dir.getName().equals("logs")) {
                out.add(f);
            }
        }
        return out;
    }

    /* This app's lines from the system log (Android shows an app only its own). */
    static byte[] logcat() {
        try {
            Process p = new ProcessBuilder("logcat", "-d", "-v", "time", "-t", "20000").redirectErrorStream(true).start();
            byte[] b = KitActivity.readAll(p.getInputStream());
            p.waitFor();
            return b;
        } catch (Exception e) {
            return ("logcat not available: " + e).getBytes(StandardCharsets.UTF_8);
        }
    }

    static byte[] read(File f) throws Exception {
        try (InputStream in = new FileInputStream(f)) {
            byte[] b = KitActivity.readAll(in);
            return b.length > MAX_FILE ? Arrays.copyOfRange(b, b.length - MAX_FILE, b.length) : b;   /* the newest part */
        }
    }

    static void put(ZipOutputStream z, String name, byte[] data) throws Exception {
        z.putNextEntry(new ZipEntry(name));
        z.write(data);
        z.closeEntry();
    }
}
