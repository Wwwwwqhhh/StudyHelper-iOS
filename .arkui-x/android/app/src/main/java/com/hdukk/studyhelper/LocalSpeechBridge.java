package com.hdukk.studyhelper;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;
import android.util.Log;
import java.io.File;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import com.k2fsa.sherpa.onnx.*;
import ohos.ace.adapter.capability.bridge.BridgePlugin;


public final class LocalSpeechBridge extends BridgePlugin {
    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Map<String, Session> sessions = new HashMap<>();
    private long sequence;
    private volatile boolean disposed;

    private Model cachedModel;
    private String cachedDirectory;
    private OfflineTts narration;
    private String narrationDirectory;

    private static final class Model {

        OnlineRecognizer recognizer;
        int sessions;
        boolean cached;
        void releaseIfUnused() {
            if (!cached && sessions == 0 && recognizer != null) {
                recognizer.release();
                recognizer = null;
            }
        }
    }
    private static final class Session {
        final Model model;
        OnlineStream stream;
        Session(Model model) { this.model = model; model.sessions++; }
        void release() {
            if (stream != null) { stream.release(); stream = null; }
            model.sessions--;
            model.releaseIfUnused();
        }
    }
    private void releaseCachedModel() {
        if (cachedModel != null) {
            cachedModel.cached = false;
            cachedModel.releaseIfUnused();
            cachedModel = null;
            cachedDirectory = null;
        }
    }
    public LocalSpeechBridge(Activity activity) {
        super("StudyHelperLocalSpeech", BridgeType.JSON_TYPE);
        this.activity = activity;
    }
    private interface Operation { String run() throws Exception; }
    private String submit(String operation, Operation action) {
        if (disposed) return "closed";
        worker.execute(() -> {
            try { respond(operation, true, action.run()); }
            catch (Exception | LinkageError error) {

                Log.w("StudyHelperLocalSpeech", error.getClass().getSimpleName() + ": " + error.getMessage());
                respond(operation, false, "Paraformer 本地引擎不可用，请检查模型文件后重试");
            }
        });
        return "accepted";
    }
    private void respond(String operation, boolean success, String value) {
        main.post(() -> { if (!disposed) callMethod("localSpeechResponse", operation, success, value); });
    }
    private Model loadModel(String directory) throws Exception {


        String modelDirectory = new File(directory).getName();
        if (!modelDirectory.matches("paraformer-streaming-[A-Za-z0-9._-]+")) throw new IllegalArgumentException("Invalid model directory");
        File root = new File(activity.getFilesDir(), "files").getCanonicalFile();
        File path = new File(root, modelDirectory).getCanonicalFile();
        if (!path.getPath().startsWith(root.getPath() + File.separator)) throw new IllegalArgumentException("Invalid model directory");
        if (cachedModel != null && path.getPath().equals(cachedDirectory)) return cachedModel;
        for (String name : new String[]{"encoder.int8.onnx", "decoder.int8.onnx", "tokens.txt"}) {
            if (!new File(path, name).isFile()) throw new IllegalArgumentException("Missing model file");
        }
        System.loadLibrary("sherpa-onnx-jni");
        LibraryLoader.setAutoLoadEnabled(false);
        Model loaded = new Model();
        OnlineModelConfig model = OnlineModelConfig.builder()
            .setParaformer(OnlineParaformerModelConfig.builder()
                .setEncoder(new File(path, "encoder.int8.onnx").getPath())
                .setDecoder(new File(path, "decoder.int8.onnx").getPath()).build())
            .setTokens(new File(path, "tokens.txt").getPath())
            .setNumThreads(2).setProvider("cpu").setModelType("paraformer").build();
        loaded.recognizer = new OnlineRecognizer(OnlineRecognizerConfig.builder()
            .setFeatureConfig(FeatureConfig.builder().setSampleRate(16000).setFeatureDim(80).setDither(0).build())
            .setOnlineModelConfig(model).setEnableEndpoint(false).setDecodingMethod("greedy_search").build());
        releaseCachedModel();
        loaded.cached = true;
        cachedModel = loaded;
        cachedDirectory = path.getPath();
        return loaded;
    }
    public String prepare(String operation, String directory) {
        return submit(operation, () -> { loadModel(directory); return ""; });
    }
    public String releaseModel(String operation) {
        return submit(operation, () -> { releaseCachedModel(); return ""; });
    }
    public String open(String operation, String directory) {
        return submit(operation, () -> {
            Session session = new Session(loadModel(directory));
            try {
                session.stream = session.model.recognizer.createStream();
                if (session.stream.getPtr() == 0) throw new IllegalStateException("Cannot create speech stream");
                String handle = Long.toString(++sequence);
                sessions.put(handle, session);
                return handle;
            } catch (Exception | LinkageError error) { session.release(); throw error; }
        });
    }
    public String accept(String operation, String handle, String encoded, boolean last) {
        return submit(operation, () -> {
            Session session = sessions.get(handle);
            if (session == null) throw new IllegalStateException("Speech session closed");
            byte[] bytes = Base64.decode(encoded, Base64.NO_WRAP);
            if ((bytes.length & 1) != 0 || bytes.length > 128000) throw new IllegalArgumentException("Invalid PCM");
            float[] samples = new float[bytes.length / 2];
            for (int i = 0; i < samples.length; i++) {
                samples[i] = (short)((bytes[i * 2] & 255) | (bytes[i * 2 + 1] << 8)) / 32768.0f;
            }
            if (samples.length > 0) session.stream.acceptWaveform(samples, 16000);
            if (last) {
                session.stream.acceptWaveform(new float[8000], 16000);
                session.stream.inputFinished();
            }
            while (session.model.recognizer.isReady(session.stream)) session.model.recognizer.decode(session.stream);
            return session.model.recognizer.getResult(session.stream).getText();
        });
    }
    public String close(String operation, String handle) {
        return submit(operation, () -> { Session session = sessions.remove(handle); if (session != null) session.release(); return ""; });
    }
    private void releaseNarration() {
        if (narration != null) narration.release();
        narration = null;
        narrationDirectory = null;
    }
    public String synthesize(String operation, String directory, String text, String output, String speedText) {
        if (disposed) return "closed";
        worker.execute(() -> {
            try {
                double speed = Double.parseDouble(speedText);
                if (text.isEmpty() || text.length() > 500 || !Double.isFinite(speed) || speed < 0.5 || speed > 2)
                    throw new IllegalArgumentException("Invalid narration parameters");
                File root = new File(activity.getFilesDir(), "files").getCanonicalFile();
                String name = new File(directory).getName();
                if (!name.equals("melotts-zh-en-int8-429313d")) throw new IllegalArgumentException("Invalid model directory");
                File model = new File(root, name).getCanonicalFile();
                File wav = new File(output).getCanonicalFile();
                String privateRoot = activity.getApplicationInfo().dataDir;
                if (!model.getPath().startsWith(root.getPath() + File.separator) ||
                    !wav.getPath().startsWith(new File(privateRoot).getCanonicalPath() + File.separator) ||
                    !wav.getName().matches("local-narration-[0-9-]+\\.wav"))
                    throw new IllegalArgumentException("Invalid narration path");
                for (String filename : new String[]{"model.int8.onnx", "lexicon.txt", "tokens.txt"}) {
                    if (!new File(model, filename).isFile()) throw new IllegalArgumentException("Missing narration model file");
                }
                if (narration == null || !model.getPath().equals(narrationDirectory)) {
                    releaseNarration();
                    System.loadLibrary("sherpa-onnx-jni");
                    LibraryLoader.setAutoLoadEnabled(false);
                    OfflineTtsVitsModelConfig vits = OfflineTtsVitsModelConfig.builder()
                        .setModel(new File(model, "model.int8.onnx").getPath())
                        .setLexicon(new File(model, "lexicon.txt").getPath())
                        .setTokens(new File(model, "tokens.txt").getPath()).build();
                    OfflineTtsModelConfig config = OfflineTtsModelConfig.builder().setVits(vits)
                        .setNumThreads(2).setProvider("cpu").build();
                    narration = new OfflineTts(OfflineTtsConfig.builder().setModel(config).setMaxNumSentences(1).build());
                    narrationDirectory = model.getPath();
                }
                GeneratedAudio audio = narration.generate(text, 0, (float)speed);
                if (audio == null || audio.getSamples().length == 0 || !audio.save(wav.getPath()))
                    throw new IllegalStateException("No narration audio");
                respond(operation, true, "");
            } catch (Exception | LinkageError error) {
                respond(operation, false, "无法生成本地朗读音频，请检查模型文件");
            }
        });
        return "accepted";
    }
    public void stopForBackground() {
        worker.execute(() -> {
            for (Session session : sessions.values()) session.release();
            sessions.clear();
            releaseCachedModel();
            releaseNarration();
        });
    }
    public void dispose() {
        disposed = true;
        stopForBackground();
        worker.shutdown();
        release();
    }
}
