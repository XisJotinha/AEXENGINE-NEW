package org.aex.render;

import android.content.ContentValues;
import android.app.Activity;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.View;
import android.view.ViewGroup;
import android.media.Image;
import android.media.MediaExtractor;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.MediaMuxer;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.ShortBuffer;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import org.haxe.extension.Extension;

public class AEXRender {
    private static MediaCodec codec;
    private static MediaMuxer muxer;
    private static File temp;
    private static String name;
    private static int width, height, fps, track, count;
    private static boolean muxing;
    private static Panel panel;
    private static final int MAX_HEIGHT = 2160;
    private static int[] columns; // posição de cada coluna do vídeo na tela
    private static int columnsSrc;
    private static final int THREADS =
        Math.max(1, Math.min(4, Runtime.getRuntime().availableProcessors()));
    private static final ExecutorService pool = Executors.newFixedThreadPool(THREADS);
    private static byte[][] rows; // uma linha de brilho (Y) por thread
    // codifica em paralelo com o jogo: no máximo 1 frame em andamento
    private static final ExecutorService encoder = Executors.newSingleThreadExecutor();
    private static Future<String> pending;

    /* Painel nativo: fica por cima do jogo e não aparece no vídeo. */
    private static class Panel extends View {
        String time = "", message = null;
        float value;
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

        Panel(Context c) { super(c); }

        @Override protected void onDraw(Canvas c) {
            float w = getWidth(), h = getHeight();
            float l = w * .2f, t = h * .15f, r = w * .8f, b = h * .85f;
            c.drawColor(Color.rgb(150, 60, 170));
            paint.setColor(Color.rgb(90, 90, 90));
            c.drawRect(l, t, r, b, paint);
            paint.setColor(Color.WHITE);
            paint.setTextAlign(Paint.Align.CENTER);
            paint.setFakeBoldText(true);
            if (message != null) {
                paint.setTextSize(h * .045f);
                float y = h * .46f;
                for (String line : message.split("\n")) {
                    c.drawText(line, w / 2, y, paint);
                    y += h * .07f;
                }
                paint.setTextSize(h * .03f);
                c.drawText("Toque para fechar", w / 2, b - h * .05f, paint);
                return;
            }
            paint.setTextSize(h * .04f);
            c.drawText("Renderizando...", w / 2, t + h * .1f, paint);
            paint.setTextSize(h * .09f);
            c.drawText(time, w / 2, h * .55f, paint);
            float bl = l + w * .03f, br = r - w * .03f, bt = h * .65f, bb = h * .75f;
            float end = bl + (br - bl) * value;
            paint.setColor(Color.rgb(50, 50, 50));
            c.drawRect(bl, bt, br, bb, paint);
            c.save();
            c.clipRect(bl, bt, end, bb);
            c.drawColor(Color.rgb(27, 115, 24));
            paint.setColor(Color.rgb(66, 186, 62));
            paint.setStrokeWidth(h * .05f);
            float step = h * .14f;
            float shift = (System.currentTimeMillis() / 8) % (long) step;
            for (float x = bl - step + shift; x < end + step; x += step)
                c.drawLine(x, bb + h * .02f, x + (bb - bt), bt - h * .02f, paint);
            c.restore();
        }
    }

    private static void show(final String time, final float value, final String message) {
        final Activity activity = Extension.mainActivity;
        activity.runOnUiThread(new Runnable() {
            public void run() {
                if (panel == null) {
                    panel = new Panel(activity);
                    activity.addContentView(panel, new ViewGroup.LayoutParams(-1, -1));
                }
                panel.time = time;
                panel.value = value;
                panel.message = message;
                if (message != null) panel.setOnClickListener(new View.OnClickListener() {
                    public void onClick(View v) {
                        ((ViewGroup) v.getParent()).removeView(v);
                        panel = null;
                    }
                });
                panel.invalidate();
            }
        });
    }

    public static void progress(String time, float value) { show(time, value, null); }

    public static void done(String message) {
        if (message.contains("Erro") || message.contains("travou") || message.contains("sem áudio:"))
            saveError(message);
        show("", 1, message);
    }

    /* Salva o erro em Download/AeX Render Errors/aex_rendercrash.txt */
    private static void saveError(String message) {
        try {
            OutputStream out;
            if (Build.VERSION.SDK_INT >= 29) {
                ContentValues v = new ContentValues();
                v.put("_display_name", "aex_rendercrash.txt");
                v.put("mime_type", "text/plain");
                v.put("relative_path", "Download/AeX Render Errors");
                Context context = Extension.mainContext;
                Uri uri = context.getContentResolver().insert(
                    Uri.parse("content://media/external/downloads"), v);
                out = context.getContentResolver().openOutputStream(uri);
            } else {
                File dir = new File(Environment.getExternalStorageDirectory(), "Download/AeX Render Errors");
                dir.mkdirs();
                out = new FileOutputStream(new File(dir, "aex_rendercrash.txt"));
            }
            try (OutputStream o = out) {
                String text = new java.util.Date() + "\n\n" + message;
                o.write(text.getBytes("UTF-8"));
            }
        } catch (Throwable ignored) {
            // salvar o erro nunca pode fechar o jogo
        }
    }

    private static volatile int blurAmount;
    private static byte[] previous; // brilho reduzido (1/4) do quadro anterior
    private static final int BLOCK = 8, RANGE = 12; // na imagem reduzida

    public static void blur(int amount) {
        blurAmount = amount;
        previous = null;
    }

    /* Borrão na direção do movimento: compara com o quadro anterior em blocos. */
    private static byte[] applyBlur(final byte[] rgba, final int w, final int h) throws Exception {
        if (blurAmount <= 0) return rgba;
        final float strength = blurAmount / 75f; // Leve 0,47 / Médio 1 / Alto 2,13
        final int sw = w / 4, sh = h / 4;
        final byte[] small = new byte[sw * sh];
        for (int y = 0; y < sh; y++)
            for (int x = 0; x < sw; x++) {
                int i = (y * 4 * w + x * 4) * 4;
                small[y * sw + x] = (byte) (((rgba[i] & 255) + 2 * (rgba[i + 1] & 255) + (rgba[i + 2] & 255)) >> 2);
            }
        final byte[] old = previous;
        previous = small;
        if (old == null || old.length != small.length) return rgba;

        final int bw = (sw + BLOCK - 1) / BLOCK, bh = (sh + BLOCK - 1) / BLOCK;
        final float[] mx = new float[bw * bh], my = new float[bw * bh];
        List<Callable<Object>> search = new ArrayList<Callable<Object>>(THREADS);
        for (int t = 0; t < THREADS; t++) {
            final int from = bh * t / THREADS, to = bh * (t + 1) / THREADS;
            search.add(new Callable<Object>() {
                public Object call() {
                    for (int by = from; by < to; by++)
                        for (int bx = 0; bx < bw; bx++) {
                            int k = by * bw + bx;
                            int still = cost(small, old, sw, sh, bx, by, 0, 0, Integer.MAX_VALUE);
                            if (still < BLOCK * BLOCK * 3) continue; // bloco parado
                            int best = still, vx = 0, vy = 0;
                            for (int dy = -RANGE; dy <= RANGE; dy++)
                                for (int dx = -RANGE; dx <= RANGE; dx++) {
                                    int penalty = (Math.abs(dx) + Math.abs(dy)) * 4;
                                    int c = cost(small, old, sw, sh, bx, by, dx, dy, best - penalty) + penalty;
                                    if (c < best) { best = c; vx = dx; vy = dy; }
                                }
                            mx[k] = vx * 4 * strength;
                            my[k] = vy * 4 * strength;
                        }
                    return null;
                }
            });
        }
        for (Future<Object> job : pool.invokeAll(search)) job.get();

        final byte[] out = rgba.clone();
        List<Callable<Object>> paint = new ArrayList<Callable<Object>>(THREADS);
        for (int t = 0; t < THREADS; t++) {
            final int from = h * t / THREADS, to = h * (t + 1) / THREADS;
            paint.add(new Callable<Object>() {
                public Object call() {
                    for (int y = from; y < to; y++) {
                        float gy = Math.max(0, Math.min(bh - 1, y / (BLOCK * 4f) - .5f));
                        int y0 = (int) gy, y1 = Math.min(bh - 1, y0 + 1);
                        float fy = gy - y0;
                        for (int x = 0; x < w; x++) {
                            // mistura os vetores vizinhos para não aparecer quadriculado
                            float gx = Math.max(0, Math.min(bw - 1, x / (BLOCK * 4f) - .5f));
                            int x0 = (int) gx, x1 = Math.min(bw - 1, x0 + 1);
                            float fx = gx - x0;
                            int a = y0 * bw + x0, b = y0 * bw + x1, c = y1 * bw + x0, d = y1 * bw + x1;
                            float lx = (mx[a] * (1 - fx) + mx[b] * fx) * (1 - fy) + (mx[c] * (1 - fx) + mx[d] * fx) * fy;
                            float ly = (my[a] * (1 - fx) + my[b] * fx) * (1 - fy) + (my[c] * (1 - fx) + my[d] * fx) * fy;
                            float length = Math.max(Math.abs(lx), Math.abs(ly));
                            if (length < 1.5f || (x < w * .28f && y < h * .15f)) continue; // painel de FPS fica nítido
                            int n = Math.min(16, (int) length / 2 + 2);
                            int r = 0, g = 0, bl = 0;
                            for (int s = 0; s < n; s++) {
                                float p = (float) s / (n - 1) - .5f;
                                int px = Math.max(0, Math.min(w - 1, (int) (x + lx * p + .5f)));
                                int py = Math.max(0, Math.min(h - 1, (int) (y + ly * p + .5f)));
                                int j = (py * w + px) * 4;
                                r += rgba[j] & 255;
                                g += rgba[j + 1] & 255;
                                bl += rgba[j + 2] & 255;
                            }
                            int i = (y * w + x) * 4;
                            out[i] = (byte) (r / n);
                            out[i + 1] = (byte) (g / n);
                            out[i + 2] = (byte) (bl / n);
                        }
                    }
                    return null;
                }
            });
        }
        for (Future<Object> job : pool.invokeAll(paint)) job.get();
        return out;
    }

    /* Diferença entre um bloco atual e o anterior deslocado; para cedo se passar do limite. */
    private static int cost(byte[] now, byte[] old, int w, int h, int bx, int by, int dx, int dy, int limit) {
        int sum = 0;
        for (int j = 0; j < BLOCK && sum < limit; j++) {
            int y = Math.min(h - 1, by * BLOCK + j), oy = Math.max(0, Math.min(h - 1, y + dy));
            for (int i = 0; i < BLOCK; i++) {
                int x = Math.min(w - 1, bx * BLOCK + i), ox = Math.max(0, Math.min(w - 1, x + dx));
                sum += Math.abs((now[y * w + x] & 255) - (old[oy * w + ox] & 255));
            }
        }
        return sum;
    }

    public static String start(int w, int h, int rate, String fileName) {
        try {
            await(); // nada pode estar codificando aqui
            release();
            saveExitReport(); // por que o app fechou da última vez
            // reduz para 720p mantendo a proporção (lados pares)
            if (h > MAX_HEIGHT) {
                w = (int) ((long) w * MAX_HEIGHT / h) & ~1;
                h = MAX_HEIGHT;
            }
            width = w; height = h; fps = rate; name = fileName;
            rows = new byte[THREADS][w];
            columns = null;
            count = 0; muxing = false;
            temp = new File(Extension.mainContext.getCacheDir(), "aex_temp.mp4");
            MediaFormat f = MediaFormat.createVideoFormat("video/avc", w, h);
            f.setInteger(MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
            // 6 Mbps em 720p60, proporcional ao tamanho e ao FPS
            long bits = 6000000L * width * height * fps / (1280L * 720 * 60);
            f.setInteger(MediaFormat.KEY_BIT_RATE, (int) Math.max(500000, Math.min(20000000, bits)));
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

    /* Salva em Download/aex_crash.txt o motivo do último fechamento (Android 11+). */
    private static void saveExitReport() {
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.content.Context c = Extension.mainContext;
            android.app.ActivityManager am = (android.app.ActivityManager)
                c.getSystemService(android.content.Context.ACTIVITY_SERVICE);
            java.util.List<android.app.ApplicationExitInfo> list =
                am.getHistoricalProcessExitReasons(null, 0, 5);
            if (list.isEmpty()) return;
            StringBuilder text = new StringBuilder(
                "motivo: 2=sinal 3=pouca memoria 4=erro Java 5=erro nativo 6=travou (ANR)\n\n");
            for (android.app.ApplicationExitInfo i : list) {
                text.append(new java.util.Date(i.getTimestamp()))
                    .append("\nmotivo=").append(i.getReason())
                    .append(" status=").append(i.getStatus())
                    .append(" RAM(KB)=").append(i.getRss())
                    .append("\n").append(i.getDescription()).append("\n\n");
            }
            android.content.ContentValues v = new android.content.ContentValues();
            v.put("_display_name", "aex_crash.txt");
            v.put("mime_type", "text/plain");
            android.net.Uri uri = c.getContentResolver().insert(
                android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
            java.io.OutputStream out = c.getContentResolver().openOutputStream(uri);
            try {
                out.write(text.toString().getBytes("UTF-8"));
            } finally {
                out.close();
            }
        } catch (Throwable ignored) {
            // o relatório nunca pode atrapalhar a renderização
        }
    }

    /* Espera o frame em andamento e devolve o erro dele, se houver. */
    private static String await() {
        if (pending == null) return "";
        try {
            return pending.get();
        } catch (Exception e) {
            return "Erro no quadro: " + e;
        } finally {
            pending = null;
        }
    }

    /* O jogo captura o próximo frame enquanto este é codificado.
       O array vindo do JNI é uma cópia, então pode ser usado depois. */
    public static String frame(final byte[] rgba, final int srcW, final int srcH) {
        String error = await();
        if (error.length() > 0) return error;
        pending = encoder.submit(new Callable<String>() {
            public String call() throws Exception {
                return encodeFrame(applyBlur(rgba, srcW, srcH), srcW, srcH);
            }
        });
        return "";
    }

    private static String encodeFrame(final byte[] rgba, final int srcW, final int srcH) {
        try {
            int index = -1;
            for (int tries = 0; index < 0 && tries < 500; tries++) {
                index = codec.dequeueInputBuffer(10000);
                drain(false);
            }
            if (index < 0) return "Encoder travou";
            Image img = codec.getInputImage(index);
            Image.Plane[] p = img.getPlanes();
            final ByteBuffer yb = p[0].getBuffer(), ub = p[1].getBuffer(), vb = p[2].getBuffer();
            final int yr = p[0].getRowStride(), yp = p[0].getPixelStride();
            final int ur = p[1].getRowStride(), up = p[1].getPixelStride();
            final int vr = p[2].getRowStride(), vp = p[2].getPixelStride();
            if (columns == null || columnsSrc != srcW) {
                columns = new int[width];
                for (int x = 0; x < width; x++) columns[x] = (int) ((long) x * srcW / width) * 4;
                columnsSrc = srcW;
            }
            // cada thread converte uma faixa de linhas
            List<Callable<Object>> jobs = new ArrayList<Callable<Object>>(THREADS);
            for (int t = 0; t < THREADS; t++) {
                final int from = height * t / THREADS, to = height * (t + 1) / THREADS;
                final byte[] row = rows[t];
                final ByteBuffer yBand = yb.duplicate(); // posição própria
                jobs.add(new Callable<Object>() {
                    public Object call() {
                        convert(rgba, srcW, srcH, from, to, row, yBand, ub, vb, yr, yp, ur, up, vr, vp);
                        return null;
                    }
                });
            }
            for (Future<Object> job : pool.invokeAll(jobs)) job.get(); // espera e repassa erros
            codec.queueInputBuffer(index, 0, width * height * 3 / 2, count * 1000000L / fps, 0);
            count++;
            drain(false);
            return "";
        } catch (Exception e) {
            return "Erro no quadro: " + e;
        }
    }

    private static void convert(byte[] rgba, int srcW, int srcH, int from, int to, byte[] row,
            ByteBuffer yBand, ByteBuffer ub, ByteBuffer vb,
            int yr, int yp, int ur, int up, int vr, int vp) {
            for (int y = from; y < to; y++) {
                int line = (int) ((long) y * srcH / height) * srcW * 4;
                boolean chromaLine = (y & 1) == 0;
                for (int x = 0; x < width; x++) {
                    int i = line + columns[x];
                    int r = rgba[i] & 255, g = rgba[i + 1] & 255, b = rgba[i + 2] & 255;
                    row[x] = (byte) (((66 * r + 129 * g + 25 * b + 128) >> 8) + 16);
                    if (chromaLine && (x & 1) == 0) {
                        ub.put((y / 2) * ur + (x / 2) * up, (byte) (((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128));
                        vb.put((y / 2) * vr + (x / 2) * vp, (byte) (((112 * r - 94 * g - 18 * b + 128) >> 8) + 128));
                    }
                }
                // copia a linha inteira de uma vez quando o encoder permite
                if (yp == 1) {
                    yBand.position(y * yr);
                    yBand.put(row, 0, width);
                } else {
                    for (int x = 0; x < width; x++) yBand.put(y * yr + x * yp, row[x]);
                }
            }
    }

    public static String finish(String audio, int offsetMs) {
        try {
            String error = await(); // último frame
            if (error.length() > 0) return error;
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
            String warning = "";
            if (audio.length() == 0) warning = "\nSem áudio: não achei o Inst.ogg";
            else try {
                addAudio(offsetMs);
            } catch (Throwable e) {
                warning = "\nSalvo sem áudio: " + e;
            }
            save();
            return "Renderização de vídeo realizada!\n(vídeo salvo em Download/AEX Render)" + warning;
        } catch (Exception e) {
            return "Erro ao salvar: " + e;
        } finally {
            release();
        }
    }

    private static short[] mix;
    private static int rate;

    // o áudio é preparado em segundo plano enquanto o vídeo renderiza
    private static final ExecutorService audioWorker = Executors.newSingleThreadExecutor();
    private static Future<Object> audioJob;
    private static ArrayList<ByteBuffer> chunks;
    private static ArrayList<Long> times;
    private static MediaFormat audioFormat;

    private static volatile int audioBits = 128000;

    public static void prepare(final String audio, final int bits) {
        audioJob = audio.length() == 0 ? null : audioWorker.submit(new Callable<Object>() {
            public Object call() throws Exception {
                audioBits = bits;
                encodeAudio(audio.split("\n"));
                return null;
            }
        });
    }

    private static MediaExtractor open(String path, String prefix) throws IOException {
        MediaExtractor ex = new MediaExtractor();
        ex.setDataSource(path);
        for (int i = 0; i < ex.getTrackCount(); i++)
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME).startsWith(prefix)) {
                ex.selectTrack(i);
                return ex;
            }
        throw new IOException("faixa não encontrada: " + path);
    }

    /* Decodifica um .ogg e soma na mixagem estéreo. */
    private static void decode(String path) throws IOException {
        MediaExtractor ex = open(path, "audio/");
        MediaFormat f = ex.getTrackFormat(ex.getSampleTrackIndex());
        MediaCodec dec = MediaCodec.createDecoderByType(f.getString(MediaFormat.KEY_MIME));
        dec.configure(f, null, null, 0);
        dec.start();
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        int inRate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE);
        int channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
        if (mix == null) {
            rate = inRate;
            long us = f.containsKey(MediaFormat.KEY_DURATION)
                ? f.getLong(MediaFormat.KEY_DURATION) : 600000000L;
            mix = new short[(int) ((us + 1000000L) * rate / 1000000L) * 2];
        }
        long read = 0;
        boolean inputDone = false;
        int idle = 0;
        try {
            while (idle < 1000) {
                while (!inputDone) {
                    int in = dec.dequeueInputBuffer(0);
                    if (in < 0) break;
                        int size = ex.readSampleData(dec.getInputBuffer(in), 0);
                        inputDone = size < 0;
                        dec.queueInputBuffer(in, 0, inputDone ? 0 : size, inputDone ? 0 : ex.getSampleTime(),
                            inputDone ? MediaCodec.BUFFER_FLAG_END_OF_STREAM : 0);
                        if (!inputDone) ex.advance();
                }
                int out = dec.dequeueOutputBuffer(info, 5000);
                if (out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    inRate = dec.getOutputFormat().getInteger(MediaFormat.KEY_SAMPLE_RATE);
                    channels = dec.getOutputFormat().getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                } else if (out >= 0) {
                    idle = 0;
                    ByteBuffer data = dec.getOutputBuffer(out);
                    data.position(info.offset);
                    data.limit(info.offset + info.size);
                    ShortBuffer pcm = data.order(ByteOrder.nativeOrder()).asShortBuffer();
                    int frames = pcm.remaining() / channels;
                    short[] samples = new short[frames * channels];
                    pcm.get(samples);
                    for (int i = 0; i < frames; i++, read++) {
                        long at = read * rate / inRate;
                        if (at < 0 || at * 2 + 1 >= mix.length) continue;
                        for (int c = 0; c < 2; c++) {
                            int k = (int) at * 2 + c;
                            int v = mix[k] + samples[i * channels + Math.min(c, channels - 1)];
                            mix[k] = (short) Math.max(-32768, Math.min(32767, v));
                        }
                    }
                    dec.releaseOutputBuffer(out, false);
                    if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return;
                } else idle++;
            }
            throw new IOException("decoder travou");
        } finally {
            dec.release();
            ex.release();
        }
    }

    /* Mixa e codifica em AAC (roda junto com o vídeo). */
    private static void encodeAudio(String[] files) throws IOException {
        mix = null;
        for (String path : files) decode(path);

        MediaFormat f = MediaFormat.createAudioFormat("audio/mp4a-latm", rate, 2);
        f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC);
        f.setInteger(MediaFormat.KEY_BIT_RATE, audioBits);
        f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384);
        MediaCodec enc = MediaCodec.createEncoderByType("audio/mp4a-latm");
        enc.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        enc.start();
        chunks = new ArrayList<ByteBuffer>();
        times = new ArrayList<Long>();
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        int position = 0, idle = 0;
        boolean inputDone = false;
        while (true) {
            while (!inputDone) {
                int in = enc.dequeueInputBuffer(0);
                if (in < 0) break;
                    ByteBuffer data = enc.getInputBuffer(in);
                    data.clear();
                    int n = Math.min(data.remaining() / 4 * 2, mix.length - position);
                    data.order(ByteOrder.nativeOrder()).asShortBuffer().put(mix, position, n);
                    inputDone = n == 0;
                    enc.queueInputBuffer(in, 0, n * 2, (position / 2) * 1000000L / rate,
                        inputDone ? MediaCodec.BUFFER_FLAG_END_OF_STREAM : 0);
                    position += n;
            }
            int out = enc.dequeueOutputBuffer(info, 5000);
            if (out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) audioFormat = enc.getOutputFormat();
            else if (out >= 0) {
                idle = 0;
                if (info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                    ByteBuffer data = enc.getOutputBuffer(out);
                    data.position(info.offset);
                    data.limit(info.offset + info.size);
                    ByteBuffer copy = ByteBuffer.allocate(info.size);
                    copy.put(data);
                    chunks.add(copy);
                    times.add(info.presentationTimeUs);
                }
                enc.releaseOutputBuffer(out, false);
                if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
            } else if (++idle > 1000) throw new IOException("encoder de áudio travou");
        }
        enc.release();
        mix = null;
    }

    /* Junta o áudio pronto com o vídeo, aplicando o atraso do início. */
    private static void addAudio(int offsetMs) throws Exception {
        if (audioJob == null) throw new IOException("áudio não preparado");
        audioJob.get(); // espera só o que ainda faltar
        audioJob = null;
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        File joined = new File(temp.getParentFile(), "aex_final.mp4");
        MediaExtractor video = open(temp.getPath(), "video/");
        MediaMuxer m = new MediaMuxer(joined.getPath(), MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
        int v = m.addTrack(video.getTrackFormat(video.getSampleTrackIndex()));
        int a = m.addTrack(audioFormat);
        m.start();
        ByteBuffer buffer = ByteBuffer.allocate(width * height * 3 / 2);
        int size;
        while ((size = video.readSampleData(buffer, 0)) >= 0) {
            info.set(0, size, video.getSampleTime(),
                (video.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_SYNC) != 0
                    ? MediaCodec.BUFFER_FLAG_KEY_FRAME : 0);
            m.writeSampleData(v, buffer, info);
            video.advance();
        }
        long end = count * 1000000L / fps;
        for (int i = 0; i < chunks.size(); i++) {
            long time = times.get(i) + offsetMs * 1000L;
            if (time < 0 || time > end) continue; // corta o que fica fora do vídeo
            chunks.get(i).position(0);
            info.set(0, chunks.get(i).capacity(), time, MediaCodec.BUFFER_FLAG_KEY_FRAME);
            m.writeSampleData(a, chunks.get(i), info);
        }
        m.stop();
        m.release();
        video.release();
        temp.delete();
        temp = joined;
        chunks = null;
        times = null;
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
        previous = null;
        try { if (codec != null) { codec.stop(); codec.release(); } } catch (Exception ignored) {}
        try { if (muxer != null) muxer.release(); } catch (Exception ignored) {}
        codec = null;
        muxer = null;
    }
}
