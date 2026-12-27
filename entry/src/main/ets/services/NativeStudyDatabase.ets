import relationalStore from '@ohos.data.relationalStore';
import { common } from '@kit.AbilityKit';
import { StudyDatabase, StudyRow, StudyValue } from '../models/StudyPersistenceModels';
import { StudyRepository } from './StudyRepository';
import { CourseScheduleStore } from './CourseScheduleStore';
import { StudyDatabaseAccess } from './StudyDatabaseAccess';
import { readScheduleWidgetSnapshot, ScheduleWidgetSnapshot } from './ScheduleWidgetData';

class NativeStudyDatabase implements StudyDatabase {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }


  async execute(sql: string, args: StudyValue[]): Promise<void> {
    await this.store.executeSql(sql, args);
  }


  async query(sql: string, args: StudyValue[]): Promise<StudyRow[]> {
    const result: relationalStore.ResultSet = await this.store.querySql(sql, args);
    const rows: StudyRow[] = [];
    try {
      while (result.goToNextRow()) {
        const row: StudyRow = {};
        for (const name of result.columnNames) {
          const index: number = result.getColumnIndex(name);
          const value: relationalStore.ValueType = result.getValue(index);
          if (value === null || typeof value === 'string' || typeof value === 'number') {
            row[name] = value as StudyValue;
          }
        }
        rows.push(row);
      }
    } finally {
      result.close();
    }
    return rows;
  }


  async begin(): Promise<void> {
    this.store.beginTransaction();
  }


  async commit(): Promise<void> {
    this.store.commit();
  }


  async rollback(): Promise<void> {
    this.store.rollBack();
  }
}


export async function openStudyRepository(context: common.Context): Promise<StudyRepository> {
  const config: relationalStore.StoreConfig = {
    name: 'studyhelper.db',
    securityLevel: relationalStore.SecurityLevel.S1
  };
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
  return new StudyRepository(new NativeStudyDatabase(store));
}



export async function readNativeScheduleWidget(context: common.Context): Promise<ScheduleWidgetSnapshot> {
  const config: relationalStore.StoreConfig = {
    name: 'studyhelper.db', securityLevel: relationalStore.SecurityLevel.S1, isReadOnly: true
  };
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
  try {
    const database: NativeStudyDatabase = new NativeStudyDatabase(store);
    return await readScheduleWidgetSnapshot(new CourseScheduleStore(database, new StudyDatabaseAccess(database)));
  } finally {
    store.close();
  }
}
