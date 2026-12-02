/* Test stand-in for tools/check_converter.py (not part of the app). Original code, GPL-3.0-or-later. */
package android.content;
import android.content.res.AssetManager;
public class Context {
    final AssetManager am; final ContentResolver cr = new ContentResolver();
    public Context(java.io.File assets) { am = new AssetManager(assets); }
    public Context getApplicationContext() { return this; }
    public AssetManager getAssets() { return am; }
    public ContentResolver getContentResolver() { return cr; }
}
