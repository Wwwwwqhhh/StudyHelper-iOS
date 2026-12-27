import { Want } from '@kit.AbilityKit';
import { FormBindingData, HarmonyFormExtension, updateScheduleForm } from './HarmonyFormKit';
import { refreshHarmonyScheduleWidget, registerScheduleForm, removeScheduleForm, scheduleWidgetBinding } from '../services/HarmonyScheduleWidget';

export default class ScheduleFormAbility extends HarmonyFormExtension {
  onAddForm(want: Want): FormBindingData {
    registerScheduleForm(this.formContext(), this.addedFormId(want));
    this.refreshStoredSchedule();
    return scheduleWidgetBinding(this.formContext());
  }

  onCastToNormalForm(formId: string): void {
    registerScheduleForm(this.formContext(), formId);
    this.onUpdateForm(formId);
  }

  onUpdateForm(formId: string): void {
    updateScheduleForm(formId, scheduleWidgetBinding(this.formContext()))
      .catch(() => { console.warn('ScheduleWidget: scheduled refresh failed'); });
    this.refreshStoredSchedule();
  }

  onFormEvent(formId: string, message: string): void {
    let action: string = message;
    if (message.startsWith('{')) {
      try {
        action = (JSON.parse(message) as Record<string, string>).message;
      } catch {
        return;
      }
    }
    if (action === 'refreshSchedule') this.onUpdateForm(formId);
  }

  private refreshStoredSchedule(): void {
    refreshHarmonyScheduleWidget(this.formContext()).catch((error: Error) => {
      console.warn('ScheduleWidget: stored timetable refresh failed: ' + error.message);
    });
  }

  onRemoveForm(formId: string): void {
    removeScheduleForm(this.formContext(), formId);
  }
}
