/* MicRoute - original code, GPL-3.0-or-later.
 *
 * Picks the microphone for voice chat (src/net/voice.gd, through JavaClassWrapper). The engine records with Android's
 * voice-communication preset (engine patch 0018), and Android sends that recording through the "communication
 * device": the phone itself, a wired or USB headset, or a Bluetooth headset. Without a choice Android uses the phone's
 * microphone, or a wired/USB headset's when one is plugged in; a Bluetooth headset's microphone is only used when it is
 * picked here (AudioManager.setCommunicationDevice, Android 12+). The choice is set while the mic is on and cleared
 * when it goes off, so a Bluetooth headset does not stay in call mode (call mode lowers its sound quality).
 * TouchPad.attach() hands over the game activity's context. */
package port.net;

import android.content.Context;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

public final class MicRoute {
    private MicRoute() { }

    private static Context app;

    public static void init(Context c) { if (c != null) app = c.getApplicationContext(); }

    private static AudioManager audio() {
        return app == null ? null : (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
    }

    /* A name for a device with a microphone, or null for devices without one (the loudspeaker is the same
     * microphone as the earpiece, so only the earpiece is listed, as "Phone microphone"). */
    private static String label(AudioDeviceInfo d) {
        String n = d.getProductName() == null ? "" : d.getProductName().toString().trim();
        switch (d.getType()) {
            case AudioDeviceInfo.TYPE_BUILTIN_EARPIECE: return "Phone microphone";
            case AudioDeviceInfo.TYPE_WIRED_HEADSET: return "Wired headset";
            case AudioDeviceInfo.TYPE_USB_HEADSET: return n.isEmpty() ? "USB headset" : "USB: " + n;
            case AudioDeviceInfo.TYPE_BLUETOOTH_SCO: return n.isEmpty() ? "Bluetooth headset" : "Bluetooth: " + n;
            case 26: /* TYPE_BLE_HEADSET (API 31) */ return n.isEmpty() ? "Bluetooth headset" : "Bluetooth: " + n;
            case AudioDeviceInfo.TYPE_HEARING_AID: return "Hearing aid";
            default: return null;
        }
    }

    private static String key(AudioDeviceInfo d) {
        String n = d.getProductName() == null ? "" : d.getProductName().toString().trim();
        return d.getType() + ":" + n.replace("=", "").replace(";", "").replace("\n", "");
    }

    /* [{"key": "7:Galaxy Buds", "name": "Bluetooth: Galaxy Buds"}, ...]; "[]" before Android 12. */
    public static String list() {
        JSONArray out = new JSONArray();
        AudioManager am = audio();
        if (am == null || Build.VERSION.SDK_INT < 31) return out.toString();
        try {
            for (AudioDeviceInfo d : am.getAvailableCommunicationDevices()) {
                String name = label(d);
                if (name == null) continue;
                JSONObject o = new JSONObject();
                o.put("key", key(d));
                o.put("name", name);
                out.put(o);
            }
        } catch (Exception ignored) { }
        return out.toString();
    }

    /* Uses the device with this key; "" clears the choice (Android's own pick). False when the device is gone. */
    public static boolean use(String wanted) {
        AudioManager am = audio();
        if (am == null || Build.VERSION.SDK_INT < 31) return wanted == null || wanted.isEmpty();
        try {
            if (wanted == null || wanted.isEmpty()) {
                am.clearCommunicationDevice();
                return true;
            }
            for (AudioDeviceInfo d : am.getAvailableCommunicationDevices()) {
                if (label(d) != null && key(d).equals(wanted)) return am.setCommunicationDevice(d);
            }
        } catch (RuntimeException ignored) { }
        return false;
    }
}
