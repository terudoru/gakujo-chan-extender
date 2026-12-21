import { Upload } from 'lucide';
import { acceptsAttachment, dropReceiverAttribute, setAssignmentAttachments } from '../shared/assignment_attachment.js';
import { styleInjected, lucideIcon } from '../shared/design.js';

export function isFileDrag(event: DragEvent) {
  return Array.from(event.dataTransfer?.types || []).includes('Files');
}

// WebKitGTK exposes file manager drops as URI strings to script, but supplies
// real Files to a native file input. Never interpret a URI from the page.
const receivers = new WeakMap<HTMLInputElement, (files: File[]) => void>();

function captureReceiverEvent(event: Event) {
  const receiver = event.target as HTMLInputElement;
  const receive = receivers.get(receiver);
  if (!receive) return;
  // The compression handler listens at document capture. Only the real
  // field's input/change pair should reach it and the form.
  event.stopImmediatePropagation();
  if (event.type !== 'change') return;
  const files = Array.from(receiver.files || []);
  receiver.value = '';
  if (receiver.isConnected && files.length) receive(files);
}

export function createAttachmentDropZone(input: HTMLInputElement, linuxFileDrop: boolean) {
  const doc = input.ownerDocument;
  const zone = doc.createElement('span');
  const info = doc.createElement('span');
  const caption = doc.createElement('span');
  caption.textContent = 'ファイルをドロップ、またはクリックして選択';
  caption.prepend(lucideIcon(Upload, 18));
  caption.style.cssText = 'display:flex;align-items:center;justify-content:center;gap:8px';
  info.setAttribute('aria-live', 'polite');
  info.style.cssText = 'display:block';
  zone.setAttribute('data-mbg-attachment-drop', '');
  styleInjected(zone, doc, 'glass');
  zone.style.cssText = 'display:grid;align-content:center;gap:4px;width:100%;min-height:112px;' +
    'box-sizing:border-box;margin:6px 0 16px;padding:16px;text-align:center;overflow-wrap:anywhere;' +
    'outline:1px dashed #777;outline-offset:-2px';
  zone.append(caption, info);
  zone.setAttribute('role', 'button');
  zone.tabIndex = 0;
  zone.style.cursor = 'pointer';
  function select() {
    if (input.isConnected && !input.matches(':disabled')) input.click();
  }
  zone.addEventListener('click', select);
  zone.addEventListener('keydown', event => {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      select();
    }
  });
  zone.addEventListener('focus', () => highlight(true));
  zone.addEventListener('blur', () => highlight(false));
  input.addEventListener('change', () => {
    info.textContent = Array.from(input.files || []).map(file => file.name).join(', ');
  });

  function highlight(active: boolean) {
    zone.style.backgroundColor = active ? 'var(--mbg-preview-glass-active)' : '';
    zone.style.outlineColor = active ? 'var(--mbg-preview-primary)' : '';
  }

  function receive(files: File[], directory = false) {
    if (!input.isConnected || input.matches(':disabled')) return;
    if (!files.length || directory) {
      info.textContent = 'ファイルを選んでください。';
    } else if (linuxFileDrop && files.some(file => file.size === 0)) {
      // WebKitGTK represents directories as empty files.
      info.textContent = 'フォルダと空のファイルはドロップできません。';
    } else if (!input.multiple && files.length > 1) {
      info.textContent = 'この欄にはファイルを1つだけ添付できます。';
    } else if (files.some(file => !acceptsAttachment(input, file.name, file.type))) {
      info.textContent = 'この欄で使えるファイル形式を選んでください。';
    } else if (setAssignmentAttachments(input, files)) {
      info.textContent = files.length === 1 ? 'ファイルを選択しました。' : files.length + '件のファイルを選択しました。';
    } else {
      info.textContent = '添付できませんでした。ファイル選択からやり直してください。';
    }
  }

  if (linuxFileDrop && doc.defaultView) {
    const receiver = doc.createElement('input');
    receiver.type = 'file';
    receiver.multiple = true;
    receiver.tabIndex = -1;
    receiver.setAttribute('aria-hidden', 'true');
    receiver.setAttribute('form', '');
    receiver.setAttribute(dropReceiverAttribute, '');
    receiver.title = 'ファイルをドロップ、またはクリックして選択';
    zone.style.position = 'relative';
    receiver.style.cssText = 'position:absolute;inset:0;width:100%;height:100%;opacity:0;' +
      'box-sizing:border-box;margin:0;padding:0;cursor:pointer';
    // The zone handles clicks and keyboard selection on the real input.
    receiver.addEventListener('click', event => event.preventDefault());
    receiver.addEventListener('dragenter', () => highlight(true));
    receiver.addEventListener('drop', () => highlight(false));
    receivers.set(receiver, receive);
    doc.defaultView.addEventListener('input', captureReceiverEvent, true);
    doc.defaultView.addEventListener('change', captureReceiverEvent, true);
    zone.appendChild(receiver);
  }

  zone.addEventListener('dragover', event => {
    if (!isFileDrag(event)) return;
    event.preventDefault();
    event.stopPropagation();
    const allowed = !input.matches(':disabled') && input.isConnected;
    event.dataTransfer!.dropEffect = allowed ? 'copy' : 'none';
    highlight(allowed);
  });
  zone.addEventListener('dragleave', event => {
    if (event.relatedTarget instanceof Node && zone.contains(event.relatedTarget)) return;
    highlight(false);
  });
  zone.addEventListener('drop', event => {
    if (!isFileDrag(event)) return;
    event.preventDefault();
    event.stopPropagation();
    highlight(false);
    const transfer = event.dataTransfer!;
    receive(Array.from(transfer.files), Array.from(transfer.items || []).some(item =>
      item.webkitGetAsEntry?.()?.isDirectory));
  });
  return zone;
}
