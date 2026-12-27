import audio from '@ohos.multimedia.audio';
import media from '@ohos.multimedia.media';
import fs from '@ohos.file.fs';

let active;
let revision = 0;

async function close(job) {
  if (active !== job) return;
  active = undefined;
  clearTimeout(job.timer);
  try { await job.player.release(); } catch {}
  try { await fs.close(job.file); } catch {}
}

export const speechOutput = {
  async play(path, mediaVolume = false) {
    const token = ++revision;
    const file = await fs.open(path, fs.OpenMode.READ_ONLY);
    let player;
    try { player = await media.createAVPlayer(); }
    catch (error) { await fs.close(file); throw error; }
    if (token !== revision) {
      try { await player.release(); } finally { await fs.close(file); }
      return 'cancelled';
    }
    return new Promise((resolve, reject) => {
      const job = {player, file, resolve, timer: undefined};
      active = job;
      const finish = async error => {
        if (active !== job) return;
        await close(job);
        if (error) reject(Error('设备音频播放失败')); else resolve('completed');
      };
      job.timer = setTimeout(() => finish(true), 180000);
      player.on('error', () => finish(true));
      player.on('stateChange', async state => {
        if (active !== job) return;
        try {
          if (state === 'initialized') {
            player.audioRendererInfo = {usage: mediaVolume ? audio.StreamUsage.STREAM_USAGE_MEDIA : audio.StreamUsage.STREAM_USAGE_VOICE_COMMUNICATION, rendererFlags: 0};
            await player.prepare();
          } else if (state === 'prepared') await player.play();
          else if (state === 'playing') console.info('VoiceChat Harmony player started');
          else if (state === 'completed') await finish(false);
          else if (state === 'error') await finish(true);
        } catch { await finish(true); }
      });
      try { player.fdSrc = {fd: file.fd}; } catch { finish(true); }
    });
  },
  async stop() {
    revision++;
    const job = active;
    if (!job) return;
    await close(job);
    job.resolve('cancelled');
  }
};

export function echoSupported(){return audio.getAudioManager().getStreamManager().isAcousticEchoCancelerSupported(audio.SourceType.SOURCE_TYPE_VOICE_COMMUNICATION);}
