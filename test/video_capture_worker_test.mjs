import {test} from 'node:test';
import assert from 'node:assert/strict';
import {captureTimestamp} from '../assets/video/video_capture_worker.js';

function stamp(us) {
  const payload = [...new TextEncoder().encode('XYCAR-CAPTURE-V1')];
  const value = BigInt(us);
  for (let shift = 56n; shift >= 0; shift -= 8n) payload.push(Number((value >> shift) & 255n));
  const encoded = [0, 0, 0, 1, 6];
  let zeros = 0;
  for (const b of [5, 24, ...payload, 128]) {
    if (zeros === 2 && b <= 3) { encoded.push(3); zeros = 0; }
    encoded.push(b);
    zeros = b === 0 ? zeros + 1 : 0;
  }
  return new Uint8Array([...encoded, 0, 0, 1, 65, 255]);
}

test('extracts capture time across escaped RBSP and multiple NAL units', () => {
  for (const time of [1, 256, 65536, 16777216, 1795694033000000]) {
    assert.equal(captureTimestamp(stamp(time)), time);
  }
});

test('missing, truncated and unrelated SEI never become a latency value', () => {
  assert.equal(captureTimestamp(new Uint8Array([0, 0, 1, 65, 255])), null);
  assert.equal(captureTimestamp(stamp(1795694033000000).slice(0, 17)), null);
  const wrong = stamp(1795694033000000);
  wrong[7] = 0;
  assert.equal(captureTimestamp(wrong), null);
});
