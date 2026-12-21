// Send only the selected bytes to the app's capability URL. The OS chooser
// owns the destination. This never calls a portal download or form action.
export function canShareFile(name: string, size: number, linux = false) {
  return name.trim() === name && name.length <= 250 && new TextEncoder().encode(name).length <= 255 &&
    !/[\x00-\x1f\x7f/\\:<>?"|*\u202a-\u202e\u2066-\u2069]/.test(name) &&
    !/^(?:con|prn|aux|nul|com[1-9]|lpt[1-9]) *\./i.test(name) &&
    /^.+\.(?:docx|xlsx|pptx|pdf|jpe?g|png|webp|txt|csv|tsv|md|markdown|log|json|xml|ya?ml|mp[34]|m4[av]|wav|ogg|opus|webm)$/i.test(name) &&
    size > 0 && size <= (!linux && /\.pdf$/i.test(name) ? 512 : 64) * 1024 * 1024;
}

export async function shareFile(base: string, name: string, data: Blob, signal?: AbortSignal) {
  const url = new URL('share-file/' + encodeURIComponent(name), base);
  if (url.protocol !== 'http:' || url.hostname !== '127.0.0.1' || !canShareFile(name, data.size)) throw Error();
  const response = await fetch(url, {
    method: 'POST', credentials: 'omit', cache: 'no-store', redirect: 'error', signal,
    body: data.slice(0, data.size, 'text/plain'),
  });
  if (!response.ok) throw Error();
}
