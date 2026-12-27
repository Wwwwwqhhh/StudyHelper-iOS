import { common, Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import fs from '@ohos.file.fs';

export type FormBindingData = formBindingData.FormBindingData;

export function lockScheduleWidgetFile(file: fs.File): Promise<void> {
  // @ts-ignore HarmonyOS-only file lock; this adapter is never invoked on Android.
  return file.lock(true);
}

// This adapter is loaded only by HarmonyOS. The cross-platform compiler
// checks the native FormKit API against all targets unless suppressed here.
export function makeFormBindingData(grid: string, nextGrid: string): FormBindingData {
  // @ts-ignore HarmonyOS FormKit API.
  return formBindingData.createFormBindingData({ grid, nextGrid });
}

export function updateScheduleForm(formId: string, data: FormBindingData): Promise<void> {
  // @ts-ignore HarmonyOS FormKit API.
  return formProvider.updateForm(formId, data);
}

// @ts-ignore HarmonyOS FormKit API.
export class HarmonyFormExtension extends FormExtensionAbility {
  protected formContext(): common.Context {
    // @ts-ignore HarmonyOS FormKit API.
    return this.context;
  }

  protected addedFormId(want: Want): string {
    // @ts-ignore HarmonyOS FormKit API.
    if (want.parameters?.[formInfo.FormParam.TEMPORARY_KEY] === true) return '';
    // @ts-ignore HarmonyOS FormKit API.
    return String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] ?? '');
  }
}
