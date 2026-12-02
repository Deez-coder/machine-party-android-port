/* Test stand-in for tools/check_converter.py (not part of the app). Original code, GPL-3.0-or-later. */
package android.content.res;
import java.io.*;
public class AssetManager {
    final File root;
    public AssetManager(File r) { root = r; }
    public String[] list(String p) { File f = new File(root, p); String[] n = f.isDirectory() ? f.list() : new String[0]; java.util.Arrays.sort(n); return n; }
    public InputStream open(String p) throws IOException { return new FileInputStream(new File(root, p)); }
}
