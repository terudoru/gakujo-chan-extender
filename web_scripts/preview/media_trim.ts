import {
  ALL_FORMATS, BlobSource, Conversion, EncodedPacketSink, Input,
  type InputAudioTrack, type InputTrack, type Output,
} from 'mediabunny';

// WebKitGTK can terminate the page in AudioData.copyTo on decoded audio.
// Never probe for this at runtime. PCM and silent video need no workaround.
export function trimMode(linux: boolean, codecs: (string | null)[], video: boolean) {
  if (!linux || codecs.every(codec => codec?.startsWith('pcm-'))) return 'normal';
  return video ? 'split' : 'copy';
}

export async function mp3Start(track: InputAudioTrack, start: number, end: number) {
  // MP3 has no timestamps in the output. Start at a whole packet so its
  // timestamp is exactly zero after shifting, even for fractional inputs.
  const sink = new EncodedPacketSink(track);
  let packet = await sink.getPacket(start) ?? await sink.getFirstPacket();
  while (packet && packet.timestamp < start) packet = await sink.getNextPacket(packet);
  if (!packet || packet.timestamp >= end) throw Error();
  return packet.timestamp;
}

export function checkJobs(jobs: Conversion[], tracks: InputTrack[]) {
  const used = jobs.flatMap(job => job.utilizedTracks);
  if (used.length !== tracks.length || tracks.some(track => !used.includes(track)) ||
      jobs.some(job => !job.isValid || job.discardedTracks.some(t => t.reason !== 'discarded_by_user'))) {
    throw Error();
  }
}

export async function checkPackets(blob: Blob, expected: InputTrack[]) {
  // A container header alone can survive a cut shorter than one packet.
  const result = new Input({source: new BlobSource(blob), formats: ALL_FORMATS});
  try {
    const tracks = await result.getTracks();
    if (!tracks.length || tracks.length !== expected.length ||
        tracks.filter(t => t.isAudioTrack()).length !== expected.filter(t => t.isAudioTrack()).length) throw Error();
    for (const track of tracks) {
      if (!await new EncodedPacketSink(track).getFirstPacket() || !(await track.computeDuration() > 0)) throw Error();
    }
  } finally {
    result.dispose();
  }
}

export async function trimMedia(
  input: Input, output: Output, start: number, end: number, linux: boolean, signal: AbortSignal,
) {
  const audio = linux ? await input.getAudioTracks() : [];
  const codecs = await Promise.all(audio.map(track => track.getCodec()));
  const mode = trimMode(linux, codecs, audio.length > 0 && !!await input.getPrimaryVideoTrack());
  const split = mode === 'split';
  const jobs: Conversion[] = [];
  const running: Promise<void>[] = [];
  let cancellation: Promise<unknown> | undefined;
  function cancel() {
    cancellation ??= Promise.allSettled([
      ...jobs.map(job => job.cancel()), ...(split ? [output.cancel()] : []),
    ]);
  }
  try {
    if (mode === 'copy' && output.format.mimeType === 'audio/mpeg') {
      start = await mp3Start(audio[0], start, end);
    }
    const options = {input, output, trim: {start, end}};
    const copy = {mode: 'forced', boundaryPolicy: 'shrink'} as const;
    if (split) {
      // Preserve the normal video cut, independent of audio packet boundaries.
      // Both jobs use the same time origin and drive their tracks concurrently.
      jobs.push(await Conversion.init({...options, composable: true, audio: {discard: true}}));
      jobs.push(await Conversion.init({...options, composable: true, video: {discard: true}, copy}));
      const tags = {...await input.getMetadataTags()};
      delete tags.creationTime;
      output.setMetadataTags(tags);
    } else {
      const job = await Conversion.init(mode === 'copy' ? {...options, copy} : options);
      jobs.push(job);
      if (!job.isValid || job.discardedTracks.length) throw Error();
    }
    const tracks = mode === 'normal' ? null : await input.getTracks();
    if (tracks) checkJobs(jobs, tracks);
    signal.throwIfAborted();
    signal.addEventListener('abort', cancel, {once: true});
    if (split) await output.start();
    signal.throwIfAborted();
    for (const job of jobs) running.push(job.execute());
    await Promise.all(running);
    if (split) await output.finalize();
    signal.throwIfAborted();
    return tracks;
  } catch (error) {
    cancel();
    await Promise.allSettled([...running, cancellation]);
    throw error;
  } finally {
    signal.removeEventListener('abort', cancel);
  }
}
