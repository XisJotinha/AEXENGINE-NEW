package org.aex.render;

import android.content.ContentValues;
import android.content.Context;
import android.media.Image;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.MediaMuxer;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import java.io.*;
import java.nio.ByteBuffer;
import org.haxe.extension.Extension;

public class AEXRender {
    private static MediaCodec codec;
    private static MediaMuxer muxer;
    private static File temp;
    private static String name;
    private static int width, height, fps, track, count;
    private static boolean muxing;

    public static String start(int w, int h, int rate, String fileName) {
        try {
            release();
            width = w; height = h; fps = rate; name = fileName;
            count = 0; muxing = false;
            temp = new File(Extension.mainContext.getCacheDir(), "aex_temp.mp4");
            MediaFormat f = MediaFormat.createVideoFormat("video/avc", w, h);
            f.setInteger(MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
            f.setInteger(MediaFormat.KEY_BIT_RATE, 6000000);
            f.setInteger(MediaFormat.KEY_FRAME_RATE, rate);
            f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
            codec = MediaCodec.createEncoderByType("video/avc");
            codec.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            codec.start();
            muxer = new MediaMuxer(temp.getPath(), MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
            return "";
        } catch (Exception e) {
            release();
            return "Erro ao iniciar: " + e;
        }
    }

    public static String frame(byte[] rgba, int srcW, int srcH) {
        try {
            int index = -1;
            for (int tries = 0; index < 0 && tries < 500; tries++) {
                index = codec.dequeueInputBuffer(10000);
                drain(false);
            }
            if (index < 0) return "Encoder travou";
            Image img = codec.getInputImage(index);
            Image.Plane[] p = img.getPlanes();
            ByteBuffer yb = p[0].getBuffer(), ub = p[1].getBuffer(), vb = p[2].getBuffer();
            int yr = p[0].getRowStride(), yp = p[0].getPixelStride();
            int ur = p[1].getRowStride(), up = p[1].getPixelStride();
            int vr = p[2].getRowStride(), vp = p[2].getPixelStride();
            int w = Math.min(width, srcW), h = Math.min(height, srcH);
            for (int y = 0; y < h; y++) {
                for (int x = 0; x < w; x++) {
                    int i = (y * srcW + x) * 4;
                    int r = rgba[i] & 255, g = rgba[i + 1] & 255, b = rgba[i + 2] & 255;
                    yb.put(y * yr + x * yp, (byte) (((66 * r + 129 * g + 25 * b + 128) >> 8) + 16));
                    if ((x & 1) == 0 && (y & 1) == 0) {
                        ub.put((y / 2) * ur + (x / 2) * up, (byte) (((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128));
                        vb.put((y / 2) * vr + (x / 2) * vp, (byte) (((112 * r - 94 * g - 18 * b + 128) >> 8) + 128));
                    }
                }
            }
            codec.queueInputBuffer(index, 0, width * height * 3 / 2, count * 1000000L / fps, 0);
            count++;
            drain(false);
            return "";
        } catch (Exception e) {
            return "Erro no quadro: " + e;
        }
    }

    public static String finish() {
        try {
            int index = -1;
            for (int tries = 0; index < 0 && tries < 500; tries++) {
                index = codec.dequeueInputBuffer(10000);
                drain(false);
            }
            if (index < 0) return "Encoder travou no final";
            codec.queueInputBuffer(index, 0, 0, count * 1000000L / fps,
                MediaCodec.BUFFER_FLAG_END_OF_STREAM);
            drain(true);
            muxer.stop();
            muxer.release();
            muxer = null;
            save();
            return "Renderização de vídeo realizada!\n(vídeo salvo em Download/AEX Render)";
        } catch (Exception e) {
            return "Erro ao salvar: " + e;
        } finally {
            release();
        }
    }

    private static void drain(boolean end) {
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        int idle = 0;
        while (true) {
            int out = codec.dequeueOutputBuffer(info, end ? 10000 : 0);
            if (out == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!end) return;
                if (++idle > 500) throw new IllegalStateException("sem fim do stream");
            } else if (out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.getOutputFormat());
                muxer.start();
                muxing = true;
            } else if (out >= 0) {
                boolean config = (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0;
                if (!config && info.size > 0 && muxing)
                    muxer.writeSampleData(track, codec.getOutputBuffer(out), info);
                codec.releaseOutputBuffer(out, false);
                if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return;
            }
        }
    }

    private static void save() throws IOException {
        Context context = Extension.mainContext;
        OutputStream out;
        if (Build.VERSION.SDK_INT >= 29) {
            ContentValues v = new ContentValues();
            v.put("_display_name", name);
            v.put("mime_type", "video/mp4");
            v.put("relative_path", "Download/AEX Render");
            Uri uri = context.getContentResolver().insert(
                Uri.parse("content://media/external/downloads"), v);
            out = context.getContentResolver().openOutputStream(uri);
        } else {
            File dir = new File(Environment.getExternalStorageDirectory(), "Download/AEX Render");
            dir.mkdirs();
            out = new FileOutputStream(new File(dir, name));
        }
        try (InputStream in = new FileInputStream(temp); OutputStream o = out) {
            byte[] buffer = new byte[65536];
            int n;
            while ((n = in.read(buffer)) > 0) o.write(buffer, 0, n);
        }
        temp.delete();
    }

    private static void release() {
        try { if (codec != null) { codec.stop(); codec.release(); } } catch (Exception ignored) {}
        try { if (muxer != null) muxer.release(); } catch (Exception ignored) {}
        codec = null;
        muxer = null;
    }
}
