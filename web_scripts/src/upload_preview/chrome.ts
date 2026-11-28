import { createElement, type IconNode } from 'lucide';

// Match the light palette emitted by packages/gakujo_theme.
const overlayStyles = `
  --mbg-preview-surface: #f9f9f9;
  --mbg-preview-background: #fff;
  --mbg-preview-container: #eee;
  --mbg-preview-on-surface: #1b1b1b;
  --mbg-preview-divider: #c6c6c6;
  --mbg-preview-primary: #276749;
  --mbg-preview-on-primary: #fff;
  --mbg-preview-hover: rgba(27, 27, 27, .08);
  --mbg-preview-font: "Segoe UI", "Yu Gothic UI", "Meiryo UI", "Hiragino Sans", "Noto Sans CJK JP", sans-serif;
  background: var(--mbg-preview-background);
  color: var(--mbg-preview-on-surface);
  font: 16px var(--mbg-preview-font);
`;

// The Dart generator strips JS comments. Keep third-party license terms in the
// bundled stylesheet so they travel with the inlined Lucide icon data.
const controls = `
  /* Lucide Icons (ISC) and icons derived from Feather (MIT)

  Copyright (c) 2026 Lucide Icons and Contributors

  Permission to use, copy, modify, and/or distribute this software for any
  purpose with or without fee is hereby granted, provided that the above
  copyright notice and this permission notice appear in all copies.

  THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
  WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
  MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
  ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
  WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
  ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
  OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

  Copyright (c) 2013-present Cole Bemis

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE. */

  .mbg-preview-dialog .mbg-preview-button {
    box-sizing: border-box;
    flex: none;
    width: 36px;
    height: 36px;
    padding: 0;
    display: inline-grid;
    place-items: center;
    border: 0;
    border-radius: 8px;
    color: var(--mbg-preview-on-surface);
    background: transparent;
    cursor: pointer;
  }
  .mbg-preview-dialog .mbg-preview-button[hidden] { display: none; }
  .mbg-preview-dialog .mbg-preview-button:disabled { opacity: .38; cursor: default; }
  .mbg-preview-dialog .mbg-preview-button:enabled:hover { background: var(--mbg-preview-hover); }
  .mbg-preview-dialog .mbg-preview-button--primary {
    background: var(--mbg-preview-primary);
    color: var(--mbg-preview-on-primary);
  }
  .mbg-preview-dialog .mbg-preview-button--primary:enabled:hover {
    background: linear-gradient(var(--mbg-preview-hover), var(--mbg-preview-hover)) var(--mbg-preview-primary);
  }
  .mbg-preview-dialog .mbg-preview-field {
    box-sizing: border-box;
    min-width: 0;
    height: 32px;
    padding: 0 8px;
    font: inherit;
    border: 1px solid var(--mbg-preview-divider);
    border-radius: 8px;
    background: var(--mbg-preview-background);
    color: var(--mbg-preview-on-surface);
  }
  .mbg-preview-dialog .mbg-preview-button:focus-visible,
  .mbg-preview-dialog .mbg-preview-field:focus-visible {
    outline: 2px solid var(--mbg-preview-primary);
    outline-offset: 1px;
  }
`;

const styledDocuments = new WeakSet<Document>();

export function applyPreviewChrome(overlay: HTMLElement) {
  overlay.className = 'mbg-preview-dialog';
  overlay.style.cssText += ';' + overlayStyles;
  const doc = overlay.ownerDocument;
  if (styledDocuments.has(doc)) return;
  const Sheet = doc.defaultView?.CSSStyleSheet;
  if (Sheet && 'adoptedStyleSheets' in doc && 'replaceSync' in Sheet.prototype) {
    // Use the document's own realm, including same-origin CampusSquare frames.
    // Constructed stylesheets also work when the page disallows inline style tags.
    const sheet = new Sheet();
    sheet.replaceSync(controls);
    doc.adoptedStyleSheets = [...doc.adoptedStyleSheets, sheet];
  } else if (doc.head) {
    const style = doc.createElement('style');
    style.textContent = controls;
    doc.head.appendChild(style);
  }
  styledDocuments.add(doc);
}

export function previewIconButton(doc: Document, label: string, icon: IconNode, primary = false) {
  const button = doc.createElement('button');
  button.type = 'button';
  button.className = primary ? 'mbg-preview-button mbg-preview-button--primary' : 'mbg-preview-button';
  button.title = label;
  button.setAttribute('aria-label', label);
  button.appendChild(createElement(icon, {
    width: 20, height: 20, 'aria-hidden': 'true', focusable: 'false',
  }));
  return button;
}
