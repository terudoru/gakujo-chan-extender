import {
  ALL_FORMATS, BlobSource, BufferTarget, Conversion, Input, Mp3OutputFormat,
  Mp4OutputFormat, OggOutputFormat, Output, WavOutputFormat, WebMOutputFormat,
} from 'mediabunny';
import {beginEdit, button, fail, notify, signal} from './preview.js';

export async function show(file: File) {
  signal.throwIfAborted();
  const ext = file.name.split('.').pop()!.toLowerCase();
  const format = ext === 'wav' ? new WavOutputFormat() : ext === 'mp3' ? new Mp3OutputFormat() :
    ext === 'webm' ? new WebMOutputFormat() : /^(ogg|opus)$/.test(ext) ? new OggOutputFormat() :
    /^(mp4|m4a|m4v)$/.test(ext) ? new Mp4OutputFormat() : null;
  if (!format) return fail();
  const video = /^(mp4|m4v|webm)$/.test(ext);
  const media = document.createElement(video ? 'video' : 'audio') as HTMLVideoElement;
  media.controls = true;
  media.style.cssText = 'display:block;margin:12px auto;max-height:55dvh;max-width:100%';
  const input = new Input({source: new BlobSource(file), formats: ALL_FORMATS});
  signal.addEventListener('abort', () => input.dispose(), {once: true});
  // A WebView can lack a media player for a format the demuxer can read.
  // In that case still allow exact time input, without playhead controls.
  const src = URL.createObjectURL(file);
  signal.addEventListener('abort', () => { media.pause(); URL.revokeObjectURL(src); }, {once: true});
  const playable = await new Promise<boolean>(resolve => {
    media.onerror = () => resolve(false);
    media.onloadedmetadata = () => resolve(true);
    media.src = src;
    document.body.append(media);
  });
  const track = await input.getPrimaryVideoTrack();
  if (track) {
    const width = await track.getDisplayWidth(), height = await track.getDisplayHeight();
    if (width > 10000 || height > 10000 || width * height > 16000000) return fail();
  }
  const duration = playable && Number.isFinite(media.duration) ? media.duration : await input.computeDuration();
  if (!Number.isFinite(duration) || duration <= 0) return fail();
  signal.throwIfAborted();
  if (!playable) media.remove();
  const row = document.createElement('div');
  row.className = 'edit-bar';
  function time(label: string, value: number) {
    const field = document.createElement('input');
    field.type = 'number';
    field.min = '0';
    field.max = String(duration);
    field.step = 'any';
    field.value = String(value);
    field.style.cssText = 'width:7em;min-height:32px;font-size:16px';
    const caption = document.createElement('label');
    caption.append(label + '（秒）', field);
    row.append(caption);
    if (playable) row.append(button('現在位置を' + label + 'に', () => { field.value = String(media.currentTime); }));
    return field;
  }
  const from = time('開始', 0), to = time('終了', duration);
  document.body.append(row);
  beginEdit(async () => {
    media.pause();
    const start = from.valueAsNumber, end = to.valueAsNumber;
    if (!(start >= 0 && end <= duration && start < end)) throw Error();
    const target = new BufferTarget();
    const output = new Output({target, format});
    const job = await Conversion.init({input, output, trim: {start, end}});
    if (!job.isValid || job.discardedTracks.length) throw Error();
    const cancel = () => { void job.cancel(); };
    signal.throwIfAborted();
    signal.addEventListener('abort', cancel, {once: true});
    try { await job.execute(); } finally { signal.removeEventListener('abort', cancel); }
    return new Blob([target.buffer!], {type: file.type || format.mimeType});
  }, (playable ? '' : '再生できないため秒数を指定してください。') +
    '指定した範囲を残します。端末やコーデックによっては保存できません');
  notify('mbg-preview-loaded');
}
