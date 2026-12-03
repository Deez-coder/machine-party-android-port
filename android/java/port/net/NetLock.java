/* NetLock - original code, GPL-3.0-or-later. After the Buckshot Roulette port's NetLatency (same author).
 *
 * Two Wi-Fi locks for multiplayer, switched by PortNet (src/net/session.gd) through JavaClassWrapper:
 *   - a multicast lock while looking for games on the local network: many phones drop broadcast packets (the game
 *     announcements) to save power unless an app holds one;
 *   - the low-latency Wi-Fi lock while in a lobby or match (API 29+; high-performance mode before): phones let the
 *     radio doze between packets, which adds tens of milliseconds to every small game packet.
 * TouchPad.attach() hands over the game activity's context. Both locks are released when not needed; failures (no
 * Wi-Fi service, missing permission) only mean playing on without them. */
package port.net;

import android.content.Context;
import android.net.wifi.WifiManager;
import android.os.Build;

public final class NetLock {
    private NetLock() { }

    private static Context app;
    private static WifiManager.MulticastLock multicast;
    private static WifiManager.WifiLock latency;

    public static void init(Context c) { if (c != null) app = c.getApplicationContext(); }

    private static WifiManager wifi() {
        return app == null ? null : (WifiManager) app.getSystemService(Context.WIFI_SERVICE);
    }

    public static synchronized boolean setListening(boolean on) {
        try {
            if (multicast == null) {
                WifiManager wm = wifi();
                if (wm == null) return false;
                multicast = wm.createMulticastLock("partyport:lobbies");
                multicast.setReferenceCounted(false);
            }
            if (on && !multicast.isHeld()) multicast.acquire();
            else if (!on && multicast.isHeld()) multicast.release();
            return multicast.isHeld();
        } catch (RuntimeException e) {
            return false;
        }
    }

    public static synchronized boolean setInLobby(boolean on) {
        try {
            if (latency == null) {
                WifiManager wm = wifi();
                if (wm == null) return false;
                @SuppressWarnings("deprecation")
                int mode = Build.VERSION.SDK_INT >= 29 ? WifiManager.WIFI_MODE_FULL_LOW_LATENCY : WifiManager.WIFI_MODE_FULL_HIGH_PERF;
                latency = wm.createWifiLock(mode, "partyport:multiplayer");
                latency.setReferenceCounted(false);
            }
            if (on && !latency.isHeld()) latency.acquire();
            else if (!on && latency.isHeld()) latency.release();
            return latency.isHeld();
        } catch (RuntimeException e) {
            return false;
        }
    }
}
