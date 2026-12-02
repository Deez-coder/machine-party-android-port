/* NativeConvert - original code, GPL-3.0-or-later. The bridge to libpartyconvert.so (native/partyconvert.cpp), which
 * turns one desktop .ctex texture (S3TC / BC5 -> ETC2, BC6H -> RGBH half float) into the phone's format. Thread safe:
 * Converter calls it from several worker threads. */
package port.launcher;

final class NativeConvert {
    static { System.loadLibrary("partyconvert"); }

    private NativeConvert() { }

    /* One whole .ctex file in, the converted .ctex out; null if the file is not a texture it can convert. */
    static native byte[] convert(byte[] ctex);
}
