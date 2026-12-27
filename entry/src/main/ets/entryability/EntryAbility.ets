import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { KeyboardAvoidMode, window } from '@kit.ArkUI';
import { currentPlatform } from '../services/CurrentPlatform';
import { setAICredentialContext } from '../services/AIStartupService';
import { cancelActiveSpeech, prepareActiveSpeech, suspendActiveVoiceChat, resumeActiveVoiceChat, endActiveVoiceChat } from '../services/SpeechLifecycle';
import { requestScheduleWidgetOpen } from '../services/NativeScheduleWidget';

export default class EntryAbility extends UIAbility {
  private keyboardWindow: window.Window | undefined = undefined;
  private windowSizeListener: ((size: window.Size) => void) | undefined = undefined;

  private releaseKeyboardWindow(): void {
    if (this.keyboardWindow === undefined) return;
    try {
      if (this.windowSizeListener !== undefined) {
        this.keyboardWindow.off('windowSizeChange', this.windowSizeListener);
      }
    } catch (error) {
      console.warn('StudyHelperKeyboard: failed to release window listener: ' + (error as Error).message);
    }
    this.keyboardWindow = undefined;
    this.windowSizeListener = undefined;
    AppStorage.setOrCreate<number>('androidWindowHeightVp', 0);
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    console.info('Ability onCreate');

    setAICredentialContext(this.context);
    this.openScheduleFromForm(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.openScheduleFromForm(want);
  }

  private openScheduleFromForm(want: Want): void {
    const params = want.parameters?.params;
    if (typeof params !== 'string') return;
    try {
      const values: Record<string, string> = JSON.parse(params) as Record<string, string>;
      if (values.scheduleWidget === 'course') requestScheduleWidgetOpen();
    } catch {

    }
  }

  onDestroy(): void {
    endActiveVoiceChat();
    this.releaseKeyboardWindow();
    cancelActiveSpeech();
    console.info('Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {

    console.info('Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        console.error(`Failed to load the content. Cause: ${JSON.stringify(err)}`);
        return;
      }
      if (currentPlatform() === 'android') {
        try {


          this.releaseKeyboardWindow();
          const mainWindow = windowStage.getMainWindowSync();
          const uiContext = mainWindow.getUIContext();
          uiContext.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
          this.keyboardWindow = mainWindow;
          this.windowSizeListener = (size: window.Size): void => {
            AppStorage.setOrCreate<number>('androidWindowHeightVp', uiContext.px2vp(size.height));
          };
          this.windowSizeListener(mainWindow.getWindowProperties().windowRect);
          mainWindow.on('windowSizeChange', this.windowSizeListener);
        } catch (error) {
          console.error('StudyHelperKeyboard: failed to configure page resizing: ' + (error as Error).message);
        }
      }
      console.info('Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    endActiveVoiceChat();
    this.releaseKeyboardWindow();

    console.info('Ability onWindowStageDestroy');
  }

  onForeground(): void {
    resumeActiveVoiceChat();
    prepareActiveSpeech();
    AppStorage.setOrCreate('homeworkReminderResume', Date.now());

    console.info('Ability onForeground');
  }

  onBackground(): void {
    suspendActiveVoiceChat();
    cancelActiveSpeech();

    console.info('Ability onBackground');
  }
}
