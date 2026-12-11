import { visitWindowFrames } from '../shared/visit_window_frames.js';

declare const __mbgConfig: {
  zoom: number;
  maximumZoom: number;
  originX: number | null;
  originY: number | null;
  pageFinished?: boolean;
  shortcuts?: {
    key: string;
    ctrl: boolean;
    meta: boolean;
    alt: boolean;
    shift: boolean;
    action: string;
  }[];
};

function forwardShortcut(event: KeyboardEvent) {
  if (!event.isTrusted || event.isComposing || event.keyCode === 229 ||
      event.defaultPrevented) return;

  let action: string | undefined;
  if ((event.metaKey || event.ctrlKey) && !event.altKey) {
    switch (event.key) {
      case '+': case '=': action = 'in'; break;
      case '-': case '_': action = 'out'; break;
      case '0': action = 'reset'; break;
    }
  }
  if (!action && !event.repeat) {
    action = __mbgConfig.shortcuts?.find(binding =>
      binding.key === (event.key.length === 1 ? event.key.toLowerCase() : event.key) &&
      binding.ctrl === event.ctrlKey && binding.meta === event.metaKey &&
      binding.alt === event.altKey && binding.shift === event.shiftKey
    )?.action;
  }
  if (!action) return;
  // Alt+Arrow can belong to an editor or form control. Check the composed
  // path so editors in shadow DOM can keep their keyboard behavior too.
  if (event.altKey && (action === 'back' || action === 'forward') &&
      event.composedPath().some(node => {
        const element = node as HTMLElement;
        return element.isContentEditable ||
          element.matches?.('input, textarea, select, [role="textbox"]');
      })) return;

  try {
    window.MoreBetterGakujoDesktopZoom.postMessage(action);
    event.preventDefault();
  } catch (e) {}
}

function desktopPageZoom() {
  var version = 7;
  type ZoomCause = 'user' | 'shape' | 'resize' | 'load';
  var currentCause: ZoomCause = 'user';
  var initialZoom = __mbgConfig.zoom;
  var initialOrigin = {
    x: __mbgConfig.originX,
    y: __mbgConfig.originY
  };

  function clamp(value: number) {
    if (!isFinite(value)) {
      return 1;
    }
    return Math.max(0.5, Math.min(__mbgConfig.maximumZoom, value));
  }

  function allWindows() {
    var windows: (Window & typeof globalThis)[] = [];
    visitWindowFrames(window, function(win) {
      if (!win || !win.document) return false;
      windows.push(win as Window & typeof globalThis);
    });
    return windows;
  }

  function measuredSize(win: Window & typeof globalThis) {
    var doc = win.document;
    var body = doc.body;
    var element = doc.documentElement;
    var previousTransform = body.style.transform;
    var previousBodyMinWidth = body.style.minWidth;
    var previousBodyMinHeight = body.style.minHeight;
    var previousElementMinWidth = element.style.minWidth;
    var previousElementMinHeight = element.style.minHeight;
    body.style.transform = 'none';
    body.style.minWidth = '';
    body.style.minHeight = '';
    element.style.minWidth = '';
    element.style.minHeight = '';
    var width = Math.max(
      body.scrollWidth || 0,
      body.offsetWidth || 0,
      element.scrollWidth || 0,
      element.offsetWidth || 0,
      win.innerWidth || 0
    );
    var height = Math.max(
      body.scrollHeight || 0,
      body.offsetHeight || 0,
      element.scrollHeight || 0,
      element.offsetHeight || 0,
      win.innerHeight || 0
    );
    body.style.transform = previousTransform;
    body.style.minWidth = previousBodyMinWidth;
    body.style.minHeight = previousBodyMinHeight;
    element.style.minWidth = previousElementMinWidth;
    element.style.minHeight = previousElementMinHeight;
    return { width: width, height: height };
  }

  function fitScaleFor(win: Window & typeof globalThis, size: { width: number; height: number }) {
    var doc = win.document;
    var element = doc && doc.documentElement;
    var viewportWidth = (element && element.clientWidth) || win.innerWidth || 0;
    if (!viewportWidth || !size.width) {
      return 1;
    }

    var scale = viewportWidth / size.width;
    if (!isFinite(scale)) {
      return 1;
    }
    return Math.max(0.5, Math.min(1, scale));
  }

  function effectiveZoomFor(win: Window & typeof globalThis, zoom: number, size: { width: number; height: number }) {
    var baseScale = fitScaleFor(win, size);
    var effectiveZoom = zoom * baseScale;
    if (!isFinite(effectiveZoom)) {
      effectiveZoom = 1;
    }
    window.__MBG_PAGE_ZOOM_BASE_SCALE = baseScale;
    return Math.max(0.25, effectiveZoom);
  }

  function originFor(win: Window & typeof globalThis) {
    var origin = window.__MBG_PAGE_ZOOM_ORIGIN || initialOrigin || {};
    var x = origin.x == null ? NaN : Number(origin.x);
    var y = origin.y == null ? NaN : Number(origin.y);
    if (!isFinite(x) || !isFinite(y)) {
      x = (win.innerWidth || 0) / 2;
      y = (win.innerHeight || 0) / 2;
    }
    return {
      x: Math.max(0, x),
      y: Math.max(0, y)
    };
  }

  function applyZoom(win: Window & typeof globalThis, zoom: number, cause: ZoomCause = currentCause) {
    try {
      var doc = win.document;
      var body = doc && doc.body;
      var element = doc && doc.documentElement;
      if (!body || !element) {
        return;
      }

      body.style.zoom = '';
      element.style.zoom = '';
      body.style.webkitTextSizeAdjust = '100%';
      body.style.textSizeAdjust = '100%';
      element.style.webkitTextSizeAdjust = '100%';
      element.style.textSizeAdjust = '100%';

      // Measuring temporarily removes the transform and minimum dimensions.
      // The browser can clamp the scroll position during that reflow, so the
      // visible position must be captured before measurement starts.
      var previousScrollX = win.scrollX || win.pageXOffset || 0;
      var previousScrollY = win.scrollY || win.pageYOffset || 0;
      var bounds = body.getBoundingClientRect ? body.getBoundingClientRect() : null;
      var bodyOriginX = bounds ? bounds.left + previousScrollX : 0;
      var bodyOriginY = bounds ? bounds.top + previousScrollY : 0;
      var size = measuredSize(win);
      var effectiveZoom = effectiveZoomFor(win, zoom, size);
      var previousZoom = win.__MBG_PAGE_EFFECTIVE_ZOOM as number;
      var hasPreviousZoom = isFinite(previousZoom) && previousZoom > 0;
      // A page that changes shape must not rescale under someone who has
      // scrolled to a spot. Only the user's zoom and a window resize refit it.
      if (cause === 'shape' && hasPreviousZoom && (previousScrollX !== 0 || previousScrollY !== 0)) {
        effectiveZoom = previousZoom;
      }
      if (!hasPreviousZoom) previousZoom = 1;
      var origin = cause === 'user' ? originFor(win) : { x: 0, y: 0 };
      if (Math.abs(effectiveZoom - 1) < 0.001) {
        body.style.transform = '';
        body.style.transformOrigin = '';
        body.style.minWidth = '';
        body.style.minHeight = '';
        body.style.overflow = '';
        element.style.minWidth = '';
        element.style.minHeight = '';
      } else {
        body.style.transformOrigin = '0 0';
        body.style.transform = 'scale(' + effectiveZoom + ')';
        element.style.minWidth = Math.ceil(size.width * effectiveZoom) + 'px';
        element.style.minHeight = Math.ceil(size.height * effectiveZoom) + 'px';
        body.style.overflow = 'auto';
      }
      win.__MBG_PAGE_EFFECTIVE_ZOOM = effectiveZoom;
      if (isFinite(previousZoom) && previousZoom > 0) {
        var contentX = (previousScrollX + origin.x - bodyOriginX) / previousZoom;
        var contentY = (previousScrollY + origin.y - bodyOriginY) / previousZoom;
        var nextScrollX = Math.max(0, bodyOriginX + contentX * effectiveZoom - origin.x);
        var nextScrollY = Math.max(0, bodyOriginY + contentY * effectiveZoom - origin.y);
        if (Math.abs((win.scrollX || 0) - nextScrollX) > 0.5 ||
            Math.abs((win.scrollY || 0) - nextScrollY) > 0.5) {
          win.scrollTo(nextScrollX, nextScrollY);
        }
      }
    } catch (e) {}
  }

  function applyEverywhere(zoom: number) {
    applyZoom(window, zoom);
  }

  function setZoom(nextZoom: number, cause: ZoomCause = 'user') {
    var zoom = clamp(nextZoom);
    window.__MBG_PAGE_ZOOM_VALUE = zoom;
    window.__MBG_PAGE_ZOOM_ORIGIN = initialOrigin;
    currentCause = cause;
    applyEverywhere(zoom);
    return zoom;
  }

  // Events from any watched frame remeasure the same top document.
  function scheduleReapply(cause: 'shape' | 'resize') {
    try {
      if (cause === 'resize') window.__MBG_PAGE_ZOOM_REAPPLY_RESIZE = true;
      window.clearTimeout(window.__MBG_PAGE_ZOOM_REAPPLY_TIMER);
      function reapply() {
        if (Date.now() - (window.__MBG_PAGE_ZOOM_LAST_SCROLL || 0) < 150) {
          window.__MBG_PAGE_ZOOM_REAPPLY_TIMER = window.setTimeout(reapply, 150);
          return;
        }
        var resize = window.__MBG_PAGE_ZOOM_REAPPLY_RESIZE;
        window.__MBG_PAGE_ZOOM_REAPPLY_RESIZE = false;
        window.__MBG_PAGE_ZOOM_REAPPLY_TIMER = undefined;
        var apply = window.__MBG_SET_PAGE_ZOOM || setZoom;
        apply(window.__MBG_PAGE_ZOOM_VALUE || initialZoom, resize ? 'resize' : 'shape');
      }
      window.__MBG_PAGE_ZOOM_REAPPLY_TIMER = window.setTimeout(reapply, 150);
    } catch (e) {}
  }

  function attachNativeZoomBlockers() {
    var wins = allWindows();
    for (var i = 0; i < wins.length; i += 1) {
      try {
        (function(win: Window & typeof globalThis) {
          if (win.__MBG_NATIVE_ZOOM_BLOCKERS_ATTACHED) {
            return;
          }
          win.__MBG_NATIVE_ZOOM_BLOCKERS_ATTACHED = true;
          win.addEventListener('keydown', forwardShortcut, true);

          win.addEventListener('wheel', function(event) {
            if (!event.metaKey && !event.ctrlKey) {
              return;
            }
            event.preventDefault();
          }, { capture: true, passive: false });

          win.addEventListener('scroll', function() {
            window.__MBG_PAGE_ZOOM_LAST_SCROLL = Date.now();
          }, { capture: true, passive: true });

          win.addEventListener('resize', function() {
            scheduleReapply('resize');
          }, true);

          win.document.addEventListener('load', function(event) {
            var target = event.target as Element | null;
            if (!target) {
              return;
            }
            if (/^(iframe|frame)$/i.test(target.tagName)) {
              attachNativeZoomBlockers();
            } else if (!/^img$/i.test(target.tagName)) {
              return;
            }
            scheduleReapply('shape');
          }, true);

          if (win.MutationObserver && win.document && win.document.body) {
            win.__MBG_PAGE_ZOOM_OBSERVER = new win.MutationObserver(function(mutations) {
              for (var m = 0; m < mutations.length; m += 1) {
                if (mutations[m].type === 'attributes' &&
                    mutations[m].attributeName === 'style') {
                  continue;
                }
                scheduleReapply('shape');
                return;
              }
            });
            win.__MBG_PAGE_ZOOM_OBSERVER.observe(win.document.body, {
              attributes: true,
              childList: true,
              subtree: true
            });
          }
        })(wins[i]);
      } catch (e) {}
    }
  }

  if (window.__MBG_PAGE_ZOOM_VERSION !== version) {
    window.__MBG_PAGE_ZOOM_VERSION = version;
    window.__MBG_SET_PAGE_ZOOM = setZoom;
  } else {
    window.__MBG_SET_PAGE_ZOOM = setZoom;
  }

  attachNativeZoomBlockers();
  setZoom(initialZoom, __mbgConfig.pageFinished ? 'load' : 'user');
}

desktopPageZoom();
