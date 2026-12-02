/* Test stand-in for tools/check_converter.py (not part of the app). Original code, GPL-3.0-or-later. */
package port.launcher;
/* PC test stand-in: returns the texture converted earlier by tools/transcode_etc2.gd (.work/etc2), found by the
 * SHA-256 of the desktop data (map file written by tools/check_converter.py). */
final class NativeConvert {
    static final java.util.Map<String, String> MAP = new java.util.HashMap<>();
    static {
        try { for (String l : java.nio.file.Files.readAllLines(java.nio.file.Paths.get(System.getProperty("texmap")))) {
            String[] p = l.split("\t", 2); MAP.put(p[0], p[1]); } } catch (Exception e) { throw new RuntimeException(e); }
    }
    static byte[] convert(byte[] d) throws Exception {
        String f = MAP.get(Converter.hex(java.security.MessageDigest.getInstance("SHA-256").digest(d)));
        return f == null ? null : java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(f));
    }
}
