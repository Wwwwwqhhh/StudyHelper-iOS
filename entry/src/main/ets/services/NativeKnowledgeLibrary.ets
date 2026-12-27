import relationalStore from '@ohos.data.relationalStore';
import { common } from '@kit.AbilityKit';
import { StudyDatabase, StudyRow, StudyValue } from '../models/StudyPersistenceModels';
import { KnowledgeStore, NETWORK_EXAMPLE_TITLE } from './KnowledgeStore';
import { recoverKnowledgeFiles } from './NativeKnowledgeFiles';
class KnowledgeDatabase implements StudyDatabase {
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


let instance: KnowledgeStore | undefined = undefined;
let opening: Promise<KnowledgeStore> | undefined = undefined;
let recoveryNotice: string = '';
export function getKnowledgeRecoveryNotice(): string { return recoveryNotice; }
export function getKnowledgeStore(): KnowledgeStore | undefined { return instance; }
export function initializeKnowledgeLibrary(context: common.Context): Promise<KnowledgeStore> {


  if (opening === undefined) opening = openLibrary(context).catch((error: Error) => { opening = undefined; throw error; });
  return opening;
}
async function openLibrary(context: common.Context): Promise<KnowledgeStore> {
  const config: relationalStore.StoreConfig = { name: 'knowledge.db', securityLevel: relationalStore.SecurityLevel.S1 };
  const native: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
  const database: KnowledgeDatabase=new KnowledgeDatabase(native);
  const store: KnowledgeStore = new KnowledgeStore(database);
  await store.initialize();
  // Initialization is still private here: include retained revisions, since an old
  // PDF can be committed even if its marker cleanup failed before a later replace.
  const revisions: StudyRow[]=await database.query('SELECT DISTINCT file_path FROM knowledge_revisions WHERE file_path<>\'\'',[]);
  const interrupted: string[]=await recoverKnowledgeFiles(context.filesDir,revisions.map((row:StudyRow):string=>row['file_path'] as string));


  if(interrupted.length>0)recoveryNotice='上次有 '+interrupted.length+' 份资料导入未完成（'+interrupted.join('、')+'）。未发布副本已清理，请重新导入重试。';
  if (!await store.hasNetworkExampleOrRemoval()) {
    await store.importDocument({ courseId: 'builtin-network-example', courseName: '示例·计算机网络', title: NETWORK_EXAMPLE_TITLE, format: 'md', source: 'builtin', text: BUILTIN_NETWORK, filePath: '' });
  }
  const documents = await store.listDocuments();
  let enabled: number = 0;
  for (const document of documents) if (document.enabled) enabled++;
  instance = store;
  console.info('Knowledge library ready: documents=' + documents.length + ' enabled=' + enabled);
  return store;
}
const BUILTIN_NETWORK: string = '# TCP 基础（教学样例）\n本资料由应用团队整理用于演示检索链路，不是用户课程资料或教师讲义，不作为权威教材。参考 RFC 9293 https://www.rfc-editor.org/rfc/rfc9293 与 RFC 5681 https://www.rfc-editor.org/rfc/rfc5681 。\n\n## 连接建立与关闭\nTCP 通过 SYN、SYN+ACK、ACK 三次握手同步初始序列号，确认双向通信。关闭每个方向分别使用 FIN 与 ACK，TCP 支持半关闭。握手次数不能简单等同于数据包数量（重传和合并会改变实际数量）。\n\n## 流量控制与拥塞控制\n流量控制保护接收端缓冲区，接收端通过接收窗口 rwnd 告知可接收的数据量。拥塞控制保护网络，发送端维护拥塞窗口 cwnd，根据拥塞信号调节发送速率。在常见 TCP 模型中，可发送的未确认数据受 min(rwnd,cwnd) 等约束。接收窗口大不意味着网络没有拥塞。\n\n## 慢启动与拥塞避免\n经典 RFC 5681 模型使用慢启动、拥塞避免、快速重传和快速恢复。慢启动阶段拥塞窗口随收到的确认增长；达到慢启动阈值后进入拥塞避免。不同实现可能采用不同拥塞算法，不能把某一算法的规则概括为所有 TCP。\n\n## 确认与重传\nTCP 使用字节序列号和累计确认实现可靠有序字节流。超时重传由重传计时器触发；经典快速重传由三个重复 ACK 触发。重复 ACK 不一定意味着接收端完全没有收到后续数据；它可能表示中间存在缺口。重传不等于建立新连接。\n\n## 易错对比\n流量控制关注接收端，拥塞控制关注网络。TCP 是字节流，不保留应用消息边界。可靠传输不等于应用一定成功处理数据。ACK 确认的是接收进度，不能直接作为业务完成凭证。';
