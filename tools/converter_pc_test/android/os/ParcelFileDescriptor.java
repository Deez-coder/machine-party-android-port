/* Test stand-in for tools/check_converter.py (not part of the app). Original code, GPL-3.0-or-later. */
package android.os;
public class ParcelFileDescriptor {
    final java.io.FileInputStream in;
    public ParcelFileDescriptor(java.io.FileInputStream i) { in = i; }
    public java.io.FileDescriptor getFileDescriptor() throws java.io.IOException { return in.getFD(); }
    public void close() throws java.io.IOException { in.close(); }
}
