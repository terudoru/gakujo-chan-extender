// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/popup_relay/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoPopupRelayJs = r'''
"use strict";
(() => {
  // web_scripts/src/popup_relay/main.ts
  function popupRelay() {
    if (window.opener && window.parent === window) {
      var fromOpener = function(source) {
        var opener = window.opener;
        if (!opener || !source) return false;
        if (source === opener) return true;
        try {
          return source === opener.top;
        } catch (_) {
          return false;
        }
      };
      window.addEventListener("message", function(event) {
        var _a, _b, _c, _d, _e, _f, _g, _h;
        const pdf = ((_a = event.data) == null ? void 0 : _a.type) === "mbg-preview-pdf" ? event.data.data : null;
        const pdfSize = pdf instanceof Blob ? pdf.size : pdf instanceof ArrayBuffer ? pdf.byteLength : 0;
        if (fromOpener(event.source) && event.data instanceof ArrayBuffer) {
          window.postMessage(event.data, "*", [event.data]);
        } else if (fromOpener(event.source) && pdfSize > 0 && pdfSize <= 512 * 1024 * 1024 && (event.data.initialPage === void 0 || Number.isInteger(event.data.initialPage) && event.data.initialPage >= 1 && event.data.initialPage <= 2e3)) {
          window.postMessage({
            type: "mbg-preview-pdf",
            data: pdf,
            initialPage: event.data.initialPage
          }, "*", pdf instanceof ArrayBuffer ? [pdf] : []);
        } else if (fromOpener(event.source) && event.data && typeof event.data === "object" && event.data.type === "mbg-preview-title" && typeof event.data.name === "string") {
          const destination = ["remote", "local"].includes(event.data.destination) ? event.data.destination : void 0;
          const replacing = event.data.replacing === true;
          const endpoint = typeof event.data.endpoint === "string" ? event.data.endpoint : void 0;
          const original = event.data.original instanceof File ? event.data.original : void 0;
          window.postMessage({ type: "mbg-preview-title", name: event.data.name, destination, replacing, endpoint, original }, "*");
        } else if (fromOpener(event.source) && (event.data === "mbg-edit-failed" || event.data === "mbg-request-discard")) {
          window.postMessage(event.data, "*");
        } else if (fromOpener(event.source) && ((_b = event.data) == null ? void 0 : _b.type) === "mbg-preview-office" && event.data.data instanceof ArrayBuffer && event.data.data.byteLength > 0 && event.data.data.byteLength <= 32 * 1024 * 1024 && ["docx", "xlsx", "pptx"].includes(event.data.format)) {
          window.postMessage({ type: "mbg-preview-office", data: event.data.data, format: event.data.format }, "*", [event.data.data]);
        } else if (fromOpener(event.source) && ((_c = event.data) == null ? void 0 : _c.type) === "mbg-preview-media" && event.data.file instanceof File && event.data.file.size > 0 && event.data.file.size <= 64 * 1024 * 1024) {
          window.postMessage({ type: "mbg-preview-media", file: event.data.file }, "*");
        } else if (event.source === window && ((_d = event.data) == null ? void 0 : _d.type) === "mbg-preview-edited" && event.data.data instanceof Blob && event.data.data.size > 0 && event.data.data.size <= 64 * 1024 * 1024) {
          (_e = window.opener) == null ? void 0 : _e.postMessage({ type: "mbg-preview-edited", data: event.data.data }, "*");
        } else if (fromOpener(event.source) && ((_f = event.data) == null ? void 0 : _f.type) === "mbg-preview-zoom" && Number.isFinite(event.data.factor) && event.data.factor > 0) {
          window.postMessage({ type: "mbg-preview-zoom", factor: event.data.factor }, "*");
        } else if (fromOpener(event.source) && event.data && event.data.type === "mbg-preview-image" && event.data.data instanceof ArrayBuffer && event.data.data.byteLength > 0 && event.data.data.byteLength <= 64 * 1024 * 1024 && ["image/png", "image/jpeg", "image/webp"].includes(event.data.mime)) {
          window.postMessage({ type: "mbg-preview-image", data: event.data.data, mime: event.data.mime }, "*", [event.data.data]);
        } else if (fromOpener(event.source) && event.data && event.data.type === "mbg-preview-text" && typeof event.data.text === "string" && event.data.text.length <= 4e6 && (event.data.note === void 0 || typeof event.data.note === "string") && (event.data.note === void 0 || event.data.note.length <= 4e6)) {
          window.postMessage({ type: "mbg-preview-text", text: event.data.text, note: event.data.note, bom: event.data.bom === true }, "*");
        } else if (event.source === window && ((_g = event.data) == null ? void 0 : _g.type) === "mbg-preview-page" && Number.isInteger(event.data.page) && event.data.page >= 1 && event.data.page <= 2e3) {
          (_h = window.opener) == null ? void 0 : _h.postMessage({ type: "mbg-preview-page", page: event.data.page }, "*");
        } else if (event.source === window && typeof event.data === "string" && event.data.indexOf("mbg-preview-") === 0) {
          window.opener.postMessage(event.data, "*");
        }
      });
    }
  }
  popupRelay();
})();
''';
