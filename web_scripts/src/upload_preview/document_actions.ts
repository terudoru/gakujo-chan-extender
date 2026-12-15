declare global {
  interface Window {
    MbgPdfReadingProgress?: {postMessage(data: string): void};
    __MBG_PDF_READING_PROGRESS?: (id: number, page: number | null) => void;
  }
}

const MAX_HASH_BYTES = 64 * 1024 * 1024;
let nextRead = 0;
const readers = new Map<number, (page: number | null) => void>();

export function canLoadPdfReadingProgress(size: number) {
  return size <= MAX_HASH_BYTES && !!window.MbgPdfReadingProgress && !!globalThis.crypto?.subtle;
}

export async function loadPdfReadingProgress(bytes: ArrayBuffer, signal: AbortSignal) {
  const channel = window.MbgPdfReadingProgress;
  if (!channel || !globalThis.crypto?.subtle || bytes.byteLength > MAX_HASH_BYTES) return null;
  try {
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
    if (signal.aborted) return null;
    const key = Array.from(digest, value => value.toString(16).padStart(2, '0')).join('');
    window.__MBG_PDF_READING_PROGRESS = (id, page) => readers.get(id)?.(page);
    const request = nextRead = (nextRead % 0x7fffffff) + 1;
    const storedPage = await new Promise<number | null>(resolve => {
      const cancel = () => finish(null);
      const timer = window.setTimeout(cancel, 1200);
      function cleanup() {
        window.clearTimeout(timer);
        signal.removeEventListener('abort', cancel);
        readers.delete(request);
      }
      function finish(page: number | null) {
        cleanup();
        resolve(page);
      }
      readers.set(request, finish);
      signal.addEventListener('abort', cancel);
      try {
        channel.postMessage(JSON.stringify({key, request}));
      } catch (error) {
        cleanup();
        throw error;
      }
    });
    if (signal.aborted) return null;
    const initialPage = typeof storedPage === 'number' && Number.isInteger(storedPage) && storedPage >= 1 && storedPage <= 2000 ? storedPage : null;
    let lastPage = initialPage;
    let savedPage = initialPage;
    let timer: number | undefined;
    function flush() {
      window.clearTimeout(timer);
      timer = undefined;
      if (lastPage !== null && lastPage !== savedPage) {
        try {
          channel!.postMessage(JSON.stringify({key, page: lastPage}));
          savedPage = lastPage;
        } catch (_) {
          // Preview cleanup must still stop the worker and release the file.
        }
      }
    }
    return {
      initialPage: initialPage ?? 1,
      pageChanged(page: number) {
        if (!Number.isInteger(page) || page < 1 || page > 2000 || page === lastPage) return;
        lastPage = page;
        window.clearTimeout(timer);
        timer = window.setTimeout(flush, 500);
      },
      flush,
    };
  } catch (_) { return null; }
}
