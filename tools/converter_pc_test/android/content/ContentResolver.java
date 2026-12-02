/* Test stand-in for tools/check_converter.py (not part of the app). Original code, GPL-3.0-or-later. */
package android.content;
public class ContentResolver {
    public android.os.ParcelFileDescriptor openFileDescriptor(android.net.Uri u, String mode) throws java.io.IOException {
        return new android.os.ParcelFileDescriptor(new java.io.FileInputStream(u.path));
    }
}
