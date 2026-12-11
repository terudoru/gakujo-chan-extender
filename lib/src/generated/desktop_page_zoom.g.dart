// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/desktop_page_zoom/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoDesktopPageZoomJs(Map<String, Object?> config) =>
    _gakujoDesktopPageZoomJsPrefix +
    jsonEncode(config) +
    _gakujoDesktopPageZoomJsSuffix;

const String _gakujoDesktopPageZoomJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
  // web_scripts/src/shared/visit_window_frames.ts
  function visitWindowFrames(win, visit) {
    try {
      if (visit(win) === false) return;
      for (var i = 0; i < win.frames.length; i += 1) {
        visitWindowFrames(win.frames[i], visit);
      }
    } catch (_) {
    }
  }

  // web_scripts/src/desktop_page_zoom/main.ts
  function forwardShortcut(event) {
    var _a, _b;
    if (!event.isTrusted || event.isComposing || event.keyCode === 229 || event.defaultPrevented) return;
    let action;
    if ((event.metaKey || event.ctrlKey) && !event.altKey) {
      switch (event.key) {
        case "+":
        case "=":
          action = "in";
          break;
        case "-":
        case "_":
          action = "out";
          break;
        case "0":
          action = "reset";
          break;
      }
    }
    if (!action && !event.repeat) {
      action = (_b = (_a = __mbgConfig.shortcuts) == null ? void 0 : _a.find(
        (binding) => binding.key === (event.key.length === 1 ? event.key.toLowerCase() : event.key) && binding.ctrl === event.ctrlKey && binding.meta === event.metaKey && binding.alt === event.altKey && binding.shift === event.shiftKey
      )) == null ? void 0 : _b.action;
    }
    if (!action) return;
    if (event.altKey && (action === "back" || action === "forward") && event.composedPath().some((node) => {
      var _a2;
      const element = node;
      return element.isContentEditable || ((_a2 = element.matches) == null ? void 0 : _a2.call(element, 'input, textarea, select, [role="textbox"]'));
    })) return;
    try {
      window.MoreBetterGakujoDesktopZoom.postMessage(action);
      event.preventDefault();
    } catch (e) {
    }
  }
  function desktopPageZoom() {
    var version = 7;
    var currentCause = "user";
    var initialZoom = __mbgConfig.zoom;
    var initialOrigin = {
      x: __mbgConfig.originX,
      y: __mbgConfig.originY
    };
    function clamp(value) {
      if (!isFinite(value)) {
        return 1;
      }
      return Math.max(0.5, Math.min(__mbgConfig.maximumZoom, value));
    }
    function allWindows() {
      var windows = [];
      visitWindowFrames(window, function(win) {
        if (!win || !win.document) return false;
        windows.push(win);
      });
      return windows;
    }
    function measuredSize(win) {
      var doc = win.document;
      var body = doc.body;
      var element = doc.documentElement;
      var previousTransform = body.style.transform;
      var previousBodyMinWidth = body.style.minWidth;
      var previousBodyMinHeight = body.style.minHeight;
      var previousElementMinWidth = element.style.minWidth;
      var previousElementMinHeight = element.style.minHeight;
      body.style.transform = "none";
      body.style.minWidth = "";
      body.style.minHeight = "";
      element.style.minWidth = "";
      element.style.minHeight = "";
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
      return { width, height };
    }
    function fitScaleFor(win, size) {
      var doc = win.document;
      var element = doc && doc.documentElement;
      var viewportWidth = element && element.clientWidth || win.innerWidth || 0;
      if (!viewportWidth || !size.width) {
        return 1;
      }
      var scale = viewportWidth / size.width;
      if (!isFinite(scale)) {
        return 1;
      }
      return Math.max(0.5, Math.min(1, scale));
    }
    function effectiveZoomFor(win, zoom, size) {
      var baseScale = fitScaleFor(win, size);
      var effectiveZoom = zoom * baseScale;
      if (!isFinite(effectiveZoom)) {
        effectiveZoom = 1;
      }
      window.__MBG_PAGE_ZOOM_BASE_SCALE = baseScale;
      return Math.max(0.25, effectiveZoom);
    }
    function originFor(win) {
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
    function applyZoom(win, zoom, cause = currentCause) {
      try {
        var doc = win.document;
        var body = doc && doc.body;
        var element = doc && doc.documentElement;
        if (!body || !element) {
          return;
        }
        body.style.zoom = "";
        element.style.zoom = "";
        body.style.webkitTextSizeAdjust = "100%";
        body.style.textSizeAdjust = "100%";
        element.style.webkitTextSizeAdjust = "100%";
        element.style.textSizeAdjust = "100%";
        var previousScrollX = win.scrollX || win.pageXOffset || 0;
        var previousScrollY = win.scrollY || win.pageYOffset || 0;
        var bounds = body.getBoundingClientRect ? body.getBoundingClientRect() : null;
        var bodyOriginX = bounds ? bounds.left + previousScrollX : 0;
        var bodyOriginY = bounds ? bounds.top + previousScrollY : 0;
        var size = measuredSize(win);
        var effectiveZoom = effectiveZoomFor(win, zoom, size);
        var previousZoom = win.__MBG_PAGE_EFFECTIVE_ZOOM;
        var hasPreviousZoom = isFinite(previousZoom) && previousZoom > 0;
        if (cause === "shape" && hasPreviousZoom && (previousScrollX !== 0 || previousScrollY !== 0)) {
          effectiveZoom = previousZoom;
        }
        if (!hasPreviousZoom) previousZoom = 1;
        var origin = cause === "user" ? originFor(win) : { x: 0, y: 0 };
        if (Math.abs(effectiveZoom - 1) < 1e-3) {
          body.style.transform = "";
          body.style.transformOrigin = "";
          body.style.minWidth = "";
          body.style.minHeight = "";
          body.style.overflow = "";
          element.style.minWidth = "";
          element.style.minHeight = "";
        } else {
          body.style.transformOrigin = "0 0";
          body.style.transform = "scale(" + effectiveZoom + ")";
          element.style.minWidth = Math.ceil(size.width * effectiveZoom) + "px";
          element.style.minHeight = Math.ceil(size.height * effectiveZoom) + "px";
          body.style.overflow = "auto";
        }
        win.__MBG_PAGE_EFFECTIVE_ZOOM = effectiveZoom;
        if (isFinite(previousZoom) && previousZoom > 0) {
          var contentX = (previousScrollX + origin.x - bodyOriginX) / previousZoom;
          var contentY = (previousScrollY + origin.y - bodyOriginY) / previousZoom;
          var nextScrollX = Math.max(0, bodyOriginX + contentX * effectiveZoom - origin.x);
          var nextScrollY = Math.max(0, bodyOriginY + contentY * effectiveZoom - origin.y);
          if (Math.abs((win.scrollX || 0) - nextScrollX) > 0.5 || Math.abs((win.scrollY || 0) - nextScrollY) > 0.5) {
            win.scrollTo(nextScrollX, nextScrollY);
          }
        }
      } catch (e) {
      }
    }
    function applyEverywhere(zoom) {
      applyZoom(window, zoom);
    }
    function setZoom(nextZoom, cause = "user") {
      var zoom = clamp(nextZoom);
      window.__MBG_PAGE_ZOOM_VALUE = zoom;
      window.__MBG_PAGE_ZOOM_ORIGIN = initialOrigin;
      currentCause = cause;
      applyEverywhere(zoom);
      return zoom;
    }
    function scheduleReapply(cause) {
      try {
        let reapply2 = function() {
          if (Date.now() - (window.__MBG_PAGE_ZOOM_LAST_SCROLL || 0) < 150) {
            window.__MBG_PAGE_ZOOM_REAPPLY_TIMER = window.setTimeout(reapply2, 150);
            return;
          }
          var resize = window.__MBG_PAGE_ZOOM_REAPPLY_RESIZE;
          window.__MBG_PAGE_ZOOM_REAPPLY_RESIZE = false;
          window.__MBG_PAGE_ZOOM_REAPPLY_TIMER = void 0;
          var apply = window.__MBG_SET_PAGE_ZOOM || setZoom;
          apply(window.__MBG_PAGE_ZOOM_VALUE || initialZoom, resize ? "resize" : "shape");
        };
        var reapply = reapply2;
        if (cause === "resize") window.__MBG_PAGE_ZOOM_REAPPLY_RESIZE = true;
        window.clearTimeout(window.__MBG_PAGE_ZOOM_REAPPLY_TIMER);
        window.__MBG_PAGE_ZOOM_REAPPLY_TIMER = window.setTimeout(reapply2, 150);
      } catch (e) {
      }
    }
    function attachNativeZoomBlockers() {
      var wins = allWindows();
      for (var i = 0; i < wins.length; i += 1) {
        try {
          (function(win) {
            if (win.__MBG_NATIVE_ZOOM_BLOCKERS_ATTACHED) {
              return;
            }
            win.__MBG_NATIVE_ZOOM_BLOCKERS_ATTACHED = true;
            win.addEventListener("keydown", forwardShortcut, true);
            win.addEventListener("wheel", function(event) {
              if (!event.metaKey && !event.ctrlKey) {
                return;
              }
              event.preventDefault();
            }, { capture: true, passive: false });
            win.addEventListener("scroll", function() {
              window.__MBG_PAGE_ZOOM_LAST_SCROLL = Date.now();
            }, { capture: true, passive: true });
            win.addEventListener("resize", function() {
              scheduleReapply("resize");
            }, true);
            win.document.addEventListener("load", function(event) {
              var target = event.target;
              if (!target) {
                return;
              }
              if (/^(iframe|frame)$/i.test(target.tagName)) {
                attachNativeZoomBlockers();
              } else if (!/^img$/i.test(target.tagName)) {
                return;
              }
              scheduleReapply("shape");
            }, true);
            if (win.MutationObserver && win.document && win.document.body) {
              win.__MBG_PAGE_ZOOM_OBSERVER = new win.MutationObserver(function(mutations) {
                for (var m = 0; m < mutations.length; m += 1) {
                  if (mutations[m].type === "attributes" && mutations[m].attributeName === "style") {
                    continue;
                  }
                  scheduleReapply("shape");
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
        } catch (e) {
        }
      }
    }
    if (window.__MBG_PAGE_ZOOM_VERSION !== version) {
      window.__MBG_PAGE_ZOOM_VERSION = version;
      window.__MBG_SET_PAGE_ZOOM = setZoom;
    } else {
      window.__MBG_SET_PAGE_ZOOM = setZoom;
    }
    attachNativeZoomBlockers();
    setZoom(initialZoom, __mbgConfig.pageFinished ? "load" : "user");
  }
  desktopPageZoom();
})();
})(''';
const String _gakujoDesktopPageZoomJsSuffix = r''');
''';
