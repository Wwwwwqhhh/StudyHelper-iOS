package com.hdukk.studyhelper;

import android.app.Activity;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.media.audiofx.AcousticEchoCanceler;
import android.os.Handler;
import android.os.Looper;
import android.media.MediaPlayer;
import android.util.Base64;
import ohos.ace.adapter.capability.bridge.BridgePlugin;

/** Platform audio I/O only. Recognition and chat remain in the shared ArkTS services. */
public final class VoiceChatBridge extends BridgePlugin {
    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final AudioManager audio;
    private volatile AudioRecord capture;
    private String captureId = "";
    private boolean foreground = true;
    private boolean visibilityObserved;
    private AcousticEchoCanceler echo;
    private Thread reader;
    private int oldMode = AudioManager.MODE_NORMAL;
    private boolean routeOwned;
    private MediaPlayer player;
    private boolean disposed;
    private String currentSpeech = "";

    public VoiceChatBridge(Activity activity) {
        super("StudyHelperVoiceChat", BridgeType.JSON_TYPE);
        this.activity = activity;
        audio = (AudioManager) activity.getSystemService(Activity.AUDIO_SERVICE);
    }
    private void result(String id, boolean ok, String value) {
        main.post(() -> { if (!disposed) callMethod("voiceResponse", id, ok, value); });
    }
    public String startCapture(String operation, String streamId) {
        main.post(() -> {
            if (disposed) return;
            if (!foreground) { result(operation, false, "应用处于后台"); return; }
            stopCaptureNow();
            try {
                oldMode = audio.getMode();
                audio.setMode(AudioManager.MODE_IN_COMMUNICATION);
                routeOwned = true;
                int minimum = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
                AudioRecord record = new AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, 16000,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, Math.max(6400, minimum));
                capture = record;
                captureId = streamId;
                if (record.getState() != AudioRecord.STATE_INITIALIZED) throw new IllegalStateException("capture");
                if (AcousticEchoCanceler.isAvailable()) {
                    echo = AcousticEchoCanceler.create(record.getAudioSessionId());
                    if (echo != null) echo.setEnabled(true);
                }
                // The communication source also enables platform-provided processing when supported.
                record.startRecording();
                reader = new Thread(() -> readAudio(record, streamId), "StudyHelperVoiceCapture");
                reader.start();
                boolean enabled = echo != null && echo.getEnabled();
                android.util.Log.i("StudyHelperVoiceChat", "AEC enabled: " + enabled);
                result(operation, true, enabled ? "aec" : "communication");
            } catch (Exception error) {
                stopCaptureNow(); result(operation, false, "无法启动通话录音，请检查麦克风权限");
            }
        });
        return "accepted";
    }
    private void readAudio(AudioRecord record, String streamId) {
        byte[] bytes = new byte[1280];
        while (capture == record) {
            int size;
            try { size = record.read(bytes, 0, bytes.length); }
            catch (RuntimeException error) { size = -1; }
            if (capture != record) return;
            if (size < 0) {
                main.post(() -> { if (capture == record && !disposed) callMethod("voiceCaptureError", streamId, "录音中断"); });
                return;
            }
            if (size > 0) {
                String encoded = Base64.encodeToString(bytes, 0, size, Base64.NO_WRAP);
                main.post(() -> { if (capture == record && !disposed) callMethod("voicePcm", streamId, encoded); });
            }
        }
    }
    private void stopCaptureNow() {
        AudioRecord record = capture;
        capture = null;
        captureId = "";
        if (record != null) {
            try { record.stop(); } catch (RuntimeException ignored) {}
        }
        if (reader != null) {
            try { reader.join(200); } catch (InterruptedException error) { Thread.currentThread().interrupt(); }
            reader = null;
        }
        if (echo != null) { echo.release(); echo = null; }
        if (record != null) record.release();
        if (routeOwned) { audio.setMode(oldMode); routeOwned = false; }
    }
    public String stopCapture(String operation, String streamId) {
        main.post(() -> { if (streamId.equals(captureId)) stopCaptureNow(); result(operation, true, ""); }); return "accepted";
    }
    private void finishSpeech(MediaPlayer source, boolean ok, String message) {
        if (source != player) return;
        String operation = currentSpeech;
        currentSpeech = "";
        player = null;
        source.release();
        result(operation, ok, message);
    }
    private void stopSpeechNow() {
        if (player != null) finishSpeech(player, true, "cancelled");
    }
    public String playSpeech(String operation, String path) {
        return playSpeechWithUsage(operation, path, AudioAttributes.USAGE_VOICE_COMMUNICATION);
    }
    public String playSpeechMedia(String operation, String path) {
        return playSpeechWithUsage(operation, path, AudioAttributes.USAGE_MEDIA);
    }
    private String playSpeechWithUsage(String operation, String path, int usage) {
        main.post(() -> {
            if (disposed || !foreground) { result(operation, true, "cancelled"); return; }
            stopSpeechNow();
            MediaPlayer source = new MediaPlayer();
            player = source;
            currentSpeech = operation;
            try {
                source.setAudioAttributes(new AudioAttributes.Builder().setUsage(usage)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build());
                source.setOnPreparedListener(ready -> {
                    if (player != ready) return;
                    try { ready.start(); }
                    catch (RuntimeException error) { finishSpeech(ready, false, "语音播放失败"); }
                });
                source.setOnCompletionListener(done -> finishSpeech(done, true, "completed"));
                source.setOnErrorListener((failed, what, extra) -> {
                    finishSpeech(failed, false, "语音播放失败");
                    return true;
                });
                source.setDataSource(path);
                source.prepareAsync();
            } catch (Exception error) { finishSpeech(source, false, "无法播放朗读音频"); }
        });
        return "accepted";
    }
    public String stopSpeech(String operation) {
        main.post(() -> { stopSpeechNow(); result(operation, true, ""); }); return "accepted";
    }
    public String voiceVisibilityState(String operation) {
        main.post(() -> { visibilityObserved = true; result(operation, true, Boolean.toString(foreground)); }); return "accepted";
    }
    public void startForForeground() {
        foreground = true;
        if (!disposed && visibilityObserved) callMethod("voiceVisibility", true);
    }
    public void stopForBackground() {
        foreground = false; stopSpeechNow(); stopCaptureNow();
        if (!disposed && visibilityObserved) callMethod("voiceVisibility", false);
    }
    public void dispose() { stopForBackground(); disposed = true; }
}
