type PageRun = (docs: Document[]) => boolean;
type WatchEntry = { doc: Document; root: Element; observer: MutationObserver };

declare global {
  interface Window {
    __MBG_PAGE_WATCH_STATE?: {
      running: number;
      observers: MutationObserver[];
      fallbacks?: { [ms: string]: { timer: number; runs: PageRun[] } };
      pending?: Set<PageRun>;
      timer?: number;
    };
  }
}

export function collectPageDocuments(win: Window): Document[] {
  var docs: Document[] = [];
  function collect(current: Window) {
    try {
      var doc = current.document;
      if (!doc || docs.indexOf(doc) >= 0 || doc.defaultView === null) return;
      docs.push(doc);
      for (var i = 0; i < current.frames.length; i += 1) {
        try { collect(current.frames[i]); } catch (_) {}
      }
    } catch (_) {}
  }
  collect(win);
  return docs;
}

export function watchPage(win: Window, callback: () => void, options: { fallbackMs: number; legacyIntervalMs: number; onMutation?: (doc: Document) => void }): () => void {
  var Observer = (win as Window & typeof globalThis).MutationObserver;
  if (typeof Observer !== 'function') {
    var legacyTimer = win.setInterval(callback, options.legacyIntervalMs);
    return function() { win.clearInterval(legacyTimer); };
  }

  var entries = new Map<Document, WatchEntry>();
  var state = win.__MBG_PAGE_WATCH_STATE || { running: 0, observers: [] };
  win.__MBG_PAGE_WATCH_STATE = state;
  var fallbacks = state.fallbacks || (state.fallbacks = {});
  var pending = state.pending || (state.pending = new Set<PageRun>());
  var disposed = false;
  var running = false;

  function runBatch(runs: PageRun[]) {
    var docs: Document[] | undefined;
    runs.forEach(function(registeredRun) {
      if (!docs) docs = collectPageDocuments(win);
      // A callback can insert or remove a frame before the next watcher runs.
      if (registeredRun(docs)) docs = undefined;
    });
  }

  function schedule() {
    if (disposed || running || state.running) return;
    pending.add(run);
    if (state.timer !== undefined) return;
    state.timer = win.setTimeout(function() {
      state.timer = undefined;
      var runs = Array.from(pending);
      pending.clear();
      runBatch(runs);
    }, 100);
  }

  function unschedule() {
    pending.delete(run);
    if (!pending.size && state.timer !== undefined) {
      win.clearTimeout(state.timer);
      state.timer = undefined;
    }
  }

  function sync(docs: Document[]) {
    const current = new Set(docs);
    entries.forEach(function(entry, doc) {
      if (!current.has(doc) || entry.root !== doc.documentElement) {
        remove(entry);
        entries.delete(doc);
      }
    });
    docs.forEach(function(doc) {
      if (!doc.documentElement || entries.has(doc)) return;
      try {
        var observer = new Observer(function() {
          if (options.onMutation) options.onMutation(doc);
          schedule();
        });
        observer.observe(doc.documentElement, { childList: true, subtree: true, characterData: true, attributes: true });
        doc.addEventListener('load', schedule, true);
        doc.addEventListener('input', schedule, true);
        doc.addEventListener('change', schedule, true);
        entries.set(doc, { doc, root: doc.documentElement, observer });
        state.observers.push(observer);
      } catch (_) {}
    });
  }

  function remove(entry: WatchEntry) {
    entry.observer.disconnect();
    var index = state.observers.indexOf(entry.observer);
    if (index >= 0) state.observers.splice(index, 1);
    entry.doc.removeEventListener('load', schedule, true);
    entry.doc.removeEventListener('input', schedule, true);
    entry.doc.removeEventListener('change', schedule, true);
  }

  function run(docs?: Document[]): boolean {
    if (disposed) return false;
    unschedule();
    sync(docs || collectPageDocuments(win));
    running = true;
    state.running += 1;
    var changed = false;
    try { callback(); } catch (_) {} finally {
      state.observers.forEach(function(observer) {
        if (observer.takeRecords().length) changed = true;
      });
      state.running -= 1;
      running = false;
    }
    return changed;
  }

  sync(collectPageDocuments(win));
  var fallbackKey = String(options.fallbackMs);
  var fallback = fallbacks[fallbackKey];
  if (!fallback) {
    fallback = { timer: win.setInterval(function() {
      runBatch(fallback.runs.slice());
    }, options.fallbackMs), runs: [] };
    fallbacks[fallbackKey] = fallback;
  }
  fallback.runs.push(run);
  return function() {
    if (disposed) return;
    disposed = true;
    unschedule();
    var index = fallback.runs.indexOf(run);
    if (index >= 0) fallback.runs.splice(index, 1);
    if (!fallback.runs.length) {
      win.clearInterval(fallback.timer);
      delete fallbacks[fallbackKey];
    }
    entries.forEach(remove);
    entries.clear();
    if (!state.observers.length && !Object.keys(fallbacks).length) delete win.__MBG_PAGE_WATCH_STATE;
  };
}
