/* Test stand-in for tools/check_converter.py (not part of the app). Original code, GPL-3.0-or-later. */
package port.launcher;
public class Main {
    public static void main(String[] a) throws Exception {
        android.content.Context c = new android.content.Context(new java.io.File(a[0]));
        java.io.File out = new java.io.File(a[2]), st = new java.io.File(a[3]);
        long t0 = System.currentTimeMillis();
        Converter v = a[1].equals("--refresh") ? Converter.refresh(c, out, st) : Converter.start(c, new android.net.Uri(a[1]), out, st);
        String last = "";
        while ("running".equals(v.state)) {
            String s = v.phase + " | " + v.detail;
            if (!s.equals(last) && System.currentTimeMillis() % 5000 < 300) { System.out.printf("%.0f%% %s%n", v.fraction * 100, s); last = s; }
            Thread.sleep(250);
        }
        Thread.sleep(300);
        System.out.println("state=" + v.state + " phase=" + v.phase + " detail=" + v.detail + " message=" + v.message
                + " in " + (System.currentTimeMillis() - t0) / 1000 + " s");
        System.out.println(new String(java.nio.file.Files.readAllBytes(st.toPath())));
    }
}
