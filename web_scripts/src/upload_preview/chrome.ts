import type { IconNode } from 'lucide';
import { designPalette, installDesignStyles, lucideIcon } from '../shared/design.js';

export function applyPreviewChrome(overlay: HTMLElement) {
  overlay.className = 'mbg-preview-dialog';
  overlay.style.cssText += ';' + designPalette +
    'background:var(--mbg-preview-dialog-background,var(--mbg-preview-background));' +
    'color:var(--mbg-preview-on-surface);font:16px var(--mbg-preview-font)';
  installDesignStyles(overlay.ownerDocument);
}

export function previewIconButton(doc: Document, label: string, icon: IconNode, primary = false) {
  const button = doc.createElement('button');
  button.type = 'button';
  button.className = primary ? 'mbg-preview-button mbg-preview-button--primary' : 'mbg-preview-button';
  button.title = label;
  button.setAttribute('aria-label', label);
  button.appendChild(lucideIcon(icon));
  return button;
}
