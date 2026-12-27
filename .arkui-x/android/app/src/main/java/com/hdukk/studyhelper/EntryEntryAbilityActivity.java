package com.hdukk.studyhelper;

import android.os.Bundle;
import android.content.Intent;
import android.util.Log;
import android.graphics.Rect;
import android.view.View;

import ohos.stage.ability.adapter.StageActivity;


/**
 * Example ace activity class, which will load ArkUI-X ability instance.
 * StageActivity is provided by ArkUI-X
 * @see <a href=
 * "https://gitee.com/arkui-x/docs/blob/master/zh-cn/application-dev/tutorial/how-to-integrate-arkui-into-android.md">
 * to build android library</a>
 */
public class EntryEntryAbilityActivity extends StageActivity {
    private LocalSpeechBridge speechBridge;
    private VoiceChatBridge voiceChatBridge;
    private ChatAttachmentBridge chatAttachmentBridge;
    private KnowledgeFilesBridge knowledgeFilesBridge;
    private WrongQuestionBridge wrongQuestionBridge;
    private ScheduleWidgetBridge scheduleWidgetBridge;
    private HomeworkReminderBridge homeworkReminderBridge;
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        Log.e("HiHelloWorld", "EntryEntryAbilityActivity");

        setInstanceName("com.hdukk.studyhelper:entry:EntryAbility:");
        super.onCreate(savedInstanceState);
        speechBridge = new LocalSpeechBridge(this);
        voiceChatBridge = new VoiceChatBridge(this);
        chatAttachmentBridge = new ChatAttachmentBridge(this);
        knowledgeFilesBridge = new KnowledgeFilesBridge(this);
        wrongQuestionBridge = new WrongQuestionBridge(this);
        scheduleWidgetBridge = new ScheduleWidgetBridge(this);
        homeworkReminderBridge = new HomeworkReminderBridge(this);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == HomeworkReminderBridge.PERMISSION_REQUEST && homeworkReminderBridge != null) {
            homeworkReminderBridge.onPermissionResult();
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (scheduleWidgetBridge != null) scheduleWidgetBridge.onNewIntent(intent);
    }

    @Override
    public void onKeyboardHeightChanged(int height) {

        super.onKeyboardHeightChanged(height);
        final View content = findViewById(android.R.id.content);
        if (content == null) return;
        content.post(() -> {
            Rect visible = new Rect();
            content.getWindowVisibleDisplayFrame(visible);
            int[] location = new int[2];
            content.getLocationOnScreen(location);
            Log.i("StudyHelperKeyboard", "imePx=" + height
                + " contentHeightPx=" + content.getHeight()
                + " contentBottomPx=" + (location[1] + content.getHeight())
                + " visibleBottomPx=" + visible.bottom
                + " softInputMode=" + getWindow().getAttributes().softInputMode);
        });
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if ((requestCode == WrongQuestionBridge.PICK_IMAGE || requestCode == WrongQuestionBridge.TAKE_IMAGE) && wrongQuestionBridge != null) {
            wrongQuestionBridge.onImageResult(requestCode,resultCode,data);
        }
        if (requestCode == ChatAttachmentBridge.PICK_ATTACHMENT && chatAttachmentBridge != null) {
            chatAttachmentBridge.onFileResult(resultCode, data);
        }
        if (requestCode == KnowledgeFilesBridge.PICK_KNOWLEDGE && knowledgeFilesBridge != null) knowledgeFilesBridge.onFileResult(resultCode, data);
    }

    @Override
    protected void onStart() {
        if (voiceChatBridge != null) voiceChatBridge.startForForeground();
        super.onStart();
    }

    @Override
    protected void onStop() {

        if (voiceChatBridge != null) voiceChatBridge.stopForBackground();
        if (speechBridge != null) speechBridge.stopForBackground();
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        if (homeworkReminderBridge != null) { homeworkReminderBridge.release(); homeworkReminderBridge = null; }
        if (scheduleWidgetBridge != null) { scheduleWidgetBridge.release(); scheduleWidgetBridge = null; }
        if (wrongQuestionBridge != null) { wrongQuestionBridge.dispose(); wrongQuestionBridge = null; }
        if (chatAttachmentBridge != null) { chatAttachmentBridge.dispose(); chatAttachmentBridge = null; }
        if (knowledgeFilesBridge != null) { knowledgeFilesBridge.dispose(); knowledgeFilesBridge = null; }
        if (voiceChatBridge != null) { voiceChatBridge.dispose(); voiceChatBridge = null; }
        if (speechBridge != null) { speechBridge.dispose(); speechBridge = null; }
        super.onDestroy();
    }
}
