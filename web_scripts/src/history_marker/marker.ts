const selector = 'button[data-mbg-submitted-preview]';
const tokenPattern = /^[A-Za-z0-9_-]{8,64}$/;
const kinds = ['starred', 'favorites', 'cachedReports'];
type Marker = { token: string; index: number; name: string; duplicate?: boolean };
type PreviewButton = HTMLButtonElement & { __mbgHistoryToken?: string };
type Frame = { path: string; url: string; token?: string };
type Config = { action: string; kind?: string; token?: string };

export function historyMarker(win: Window, config: Config): string | boolean {
  function documents(onVisit?: (doc: Document, path: string) => void): Document[] {
    const docs: Document[] = [];
    let visited = 0;
    function visit(current: Window, path: string): void {
      if (visited++ >= 64) return;
      try {
        const doc = current.document;
        if (!doc || docs.indexOf(doc) >= 0) return;
        docs.push(doc);
        onVisit?.(doc, path);
        for (let i = 0; i < current.frames.length && visited < 64; i++) {
          try { visit(current.frames[i], path ? path + '/' + i : String(i)); } catch (_) { /* cross-origin */ }
        }
      } catch (_) { /* cross-origin */ }
    }
    visit(win, '');
    return docs;
  }
  function frames(): Frame[] {
    const values: Frame[] = [];
    documents((doc, path) => {
      if (!path) return;
      const url = doc.location.href;
      const history = doc.defaultView?.history;
      if (!/^https?:/.test(url) || !history) return;
      const random = new Uint8Array(16);
      win.crypto.getRandomValues(random);
      const token = Array.from(random, byte => byte.toString(16).padStart(2, '0')).join('');
      history.replaceState(Object.assign({}, history.state, { __mbgReturnDialogFrame: token }), '');
      values.push({ path, url, token });
    });
    return values;
  }
  function marker(doc: Document): Marker | null {
    try {
      const value = doc.defaultView?.history.state?.__mbgPreview;
      return value && typeof value.token === 'string' && tokenPattern.test(value.token) &&
        Number.isInteger(value.index) && value.index >= 0 && typeof value.name === 'string' ? value : null;
    } catch (_) { return null; }
  }
  function name(button: Element): string | null {
    const source = button.previousElementSibling;
    const tag = source?.tagName.toLowerCase();
    if (tag === 'a' || tag === 'button') return (source!.textContent || '').trim();
    return tag === 'input' ? (source as HTMLInputElement).value.trim() : null;
  }
  if (config.action === 'stamp-dialog') {
    if (!config.kind || kinds.indexOf(config.kind) < 0) return false;
    win.history.replaceState(Object.assign({}, win.history.state, {
      __mbgReturnDialog: { kind: config.kind, frames: frames() },
    }), '');
    return 'ok';
  }
  if (config.action === 'read') {
    const saved = win.history.state?.__mbgReturnDialog;
    const kind = typeof saved === 'string' ? saved : saved?.kind;
    const unchanged = typeof saved === 'string' || Array.isArray(saved?.frames) && saved.frames.every((frame: Frame) => {
      try {
        let current = win;
        for (const index of frame.path.split('/')) current = current.frames[Number(index)];
        const doc = current.document;
        return doc.location.href === frame.url &&
          (frame.token === undefined || doc.defaultView?.history.state?.__mbgReturnDialogFrame === frame.token);
      } catch (_) { return false; }
    });
    const active = win.__MBG_ACTIVE_UPLOAD_PREVIEW;
    const activeToken = active?.__mbgToken;
    const preferredToken = active ? activeToken : config.token;
    const previews = documents().map(marker).filter(value => value !== null);
    const preview = previews.find(value => value.token === preferredToken) ?? previews[0];
    return JSON.stringify({
      dialog: unchanged && kinds.indexOf(kind) >= 0 ? kind : null,
      preview: preview?.token || null,
      active: active ? (active.visible ? 'visible' : 'hidden') : 'none',
      activeToken: typeof activeToken === 'string' && tokenPattern.test(activeToken) ? activeToken : null,
    });
  }
  if (config.action === 'install-preview-tracker') {
    if (win.__MBG_HISTORY_TRACKER_INSTALLED) return 'ok';
    win.__MBG_HISTORY_TRACKER_INSTALLED = true;
    const installed = new WeakSet<Document>();
    function attach(): void {
      documents().forEach(doc => {
        if (installed.has(doc)) return;
        installed.add(doc);
        doc.addEventListener('load', event => {
          const tag = (event?.target as Element | null)?.tagName;
          if (!tag || /^(?:i?frame|object)$/i.test(tag)) attach();
        }, true);
        doc.addEventListener('click', event => {
          const target = event.target as Element | null;
          const button = target?.closest?.<PreviewButton>(selector);
          if (!button || !doc.defaultView || win.__MBG_ACTIVE_UPLOAD_PREVIEW?.requestDiscard) return;
          const buttons = Array.from(doc.querySelectorAll(selector));
          const index = buttons.indexOf(button);
          const sourceName = name(button);
          if (index < 0 || sourceName === null) return;
          const random = new Uint8Array(16);
          win.crypto.getRandomValues(random);
          const token = Array.from(random, byte => byte.toString(16).padStart(2, '0')).join('');
          // Remember the live button, never its download URL or form fields.
          // The name alone cannot identify duplicate submissions after a reload.
          button.__mbgHistoryToken = token;
          const duplicate = buttons.some(other => other !== button && name(other) === sourceName);
          doc.defaultView.history.replaceState(Object.assign({}, doc.defaultView.history.state, {
            __mbgPreview: { token, index, name: sourceName, duplicate },
          }), '');
          win.setTimeout(() => {
            const active = win.__MBG_ACTIVE_UPLOAD_PREVIEW;
            if (active) active.__mbgToken = token;
          }, 0);
          try { win.MbgPreviewNavigation?.postMessage('token:' + token); } catch (_) { /* channel unavailable */ }
        }, true);
      });
    }
    attach();
    const root = win.document;
    function refreshVisible(): void {
      if (!root.hidden) attach();
    }
    root.addEventListener('visibilitychange', refreshVisible);
    win.setInterval(refreshVisible, 2000);
    return 'ok';
  }
  if (config.action === 'reopen-preview') {
    if (!config.token || !tokenPattern.test(config.token) || win.__MBG_ACTIVE_UPLOAD_PREVIEW?.requestDiscard) return false;
    for (const doc of documents()) {
      const saved = marker(doc);
      if (!saved || saved.token !== config.token) continue;
      const matches = Array.from(doc.querySelectorAll<PreviewButton>(selector))
        .filter(item => name(item) === saved.name);
      const button = matches.find(item => item.__mbgHistoryToken === saved.token) ??
        (!saved.duplicate && matches.length === 1 ? matches[0] : undefined);
      if (!button) return false;
      button.click();
      return true;
    }
    return false;
  }
  return false;
}
