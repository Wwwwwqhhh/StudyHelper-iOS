import { StudyDatabase } from '../models/StudyPersistenceModels';


export class StudyDatabaseAccess {
  private database: StudyDatabase;
  private queue: Promise<void> = Promise.resolve();

  constructor(database: StudyDatabase) {
    this.database = database;
  }

  serialized<T>(operation: () => Promise<T>): Promise<T> {
    const result: Promise<T> = this.queue.then(operation);

    this.queue = result.then(() => {}, () => {});
    return result;
  }

  async transaction<T>(operation: () => Promise<T>): Promise<T> {

    await this.database.begin();
    try {
      const result: T = await operation();
      await this.database.commit();
      return result;
    } catch (error) {
      await this.database.rollback();
      throw error as Error;
    }
  }
}
