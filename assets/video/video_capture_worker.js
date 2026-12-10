const captureUuid = new TextEncoder().encode('XYCAR-CAPTURE-V1');

export function captureTimestamp(bytes) {
  const starts = [];
  for (let i = 0; i + 3 < bytes.length; i++) {
    if (bytes[i] === 0 && bytes[i + 1] === 0 && bytes[i + 2] === 1) {
      starts.push(i + 3);
      i += 2;
    }
  }
  for (let n = 0; n < starts.length; n++) {
    const start = starts[n];
    if ((bytes[start] & 31) !== 6) continue;
    const end = n + 1 < starts.length ? starts[n + 1] - 3 : bytes.length;
    const rbsp = [];
    let zeros = 0;
    for (let i = start + 1; i < end; i++) {
      const b = bytes[i];
      if (zeros === 2 && b === 3) { zeros = 0; continue; }
      rbsp.push(b);
      zeros = b === 0 ? zeros + 1 : 0;
    }
    for (let p = 0; p < rbsp.length;) {
      let type = 0, size = 0;
      while (p < rbsp.length && rbsp[p] === 255) { type += 255; p++; }
      if (p >= rbsp.length) break;
      type += rbsp[p++];
      while (p < rbsp.length && rbsp[p] === 255) { size += 255; p++; }
      if (p >= rbsp.length) break;
      size += rbsp[p++];
      if (p + size > rbsp.length) break;
      if (type === 5 && size === 24 && captureUuid.every((b, i) => rbsp[p + i] === b)) {
        let us = 0;
        for (let i = 16; i < 24; i++) us = us * 256 + rbsp[p + i];
        return Number.isSafeInteger(us) && us > 0 ? us : null;
      }
      p += size;
    }
  }
  return null;
}

// Keep the encoded frame unchanged; associate its in-band stamp with the renderer's RTP frame.
if (typeof self !== 'undefined') self.onrtctransform = (event) => {
  const { readable, writable } = event.transformer;
  readable.pipeThrough(new TransformStream({
    transform(frame, controller) {
      const captureUs = captureTimestamp(new Uint8Array(frame.data));
      const rtp = frame.getMetadata().rtpTimestamp;
      if (captureUs !== null && Number.isInteger(rtp)) self.postMessage({rtp, captureUs});
      controller.enqueue(frame);
    },
  })).pipeTo(writable).catch(() => self.postMessage({failed: true}));
};
