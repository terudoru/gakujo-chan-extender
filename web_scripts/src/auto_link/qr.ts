import jsQrModule from 'jsqr';

// The published CommonJS entry exports the decoder directly.
const jsQR = jsQrModule as unknown as typeof jsQrModule.default;

export function webUrl(value: string): URL | null {
  if (!/^https?:\/\//i.test(value) || /[\u0000-\u0020\u007f\\]/.test(value)) return null;
  try {
    const url = new URL(value);
    return url.hostname && !url.username && !url.password ? url : null;
  } catch (_) {
    return null;
  }
}

export function imageQrLink(image: HTMLImageElement): URL | null {
  const canvas = image.ownerDocument.createElement('canvas');
  const scale = Math.min(1, 768 / Math.max(image.naturalWidth, image.naturalHeight));
  canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
  canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
  const context = canvas.getContext('2d', { willReadFrequently: true });
  if (!context) return null;
  try {
    context.fillStyle = '#fff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    const pixels = context.getImageData(0, 0, canvas.width, canvas.height);
    return webUrl(jsQR(pixels.data, canvas.width, canvas.height)?.data ?? '');
  } catch (_) {
    // Reading a cross-origin image without CORS taints the canvas.
    return null;
  }
}
