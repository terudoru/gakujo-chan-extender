// The port is transferred only to the sandboxed viewer during its title
// handshake. No document data is broadcast on the portal's message event.
export function linuxAction(action: string, name: string, data: string | Blob, signal?: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    const port = (window as Window & {mbgActions?: MessagePort}).mbgActions;
    if (!port || signal?.aborted) return reject();
    const reply = new MessageChannel();
    function finish(ok: boolean) {
      signal?.removeEventListener('abort', abort);
      reply.port1.close();
      if (ok) resolve(); else reject();
    }
    function abort() {
      reply.port1.postMessage('cancel');
      finish(false);
    }
    reply.port1.onmessage = e => finish(e.data === true);
    signal?.addEventListener('abort', abort, {once: true});
    port.postMessage({action, name, data}, [reply.port2]);
  });
}
