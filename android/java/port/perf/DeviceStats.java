/* DeviceStats - original code, GPL-3.0-or-later.
 *
 * Numbers for the performance overlay (src/ui/perf_overlay.gd, through JavaClassWrapper) that Godot cannot read on
 * Android: battery temperature, Android's thermal status (how hard the phone is throttling) and the chip's name.
 * Read-only; changes nothing. TouchPad.attach() hands over the game activity's context. */
package port.perf;

import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.BatteryManager;
import android.os.Build;
import android.os.PowerManager;

import org.json.JSONObject;

public final class DeviceStats {
    private DeviceStats() { }

    private static Context app;

    public static void init(Context c) { if (c != null) app = c.getApplicationContext(); }

    /* {"battery_c": 34.5, "battery_pct": 80, "charging": false, "thermal": "none", "soc": "SM6225"} (missing = unknown) */
    public static String stats() {
        JSONObject o = new JSONObject();
        try {
            if (Build.VERSION.SDK_INT >= 31) o.put("soc", Build.SOC_MANUFACTURER + " " + Build.SOC_MODEL);
            else o.put("soc", Build.HARDWARE);
            if (app == null) return o.toString();
            /* A sticky broadcast: registering with a null receiver just returns the last one. */
            Intent b = app.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
            if (b != null) {
                int t = b.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Integer.MIN_VALUE);
                if (t != Integer.MIN_VALUE) o.put("battery_c", t / 10.0);
                int level = b.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
                int scale = b.getIntExtra(BatteryManager.EXTRA_SCALE, -1);
                if (level >= 0 && scale > 0) o.put("battery_pct", level * 100 / scale);
                int plugged = b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0);
                o.put("charging", plugged != 0);
            }
            if (Build.VERSION.SDK_INT >= 29) {
                PowerManager pm = (PowerManager) app.getSystemService(Context.POWER_SERVICE);
                if (pm != null) {
                    String[] names = {"none", "light", "moderate", "severe", "critical", "emergency", "shutdown"};
                    int s = pm.getCurrentThermalStatus();
                    o.put("thermal", s >= 0 && s < names.length ? names[s] : String.valueOf(s));
                }
            }
        } catch (Exception e) {
            /* keep what we have */
        }
        return o.toString();
    }
}
