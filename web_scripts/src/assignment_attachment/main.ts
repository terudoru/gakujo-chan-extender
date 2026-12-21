import { watchPage } from '../shared/page_watch.js';
import { injectedButton } from '../shared/design.js';
import { createAttachmentDropZone, isFileDrag } from './desktop_drop.js';
import { acceptsAttachment, attachmentInputSelector, setAssignmentAttachment, snapshotAttachment } from '../shared/assignment_attachment.js';

declare const __mbgConfig: { scan: boolean; shared: boolean; drop: boolean; linuxFileDrop?: boolean; edited?: boolean; editEndpoint?: string };
const MAX_BYTES = 64 * 1024 * 1024;
const CHUNK_BYTES = 256 * 1024;

interface Request {
  id: string;
  input: HTMLInputElement;
  current: () => boolean;
  edited: boolean;
}
interface Transfer {
  name: string;
  mime: string;
  size: number;
  received: number;
  parts: Uint8Array<ArrayBuffer>[];
}
interface AttachmentApi {
  hasEdit(): boolean;
  editEndpoint(): string | undefined;
  setShared(available: boolean, edited?: boolean, endpoint?: string): void;
  pending(id: string): boolean;
  begin(id: string, name: string, mime: string, size: number): boolean;
  chunk(id: string, index: number, data: string): boolean;
  finish(id: string): boolean;
  cancel(id: string): void;
}
declare global {
  interface Window {
    __MBG_ASSIGNMENT_ATTACHMENT?: AttachmentApi;
    MbgAssignmentAttachment?: {postMessage(data: string): void};
  }
}

function installAssignmentAttachment() {
  if (window.__MBG_ASSIGNMENT_ATTACHMENT) {
    window.__MBG_ASSIGNMENT_ATTACHMENT.setShared(__mbgConfig.shared, __mbgConfig.edited, __mbgConfig.editEndpoint);
    return;
  }
  let shared = __mbgConfig.shared;
  let edited = !!__mbgConfig.edited;
  let editEndpoint = __mbgConfig.editEndpoint;
  let request: Request | null = null;
  let transfer: Transfer | null = null;
  let requestAckTimer: number | undefined;
  const controls = new WeakMap<HTMLInputElement, HTMLSpanElement>();
  const dropDocuments = new WeakSet<Document>();

  function start(input: HTMLInputElement, kind: 'scan' | 'share' | 'edited') {
    const channel = window.MbgAssignmentAttachment;
    const view = input.ownerDocument.defaultView;
    if (!channel || !view || request?.current() || !input.isConnected || input.matches(':disabled')) return;
    const id = Array.from(crypto.getRandomValues(new Uint8Array(16)),
      byte => byte.toString(16).padStart(2, '0')).join('');
    request = {id, input, current: snapshotAttachment(input), edited: kind === 'edited'};
    window.clearTimeout(requestAckTimer);
    requestAckTimer = window.setTimeout(() => {
      if (request?.id === id) transfer = request = null;
    }, 5000);
    try { channel.postMessage(JSON.stringify({id, kind, accept: input.accept.slice(0, 1024)})); }
    catch (_) { transfer = request = null; }
  }

  function attach(view: Window) {
    try {
      const doc = view.document;
      if (__mbgConfig.drop && !dropDocuments.has(doc)) {
        dropDocuments.add(doc);
        // Dropping elsewhere on the page should never replace the form with a file.
        doc.addEventListener('dragover', event => {
          if (!isFileDrag(event) || event.defaultPrevented) return;
          event.preventDefault();
          event.dataTransfer!.dropEffect = 'none';
        });
        doc.addEventListener('drop', event => { if (isFileDrag(event)) event.preventDefault(); });
      }
      for (const input of Array.from(doc.querySelectorAll<HTMLInputElement>(attachmentInputSelector))) {
        if (!input.parentNode) continue;
        let group = controls.get(input);
        if (!group) {
          group = doc.createElement('span');
          group.appendChild(button('共有したファイルを添付', 'share'));
          group.appendChild(button('編集したファイルを添付', 'edited'));
          if (__mbgConfig.scan) group.appendChild(button('撮ってPDFにする', 'scan'));
          if (__mbgConfig.drop) {
            group.setAttribute('data-mbg-attachment-drop-group', '');
            group.style.display = 'block';
            group.appendChild(createAttachmentDropZone(input, !!__mbgConfig.linuxFileDrop));
            input.style.display = 'none';
          }
          controls.set(input, group);
        }
        group.querySelector<HTMLButtonElement>('[data-mbg-share-attachment]')!.hidden = !shared;
        const editedButton = group.querySelector<HTMLButtonElement>('[data-mbg-edited-attachment]')!;
        editedButton.hidden = !edited;
        editedButton.disabled = input.matches(':disabled');
        const scan = group.querySelector<HTMLButtonElement>('[data-mbg-scan-attachment]');
        if (scan) scan.hidden = !acceptsAttachment(input, '答案.pdf', 'application/pdf');
        const drop = group.querySelector<HTMLElement>('[data-mbg-attachment-drop]');
        if (drop) {
          const hidden = input.hidden || input.matches(':disabled');
          drop.hidden = hidden;
          drop.style.display = hidden ? 'none' : 'grid';
        }
        if (group.previousSibling !== input) input.after(group);
        function button(label: string, kind: 'scan' | 'share' | 'edited') {
          const element = injectedButton(doc, label);
          element.setAttribute('data-mbg-' + kind + '-attachment', '');
          element.style.margin = '4px 6px';
          element.addEventListener('click', event => { if (event.isTrusted) start(input, kind); });
          return element;
        }
      }
      for (let index = 0; index < view.frames.length; index++) attach(view.frames[index]);
    } catch (_) {}
  }

  window.__MBG_ASSIGNMENT_ATTACHMENT = {
    hasEdit: () => edited,
    editEndpoint: () => editEndpoint,
    setShared(available, hasEdit, endpoint) {
      editEndpoint = endpoint;
      shared = available;
      edited = !!hasEdit;
      attach(window);
    },
    pending(id) {
      if (request?.id !== id || !request.current()) return false;
      window.clearTimeout(requestAckTimer);
      return true;
    },
    begin(id, name, mime, size) {
      if (request?.id !== id || !request.current() || !Number.isSafeInteger(size) ||
          (request.edited && !request.input.multiple && request.input.files?.length) ||
          size < 1 || size > MAX_BYTES || !name || name.length > 250 ||
          /[\u0000-\u001f/\\]/.test(name) || !acceptsAttachment(request.input, name, mime)) return false;
      transfer = {name, mime, size, received: 0, parts: []};
      return true;
    },
    chunk(id, index, data) {
      if (!request || request.id !== id || !transfer || !request.current() ||
          index !== transfer.parts.length || data.length > Math.ceil(CHUNK_BYTES / 3) * 4) return false;
      const raw = atob(data);
      if (!raw.length || raw.length > CHUNK_BYTES || transfer.received + raw.length > transfer.size) return false;
      transfer.parts.push(Uint8Array.from(raw, character => character.charCodeAt(0)));
      transfer.received += raw.length;
      return true;
    },
    finish(id) {
      if (!request || request.id !== id || !transfer) return false;
      const target = request;
      const file = transfer;
      transfer = request = null;
      if (file.received !== file.size || !target.current()) return false;
      return setAssignmentAttachment(target.input, new File(file.parts, file.name, {type: file.mime}));
    },
    cancel(id) { if (request?.id === id) transfer = request = null; },
  };
  window.addEventListener('pagehide', () => {
    window.clearTimeout(requestAckTimer);
    transfer = request = null;
  });
  attach(window);
  watchPage(window, () => attach(window), {fallbackMs: 5000, legacyIntervalMs: 1000});
}
installAssignmentAttachment();
