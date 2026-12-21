// The top-level script owns the only active transfer. Keep the Blob here and
// let Dart pull one piece at a time through the authenticated page channel.
export function linuxActions() {
  const piece = 1024 * 1024;
  let cancel: (() => void) | undefined;

  function send(action: string, name: string, data: Blob | string, reply?: MessagePort): Promise<void> {
    const channel = window.MbgPreviewAction;
    if (!channel || window.__MBG_PREVIEW_ACTION || typeof name !== 'string' ||
        name.length > 250 || typeof action !== 'string' || action.length > 64) return Promise.reject();
    let file: Blob | undefined = typeof data === 'string' ? new Blob([data]) : data;
    if (!(file instanceof Blob) || file.size < 1 || file.size > 64 * piece) {
      return Promise.reject();
    }
    const size = file.size;
    const id = Array.from(crypto.getRandomValues(new Uint8Array(16)),
      n => n.toString(16).padStart(2, '0')).join('');
    return new Promise((resolve, reject) => {
      let index = 0;
      let pending = false;
      let encoded: string | undefined;
      const reader = new FileReader();
      let timer = window.setTimeout(abort, 15000);
      function finish(key: string, ok: boolean) {
        if (id !== key || cancel !== abort) return;
        window.clearTimeout(timer);
        delete window.__MBG_PREVIEW_ACTION;
        cancel = undefined;
        file = undefined;
        reader.abort();
        if (ok) resolve(); else reject();
      }
      function abort() {
        if (cancel !== abort) return;
        finish(id, false);
        channel?.postMessage(JSON.stringify({id, cancel: true}));
      }
      cancel = abort;
      if (reply) reply.onmessage = event => {
        if (event.data === 'cancel') abort();
      };
      reader.onerror = abort;
      reader.onload = () => { encoded = String(reader.result).split(',')[1]; };
      window.__MBG_PREVIEW_ACTION = {
        read(key, i) {
          if (key !== id || cancel !== abort) return '';
          if (!file || i !== index || i * piece >= size) { abort(); return ''; }
          if (!pending) {
            pending = true;
            reader.readAsDataURL(file.slice(i * piece, (i + 1) * piece));
          }
          if (!encoded) return 'pending';
          window.clearTimeout(timer);
          const result = id + ':' + index++ + ':' + encoded;
          encoded = undefined;
          pending = false;
          // The system mail chooser can take longer than the transfer.
          if (index * piece >= size) file = undefined;
          if (file || action !== 'share-file') timer = window.setTimeout(abort, 15000);
          return result;
        },
        finish,
      };
      try { channel.postMessage(JSON.stringify({id, action, name, size})); }
      catch { finish(id, false); }
    });
  }

  return {send, cancel: () => cancel?.()};
}
