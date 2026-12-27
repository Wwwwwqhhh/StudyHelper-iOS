import { RuntimePlatform } from './RuntimePlatform';
import { common } from '@kit.AbilityKit';
export interface KnowledgePickedFile { name: string; base64: string; }
export declare function pickKnowledgeFiles(context: common.Context, platform: RuntimePlatform): Promise<KnowledgePickedFile[]>;
export declare function saveKnowledgeFile(context: common.Context, file: KnowledgePickedFile): Promise<string>;
export declare function readKnowledgeFile(path: string, root: string): Promise<string>;
export declare function removeKnowledgeFile(path: string, root: string): Promise<void>;
export declare function decodeKnowledgeText(base64: string): string;
export declare function finishKnowledgeFile(path: string, root: string): Promise<void>;
export declare function recoverKnowledgeFiles(root: string, publishedPaths: string[]): Promise<string[]>;
