import { ChevronDown, ChevronLeft, ChevronRight, ChevronUp, CornerDownLeft, MoveHorizontal, Share2, X, ZoomIn, ZoomOut } from 'lucide';

import { readBoundedOfficeStream, validateOfficeDirectory } from '../shared/office_zip.js';
import { watchPage } from '../shared/page_watch.js';
import { mbgValidateImage } from '../shared/image_bounds.js';
import { attachmentInputSelector, setAssignmentAttachment, snapshotAttachment } from '../shared/assignment_attachment.js';
import { canShareFile, shareFile } from '../shared/preview_share.js';
import { canLoadPdfReadingProgress, loadPdfReadingProgress } from './document_actions.js';
import { applyPreviewChrome, previewIconButton } from './chrome.js';
import { linuxActions } from './linux_actions.js';

const MAX_PREVIEW_SCALE = 16;
const MAX_PDF_PREVIEW_BYTES = 512 * 1024 * 1024;
const MIN_PDF_BLOB_BYTES = 16 * 1024 * 1024;

declare const __mbgConfig: { compactAndroid: boolean };

function uploadPreview() {
var mbgCompactAndroid = __mbgConfig.compactAndroid;
  if (window.__MBG_UPLOAD_PREVIEW_INSTALLED) return;
  window.__MBG_UPLOAD_PREVIEW_INSTALLED = true;
  function mbgPreviewReport(state: string) {
    var channel = window.MbgPreviewNavigation;
    if (channel && channel.postMessage) channel.postMessage(state);
  }
  window.__MBG_PREVIEW_NAVIGATE = function(direction) {
    var preview = window.__MBG_ACTIVE_UPLOAD_PREVIEW;
    if (!preview || typeof preview.setVisible !== 'function') return false;
    if (direction === 'back' && preview.requestDiscard) preview.requestDiscard();
    else if (direction === 'back' && preview.visible) preview.setVisible(false);
    else if (direction === 'forward' && !preview.visible) preview.setVisible(true);
    else if (direction === 'forward' && preview.visible) return true;
    else return false;
    return true;
  };
  window.__MBG_PREVIEW_ZOOM = function(factor) {
    var preview = window.__MBG_ACTIVE_UPLOAD_PREVIEW;
    if (!preview || !preview.visible || !preview.zoomBy || !Number.isFinite(factor) || factor <= 0) return false;
    preview.zoomBy(Math.max(.75, Math.min(1.33, factor)));
    return true;
  };
  var waiters: (() => void)[] = [];
  window.__MBG_UPLOAD_PREVIEW_LIBRARY_LOADED = function() {
    var pending = waiters.splice(0);
    pending.forEach(function(done) { done(); });
  };
  function pdfLibrary(setCancel: (cancel: (() => void) | null) => void) {
    if (window.__MBG_PDF_PREVIEW_URL) return Promise.resolve();
    if (window.pdfjsLib && window.pdfjsViewer && window.__MBG_PDF_WORKER_URL &&
        window.__MBG_PDF_VIEWER_CSS && window.__MBG_PDF_CMAPS && window.__MBG_PDF_STANDARD_FONTS) return Promise.resolve();
    return new Promise<void>(function(resolve, reject) {
      var channel = window.MbgUploadCompression;
      if (!channel || !channel.postMessage) { reject(new Error('PDFプレビューを読み込めません')); return; }
      var timer = window.setTimeout(function() {
        var index = waiters.indexOf(done);
        if (index >= 0) waiters.splice(index, 1);
        setCancel(null);
        reject(new Error('PDFの読み込みが時間切れ'));
      }, 30000);
      function done() {
        window.clearTimeout(timer);
        setCancel(null);
        if (window.__MBG_PDF_PREVIEW_URL || (window.pdfjsLib && window.pdfjsViewer && window.__MBG_PDF_WORKER_URL &&
            window.__MBG_PDF_VIEWER_CSS && window.__MBG_PDF_CMAPS && window.__MBG_PDF_STANDARD_FONTS)) resolve();
        else reject(new Error('PDFプレビューを読み込めません'));
      }
      waiters.push(done);
      setCancel(function() {
        window.clearTimeout(timer);
        var index = waiters.indexOf(done);
        if (index >= 0) waiters.splice(index, 1);
        resolve();
      });
      if (waiters.length === 1) channel.postMessage('preview');
    });
  }
  // Gakujo sends some attachment names percent-encoded (UTF-8).
  function mbgDisplayFileName(name: string) {
    if (!/%[0-9A-Fa-f]{2}/.test(name)) return name;
    try { return decodeURIComponent(name); } catch (_) { return name; }
  }
  function documents() {
    var result: Document[] = [], seen = new Set<Document>();
    function visit(doc: Document) {
      if (!doc || seen.has(doc) || result.length >= 64) return;
      seen.add(doc); result.push(doc);
      var frames = doc.querySelectorAll('iframe,frame');
      for (var i = 0; i < frames.length && result.length < 64; i++) {
        try { visit((frames[i] as HTMLIFrameElement).contentWindow!.document); }
        catch (e) { /* Different origins are not accessible. */ }
      }
    }
    visit(document);
    return result;
  }
  function show(input: HTMLInputElement, file: File, onClosed?: () => void, initiallyVisible?: boolean) {
    var owner: Window = window;
    try {
      if (window.top && window.top.location.origin === window.location.origin) owner = window.top;
    } catch (_) {}
    var previousPreview = owner.__MBG_ACTIVE_UPLOAD_PREVIEW;
    if (previousPreview?.requestDiscard) {
      previousPreview.requestDiscard();
      return;
    }
    // A remote attachment preview first shows a loader, then hands the file
    // to this viewer; keep its history token so back/forward can find it.
    var inheritedToken = previousPreview && previousPreview.__mbgToken;
    if (previousPreview && typeof previousPreview.close === 'function') previousPreview.close();
    var doc = input.ownerDocument;
    var remote = input.type === 'hidden';
    const current = remote ? null : snapshotAttachment(input);
    var progress: Awaited<ReturnType<typeof loadPdfReadingProgress>> = null;
    var progressRead: AbortController | null = null;
    var overlay = doc.createElement('div');
    overlay.setAttribute('role', 'dialog');
    overlay.setAttribute('aria-modal', 'true');
    overlay.setAttribute('aria-label', 'ファイルのプレビュー');
    overlay.style.cssText = 'position:fixed;inset:0;z-index:2147483647;display:flex;flex-direction:column';
    applyPreviewChrome(overlay);
    var bar = doc.createElement('div');
    bar.className = 'mbg-preview-bar mbg-design-glass';
    bar.style.cssText = 'display:flex;gap:4px;align-items:center;box-sizing:border-box;padding:0 8px;flex-wrap:nowrap;font:14px var(--mbg-preview-font)';
    var bundledViewerActive = false;
    // CampusSquare can use a desktop-sized layout viewport on a phone. Keep
    // controls readable even when the WebView scales that viewport down.
    var sourceWindow = doc.defaultView || window;
    bar.style.height = bar.style.minHeight =
      sourceWindow.matchMedia?.('(pointer: coarse)').matches ? '48px' : '40px';
    var viewport = sourceWindow.visualViewport;
    var rootViewport = window.visualViewport;
    var previewFrame: HTMLIFrameElement | null = null;
    function displayedScale() {
      var scale = (viewport && Number(viewport.scale)) as number;
      if (!(scale > 0)) scale = 1;
      if (sourceWindow === window) return scale;
      try {
        var rootScale = rootViewport && Number(rootViewport.scale);
        if (rootScale! > 0) scale *= rootScale!;
        var current: Window = sourceWindow;
        for (var depth = 0; current !== window && depth < 64; depth++) {
          var element = current.frameElement as HTMLElement | null;
          if (!element) break;
          if (element.offsetWidth && element.getBoundingClientRect) {
            var ratio = element.getBoundingClientRect().width / element.offsetWidth;
            if (ratio > 0 && isFinite(ratio)) scale *= ratio;
          }
          current = current.parent;
          if (!current) break;
        }
      } catch (_) { /* A cross-origin ancestor is not accessible. */ }
      return scale;
    }
    function resizeToolbar() {
      var scale = displayedScale();
      bar.style.zoom = String(scale > 0 ? Math.min(3, Math.max(1, 1 / scale)) : 1);
      // In a landscape phone with the keyboard open, retain the viewer's
      // search field instead of spending the remaining height on this header.
      var screen = sourceWindow.screen;
      var compact = !!(mbgCompactAndroid && previewFrame && viewport && screen && screen.width > screen.height &&
        viewport.height * scale < 180);
      bar.style.display = bundledViewerActive || compact ? 'none' : 'flex';
      if (visual && textZoom) visual.style.zoom = bar.style.zoom;
      if (previewFrame) {
        // A desktop-width page on a phone can be scaled below 100%. Give the
        // embedded viewer the physical viewport size and scale its
        // frame back up, so its toolbar and hit targets stay on screen.
        var frameScale = scale > 0 ? Math.max(.1, Math.min(5, scale)) : 1;
        previewFrame.style.width = (frameScale * 100) + '%';
        previewFrame.style.height = (frameScale * 100) + '%';
        previewFrame.style.transform = 'scale(' + (1 / frameScale) + ')';
        previewFrame.style.transformOrigin = 'top left';
      }
      // The layout viewport may be wider or taller than the visible area on
      // Android. A fixed inset:0 overlay otherwise extends off-screen when
      // the user has panned or the page has a desktop-sized layout viewport.
      if (viewport && viewport.width > 0 && viewport.height > 0) {
        overlay.style.left = (viewport.offsetLeft || 0) + 'px';
        overlay.style.top = (viewport.offsetTop || 0) + 'px';
        overlay.style.width = viewport.width + 'px';
        overlay.style.height = viewport.height + 'px';
        overlay.style.right = 'auto'; overlay.style.bottom = 'auto';
      }
    }
    resizeToolbar();
    if (viewport) {
      viewport.addEventListener('resize', resizeToolbar);
      viewport.addEventListener('scroll', resizeToolbar);
    }
    if (rootViewport && rootViewport !== viewport) {
      rootViewport.addEventListener('resize', resizeToolbar);
      rootViewport.addEventListener('scroll', resizeToolbar);
    }
    const displayName = remote ? mbgDisplayFileName(file.name) : file.name;
    var title = doc.createElement('strong'); title.textContent = displayName;
    title.style.cssText = 'flex:1 1 0;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap';
    var close = previewIconButton(doc, '閉じる', X);
    var previous = previewIconButton(doc, '前のページ', ChevronLeft);
    var next = previewIconButton(doc, '次のページ', ChevronRight);
    var zoomOut = previewIconButton(doc, '縮小', ZoomOut);
    var zoomIn = previewIconButton(doc, '拡大', ZoomIn);
    var imageZoomLabel = doc.createElement('span'); imageZoomLabel.hidden = true;
    imageZoomLabel.setAttribute('aria-label', '表示倍率');
    var count = doc.createElement('span');
    bar.append(title, previous, count, next, zoomOut, imageZoomLabel, zoomIn);
    const actions = linuxActions();
    if ((window.__MBG_PDF_PREVIEW_URL || window.MbgUploadCompression) &&
        canShareFile(displayName, file.size, !!window.MbgPreviewAction)) {
      const share = previewIconButton(doc, '共有', Share2);
      share.onclick = async event => {
        if (!event.isTrusted || share.disabled) return;
        share.disabled = true;
        try {
          await pdfLibrary(cancel => { cancelLibrary = cancel; });
          if (!closed) {
            if (window.__MBG_PDF_PREVIEW_URL?.startsWith('mbg-preview:')) {
              await actions.send('share-file', displayName, file);
            } else await shareFile(window.__MBG_PDF_PREVIEW_URL!, displayName, file);
          }
        } catch {
          status.textContent = '共有画面を開けませんでした';
        } finally {
          share.disabled = false;
        }
      };
      bar.appendChild(share);
    }
    bar.appendChild(close);
    var body = doc.createElement('div'); body.style.cssText = 'overflow:auto;flex:1;text-align:center;padding:12px';
    body.className = 'mbg-preview-content';
    var status = doc.createElement('p'); status.textContent = '読み込み中…';
    body.appendChild(status); overlay.append(bar, body);
    // CampusSquare scales its body with a CSS transform; a fixed descendant
    // would cover only the scaled body instead of the viewport.
    (doc.documentElement || doc.body).appendChild(overlay);
    var gestureGeneration = 0;
    var closed = false, pdfStopped = false, worker: Worker | null = null, task: MbgPdfTask | null = null, pdf: MbgPdfDocument | null = null, objectUrl: string | null = null, visual: (HTMLElement & Partial<HTMLMediaElement>) | null = null, zoom = 100, watchdog: number | null = null;
    var reader: FileReader | null = null, cancelLibrary: (() => void) | null = null, pdfViewerCleanup: (() => void) | null = null, imageGestureCleanup: (() => void) | null = null;
    var textZoom = false;
    var detachWatcher = window.setInterval(function() {
      var detached = input.isConnected === false && !preview.requestDiscard;
      try {
        if (sourceWindow !== window && (!sourceWindow.frameElement || sourceWindow.frameElement.isConnected === false)) detached = true;
      } catch (_) { detached = true; }
      if (detached) cleanup();
    }, 1000);
    var preview: NonNullable<Window['__MBG_ACTIVE_UPLOAD_PREVIEW']> =
      {close: cleanup, visible: initiallyVisible !== false, setVisible: setVisible};
    if (inheritedToken) preview.__mbgToken = inheritedToken;
    owner.__MBG_ACTIVE_UPLOAD_PREVIEW = preview;
    function saveBeforeSuspend() {
      if (doc.hidden) progress?.flush();
    }
    function setVisible(visible: boolean) {
      if (closed) return;
      if (!visible) progress?.flush();
      gestureGeneration++;
      preview.visible = visible;
      overlay.style.display = visible ? 'flex' : 'none';
      if (!visible && visual && /^(AUDIO|VIDEO)$/i.test(visual.tagName || '')) {
        try { visual.pause!(); } catch (_) {}
      }
      mbgPreviewReport(visible ? 'visible' : 'hidden');
    }
    setVisible(preview.visible);
    function stopPdf() {
      actions.cancel();
      pdfStopped = true;
      progressRead?.abort();
      progressRead = null;
      if (watchdog) { window.clearTimeout(watchdog); watchdog = null; }
      if (cancelLibrary) { cancelLibrary(); cancelLibrary = null; }
      if (reader) { try { reader.abort(); } catch (e) {} reader = null; }
      if (visual && /^(AUDIO|VIDEO)$/i.test(visual.tagName || '')) {
        try { visual.pause!(); visual.removeAttribute('src'); visual.load!(); } catch (e) {}
      }
      if (pdfViewerCleanup) { try { pdfViewerCleanup(); } catch (_) {} pdfViewerCleanup = null; }
      if (task) { try { Promise.resolve(task.destroy()).catch(function() {}); } catch (e) {} task = null; }
      if (worker) { worker.terminate(); worker = null; }
      pdf = null;
    }
    function previewTimedOut() {
      stopPdf();
      bundledViewerActive = false; resizeToolbar();
      if (!closed) status.textContent = extension === 'pdf' || file.type === 'application/pdf'
        ? 'PDFの読み込みが時間切れになりました。閉じてもう一度お試しください。'
        : 'プレビューが時間切れ';
    }
    function armWatchdog() {
      if (watchdog) window.clearTimeout(watchdog);
      watchdog = window.setTimeout(previewTimedOut, 30000);
    }
    function cleanup() {
      if (closed) return;
      closed = true;
      if (progress) {
        sourceWindow.removeEventListener('visibilitychange', saveBeforeSuspend);
        progress.flush();
      }
      if (imageGestureCleanup) { imageGestureCleanup(); imageGestureCleanup = null; }
      stopPdf();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
      overlay.remove();
      input.removeEventListener('change', selectionChanged);
      window.removeEventListener('pagehide', cleanup);
      if (viewport) {
        viewport.removeEventListener('resize', resizeToolbar);
        viewport.removeEventListener('scroll', resizeToolbar);
      }
      if (rootViewport && rootViewport !== viewport) {
        rootViewport.removeEventListener('resize', resizeToolbar);
        rootViewport.removeEventListener('scroll', resizeToolbar);
      }
      if (sourceWindow !== window) sourceWindow.removeEventListener('pagehide', cleanup);
      window.clearInterval(detachWatcher);
      if (owner.__MBG_ACTIVE_UPLOAD_PREVIEW === preview) {
        delete owner.__MBG_ACTIVE_UPLOAD_PREVIEW;
        mbgPreviewReport('none');
      }
      if (onClosed) onClosed();
    }
    close.addEventListener('click', cleanup);
    function selectionChanged() {
      // A changing form invalidates Apply. Keep the editor so the user can
      // still share the work or discard it explicitly.
      if (!preview.requestDiscard) cleanup();
    }
    input.addEventListener('change', selectionChanged);
    window.addEventListener('pagehide', cleanup);
    if (sourceWindow !== window) sourceWindow.addEventListener('pagehide', cleanup);
    previous.hidden = next.hidden = true;
    function fail(error: Error) { stopPdf(); bundledViewerActive = false; resizeToolbar(); if (!closed) status.textContent = 'プレビューできません: ' + (error.message || error); }
    function enableVisualZoom(element: HTMLElement, isText: boolean) {
      visual = element; textZoom = isText;
      resizeToolbar();
      imageZoomLabel.hidden = false; imageZoomLabel.textContent = '100%';
      var gestures = mbgPreviewGestures(body, {
        min: .25, getScale: function() { return zoom / 100; },
        generation: function() { return gestureGeneration; },
        setScale: function(scale) { setZoom(scale * 100); }
      });
      imageGestureCleanup = gestures;
      preview.zoomBy = gestures.zoomBy;
    }
    function openBundledViewer(send: (viewer: Window) => void, onFailure: () => void, onTimeout?: () => void) {
      bundledViewerActive = true; resizeToolbar();
      var popup = !!window.__MBG_PDF_PREVIEW_POPUP;
      var frame = popup ? null : doc.createElement('iframe');
      var viewer: Window | null = null, popupTimer: number | null = null;
      let actionPort: MessagePort | undefined;
      var sent = false;
      if (frame) {
        frame.setAttribute('title', 'ファイルプレビュー');
        frame.setAttribute('sandbox', 'allow-scripts');
        frame.style.cssText = 'width:100%;height:100%;border:0;display:block';
      }
      body.style.cssText = 'position:relative;overflow:hidden;flex:1;min-height:0;padding:0';
      status.style.cssText = 'position:absolute;z-index:1;top:0;left:0;right:0;text-align:center;pointer-events:none';
      zoomOut.hidden = zoomIn.hidden = true;
      function onViewerMessage(event: MessageEvent) {
        if (closed || pdfStopped || event.source !== viewer) return;
        if (event.data === 'mbg-preview-ready' && !sent) {
          sent = true;
          if (watchdog) window.clearTimeout(watchdog);
          watchdog = window.setTimeout(onTimeout || onFailure, 30000);
          const endpoint = remote ? window.__MBG_ASSIGNMENT_ATTACHMENT?.editEndpoint() : undefined;
          const ports: MessagePort[] = [];
          if (window.__MBG_PDF_PREVIEW_URL?.startsWith('mbg-preview:')) {
            const pair = new MessageChannel();
            ports.push(pair.port2);
            actionPort = pair.port1;
            actionPort.onmessage = e => {
              const reply = e.ports[0];
              if (!reply || !e.data || closed || pdfStopped) return;
              actions.send(e.data.action, e.data.name, e.data.data, reply)
                .then(() => reply.postMessage(true), () => reply.postMessage(false))
                .finally(() => reply.close());
            };
          }
          const viewOnly = /^(docm|xlsm|pptm)$/.test(extension);
          viewer!.postMessage({type: 'mbg-preview-title', name: displayName,
            original: viewOnly ? undefined : file,
            replacing: remote && window.__MBG_ASSIGNMENT_ATTACHMENT?.hasEdit(),
            endpoint: viewOnly ? undefined : endpoint,
            destination: !viewOnly && file.size <= 64 * 1024 * 1024 ? remote ? endpoint && 'remote' : 'local' : undefined}, '*', ports);
          send(viewer!);
        } else if (sent && event.data === 'mbg-preview-editing') {
          preview.requestDiscard = () => viewer!.postMessage('mbg-request-discard', '*');
          if (!preview.visible) setVisible(true);
          mbgPreviewReport('editing');
        } else if (sent && current && event.data?.type === 'mbg-preview-edited') {
          const blob = event.data.data;
          if (blob instanceof Blob && blob.size && blob.size <= 64 * 1024 * 1024 && current() &&
              setAssignmentAttachment(input, new File([blob], file.name, {type: file.type || blob.type}), file)) {
            cleanup();
          } else {
            viewer!.postMessage('mbg-edit-failed', '*');
          }
        } else if (event.data === 'mbg-preview-password-requested' && sent) {
          if (watchdog) { window.clearTimeout(watchdog); watchdog = null; }
          status.textContent = '';
        } else if (event.data === 'mbg-preview-password-finished' && sent) {
          armWatchdog();
        } else if (event.data === 'mbg-preview-loaded' && sent) {
          if (watchdog) { window.clearTimeout(watchdog); watchdog = null; }
          status.textContent = '';
        } else if (sent && event.data?.type === 'mbg-preview-page') {
          progress?.pageChanged(event.data.page);
        } else if (event.data === 'mbg-preview-close') {
          cleanup();
        } else if (event.data === 'mbg-preview-failed') {
          onFailure();
        }
      }
      sourceWindow.addEventListener('message', onViewerMessage);
      pdfViewerCleanup = function() {
        actionPort?.close();
        actions.cancel();
        preview.zoomBy = undefined;
        sourceWindow.removeEventListener('message', onViewerMessage);
        if (popupTimer) window.clearInterval(popupTimer);
        if (frame) frame.remove();
        else if (viewer) { try { viewer.close(); } catch (_) {} }
        previewFrame = null;
      };
      if (popup) {
        viewer = sourceWindow.open(window.__MBG_PDF_PREVIEW_URL, '_blank');
        if (!viewer) { onFailure(); return; }
        if (!preview.visible) mbgPreviewReport('hidden');
        popupTimer = window.setInterval(function() {
          try { if (viewer!.closed) cleanup(); } catch (_) { cleanup(); }
        }, 500);
      } else {
        previewFrame = frame;
        resizeToolbar();
        frame!.src = window.__MBG_PDF_PREVIEW_URL!;
        body.appendChild(frame!);
        viewer = frame!.contentWindow;
      }
      preview.zoomBy = function(factor) {
        if (sent && viewer) viewer.postMessage({type:'mbg-preview-zoom', factor:factor}, '*');
      };
    }
    function showRichPreview(payload: () => Promise<object>, fallback: () => void) {
      if (!window.__MBG_PDF_PREVIEW_URL && !(window.MbgUploadCompression && window.MbgUploadCompression.postMessage)) { fallback(); return; }
      var finished = false;
      function fallbackOnce() {
        if (closed || pdfStopped || finished) return;
        finished = true;
        if (watchdog) { window.clearTimeout(watchdog); watchdog = null; }
        if (cancelLibrary) { var cancel = cancelLibrary; cancelLibrary = null; cancel(); }
        if (pdfViewerCleanup) { var dispose = pdfViewerCleanup; pdfViewerCleanup = null; dispose(); }
        bundledViewerActive = false; resizeToolbar();
        body.style.cssText = 'overflow:auto;flex:1;text-align:center;padding:12px';
        status.style.cssText = ''; zoomOut.hidden = zoomIn.hidden = false;
        fallback();
      }
      if (watchdog) window.clearTimeout(watchdog);
      watchdog = window.setTimeout(fallbackOnce, 30000);
      pdfLibrary(function(cancel) { cancelLibrary = cancel; }).then(function() {
        if (closed || pdfStopped || finished) return null;
        if (!window.__MBG_PDF_PREVIEW_URL) { fallbackOnce(); return null; }
        return payload();
      }).then(function(message) {
        if (!message || closed || pdfStopped || finished) return;
        openBundledViewer(function(viewer) {
          var image = message as {data?: ArrayBuffer};
          if (image.data) viewer.postMessage(message, '*', [image.data]);
          else viewer.postMessage(message, '*');
        }, fallbackOnce);
      }).catch(fallbackOnce);
    }
    function showText(text: string, note?: string, bom = false) {
      function fallback() {
        if (watchdog) { window.clearTimeout(watchdog); watchdog = null; }
        var pre = doc.createElement('pre');
        pre.style.cssText = 'white-space:pre-wrap;overflow-wrap:anywhere;text-align:left';
        pre.textContent = text; body.appendChild(pre);
        enableVisualZoom(pre, true); status.textContent = note || '';
      }
      if (text.length > 4000000) { fallback(); return; }
      showRichPreview(async () => ({type: 'mbg-preview-text', text, note, bom}), fallback);
    }
    var extension = (file.name.split('.').pop() || '').toLowerCase();
    if (file.type.indexOf('image/') === 0 || /^(jpg|jpeg|png|webp)$/.test(extension)) {
      mbgValidateImage(file).then(function() {
        if (closed) return;
        function fallback() {
          objectUrl = URL.createObjectURL(file);
          var image = doc.createElement('img'); image.alt = file.name;
          image.style.cssText = 'width:100%;height:auto';
          image.onerror = function() { fail(new Error('画像を開けません')); };
          image.src = objectUrl; body.appendChild(image); status.textContent = '';
          enableVisualZoom(image, false);
        }
        if (file.size > 64 * 1024 * 1024) { fallback(); return; }
        showRichPreview(function() {
          return file.arrayBuffer().then(function(data) {
            var b = new Uint8Array(data);
            var mime = b[0] === 137 ? 'image/png' : b[0] === 255 ? 'image/jpeg' : 'image/webp';
            return {type: 'mbg-preview-image', data: data, mime: mime};
          });
        }, fallback);
      }).catch(fail);
    } else if (file.type === 'application/pdf' || extension === 'pdf') {
      if (file.size > MAX_PDF_PREVIEW_BYTES) { fail(new Error('PDFが大きすぎます')); return; }
      const sendBlob = file.size >= MIN_PDF_BLOB_BYTES;
      armWatchdog();
      pdfLibrary(function(cancel) { cancelLibrary = cancel; }).then(function() {
        if (closed || pdfStopped) return null;
        if (window.__MBG_PDF_PREVIEW_URL) {
          bundledViewerActive = true; resizeToolbar();
          if (sendBlob && (!remote || !canLoadPdfReadingProgress(file.size))) return null;
        }
        return new Promise<ArrayBuffer | null>(function(resolve, reject) {
          reader = new FileReader();
          reader.onload = function() { var result = reader && reader.result; reader = null; resolve(result as ArrayBuffer | null); };
          reader.onerror = function() { reader = null; reject(new Error('PDFを読み込めません')); };
          reader.onabort = function() { reader = null; resolve(null); };
          reader.readAsArrayBuffer(file);
        });
      }).then(async function(bytes) {
        if (closed || pdfStopped) return null;
        if (remote && bytes) {
          progressRead = new AbortController();
          progress = await loadPdfReadingProgress(bytes, progressRead.signal);
          progressRead = null;
        }
        if (closed || pdfStopped) return null;
        if (progress) sourceWindow.addEventListener('visibilitychange', saveBeforeSuspend);
        if (window.__MBG_PDF_PREVIEW_URL) {
          // The buffered copy is only needed for the reading position lookup.
          if (sendBlob) bytes = null;
          openBundledViewer(function(viewer) {
            if (bytes) {
              const payload = progress
                ? {type: 'mbg-preview-pdf', data: bytes, initialPage: progress.initialPage}
                : bytes;
              viewer.postMessage(payload, '*', [bytes]);
              bytes = null;
            } else {
              viewer.postMessage({
                type: 'mbg-preview-pdf', data: file, initialPage: progress?.initialPage,
              }, '*');
            }
          }, function() { fail(new Error('PDFを開けません')); }, previewTimedOut);
          return null;
        }
        if (!bytes) return null;
        worker = new Worker(window.__MBG_PDF_WORKER_URL!);
        var pdfWorker = window.pdfjsLib!.PDFWorker.fromPort({port: worker});
        function CMapReaderFactory() {}
        CMapReaderFactory.prototype.fetch = function(request: {name: string}) {
          var name = request && request.name;
          var maps = window.__MBG_PDF_CMAPS;
          if (!name || !/^[A-Za-z0-9_-]{1,80}$/.test(name) || !maps ||
              !Object.prototype.hasOwnProperty.call(maps, name)) {
            return Promise.reject(new Error('PDF文字データを読み込めません'));
          }
          var raw = atob(maps[name]), data = new Uint8Array(raw.length);
          for (var i = 0; i < raw.length; i++) data[i] = raw.charCodeAt(i);
          return Promise.resolve({cMapData: data, compressionType: 1});
        };
        function StandardFontDataFactory() {}
        StandardFontDataFactory.prototype.fetch = function(request: {filename: string}) {
          var name = request && request.filename, fonts = window.__MBG_PDF_STANDARD_FONTS;
          if (!name || !/^[A-Za-z0-9_.-]{1,80}$/.test(name) || !fonts ||
              !Object.prototype.hasOwnProperty.call(fonts, name)) {
            return Promise.reject(new Error('PDFフォントデータを読み込めません'));
          }
          var raw = atob(fonts[name]), data = new Uint8Array(raw.length);
          for (var i = 0; i < raw.length; i++) data[i] = raw.charCodeAt(i);
          return Promise.resolve(data);
        };
        task = window.pdfjsLib!.getDocument({data: new Uint8Array(bytes), worker: pdfWorker,
          CMapReaderFactory: CMapReaderFactory, StandardFontDataFactory: StandardFontDataFactory,
          cMapPacked: true, useWorkerFetch: false, enableXfa: false,
          isEvalSupported: false, useSystemFonts: true, stopAtErrors: true, maxImageSize: 16000000});
        return task.promise;
      }).then(function(result) {
        if (closed || pdfStopped || !result) return;
        if (result.numPages > 2000) throw new Error('ページ数が安全な上限を超えています');
        pdf = result;
        pdfViewerCleanup = mbgCreatePdfViewer(doc, body, bar, status, pdf, previous, next, count, zoomOut, zoomIn,
          function() { if (watchdog) { window.clearTimeout(watchdog); watchdog = null; } },
          function() { return gestureGeneration; }, function(zoomBy) { preview.zoomBy = zoomBy; },
           progress?.initialPage ?? 1, page => progress?.pageChanged(page));
      }).catch(fail);
    } else if (/^(mp3|m4a|wav|ogg|opus|mp4|m4v|webm)$/i.test(extension) ||
        /^(audio\/(mpeg|mp4|wav|ogg|opus)|video\/(mp4|webm))$/i.test(file.type)) {
      if (file.size > 64 * 1024 * 1024) { fail(new Error('メディアファイルが大きすぎます')); return; }
      var isVideo = /^(mp4|m4v|webm)$/i.test(extension) || /^video\//i.test(file.type);
      var media = doc.createElement(isVideo ? 'video' : 'audio') as HTMLVideoElement;
      media.controls = true; media.preload = 'metadata';
      media.style.cssText = 'max-width:100%;max-height:80vh';
      // Native playback and the trimming library have independent codec
      // support. A playback error must not stop (or close) the editor.
      media.onerror = function() {
        if (!closed && !pdfStopped && !media.hidden) status.textContent = 'この端末では再生できません';
      };
      media.onloadedmetadata = function() {
        if (isVideo && (!media.videoWidth || !media.videoHeight || media.videoWidth > 10000 ||
            media.videoHeight > 10000 || media.videoWidth * media.videoHeight > 16000000)) {
          trimButton?.remove();
          fail(new Error('動画のサイズが安全な範囲を超えています'));
        }
      };
      let trimButton: HTMLButtonElement | undefined;
      objectUrl = URL.createObjectURL(file); media.src = objectUrl;
      body.appendChild(media); visual = media; status.textContent = '';
      zoomOut.hidden = zoomIn.hidden = true;
      if ((!remote || window.__MBG_ASSIGNMENT_ATTACHMENT?.editEndpoint()) &&
          (window.__MBG_PDF_PREVIEW_URL || window.MbgUploadCompression)) {
        const trim = doc.createElement('button');
        trimButton = trim;
        trim.type = 'button';
        trim.textContent = '切り取り';
        trim.onclick = () => {
          media.pause();
          media.hidden = trim.hidden = true;
          showRichPreview(async () => ({type: 'mbg-preview-media', file}), () => {
            media.hidden = trim.hidden = false;
            zoomOut.hidden = zoomIn.hidden = true;
            status.textContent = 'この端末では切り取りができません';
          });
        };
        bar.insertBefore(trim, close);
      }
    } else if (/^(docx|docm|xlsx|xlsm|pptx|pptm)$/i.test(extension)) {
      if (file.size > 32 * 1024 * 1024) { fail(new Error('文書が大きすぎます')); return; }
      armWatchdog();
      new Promise<ArrayBuffer | null>(function(resolve, reject) {
        reader = new FileReader();
        reader.onload = function() { var result = reader && reader.result; reader = null; resolve(result as ArrayBuffer | null); };
        reader.onerror = function() { reader = null; reject(new Error('文書を読み込めません')); };
        reader.onabort = function() { reader = null; resolve(null); };
        reader.readAsArrayBuffer(file);
      }).then(function(bytes) {
        if (closed || pdfStopped || !bytes) return null;
        const macro = extension.endsWith('m');
        const format = extension.replace(/m$/, 'x');
        const parts = validateOfficeDirectory(bytes, macro ? 'strip-macros' : 'preview');
        const part = format === 'docx' ? 'word/document.xml' : format === 'xlsx' ?
          'xl/workbook.xml' : 'ppt/presentation.xml';
        const fallback = () => {
          armWatchdog();
          officeLibrary(function(cancel) { cancelLibrary = cancel; }).then(() => {
            if (closed || pdfStopped) return null;
            return mbgOfficeText(bytes, extension, function() { return closed || pdfStopped; });
          }).then(text => {
            if (closed || pdfStopped || text === null) return;
            showText(text, 'テキストのみ（書式・画像・数式は省略）');
          }).catch(fail);
        };
        if (parts?.has(part)) {
          showRichPreview(async () => {
            if (!macro) return {type: 'mbg-preview-office', format, data: bytes.slice(0)};
            await officeLibrary(cancel => { cancelLibrary = cancel; });
            if (closed || pdfStopped) throw new Error('プレビューを中止しました');
            const data = await macroFreePreview(bytes, () => closed || pdfStopped);
            if (!validateOfficeDirectory(data)?.has(part)) throw new Error('文書の構造を確認できません');
            return {type: 'mbg-preview-office', format, data};
          }, fallback);
        } else fallback();
      }).catch(fail);
    } else if (/^(txt|csv|tsv|md|markdown|log|json|xml|yaml|yml)$/i.test(extension) ||
        /^text\/(plain|csv|tab-separated-values|(?:x-)?markdown)(?:;|$)/i.test(file.type) ||
        /^application\/(json|xml)$/i.test(file.type)) {
      if (file.size > 4 * 1024 * 1024) { fail(new Error('テキストが大きすぎます')); return; }
      reader = new FileReader();
      reader.onload = function() {
        var bytes = reader && reader.result; reader = null;
        if (closed || pdfStopped) return;
        var text;
        try {
          var data = new Uint8Array(bytes as ArrayBuffer), encoding = 'utf-8';
          if (data.length >= 2 && data[0] === 255 && data[1] === 254) encoding = 'utf-16le';
          else if (data.length >= 2 && data[0] === 254 && data[1] === 255) encoding = 'utf-16be';
          try { text = new TextDecoder(encoding, {fatal: true}).decode(data); }
          catch (error) {
            if (encoding !== 'utf-8') throw error;
            encoding = 'shift_jis';
            text = new TextDecoder(encoding, {fatal: true}).decode(data);
          }
        } catch (_) { fail(new Error('テキストの文字コードを読み取れません')); return; }
        const declared = /^\s*<\?xml\s+[^?]*encoding\s*=\s*['"]([^'"]+)['"]/i.exec(text)?.[1];
        const note = declared && !/^utf-?8$/i.test(declared)
          ? 'UTF-8以外の文字コードが指定されたXMLは表示のみです' : undefined;
        const bom = (data[0] === 239 && data[1] === 187 && data[2] === 191) ||
          (encoding !== 'utf-8' && /^(csv|tsv)$/.test(extension));
        showText(text, note, bom);
      };
      reader.onerror = function() { reader = null; fail(new Error('テキストを読み込めません')); };
      reader.onabort = function() { reader = null; };
      reader.readAsArrayBuffer(file);
    } else {
      status.textContent = 'プレビュー非対応の形式です';
    }
    function setZoom(value: number) {
      if (pdf) return;
      zoom = Math.max(25, Math.min(MAX_PREVIEW_SCALE * 100, value));
      if (visual) {
        if (textZoom) visual.style.fontSize = zoom + '%';
        else visual.style.width = zoom + '%';
        imageZoomLabel.textContent = Math.round(zoom) + '%';
      }
    }
    zoomOut.addEventListener('click', function() { setZoom(zoom / 1.2); });
    zoomIn.addEventListener('click', function() { setZoom(zoom * 1.2); });
    close.focus();
  }
  function attach() {
    documents().forEach(function(doc) {
      var inputs = doc.querySelectorAll<HTMLInputElement>(attachmentInputSelector);
      for (var i = 0; i < inputs.length; i++) {
        var input = inputs[i];
        if (input.__mbgPreviewButton && input.__mbgPreviewButton.isConnected) continue;
        if (!input.parentNode) continue;
        var button = doc.createElement('button'); button.type = 'button';
        button.textContent = '選択したファイルをプレビュー';
        button.setAttribute('data-mbg-upload-preview', 'true');
        button.style.cssText = 'margin:4px 8px;padding:6px 10px';
        var dropGroup = input.nextElementSibling;
        var anchor = dropGroup?.hasAttribute('data-mbg-attachment-drop-group') ? dropGroup : input;
        input.parentNode.insertBefore(button, anchor.nextSibling);
        input.__mbgPreviewButton = button;
        (function(target: HTMLInputElement, control: HTMLButtonElement) {
          var list: HTMLDivElement | null = null;
          target.addEventListener('change', function() {
            if (list) { list.remove(); list = null; }
          });
          control.addEventListener('click', function() {
            if (list) { list.remove(); list = null; }
            if (target.__mbgUploadCompressionPending) { control.textContent = '圧縮中'; return; }
            var files = target.files || [];
            if (!files.length) { control.textContent = 'ファイルを選択してください'; return; }
            control.textContent = '選択したファイルをプレビュー';
            // Multiple selection: provide a separate button for each file.
            if (files.length === 1) { show(target, files[0]); return; }
            var doc = target.ownerDocument;
            var chooser = list = doc.createElement('div');
            Array.prototype.forEach.call(files, function(file: File) {
              var choice = doc.createElement('button'); choice.type = 'button'; choice.textContent = file.name;
              choice.setAttribute('data-mbg-upload-preview', 'true');
              choice.addEventListener('click', function() {
                if (list !== chooser) return;
                chooser.remove();
                list = null;
                if (target.__mbgUploadCompressionPending ||
                    !Array.prototype.includes.call(target.files || [], file)) return;
                show(target, file);
              });
              chooser.appendChild(choice);
            });
            control.after(list);
          });
        })(input, button);
      }
      mbgAttachSubmittedPreviews(doc);
    });
  }
// GakujoRemoteFilePreviewScript
// Retrieves a selected attachment into memory and hands it to the local
// preview. It never writes the response to a download destination.
  function mbgSubmittedFileRequest(anchor: MbgPreviewAnchor) {
    try {
      if (!anchor || !anchor.ownerDocument ||
          !/^javascript:\s*void\s*\(\s*0\s*\)\s*;?$/i.test(anchor.getAttribute('href') || '')) return null;
      var handler = anchor.getAttribute('onclick') || '';
      // Only parse the known read-only handler; never evaluate page code or
      // invoke its form submission when the user asks for a preview.
      var match = /^\s*(?:return\s+)?callFileDownLoad\s*\(\s*(['"])answerDownLoad\1\s*,\s*(['"]?)(\d{1,9})\2\s*,\s*(['"]?)(\d{1,9})\4\s*,\s*(['"])([^'"\\\r\n]{0,256})\6\s*\)\s*;?\s*$/i.exec(handler);
      if (!match) return null;
      var page = new URL(anchor.ownerDocument.location.href);
      if (page.origin !== 'https://gakujo.iess.niigata-u.ac.jp' || page.username || page.password ||
          page.pathname.toLowerCase() !== '/campusweb/campussquare.do') return null;
      var flow = page.searchParams.getAll('_flowExecutionKey');
      if (flow.length !== 1 || !flow[0] || flow[0].length > 1024) return null;
      var url = new URL('/campusweb/campussquare.do', page.origin);
      url.searchParams.set('_flowExecutionKey', flow[0]);
      url.searchParams.set('_eventId', 'answerDownLoad');
      url.searchParams.set('questionSort', match[3]);
      url.searchParams.set('tempNo', match[5]);
      url.searchParams.set('ansTempId', match[7]);
      var name = (anchor.textContent || '').replace(/\s+/g, ' ').trim();
      return {url: url.href, method: 'GET', fileName: name.slice(0, 240), formFields: {}};
    } catch (_) { return null; }
  }
  var mbgRejectedPreviewAnchors = new WeakMap<Element, string>();
  function mbgAttachSubmittedPreviews(doc: Document) {
    var anchors = doc.querySelectorAll<MbgPreviewAnchor>('a[href], button, input[type="submit"], input[type="button"]');
    for (var i = 0; i < anchors.length; i++) {
      var anchor = anchors[i];
      if (anchor.__mbgSubmittedPreviewButton && anchor.__mbgSubmittedPreviewButton.isConnected) continue;
      if (!anchor.parentNode) continue;
      var signature: string | null = null;
      if (String(anchor.tagName || '').toLowerCase() === 'a') {
        signature = (anchor.getAttribute('href') || '') + '\n' +
          (anchor.getAttribute('onclick') || '') + '\n' + anchor.ownerDocument.location.href + '\n' + anchor.ownerDocument.baseURI;
        if (mbgRejectedPreviewAnchors.get(anchor) === signature) continue;
      }
      const remote = mbgRemoteFileRequest(anchor);
      if (!remote) {
        if (signature !== null) mbgRejectedPreviewAnchors.set(anchor, signature);
        continue;
      }
      if (signature !== null) mbgRejectedPreviewAnchors.delete(anchor);
      var button = doc.createElement('button'); button.type = 'button';
      button.textContent = 'プレビューを見る';
      button.setAttribute('data-mbg-submitted-preview', 'true');
      button.style.cssText = 'margin:4px 8px;padding:6px 10px';
      anchor.parentNode.insertBefore(button, anchor.nextSibling);
      anchor.__mbgSubmittedPreviewButton = button;
      (function(target: MbgPreviewAnchor, control: HTMLButtonElement) {
        control.addEventListener('click', function() {
          var request = mbgRemoteFileRequest(target);
          if (!request || !window.__MBG_OPEN_REMOTE_PREVIEW!(request)) {
            control.textContent = 'プレビューできません';
            return;
          }
          control.textContent = 'プレビューを見る';
        });
      })(anchor, button);
    }
  }
  function mbgRemoteFileRequest(anchor: MbgPreviewAnchor) {
    try {
      // Injected controls can inherit download forms; never scan them.
      if ((anchor.getAttribute('id') || '').startsWith('mbg-') ||
          anchor.getAttributeNames().some(function(name) { return name.startsWith('data-mbg-'); })) return null;
      var page = new URL(anchor.ownerDocument.location.href);
      if (page.origin !== 'https://gakujo.iess.niigata-u.ac.jp' || page.username || page.password) return null;
      if (String(anchor.tagName || '').toLowerCase() !== 'a') {
        // Never run a page's onclick or replay a workflow action to preview.
        if (anchor.getAttribute('onclick')) return null;
        var form = anchor.form;
        if (!form) return null;
        var method = (anchor.getAttribute('formmethod') || form.getAttribute('method') || 'GET').toUpperCase();
        var enctype = (anchor.getAttribute('formenctype') || form.getAttribute('enctype') || 'application/x-www-form-urlencoded').toLowerCase();
        var target = anchor.getAttribute('formtarget') || form.getAttribute('target') || '_self';
        if (!/^(GET|POST)$/.test(method) || (method === 'POST' && enctype !== 'application/x-www-form-urlencoded') || !/^_self$/i.test(target)) return null;
        var action = anchor.getAttribute('formaction') ?? form.getAttribute('action');
        var fields: Record<string, string> = {}, unsafe = false, data = new FormData(form);
        if (anchor.name) data.set(anchor.name, anchor.value || '');
        data.forEach(function(value, key) { if (typeof value !== 'string' || /^(?:__proto__|constructor|prototype)$/.test(key) || Object.prototype.hasOwnProperty.call(fields, key)) unsafe = true; else fields[key] = value; });
        if (unsafe) return null;
        var formRequest = {url: action ? new URL(action, anchor.ownerDocument.baseURI).href : page.href, method: method,
          fileName: String(anchor.textContent || anchor.value || '').trim().slice(0, 240), formFields: fields};
        return mbgValidateRemotePreviewRequest(formRequest) ? formRequest : null;
      }
      var submitted = mbgSubmittedFileRequest(anchor);
      if (submitted) return submitted;
      var href = (anchor.getAttribute('href') || '').trim();
      if (!href || /^javascript:/i.test(href) || href.charAt(0) === '#') return null;
      var request = {url: new URL(href, anchor.ownerDocument.baseURI).href, method: 'GET',
        fileName: String(anchor.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 240), formFields: {}};
      return mbgValidateRemotePreviewRequest(request) ? request : null;
    } catch (_) { return null; }
  }
  function mbgValidateRemotePreviewRequest(request: MbgPreviewRequest) {
    if (window.location.origin !== 'https://gakujo.iess.niigata-u.ac.jp') return false;
    var url;
    try { url = new URL(request.url, window.location.href); } catch (_) { return false; }
    if (url.origin !== window.location.origin || url.username || url.password) return false;
    var method = String(request.method || '').toUpperCase();
    if (method !== 'GET' && method !== 'POST') return false;
    var fields = request.formFields || {}, strong = false, workflow = false;
    var fileRefer = false, fileId = false;
    function inspect(value: string, key: string) {
      var named = /^_eventId_(.*)$/i.exec(key);
      if (/^_eventId$/i.test(key) || named) {
        var action = named ? named[1] : String(value);
        if (/download/i.test(action)) strong = true;
        if (/(confirm|entry|submit|save|regist|update|delete|back|clear|cancel|next|prev|complete|finish|reset)/i.test(action) ||
            (action.trim() && !/download/i.test(action))) workflow = true;
      }
      if (/^(file.?download|download.?file|downloadType)$/i.test(key)) strong = true;
      if (/^_flowId$/i.test(key) && /filerefer/i.test(String(value))) fileRefer = true;
      if (/^fileId$/i.test(key) && String(value).trim()) fileId = true;
    }
    url.searchParams.forEach(inspect);
    Object.keys(fields).forEach(function(key) { inspect(fields[key], key); });
    if (/\.(pdf|png|jpe?g|webp|txt|csv|tsv|md|markdown|log|json|xml|ya?ml|mp3|m4a|wav|ogg|opus|mp4|m4v|webm|docx|docm|xlsx|xlsm|pptx|pptm)(?:$|[?#])/i.test(url.pathname)) strong = true;
    if (fileRefer && fileId) strong = true;
    if (!strong || workflow) return false;
    var keys = Object.keys(fields);
    if (keys.length > 100 || keys.some(function(key) {
      return key.length > 1024 || String(fields[key]).length > 16384;
    })) return false;
    return true;
  }
  window.__MBG_OPEN_REMOTE_PREVIEW = function(request) {
    if (!mbgValidateRemotePreviewRequest(request)) return false;
    var url = new URL(request.url, window.location.href);
    var method = String(request.method || '').toUpperCase();
    var fields = request.formFields || {}, keys = Object.keys(fields);

    var previous = window.__MBG_ACTIVE_UPLOAD_PREVIEW;
    if (previous?.requestDiscard) {
      previous.requestDiscard();
      return true;
    }
    if (previous && typeof previous.close === 'function') previous.close();
    var doc = document, overlay = doc.createElement('div');
    overlay.setAttribute('role', 'dialog');
    overlay.setAttribute('aria-modal', 'true');
    overlay.setAttribute('aria-label', 'ファイルのプレビュー');
    overlay.style.cssText = 'position:fixed;inset:0;z-index:2147483647;padding:24px';
    applyPreviewChrome(overlay);
    var status = doc.createElement('p'); status.textContent = '読み込み中…';
    status.className = 'mbg-design-glass';
    status.style.cssText = 'display:inline-block;vertical-align:middle;max-width:calc(100% - 48px);margin:0 8px 0 0;padding:8px 12px';
    var close = previewIconButton(doc, '閉じる', X);
    close.className += ' mbg-design-glass';
    overlay.append(status, close); (doc.documentElement || doc.body).appendChild(overlay);
    var controller = new AbortController(), closed = false;
    var timeout = window.setTimeout(function() {
      controller.abort();
      if (!closed) status.textContent = '読み込みがタイムアウトしました。';
    }, 30000);
    var operation = {close: cleanup, visible: true, setVisible: setVisible};
    window.__MBG_ACTIVE_UPLOAD_PREVIEW = operation;
    function setVisible(visible: boolean) {
      if (closed) return;
      operation.visible = visible;
      overlay.style.display = visible ? 'block' : 'none';
      mbgPreviewReport(visible ? 'visible' : 'hidden');
    }
    setVisible(true);
    function cleanup(preserveState?: boolean | Event) {
      if (closed) return;
      closed = true; controller.abort(); window.clearTimeout(timeout);
      window.removeEventListener('pagehide', cleanup); overlay.remove();
      if (window.__MBG_ACTIVE_UPLOAD_PREVIEW === operation) {
        delete window.__MBG_ACTIVE_UPLOAD_PREVIEW;
        if (preserveState !== true) mbgPreviewReport('none');
      }
    }
    close.addEventListener('click', cleanup);
    window.addEventListener('pagehide', cleanup);
    close.focus();
    var options: RequestInit = {method: method, credentials: 'same-origin', redirect: 'error',
      cache: 'no-store', signal: controller.signal};
    if (method === 'GET') {
      keys.forEach(function(key) { url.searchParams.set(key, String(fields[key])); });
    } else {
      var body = new URLSearchParams();
      keys.forEach(function(key) { body.append(key, String(fields[key])); });
      options.body = body.toString();
      options.headers = {'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8'};
    }
    fetch(url.href, options).then(async function(response) {
      if (!response.ok || !response.url || new URL(response.url).origin !== window.location.origin) {
        throw new Error('ファイルを取得できません');
      }
      var type = (response.headers.get('content-type') || '').split(';')[0].trim().toLowerCase();
      if (type === 'text/html' || type === 'application/xhtml+xml') throw new Error('ファイルではなくページが返されました');
      var length = response.headers.get('content-length');
      if (length && (!/^\d+$/.test(length) || Number(length) > MAX_PDF_PREVIEW_BYTES)) throw new Error('ファイルが大きすぎます');
      if (!response.body || !response.body.getReader) throw new Error('この環境では安全に読み込めません');
      var disposition = response.headers.get('content-disposition') || '';
      var extended = /(?:^|;)\s*filename\*\s*=\s*UTF-8''([^;]+)/i.exec(disposition);
      var plain = /(?:^|;)\s*filename\s*=\s*(?:"([^"]*)"|([^;]*))/i.exec(disposition);
      var suggested = plain ? (plain[1] || plain[2] || '').trim() : '';
      if (extended) { try { suggested = decodeURIComponent(extended[1].trim()); } catch (_) {} }
      var reader = response.body.getReader(), size = 0;
      var parts: Blob[] = [], batch: Uint8Array<ArrayBuffer>[] = [], batchSize = 0;
      var header = new Uint8Array(1024), headerSize = 0;
      try {
        while (!closed) {
          var item = await reader.read();
          if (closed || item.done) break;
          var chunk = item.value;
          size += chunk.byteLength;
          if (size > MAX_PDF_PREVIEW_BYTES) { controller.abort(); throw new Error('ファイルが大きすぎます'); }
          if (!chunk.length) continue;
          if (headerSize < header.length) {
            var prefixChunk = chunk.subarray(0, header.length - headerSize);
            header.set(prefixChunk, headerSize);
            headerSize += prefixChunk.length;
          }
          batch.push(chunk);
          batchSize += chunk.byteLength;
          if (batchSize >= 1024 * 1024 || batch.length >= 64) {
            // File can reference immutable Blob data without copying the full
            // response from JavaScript byte arrays at the end of the fetch.
            parts.push(new Blob(batch));
            batch = [];
            batchSize = 0;
          }
        }
      } finally {
        reader.releaseLock();
      }
      if (closed) return;
      if (batch.length) parts.push(new Blob(batch));
      var name = String(suggested || request.fileName || '').trim() || 'ファイル';
      var first = header.subarray(0, headerSize);
      var prefix = String.fromCharCode.apply(null, first as never);
      if (/^(?:\xEF\xBB\xBF)?\s*(?:<!doctype\s+html|<html)(?:\s|>)/i.test(prefix)) throw new Error('ファイルではなくページが返されました');
      if (prefix.indexOf('%PDF-') === 0) type = 'application/pdf';
      else if (first.length >= 3 && first[0] === 255 && first[1] === 216 && first[2] === 255) type = 'image/jpeg';
      else if (first.length >= 8 && first[0] === 137 && prefix.slice(1, 4) === 'PNG') type = 'image/png';
      else if (prefix.slice(0, 4) === 'RIFF' && prefix.slice(8, 12) === 'WEBP') type = 'image/webp';
      var file = new File(parts, name, {type: type});
      var extension = (name.split('.').pop() || '').toLowerCase();
      var isImage = type.indexOf('image/') === 0 || /^(jpg|jpeg|png|webp)$/.test(extension);
      if (file.size > 64 * 1024 * 1024 && (isImage || (type !== 'application/pdf' && extension !== 'pdf'))) {
        throw new Error('ファイルが大きすぎます');
      }
      var anchor = doc.createElement('input'); anchor.type = 'hidden'; doc.body.appendChild(anchor);
      var visible = operation.visible;
      var token = (operation as {__mbgToken?: string}).__mbgToken;
      cleanup(true);
      show(anchor, file, function() { anchor.remove(); }, visible);
      // Carry the history token of the button that opened this preview.
      var shown = window.__MBG_ACTIVE_UPLOAD_PREVIEW;
      if (token && shown && !shown.__mbgToken) shown.__mbgToken = token;
    }).catch(function(error) {
      window.clearTimeout(timeout);
      if (!closed && error.name !== 'AbortError') status.textContent = 'プレビューできません: ' + (error.message || error);
    });
    return true;
  };
// GakujoOfficePreviewScript
// A bounded, text-only Office preview. Document content is inserted as text,
// and macros, links, formulas and embedded objects are never executed.
  var officeWaiters: (() => void)[] = [];
  window.__MBG_UPLOAD_PREVIEW_OFFICE_LIBRARY_LOADED = function() {
    var pending = officeWaiters.splice(0);
    pending.forEach(function(done) { done(); });
  };
  function officeLibrary(setCancel: (cancel: (() => void) | null) => void) {
    if (window.JSZip && window['__MBG_UPLOAD_LIBRARY_READY_preview-office']) return Promise.resolve();
    return new Promise<void>(function(resolve, reject) {
      var channel = window.MbgUploadCompression;
      if (!channel || !channel.postMessage) { reject(new Error('文書プレビューを読み込めません')); return; }
      var timer = window.setTimeout(function() {
        var index = officeWaiters.indexOf(done);
        if (index >= 0) officeWaiters.splice(index, 1);
        setCancel(null); reject(new Error('文書の読み込みが時間切れ'));
      }, 30000);
      function done() {
        window.clearTimeout(timer); setCancel(null);
        if (window.JSZip && window['__MBG_UPLOAD_LIBRARY_READY_preview-office']) resolve();
        else reject(new Error('文書プレビューを読み込めません'));
      }
      officeWaiters.push(done);
      setCancel(function() {
        window.clearTimeout(timer);
        var index = officeWaiters.indexOf(done);
        if (index >= 0) officeWaiters.splice(index, 1);
        resolve();
      });
      if (officeWaiters.length === 1) channel.postMessage('preview-office');
    });
  }
  function mbgOfficeEntry(entry: MbgZipEntry, stopped: () => boolean) {
    return readBoundedOfficeStream(
      entry.internalStream('uint8array'), stopped, 4 * 1024 * 1024,
      'プレビューを中止しました', '文書内のデータが大きすぎるか中止されました',
      '文書内のデータが大きすぎるか中止されました',
    );
  }
  // Only the read-only viewer receives this temporary package. Never replace
  // the selected File or send macro binaries through the viewer's title message.
  async function macroFreePreview(buffer: ArrayBuffer, stopped: () => boolean) {
    const zip = await window.JSZip!.loadAsync(buffer);
    const active = /\.bin$|(?:^|\/)(?:vbaProject[^/]*|vbaData\.xml|activeX\/.*|macrosheets\/.*|embeddings\/.*)$/i;
    for (const name of Object.keys(zip.files)) {
      if (active.test(name)) delete zip.files[name];
    }
    return (await readBoundedOfficeStream(
      zip.generateInternalStream({type: 'uint8array', compression: 'DEFLATE', streamFiles: true}),
      stopped, 32 * 1024 * 1024, 'プレビューを中止しました', '文書が大きすぎます',
    )).buffer;
  }
  function mbgOfficeText(buffer: ArrayBuffer, extension: string, stopped: () => boolean) {
    return window.JSZip!.loadAsync(buffer).then(function(zip) {
      var entries = Object.keys(zip.files);
      if (entries.length > 5000) throw new Error('文書内のファイルが多すぎます');
      var selected: string[];
      if (/^doc[xm]$/i.test(extension)) selected = ['word/document.xml'];
      else if (/^ppt[xm]$/i.test(extension)) selected = entries.filter(function(n) { return /^ppt\/slides\/slide\d+\.xml$/i.test(n); });
      else selected = entries.filter(function(n) { return /^xl\/worksheets\/sheet\d+\.xml$/i.test(n); });
      selected.sort(function(a, b) { return a.localeCompare(b, undefined, {numeric: true}); });
      if (!selected.length || selected.length > 100 || selected.some(function(n) { return !zip.files[n]; })) throw new Error('文書の本文を確認できません');
      var total = 0, output: string[] = [], shared: string[] = [];
      function xml(name: string) {
        var entry = zip.files[name], size = entry && entry._data && entry._data.uncompressedSize;
        if (!entry || !Number.isSafeInteger(size) || size < 0 || size > 4 * 1024 * 1024) throw new Error('文書内のデータが大きすぎます');
        return mbgOfficeEntry(entry, stopped).then(function(bytes) {
          total += bytes.length;
          if (total > 12 * 1024 * 1024) throw new Error('文書の展開サイズが大きすぎます');
          var text = new TextDecoder('utf-8', {fatal: true}).decode(bytes);
          if (/<!DOCTYPE|<!ENTITY/i.test(text)) throw new Error('未対応の文書形式です');
          var result = new DOMParser().parseFromString(text, 'application/xml');
          if (result.getElementsByTagName('parsererror').length) throw new Error('文書の内容を読み込めません');
          return result;
        });
      }
      function elements(node: Document | Element, name: string): Element[] { return Array.prototype.slice.call(node.getElementsByTagNameNS('*', name)); }
      function paragraphText(node: Document | Element) { return elements(node, 't').map(function(x) { return x.textContent; }).join(''); }
      var preparation = Promise.resolve();
      if (/^xls[xm]$/i.test(extension) && zip.files['xl/sharedStrings.xml']) {
        preparation = xml('xl/sharedStrings.xml').then(function(document) {
          var strings = elements(document, 'si');
          if (strings.length > 50000) throw new Error('文書の項目が多すぎます');
          shared = strings.map(paragraphText);
        });
      }
      return preparation.then(function() {
        return selected.reduce(function(chain, name, index) {
          return chain.then(function() {
            if (stopped()) throw new Error('プレビューを中止しました');
            return xml(name).then(function(document) {
              var lines: string[] = [];
              if (/^xls[xm]$/i.test(extension)) {
                var rows = elements(document, 'row');
                if (rows.length > 10000) throw new Error('行が多すぎます');
                rows.forEach(function(row) {
                  var cells = elements(row, 'c');
                  if (cells.length > 1000) throw new Error('列が多すぎます');
                  lines.push(cells.map(function(cell) {
                    var values = elements(cell, 'v'), value = values.length ? values[0].textContent : paragraphText(cell);
                    return cell.getAttribute('t') === 's' ? (shared[Number(value)] || '') : value;
                  }).join('\t'));
                });
              } else {
                var paragraphs = elements(document, 'p');
                if (paragraphs.length > 50000) throw new Error('文書の項目が多すぎます');
                lines = paragraphs.map(paragraphText);
              }
              if (selected.length > 1) output.push((/^xls[xm]$/i.test(extension) ? 'シート ' : 'スライド ') + (index + 1));
              output.push(lines.join('\n'));
              if (output.join('\n').length > 1000000) throw new Error('表示できる文字数を超えました');
            });
          });
        }, Promise.resolve()).then(function() { return output.join('\n'); });
      });
    });
  }
// GakujoPdfViewerScript
// Offline PDF.js viewer controls, kept inside the preview lifecycle.
  function mbgPreviewGestures(node: HTMLElement, callbacks: MbgPreviewGestureCallbacks) {
    var start: {id: number; x: number; y: number; time: number; left: number; top: number} | null = null, pinch: {distance: number; scale: number} | null = null, pending: {scale: number; point: {x: number; y: number}} | null = null, frame: number | null = null;
    var blocked = false, generation = 0, oldTouchAction = node.style.touchAction;
    function currentGeneration() { return callbacks.generation ? callbacks.generation() : 0; }
    function hasSelection() { var selection = node.ownerDocument.getSelection?.(); return selection && !selection.isCollapsed; }
    function canSwipe() {
      return !!(callbacks.previous || callbacks.next) && callbacks.getScale() <= 1.001 &&
        node.scrollWidth <= node.clientWidth + 1 && !hasSelection();
    }
    function updateTouchAction() {
      // A zoomed/oversized document must retain horizontal touch panning.
      node.style.touchAction = canSwipe() ? 'pan-y' : 'pan-x pan-y';
    }
    updateTouchAction();
    function distance(a: Touch, b: Touch) { return Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY); }
    function centre(a: Touch, b: Touch) { return {x:(a.clientX+b.clientX)/2, y:(a.clientY+b.clientY)/2}; }
    function applyScale(value: number, point: {x: number; y: number}) {
      var old = callbacks.getScale();
      if (!Number.isFinite(old) || old <= 0 || !Number.isFinite(value)) return;
      var next = Math.max(callbacks.min, Math.min(MAX_PREVIEW_SCALE, value));
      var rect = node.getBoundingClientRect(), x = point.x - rect.left, y = point.y - rect.top;
      var left = node.scrollLeft, top = node.scrollTop;
      callbacks.setScale(next);
      updateTouchAction();
      node.scrollLeft = (left + x) * next / old - x;
      node.scrollTop = (top + y) * next / old - y;
    }
    function flush() {
      frame = null;
      if (generation !== currentGeneration()) { onCancel(); return; }
      if (pending) { var value = pending; pending = null; applyScale(value.scale, value.point); }
    }
    function onStart(event: TouchEvent) {
      if (event.target && (event.target as Element).closest && (event.target as Element).closest('a,button,input,textarea,select,audio,video')) { onCancel(); blocked = true; return; }
      if (event.touches.length > 2) { onCancel(); blocked = true; return; }
      if (event.touches.length === 2) {
        onCancel(); blocked = true; generation = currentGeneration();
        var length = distance(event.touches[0], event.touches[1]);
        pinch = length > 0 ? {distance:length, scale:callbacks.getScale()} : null; start = null;
      } else if (event.touches.length === 1 && !blocked) {
        generation = currentGeneration();
        if (!canSwipe()) { start = null; return; }
        var touch = event.touches[0];
        start = {id:touch.identifier, x:touch.clientX, y:touch.clientY, time:Date.now(), left:node.scrollLeft, top:node.scrollTop}; pinch = null;
      }
    }
    function onMove(event: TouchEvent) {
      if (generation !== currentGeneration()) { onCancel(); blocked = true; return; }
      if (start) {
        var touch = event.touches[0];
        if (event.touches.length !== 1 || !touch || touch.identifier !== start.id ||
            node.scrollLeft !== start.left || node.scrollTop !== start.top || !canSwipe()) { start = null; }
        else {
          var dx = Math.abs(touch.clientX-start.x), dy = Math.abs(touch.clientY-start.y);
          // Once a gesture is scrolling vertically, its tail cannot turn pages.
          if (dy > 12 && dy * 1.5 >= dx) start = null;
        }
      }
      if (!pinch || event.touches.length !== 2) return;
      if (event.cancelable) event.preventDefault();
      pending = {scale:pinch.scale * distance(event.touches[0], event.touches[1]) / pinch.distance,
        point:centre(event.touches[0], event.touches[1])};
      if (frame === null) frame = window.requestAnimationFrame(flush);
    }
    function onEnd(event: TouchEvent) {
      if (generation !== currentGeneration()) { onCancel(); blocked = !!event.touches.length; return; }
      if (pinch) {
        if (frame !== null) { window.cancelAnimationFrame(frame); frame = null; }
        if (pending) flush();
        if (event.touches.length < 2) { pinch = null; start = null; }
        blocked = !!event.touches.length;
        return;
      }
      if (!event.touches.length) blocked = false;
      if (!start || event.touches.length || !event.changedTouches.length) return;
      var touch = event.changedTouches[0], dx = touch.clientX-start.x, dy = touch.clientY-start.y;
      if (touch.identifier === start.id && canSwipe() && node.scrollLeft === start.left && node.scrollTop === start.top &&
          Date.now()-start.time < 900 && Math.abs(dx) >= 80 && Math.abs(dx) > Math.abs(dy)*1.5) {
        if (dx < 0 && callbacks.next) callbacks.next();
        else if (dx > 0 && callbacks.previous) callbacks.previous();
      }
      start = null;
    }
    function onCancel() {
      start = pinch = pending = null;
      blocked = false;
      if (frame !== null) { window.cancelAnimationFrame(frame); frame = null; }
    }
    function onWheel(event: WheelEvent) {
      if (!event.ctrlKey && !event.metaKey) return;
      onCancel(); generation = currentGeneration();
      if (event.cancelable) event.preventDefault();
      var multiplier = Math.max(0.75, Math.min(1.33, Math.exp(-event.deltaY * 0.01)));
      applyScale(callbacks.getScale()*multiplier, {x:event.clientX, y:event.clientY});
    }
    node.addEventListener('touchstart', onStart, {passive:true});
    node.addEventListener('touchmove', onMove, {passive:false});
    node.addEventListener('touchend', onEnd, {passive:true});
    node.addEventListener('touchcancel', onCancel, {passive:true});
    node.addEventListener('wheel', onWheel, {passive:false});
    var cleanup = Object.assign(function() {
      onCancel();
      node.style.touchAction = oldTouchAction;
      node.removeEventListener('touchstart', onStart); node.removeEventListener('touchmove', onMove);
      node.removeEventListener('touchend', onEnd); node.removeEventListener('touchcancel', onCancel);
      node.removeEventListener('wheel', onWheel);
    }, {updateTouchAction:updateTouchAction, zoomBy:function(factor: number) {
      onCancel(); generation = currentGeneration();
      var rect = node.getBoundingClientRect();
      applyScale(callbacks.getScale() * factor, {x:rect.left + node.clientWidth / 2, y:rect.top + node.clientHeight / 2});
    }});
    return cleanup;
  }
  function mbgCreatePdfViewer(doc: Document, body: HTMLElement, bar: HTMLElement, status: HTMLElement, pdf: MbgPdfDocument, previous: HTMLButtonElement, next: HTMLButtonElement, count: HTMLElement, zoomOut: HTMLButtonElement, zoomIn: HTMLButtonElement, onFirstPage: () => void, generation: () => number, registerZoom: (zoomBy: (factor: number) => void) => void, initialPage: number, onPage: (page: number) => void) {
    var host = doc.createElement('div');
    host.style.cssText = 'position:absolute;inset:0';
    var root = host.attachShadow({mode:'closed'});
    var style = doc.createElement('style'); style.textContent = window.__MBG_PDF_VIEWER_CSS!;
    var container = doc.createElement('div');
    container.style.cssText = 'position:absolute;inset:0;overflow:auto;background:var(--mbg-preview-container)';
    var pages = doc.createElement('div'); pages.className = 'pdfViewer';
    container.appendChild(pages); root.append(style, container); body.appendChild(host);
    body.style.cssText = 'position:relative;flex:1;min-height:0';
    bar.appendChild(status); status.style.cssText = 'font-size:12px;margin:0';
    status.textContent = '読み込み中…';
    var search = doc.createElement('input'); search.type = 'search'; search.placeholder = '検索';
    search.className = 'mbg-preview-field';
    search.setAttribute('aria-label', '文書内を検索'); search.maxLength = 256;
    var findPrevious = previewIconButton(doc, '前の検索結果', ChevronUp);
    var findNext = previewIconButton(doc, '次の検索結果', ChevronDown);
    var matches = doc.createElement('span'); matches.setAttribute('aria-live', 'polite');
    var pageInput = doc.createElement('input'); pageInput.type = 'number'; pageInput.min = '1';
    pageInput.className = 'mbg-preview-field';
    pageInput.max = String(pdf.numPages); pageInput.style.cssText = 'width:4.5em';
    pageInput.setAttribute('aria-label', 'ページ番号');
    var go = previewIconButton(doc, 'ページ移動', CornerDownLeft, true);
    var zoomLabel = doc.createElement('span'); zoomLabel.setAttribute('aria-label', '表示倍率');
    var fit = previewIconButton(doc, '幅に合わせる', MoveHorizontal);
    bar.insertBefore(pageInput, zoomOut); bar.insertBefore(go, zoomOut);
    bar.insertBefore(search, zoomOut); bar.insertBefore(findPrevious, zoomOut);
    bar.insertBefore(findNext, zoomOut); bar.insertBefore(matches, zoomOut);
    bar.insertBefore(zoomLabel, zoomOut); bar.insertBefore(fit, zoomOut);
    var events = new window.pdfjsViewer!.EventBus();
    var links = new window.pdfjsViewer!.PDFLinkService({eventBus: events});
    links.externalLinkEnabled = false;
    var finder = new window.pdfjsViewer!.PDFFindController({eventBus: events, linkService: links});
    var viewer = new window.pdfjsViewer!.PDFViewer({container: container, viewer: pages,
      eventBus: events, linkService: links, findController: finder,
      // Annotation icons must never resolve against the university page or an
      // address supplied by a PDF. The fragment absorbs PDF.js's icon name.
      imageResourcesPath: 'data:image/svg+xml,%3Csvg xmlns="http://www.w3.org/2000/svg" width="20" height="20"%3E%3Ccircle cx="10" cy="10" r="7" fill="%23555"/%3E%3C/svg%3E#',
      annotationMode: window.pdfjsLib!.AnnotationMode.ENABLE, maxCanvasPixels: 2000000});
    links.setViewer(viewer); links.setDocument(pdf, null); finder.setDocument(pdf);
    function updatePage() {
      var current = viewer.currentPageNumber || 1;
      count.textContent = current + ' / ' + pdf.numPages;
      pageInput.value = String(current);
      previous.disabled = current <= 1; next.disabled = current >= pdf.numPages;
    }
    var ready = false;
    events.on('pagesinit', function() {
      viewer.currentScaleValue = 'page-width';
      if (initialPage > 1 && initialPage <= pdf.numPages) viewer.currentPageNumber = initialPage;
      updatePage();
      ready = true;
    });
    events.on('pagechanging', function() {
      updatePage();
      if (ready) onPage(viewer.currentPageNumber);
    });
    events.on('scalechanging', function(event) { zoomLabel.textContent = Math.round(event.scale * 100) + '%'; });
    events.on('pagerendered', function(event) {
      if (event.error) {
        status.textContent = /maximum allowed size/i.test(String(event.error.message || event.error))
          ? '画像が大きすぎるため、このページを表示できません' : 'ページを表示できません';
      } else { status.textContent = '大きな画像は表示されない場合があります'; }
      onFirstPage();
    });
    function updateMatches(event: MbgPdfEvent) {
      var value = event.matchesCount || {};
      matches.textContent = search.value ? (value.current || 0) + ' / ' + (value.total || 0) : '';
    }
    var alternatives: string[] = [], alternative = 0;
    events.on('updatefindmatchescount', updateMatches);
    events.on('updatefindcontrolstate', function(event) {
      // Some producers store right-to-left text in visual order or map Arabic
      // and Persian letter variants differently. Retry only after no match.
      if (event.rawQuery === alternatives[alternative] && event.state === 1 &&
          alternative + 1 < alternatives.length) {
        alternative++; dispatchFind(false, false); return;
      }
      updateMatches(event);
    });
    function searchAlternatives(query: string) {
      if (!/[\u0590-\u08ff\ufb1d-\ufeff]/.test(query)) return [query];
      var forms = [query, query.replace(/[يى]/g, 'ی').replace(/ك/g, 'ک'),
        query.replace(/ی/g, 'ي').replace(/ک/g, 'ك')];
      var result: string[] = [];
      forms.forEach(function(form) {
        var units;
        if (typeof Intl !== 'undefined' && Intl.Segmenter) {
          units = Array.from(new Intl.Segmenter(undefined, {granularity:'grapheme'}).segment(form), function(x) { return x.segment; });
        } else { units = Array.from(form); }
        [form, units.reverse().join('')].forEach(function(value) {
          if (result.indexOf(value) < 0) result.push(value);
        });
      });
      return result;
    }
    function dispatchFind(again: boolean, backwards: boolean) {
      events.dispatch('find', {source: search, type: again ? 'again' : '', query: alternatives[alternative],
        caseSensitive: false, entireWord: false, highlightAll: true,
        findPrevious: backwards, matchDiacritics: false});
    }
    function find(again: boolean, backwards: boolean) {
      if (!again || !alternatives.length) { alternatives = searchAlternatives(search.value); alternative = 0; }
      dispatchFind(again, backwards);
    }
    search.addEventListener('input', function() { find(false, false); });
    search.addEventListener('keydown', function(event) {
      if (event.key === 'Enter') { event.preventDefault(); find(true, !!event.shiftKey); }
    });
    (bar.parentNode as HTMLElement).addEventListener('keydown', function(event) {
      if ((event.ctrlKey || event.metaKey) && String(event.key).toLowerCase() === 'f') {
        event.preventDefault(); search.focus();
      }
    });
    function goToPage() {
      var page = Number(pageInput.value);
      if (Number.isInteger(page) && page >= 1 && page <= pdf.numPages) viewer.currentPageNumber = page;
      else updatePage();
    }
    pageInput.addEventListener('keydown', function(event) { if (event.key === 'Enter') { event.preventDefault(); goToPage(); } });
    go.addEventListener('click', goToPage);
    findPrevious.addEventListener('click', function() { find(true, true); });
    findNext.addEventListener('click', function() { find(true, false); });
    previous.addEventListener('click', function() { if (viewer.currentPageNumber > 1) viewer.currentPageNumber--; });
    next.addEventListener('click', function() { if (viewer.currentPageNumber < pdf.numPages) viewer.currentPageNumber++; });
    zoomOut.addEventListener('click', function() { viewer.currentScale = Math.max(0.25, viewer.currentScale / 1.25); });
    zoomIn.addEventListener('click', function() {
      viewer.currentScale = Math.min(MAX_PREVIEW_SCALE, viewer.currentScale * 1.25);
    });
    fit.addEventListener('click', function() { viewer.currentScaleValue = 'page-width'; });
    var removeGestures = mbgPreviewGestures(container, {
      min:0.25, getScale:function() { return viewer.currentScale; },
      generation:generation,
      setScale:function(value) { viewer.currentScale = value; },
      previous:function() { if (viewer.currentPageNumber > 1) viewer.currentPageNumber--; },
      next:function() { if (viewer.currentPageNumber < pdf.numPages) viewer.currentPageNumber++; }
    });
    events.on('scalechanging', removeGestures.updateTouchAction);
    events.on('pagesinit', removeGestures.updateTouchAction);
    registerZoom(removeGestures.zoomBy);
    previous.hidden = next.hidden = false; updatePage();
    viewer.setDocument(pdf);
    return function() {
      removeGestures();
      try { viewer.setDocument(null); links.setDocument(null, null); } catch (_) {}
      host.remove();
    };
  }
  attach();
  window.__MBG_UPLOAD_PREVIEW_WATCH_DISPOSE = watchPage(window, attach, { fallbackMs: 5000, legacyIntervalMs: 1000 });
}

uploadPreview();
