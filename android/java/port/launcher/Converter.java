/* Converter - turns the player's own copy of Machine Party ("Machine Party.pck" from their Steam folder) into the
 * game.pck the engine runs on the phone. Original code, GPL-3.0-or-later. The on-device counterpart of
 * tools/build_patched_pck.py --android (same checks, same patches, same output); structure after the Buckshot Roulette
 * port's Converter (same author). Textures go through libpartyconvert (native/partyconvert.cpp).
 *
 * Runs on a background thread inside the launcher, which shows its progress. One conversion at a time
 * (Converter.current). Everything stays on the phone; the picked file is only read.
 *
 * PCK format 3 (Godot 4.4+, see tools/gdpck.py), little endian: header "GDPC", u32 version 3, u32 major/minor/patch,
 * u32 flags (2 = file base relative to the pack start), u64 file_base, u64 dir_offset, 16 x u32 reserved (112 bytes);
 * file data, each file 16-byte aligned; at dir_offset: u32 count, per file u32 path length (padded to 4), path without
 * "res://", u64 offset (from file_base), u64 size, 16 B md5, u32 flags. Because the directory comes last, the new pack is
 * written in one pass: textures are converted on worker threads a little ahead of the writer, no temporary copies.
 * project.binary ("ECFG"): u32 count, then key/value pairs in Godot's Variant encoding (tools/ecfg.py). */
package port.launcher;

import android.content.Context;
import android.content.res.AssetManager;
import android.net.Uri;
import android.os.ParcelFileDescriptor;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

final class Converter implements Runnable {
    static volatile Converter current;

    static final String RES_PREFIX = "res://port/";
    static final String PAYLOAD = "payload/port";                 /* our scripts in the APK's assets (repo src/) */
    static final String CLASS_CACHE = "res://.godot/global_script_class_cache.cfg";
    static final long SPACE_NEEDED = 800L << 20;                  /* the new game.pck is ~660 MB */

    /* State the launcher shows (written by the worker, read by the UI thread). */
    volatile String state = "running";   /* running | done | error */
    volatile String phase = "Starting";
    volatile String detail = "";
    volatile String message = "";
    volatile float fraction = 0f;

    private final Context ctx;
    private final Uri source;
    private final File out, status;
    private boolean refreshOnly;

    private Converter(Context c, Uri source, File out, File status) {
        this.ctx = c.getApplicationContext();
        this.source = source;
        this.out = out;
        this.status = status;
    }

    /* Starts a conversion from the picked file unless one is running. */
    static synchronized Converter start(Context c, Uri source, File out, File status) {
        if (current != null && "running".equals(current.state)) return current;
        current = new Converter(c, source, out, status);
        startThread(current, "partyport-convert");
        return current;
    }

    /* After an app update: the converted game.pck gets this app's scripts, autoloads and setting overrides; every game
     * file is copied as it is (no game file needed, about a minute). */
    static synchronized Converter refresh(Context c, File out, File status) {
        if (current != null && "running".equals(current.state)) return current;
        current = new Converter(c, null, out, status);
        current.refreshOnly = true;
        startThread(current, "partyport-refresh");
        return current;
    }

    private static void startThread(Converter c, String name) {
        Thread t = new Thread(c, name);
        t.setPriority(Thread.NORM_PRIORITY - 1);
        t.start();
    }

    /* A fingerprint of this app's payload (assets/payload), kept in convert_status.json, so the launcher knows when the
     * converted game has older scripts than the app. */
    private static String payloadHash;

    static synchronized String payloadHash(Context c) {
        if (payloadHash != null) return payloadHash;
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            hashAssets(c.getAssets(), "payload", md);
            payloadHash = hex(md.digest());
        } catch (Exception e) {
            payloadHash = "";
        }
        return payloadHash;
    }

    private static void hashAssets(AssetManager am, String dir, MessageDigest md) throws Exception {
        String[] names = am.list(dir);
        if (names == null) return;
        java.util.Arrays.sort(names);
        for (String n : names) {
            String p = dir + "/" + n;
            String[] sub = am.list(p);
            if (sub != null && sub.length > 0) hashAssets(am, p, md);
            else try (InputStream in = am.open(p)) {
                md.update(p.getBytes(StandardCharsets.UTF_8));
                md.update(readAll(in));
            }
        }
    }

    static final class Entry { String path; long offset, size; }
    static final class Fail extends Exception { Fail(String m) { super(m); } }

    private FileChannel src;
    private int[] engine = new int[3];
    private final List<Entry> entries = new ArrayList<>();
    private final Map<String, Entry> byPath = new LinkedHashMap<>();

    /* ------------------------------------------------------------ the work */
    @Override public void run() {
        ParcelFileDescriptor pfd = null;
        try {
            JSONObject versions = new JSONObject(asset("payload/versions.json"));
            JSONObject autoloadCfg = new JSONObject(asset("payload/autoloads.json"));
            File dir = out.getParentFile();
            /* The new pack is written next to the old one and replaces it at the end. */
            if (dir != null && dir.getUsableSpace() < SPACE_NEEDED)
                throw new Fail("Not enough free space: setting up needs about 0.8 GB free on this phone.");
            if (refreshOnly) {
                refreshScripts(versions, autoloadCfg);
                return;
            }
            set("Checking the game file", "", 0f);
            pfd = ctx.getContentResolver().openFileDescriptor(source, "r");
            if (pfd == null) throw new Fail("The file could not be opened.");
            src = new FileInputStream(pfd.getFileDescriptor()).getChannel();
            readPck();
            JSONObject ver = identify(versions);
            if (ver == null) throw new Fail("This file is not a supported version of Machine Party. Pick \"Machine Party.pck\" "
                    + "from the game's Steam folder. Supported: " + supportedNames(versions) + ".");
            long len = src.size();
            if (len != ver.getLong("pck_size"))
                throw new Fail("The game file is incomplete or changed. Copy \"Machine Party.pck\" again from your Steam folder.");
            set("Checking the game file", "Verifying " + ver.getString("name"), 0.01f);
            if (!sha256(len).equals(ver.getString("pck_sha256")))
                throw new Fail("The game file does not match the original " + ver.getString("name") + ". Copy it again.");

            set("Patching", ver.getString("name"), 0.06f);
            Map<String, byte[]> replaced = new LinkedHashMap<>();
            replaced.put("res://project.binary", patchProject(read("res://project.binary"), versions, autoloadCfg));
            replaced.put(CLASS_CACHE, addScriptClasses(utf8(read(CLASS_CACHE)), autoloadCfg.optJSONArray("script_classes"))
                    .getBytes(StandardCharsets.UTF_8));
            JSONArray swaps = versions.optJSONArray("type_swaps");
            for (int i = 0; swaps != null && i < swaps.length(); i++) {
                JSONObject sw = swaps.getJSONObject(i);
                JSONArray files = sw.getJSONArray("files");
                for (int k = 0; k < files.length(); k++) {
                    String p = files.getString(k);
                    replaced.put(p, swapType(read(p), sw.getString("from"), sw.getString("to"), sw.getInt("count")));
                }
            }
            Set<String> dropped = new HashSet<>();
            JSONArray rm = versions.optJSONArray("remove_files");
            for (int i = 0; rm != null && i < rm.length(); i++) dropped.add(rm.getString(i));

            /* Textures: every remap with a desktop entry (path.s3tc / path.bptc) gets the converted data in place of the
             * desktop file and a path.etc2 line naming the same file (the .ctex header carries the real format). */
            Set<String> textures = new HashSet<>();
            for (Entry e : entries) {
                if (!e.path.endsWith(".import")) continue;
                String text = utf8(read(e.path));
                String target = desktopTarget(text);
                if (target == null || !byPath.containsKey(target)) continue;
                textures.add(target);
                replaced.put(e.path, addEtc2Remap(text).getBytes(StandardCharsets.UTF_8));
            }

            Map<String, byte[]> ours = new LinkedHashMap<>();
            collectPayload(ctx.getAssets(), PAYLOAD, ours);
        addExtensionList(ours);

            List<Object[]> items = new ArrayList<>();   /* [path, source: Entry | byte[] | Texture] */
            for (Entry e : entries) {
                if (dropped.contains(e.path) || ours.containsKey(e.path)) continue;
                if (textures.contains(e.path)) items.add(new Object[]{e.path, new Texture(e)});
                else if (replaced.containsKey(e.path)) items.add(new Object[]{e.path, replaced.get(e.path)});
                else items.add(new Object[]{e.path, e});
            }
            for (Map.Entry<String, byte[]> o : ours.entrySet()) items.add(new Object[]{o.getKey(), o.getValue()});
            write(items, textures.size());
            set("Done", ver.getString("name") + " is ready (" + textures.size() + " textures converted).", 1f);
            state = "done";
        } catch (Throwable t) {
            message = t instanceof Fail ? t.getMessage() : "Setup failed: " + t;
            state = "error";
        } finally {
            try { if (src != null) src.close(); } catch (Exception ignored) { }
            try { if (pfd != null) pfd.close(); } catch (Exception ignored) { }
            writeStatus();
        }
    }

    private void refreshScripts(JSONObject versions, JSONObject autoloadCfg) throws Exception {
        set("Updating the game", "Party Port's scripts", 0f);
        if (!out.exists()) throw new Fail("The game is not set up yet.");
        src = new FileInputStream(out).getChannel();
        readPck();
        if (!byPath.containsKey("res://project.binary")) throw new Fail("The converted game could not be read. Set it up again.");
        byte[] pb = patchProject(read("res://project.binary"), versions, autoloadCfg);
        byte[] cache = addScriptClasses(utf8(read(CLASS_CACHE)), autoloadCfg.optJSONArray("script_classes"))
                .getBytes(StandardCharsets.UTF_8);
        Map<String, byte[]> ours = new LinkedHashMap<>();
        collectPayload(ctx.getAssets(), PAYLOAD, ours);
        addExtensionList(ours);
        List<Object[]> items = new ArrayList<>();
        for (Entry e : entries) {
            if (e.path.startsWith(RES_PREFIX) || ours.containsKey(e.path)) continue;   /* the old app version's */
            if (e.path.equals("res://project.binary")) items.add(new Object[]{e.path, pb});
            else if (e.path.equals(CLASS_CACHE)) items.add(new Object[]{e.path, cache});
            else items.add(new Object[]{e.path, e});
        }
        for (Map.Entry<String, byte[]> o : ours.entrySet()) items.add(new Object[]{o.getKey(), o.getValue()});
        write(items, 0);
        set("Done", "The game is up to date.", 1f);
        state = "done";
    }

    /* project.binary: our autoloads before the game's (old ones of ours removed first), then the setting overrides. */
    private static byte[] patchProject(byte[] data, JSONObject versions, JSONObject autoloadCfg) throws Exception {
        Ecfg pb = new Ecfg(data);
        pb.items.removeIf(it -> it[0].startsWith("autoload/") && it[1].contains(RES_PREFIX));
        String firstGameAutoload = null;
        for (String[] it : pb.items) if (it[0].startsWith("autoload/")) { firstGameAutoload = it[0]; break; }
        JSONArray autoloads = autoloadCfg.getJSONArray("autoloads");
        for (int i = 0; i < autoloads.length(); i++) {
            JSONObject a = autoloads.getJSONObject(i);
            pb.insertBefore(firstGameAutoload, "autoload/" + a.getString("name"), "*" + RES_PREFIX + a.getString("script"));
        }
        JSONObject ov = versions.getJSONObject("overrides");
        applyOverrides(pb, ov.getJSONObject("common"));
        applyOverrides(pb, ov.getJSONObject("android"));
        return pb.toBytes();
    }

    /* A texture converted on a worker thread just before the writer needs it. */
    static final class Texture { final Entry e; Future<byte[]> result; Texture(Entry e) { this.e = e; } }

    /* ------------------------------------------------------------ status */
    private void set(String p, String d, float f) {
        phase = p;
        detail = d;
        fraction = f;
    }

    /* convert_status.json, which the launcher reads to know whether the game is ready (and why setup failed). */
    private void writeStatus() {
        try {
            JSONObject o = new JSONObject();
            o.put("state", state).put("phase", phase).put("detail", detail).put("message", message).put("fraction", fraction);
            if ("done".equals(state)) o.put("payload", payloadHash(ctx));
            try (FileOutputStream f = new FileOutputStream(status)) { f.write(o.toString().getBytes(StandardCharsets.UTF_8)); }
        } catch (Exception ignored) { }
    }

    /* ------------------------------------------------------------ reading a pack (format 3, or 2) */
    private ByteBuffer readAt(long pos, int len) throws Exception {
        ByteBuffer b = ByteBuffer.allocate(len).order(ByteOrder.LITTLE_ENDIAN);
        while (b.hasRemaining()) {
            int n = src.read(b, pos + b.position());
            if (n < 0) throw new Fail("The game file is incomplete or damaged. Copy \"Machine Party.pck\" from your Steam folder again.");
        }
        b.flip();
        return b;
    }

    private void readPck() throws Exception {
        long len = src.size();
        if (len < 112) throw new Fail("This file is not Machine Party's game data.");
        ByteBuffer h = readAt(0, 112);
        if (!"GDPC".equals(new String(h.array(), 0, 4, StandardCharsets.US_ASCII)))
            throw new Fail("This file is not Machine Party's game data. Pick \"Machine Party.pck\", not the .exe.");
        h.position(4);
        int version = h.getInt();
        engine = new int[]{h.getInt(), h.getInt(), h.getInt()};
        int flags = h.getInt();
        long fileBase = h.getLong();
        if ((flags & 1) != 0) throw new Fail("This game file is encrypted; it is not a supported version.");
        long dirPos;
        if (version == 3) dirPos = h.getLong();
        else if (version == 2) dirPos = 4 + 4 + 12 + 4 + 8 + 64;
        else throw new Fail("This game pack format (" + version + ") is not supported.");
        int count = readAt(dirPos, 4).getInt();
        ByteBuffer d = readAt(dirPos + 4, (int) Math.min(len - dirPos - 4, 32 << 20));
        for (int i = 0; i < count; i++) {
            int n = d.getInt();
            byte[] raw = new byte[n];
            d.get(raw);
            int z = 0;
            while (z < n && raw[z] != 0) z++;
            Entry e = new Entry();
            e.path = new String(raw, 0, z, StandardCharsets.UTF_8);
            if (!e.path.startsWith("res://")) e.path = "res://" + e.path;
            e.offset = fileBase + d.getLong();
            e.size = d.getLong();
            d.position(d.position() + 16 + 4);   /* md5, flags */
            entries.add(e);
            byPath.put(e.path, e);
        }
    }

    byte[] read(String path) throws Exception {
        Entry e = byPath.get(path);
        if (e == null) throw new Fail("The game file is missing " + path + ".");
        return readAt(e.offset, (int) e.size).array();
    }

    private JSONObject identify(JSONObject versions) throws Exception {
        if (!byPath.containsKey("res://project.binary")) return null;
        String eng = engine[0] + "." + engine[1] + "." + engine[2];
        String md5 = hex(MessageDigest.getInstance("MD5").digest(read("res://project.binary")));
        JSONArray sup = versions.getJSONArray("supported");
        for (int i = 0; i < sup.length(); i++) {
            JSONObject v = sup.getJSONObject(i);
            if (v.getString("engine").equals(eng) && v.getString("project_binary_md5").equals(md5)) return v;
        }
        return null;
    }

    private static String supportedNames(JSONObject versions) throws Exception {
        JSONArray sup = versions.getJSONArray("supported");
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < sup.length(); i++) b.append(i > 0 ? ", " : "").append(sup.getJSONObject(i).getString("name"));
        return b.toString();
    }

    private String sha256(long len) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        ByteBuffer b = ByteBuffer.allocate(1 << 20);
        long pos = 0;
        while (pos < len) {
            b.clear();
            int n = src.read(b, pos);
            if (n < 0) break;
            md.update(b.array(), 0, n);
            pos += n;
            set("Checking the game file", detail, 0.01f + 0.05f * pos / len);
        }
        return hex(md.digest());
    }

    /* ------------------------------------------------------------ writing the new pack (format 3, one pass) */
    private void write(List<Object[]> items, int textureCount) throws Exception {
        final long fileBase = 112;
        File part = new File(out.getPath() + ".part");
        int threads = Math.max(1, Math.min(6, Runtime.getRuntime().availableProcessors() - 2));
        ExecutorService pool = Executors.newFixedThreadPool(threads);
        long[] offsets = new long[items.size()], sizes = new long[items.size()];
        byte[][] md5s = new byte[items.size()][];
        long totalBytes = 0;
        for (Object[] it : items) totalBytes += it[1] instanceof byte[] ? ((byte[]) it[1]).length
                : it[1] instanceof Entry ? ((Entry) it[1]).size : ((Texture) it[1]).e.size;
        try (RandomAccessFile raf = new RandomAccessFile(part, "rw")) {
            raf.setLength(0);
            FileChannel oc = raf.getChannel();
            ByteBuffer buf = ByteBuffer.allocate(1 << 20);
            ArrayDeque<Texture> ahead = new ArrayDeque<>();
            int next = 0;                          /* next item whose texture may be queued */
            long pos = fileBase, done = 0;
            int texDone = 0;
            for (int i = 0; i < items.size(); i++) {
                /* keep up to 3 conversions per thread queued ahead of the writer (bounded memory) */
                while (next < items.size() && ahead.size() < threads * 3) {
                    Object s = items.get(next++)[1];
                    if (s instanceof Texture) {
                        final Texture t = (Texture) s;
                        t.result = pool.submit(() -> NativeConvert.convert(readAt(t.e.offset, (int) t.e.size).array()));
                        ahead.add(t);
                    }
                }
                Object s = items.get(i)[1];
                MessageDigest md = MessageDigest.getInstance("MD5");
                long size;
                offsets[i] = pos - fileBase;
                if (s instanceof Texture) {
                    Texture t = (Texture) s;
                    ahead.remove(t);
                    byte[] d = t.result.get();
                    t.result = null;               /* let it go: items keeps the Texture until the end (the first phone
                                                      run kept every converted texture and ran out of memory at 90 %) */
                    if (d == null) throw new Fail("A texture could not be converted: " + items.get(i)[0]);
                    md.update(d);
                    oc.write(ByteBuffer.wrap(d), pos);
                    size = d.length;
                    texDone++;
                } else if (s instanceof byte[]) {
                    byte[] d = (byte[]) s;
                    md.update(d);
                    oc.write(ByteBuffer.wrap(d), pos);
                    size = d.length;
                } else {
                    Entry e = (Entry) s;
                    long left = e.size, p = 0;
                    while (left > 0) {
                        buf.clear();
                        buf.limit((int) Math.min(buf.capacity(), left));
                        int n = src.read(buf, e.offset + p);
                        if (n < 0) throw new Fail("The game file is incomplete or damaged. Copy \"Machine Party.pck\" from your Steam folder again.");
                        buf.flip();
                        md.update(buf.array(), 0, n);
                        oc.write(buf, pos + p);
                        p += n;
                        left -= n;
                    }
                    size = e.size;
                }
                sizes[i] = size;
                md5s[i] = md.digest();
                pos += size + pad(size, 16);
                done += s instanceof Texture ? ((Texture) s).e.size : size;
                if (i % 20 == 0 || i == items.size() - 1) {
                    String what = textureCount > 0 ? "Converting for the phone: " + texDone + " of " + textureCount + " textures"
                            : "Writing the game data: " + (i + 1) + " of " + items.size() + " files";
                    set(refreshOnly ? "Updating the game" : "Setting up the game", what, 0.07f + 0.93f * done / Math.max(1, totalBytes));
                }
            }
            pool.shutdown();
            /* the directory after the data, then the header */
            long dirOffset = pos;
            ByteArrayOutputStream dir = new ByteArrayOutputStream();
            dir.write(le4(items.size()));
            for (int i = 0; i < items.size(); i++) {
                byte[] p = ((String) items.get(i)[0]).substring("res://".length()).getBytes(StandardCharsets.UTF_8);
                int pd = pad(p.length, 4);
                ByteBuffer e = ByteBuffer.allocate(4 + p.length + pd + 8 + 8 + 16 + 4).order(ByteOrder.LITTLE_ENDIAN);
                e.putInt(p.length + pd).put(p).put(new byte[pd]).putLong(offsets[i]).putLong(sizes[i]).put(md5s[i]).putInt(0);
                dir.write(e.array());
            }
            oc.write(ByteBuffer.wrap(dir.toByteArray()), dirOffset);
            ByteBuffer hb = ByteBuffer.allocate(112).order(ByteOrder.LITTLE_ENDIAN);
            hb.put("GDPC".getBytes(StandardCharsets.US_ASCII)).putInt(3).putInt(engine[0]).putInt(engine[1]).putInt(engine[2])
                    .putInt(2).putLong(fileBase).putLong(dirOffset).put(new byte[64]);
            hb.flip();
            oc.write(hb, 0);
            oc.force(false);
        } catch (Throwable t) {
            pool.shutdownNow();
            part.delete();
            throw t;
        }
        if (src != null) { src.close(); src = null; }        /* refresh reads the old game.pck: close it before replacing */
        if (out.exists() && !out.delete()) throw new Fail("The old game data could not be replaced.");
        if (!part.renameTo(out)) throw new Fail("The game data could not be saved. Is there enough free space?");
    }

    /* ------------------------------------------------------------ patches */
    private String asset(String name) throws Exception {
        try (InputStream in = ctx.getAssets().open(name)) { return utf8(readAll(in)); }
    }

    private static void collectPayload(AssetManager am, String dir, Map<String, byte[]> ours) throws Exception {
        String[] names = am.list(dir);
        if (names == null) return;
        for (String n : names) {
            String p = dir + "/" + n;
            String[] sub = am.list(p);
            if (sub != null && sub.length > 0) collectPayload(am, p, ours);
            else try (InputStream in = am.open(p)) {
                ours.put(RES_PREFIX + p.substring(PAYLOAD.length() + 1), readAll(in));
            }
        }
    }

    /* Multiplayer: Godot loads the WebRTC GDExtension listed in the game's extension list (its library is in the APK).
     * Replaces the game's own list (GodotSteam and others, which are removed). */
    static void addExtensionList(Map<String, byte[]> ours) {
        String ext = RES_PREFIX + "net/webrtc.gdextension";
        if (ours.containsKey(ext)) ours.put("res://.godot/extension_list.cfg", (ext + '\n').getBytes(StandardCharsets.UTF_8));
    }

    private static void applyOverrides(Ecfg pb, JSONObject o) throws Exception {
        for (Iterator<String> it = o.keys(); it.hasNext(); ) {
            String k = it.next();
            pb.set(k, o.get(k));
        }
    }

    /* The global class list (a Godot text resource "list=[{...}, ...]"): our classes appended unless present. */
    static String addScriptClasses(String text, JSONArray classes) throws Exception {
        if (classes == null) return text;
        String t = text.replaceAll("\\s+$", "");
        int end = t.lastIndexOf(']');
        StringBuilder add = new StringBuilder();
        for (int i = 0; i < classes.length(); i++) {
            JSONObject c = classes.getJSONObject(i);
            if (text.contains("\"class\": &\"" + c.getString("class") + "\"")) continue;
            add.append(", {\n\"base\": &\"").append(c.getString("base")).append("\",\n\"class\": &\"").append(c.getString("class"))
                    .append("\",\n\"icon\": \"\",\n\"is_abstract\": false,\n\"is_tool\": false,\n\"language\": &\"GDScript\",\n\"path\": \"")
                    .append(RES_PREFIX).append(c.getString("script")).append("\"\n}");
        }
        if (add.length() == 0) return text;
        return t.substring(0, end).replaceAll("\\s+$", "") + add + "]\n";
    }

    /* Renames a class stored as a type string in a binary resource (u32 length with NUL, then the name); same-length
     * names only, so nothing moves. Fails unless exactly `expected` places match. */
    static byte[] swapType(byte[] data, String from, String to, int expected) throws Exception {
        if (from.length() != to.length()) throw new Fail("Internal: type swap of different lengths.");
        byte[] key = typeKey(from), rep = typeKey(to);
        List<Integer> at = new ArrayList<>();
        outer:
        for (int i = 0; i + key.length <= data.length; i++) {
            for (int k = 0; k < key.length; k++) if (data[i + k] != key[k]) continue outer;
            at.add(i);
        }
        if (at.size() != expected) throw new Fail("The game's sound settings were not as expected (" + from + ").");
        byte[] o = data.clone();
        for (int i : at) System.arraycopy(rep, 0, o, i, rep.length);
        return o;
    }

    private static byte[] typeKey(String name) {
        byte[] n = name.getBytes(StandardCharsets.US_ASCII);
        ByteBuffer b = ByteBuffer.allocate(4 + n.length + 1).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(n.length + 1).put(n).put((byte) 0);
        return b.array();
    }

    static String desktopTarget(String importText) {
        for (String line : importText.split("\n"))
            if (line.startsWith("path.s3tc=") || line.startsWith("path.bptc=")) return strip(line.substring(line.indexOf('=') + 1).trim());
        return null;
    }

    /* A path.etc2 line naming the desktop file, right after the first desktop line (old path.etc2 lines dropped). */
    static String addEtc2Remap(String importText) {
        String target = desktopTarget(importText);
        StringBuilder b = new StringBuilder();
        boolean added = false, first = true;
        for (String line : importText.split("\n", -1)) {
            if (line.startsWith("path.etc2=")) continue;
            if (!first) b.append('\n');
            b.append(line);
            first = false;
            if (!added && (line.startsWith("path.s3tc=") || line.startsWith("path.bptc="))) {
                b.append("\npath.etc2=\"").append(target).append('"');
                added = true;
            }
        }
        return b.toString();
    }

    static byte[] readAll(InputStream in) throws java.io.IOException {
        ByteArrayOutputStream o = new ByteArrayOutputStream();
        byte[] b = new byte[1 << 16];
        for (int n; (n = in.read(b)) > 0; ) o.write(b, 0, n);
        return o.toByteArray();
    }
    private static String strip(String s) { return s.startsWith("\"") && s.endsWith("\"") ? s.substring(1, s.length() - 1) : s; }
    private static String utf8(byte[] b) {
        int n = b.length;
        while (n > 0 && b[n - 1] == 0) n--;
        return new String(b, 0, n, StandardCharsets.UTF_8);
    }
    private static int pad(long n, int a) { return (int) ((a - n % a) % a); }
    private static byte[] le4(int v) { return ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(v).array(); }
    static String hex(byte[] b) {
        StringBuilder s = new StringBuilder();
        for (byte x : b) s.append(String.format("%02x", x & 0xff));
        return s.toString();
    }
    static void deleteTree(File f) {
        File[] k = f.listFiles();
        if (k != null) for (File c : k) deleteTree(c);
        f.delete();
    }

    /* project.binary editor (port of tools/ecfg.py): untouched values keep their raw bytes. From the Buckshot port. */
    static final class Ecfg {
        final List<String[]> items = new ArrayList<>();      /* [key, raw value as ISO-8859-1 string] */

        Ecfg(byte[] d) throws Exception {
            if (d.length < 8 || d[0] != 'E' || d[1] != 'C' || d[2] != 'F' || d[3] != 'G') throw new Fail("The game's settings could not be read.");
            ByteBuffer b = ByteBuffer.wrap(d).order(ByteOrder.LITTLE_ENDIAN);
            b.position(4);
            int n = b.getInt();
            for (int i = 0; i < n; i++) {
                byte[] k = new byte[b.getInt()];
                b.get(k);
                byte[] v = new byte[b.getInt()];
                b.get(v);
                items.add(new String[]{new String(k, StandardCharsets.UTF_8), new String(v, StandardCharsets.ISO_8859_1)});
            }
        }

        static String encode(Object v) {
            ByteBuffer b;
            if (v instanceof Boolean) {
                b = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(1).putInt((Boolean) v ? 1 : 0);
            } else if (v instanceof Integer || v instanceof Long) {
                long x = ((Number) v).longValue();
                if (x >= Integer.MIN_VALUE && x <= Integer.MAX_VALUE) b = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(2).putInt((int) x);
                else b = ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN).putInt(2 | (1 << 16)).putLong(x);
            } else if (v instanceof Number) {
                double x = ((Number) v).doubleValue();
                if (x == Math.rint(x) && Math.abs(x) < 1e15) return encode((long) x);   /* JSON whole numbers are ints */
                b = ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN).putInt(3 | (1 << 16)).putDouble(x);
            } else {
                byte[] s = String.valueOf(v).getBytes(StandardCharsets.UTF_8);
                int p = pad(s.length, 4);
                b = ByteBuffer.allocate(8 + s.length + p).order(ByteOrder.LITTLE_ENDIAN).putInt(4).putInt(s.length).put(s).put(new byte[p]);
            }
            return new String(b.array(), StandardCharsets.ISO_8859_1);
        }

        void set(String key, Object v) {
            String raw = encode(v);
            for (String[] it : items) if (it[0].equals(key)) { it[1] = raw; return; }
            items.add(new String[]{key, raw});
        }

        void insertBefore(String before, String key, Object v) {
            items.removeIf(it -> it[0].equals(key));
            int idx = items.size();
            for (int i = 0; i < items.size(); i++) if (items.get(i)[0].equals(before)) { idx = i; break; }
            items.add(idx, new String[]{key, encode(v)});
        }

        byte[] toBytes() {
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            ByteBuffer h = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN);
            h.put(new byte[]{'E', 'C', 'F', 'G'}).putInt(items.size());
            o.write(h.array(), 0, 8);
            for (String[] it : items) {
                byte[] k = it[0].getBytes(StandardCharsets.UTF_8);
                byte[] v = it[1].getBytes(StandardCharsets.ISO_8859_1);
                o.write(le4(k.length), 0, 4);
                o.write(k, 0, k.length);
                o.write(le4(v.length), 0, 4);
                o.write(v, 0, v.length);
            }
            return o.toByteArray();
        }
    }
}
