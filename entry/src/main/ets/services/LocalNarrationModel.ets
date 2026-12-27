import { LocalSpeechModelStore, LocalModelDownloadProfile } from './LocalSpeechModelStore';
import { IOSNarrationModelDownloadStore } from './IOSNarrationModelDownloadStore';
import { currentPlatform } from './CurrentPlatform';

const SOURCE: string = 'csukuangfj/vits-melo-tts-zh_en/resolve/429313da50f2c58c4dcfb6e55715d46c9752c847/';
export const LOCAL_NARRATION_WEIGHT_BYTES: number = 53517430;
const NARRATION_PROFILE: LocalModelDownloadProfile = {
  version: 'melotts-zh-en-int8-429313d',
  sources: ['https://hf-mirror.com/' + SOURCE, 'https://huggingface.co/' + SOURCE],
  files: [
    { name: 'model.int8.onnx', size: LOCAL_NARRATION_WEIGHT_BYTES, sha256: 'f085f5079e05f039b800aeb542f5253c26a303211b0c6465d0d9387977855a63' },
    { name: 'lexicon.txt', size: 10000000, sha256: '' },
    { name: 'tokens.txt', size: 16384, sha256: '' },
    { name: 'LICENSE', size: 16384, sha256: '' }
  ],
  missingMessage: '请先在「语音识别设置 → 本地识别」中下载本地朗读模型'
};
const IOS_NARRATION_PROFILE: LocalModelDownloadProfile = {
  version: NARRATION_PROFILE.version,
  sources: NARRATION_PROFILE.sources,
  files: [
    NARRATION_PROFILE.files[0],
    { name: 'lexicon.txt', size: 6837650, sha256: '54359e649d3e0761f0c46d9d9284a3b3952b982cdf03b880cfa959efdcea6cfa' },
    { name: 'tokens.txt', size: 655, sha256: 'd18664a7e12bd7ea1022ddaf951e534e136815016c5a809d6b64156bffb4369d' },
    { name: 'LICENSE', size: 1053, sha256: '88a50e5a02bbc2a5c2f084dc19da751aa97b1690f5fda76cd8005c8634d1ca70' }
  ],
  missingMessage: NARRATION_PROFILE.missingMessage
};
export const localNarrationModelStore: LocalSpeechModelStore = currentPlatform() === 'ios' ?
  new IOSNarrationModelDownloadStore(IOS_NARRATION_PROFILE) : new LocalSpeechModelStore(NARRATION_PROFILE);
