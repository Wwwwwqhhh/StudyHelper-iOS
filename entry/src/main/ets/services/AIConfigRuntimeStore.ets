import fs from '@ohos.file.fs';
import { AIConfigPersistence } from '../models/AIConfigModels';


export class AIConfigRuntimeStore implements AIConfigPersistence {
  private path: string;

  constructor(filesDir: string) {
    this.path = filesDir + '/ai-config.runtime.json';
  }

  async readConfigText(): Promise<string | undefined> {

    try {
      if (!await fs.access(this.path)) {
        return undefined;
      }
      return await fs.readText(this.path);
    } catch {
      throw new Error('Private AI configuration could not be read');
    }
  }

  async saveConfigText(text: string): Promise<void> {

    const temporary: string = this.path + '.tmp';
    let file: fs.File | undefined = undefined;
    try {
      file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      await fs.write(file.fd, text);
      await fs.fsync(file.fd);
      await fs.close(file);
      file = undefined;

      if (await fs.readText(temporary) !== text) {
        throw new Error('Incomplete private configuration write');
      }

      await fs.rename(temporary, this.path);
    } catch {
      throw new Error('Private AI configuration could not be saved');
    } finally {
      try {
        if (file !== undefined) {
          await fs.close(file);
        }
      } catch {

      }
      try {
        if (await fs.access(temporary)) {
          await fs.unlink(temporary);
        }
      } catch {

      }
    }
  }
}
