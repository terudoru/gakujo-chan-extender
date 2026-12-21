import assert from 'node:assert/strict';
import test from 'node:test';
import {BufferTarget, EncodedAudioPacketSource, Output, WebMOutputFormat} from 'mediabunny';
import {checkJobs, checkPackets, trimMode} from './media_trim.ts';

test('only Linux compressed audio uses whole packets', () => {
  for (const codec of ['opus', 'vorbis', 'mp3', 'aac']) {
    assert.equal(trimMode(true, [codec], false), 'copy');
    assert.equal(trimMode(true, [codec], true), 'split');
    assert.equal(trimMode(false, [codec], false), 'normal');
    assert.equal(trimMode(false, [codec], true), 'normal');
  }
  assert.equal(trimMode(true, ['pcm-s16'], false), 'normal');
  assert.equal(trimMode(true, [], true), 'normal');
});

test('the two conversions must cover each track exactly once', () => {
  const video = {}, first = {}, second = {};
  const tracks = [video, first, second];
  const job = (...utilizedTracks) => ({
    utilizedTracks, isValid: true, discardedTracks: [{reason: 'discarded_by_user'}],
  });
  checkJobs([job(video), job(first, second)], tracks);
  assert.throws(() => checkJobs([job(video), job(first)], tracks));
  assert.throws(() => checkJobs([job(video), job(first, first)], tracks));
  assert.throws(() => checkJobs([{
    ...job(...tracks), discardedTracks: [{reason: 'cannot_copy'}],
  }], tracks));
});

test('a header without audio packets cannot replace the original attachment', async () => {
  const target = new BufferTarget();
  const output = new Output({target, format: new WebMOutputFormat()});
  const source = new EncodedAudioPacketSource('opus');
  output.addAudioTrack(source);
  await output.start();
  source.close();
  await output.finalize();
  assert(target.buffer.byteLength > 0);
  await assert.rejects(checkPackets(new Blob([target.buffer]), [{isAudioTrack: () => true}]));
});
