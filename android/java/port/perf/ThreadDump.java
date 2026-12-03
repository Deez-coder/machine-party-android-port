/* ThreadDump - original code, GPL-3.0-or-later.
 *
 * For the freeze watchdog (src/core/freeze_watch.gd, through JavaClassWrapper): this app's threads with their state and
 * the system call each one waits in, read from /proc/self/task (Godot's own file access cannot read /proc on Android).
 * Read-only; changes nothing. */
package port.perf;

import android.util.Log;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

public final class ThreadDump {
    private ThreadDump() { }

    /* arm64 system call numbers seen in waits */
    private static final Map<String, String> CALLS = new HashMap<>();
    static {
        String[] t = {"22", "epoll_pwait", "29", "ioctl", "56", "openat", "63", "read", "64", "write", "72", "pselect6",
                "73", "ppoll", "98", "futex", "101", "nanosleep", "115", "clock_nanosleep", "203", "connect",
                "206", "sendto", "207", "recvfrom", "211", "sendmsg", "212", "recvmsg", "278", "getrandom"};
        for (int i = 0; i < t.length; i += 2) CALLS.put(t[i], t[i + 1]);
    }

    /* The calling thread's id (called from the game's main thread at start). */
    public static int myTid() { return android.os.Process.myTid(); }

    /* One line per thread: "id name state waiting-in [kernel wait] [fd -> target]", the game's thread marked. */
    public static String dump(int mainTid) {
        StringBuilder sb = new StringBuilder();
        File[] tasks = new File("/proc/self/task").listFiles();
        if (tasks == null) return "(no /proc/self/task)";
        Arrays.sort(tasks, (a, b) -> Integer.compare(num(a.getName()), num(b.getName())));
        for (File t : tasks) {
            String stat = line(new File(t, "stat"));
            int open = stat.indexOf('('), close = stat.lastIndexOf(')');
            String name = open >= 0 && close > open ? stat.substring(open + 1, close) : "?";
            String state = close > 0 && stat.length() > close + 2 ? stat.substring(close + 2, close + 3) : "?";
            String sc = line(new File(t, "syscall"));
            String call = sc.isEmpty() ? "?" : sc;
            String fdNote = "";
            if (!sc.isEmpty() && !sc.equals("running")) {
                String[] p = sc.split(" ");
                call = CALLS.containsKey(p[0]) ? CALLS.get(p[0]) : "syscall " + p[0];
                if (p.length > 1 && Arrays.asList("63", "64", "203", "206", "207", "211", "212").contains(p[0])) {
                    try {
                        long fd = Long.decode(p[1]);
                        String target = android.system.Os.readlink("/proc/self/fd/" + fd);
                        fdNote = " fd " + fd + " -> " + target;
                    } catch (Exception ignored) { }
                }
            }
            String wchan = line(new File(t, "wchan"));
            sb.append("  ").append(t.getName()).append(' ').append(name).append(' ').append(state).append(' ').append(call);
            if (!wchan.isEmpty() && !wchan.equals("0")) sb.append(" [").append(wchan).append(']');
            sb.append(fdNote);
            if (num(t.getName()) == mainTid) sb.append("  <- game");
            sb.append('\n');
        }
        String out = sb.toString();
        Log.w("PartyPort", "freeze watchdog, threads:\n" + out);
        return out;
    }

    private static int num(String s) {
        try { return Integer.parseInt(s); } catch (Exception e) { return -1; }
    }

    private static String line(File f) {
        try (BufferedReader r = new BufferedReader(new FileReader(f))) {
            String l = r.readLine();
            return l == null ? "" : l.trim();
        } catch (Exception e) {
            return "";
        }
    }
}
