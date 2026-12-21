import {Compartment, EditorState} from '@codemirror/state';
import {Decoration, EditorView, keymap, MatchDecorator, showPanel, ViewPlugin} from '@codemirror/view';
import {openSearchPanel, search, searchKeymap} from '@codemirror/search';
import {copy, httpLink, openLink} from './actions.js';
import {beginEdit, canShareOriginal, notify, preview, shareOriginal, signal} from './preview.js';

// Only decorate visible lines. Never render a document as HTML or follow links
// inside the privileged loopback page.
const urls = new MatchDecorator({
  regexp: /https?:\/\/[^\s<>"'、。，．！？；：）」』】〉》〕］｝…]+/gi,
  decorate(add, from, _to, match) {
    const url = match[0].replace(/[.,!?;:]+$/, '');
    if (httpLink(url)) add(from, from + url.length, Decoration.mark({
      tagName: 'a', attributes: {role: 'link', tabindex: '0', title: url, 'data-url': url},
    }));
  },
});
const links = ViewPlugin.define(view => ({
  marks: urls.createDeco(view),
  update(update) { this.marks = urls.updateDeco(update, this.marks); },
}), {decorations: plugin => plugin.marks});

export function show(text: string, note: string, bom: boolean) {
  signal.throwIfAborted();
  const status = document.createElement('div');
  const mode = new Compartment();
  status.setAttribute('role', 'status');
  const editor = new EditorView({
    doc: text, parent: document.body,
    extensions: [
      mode.of([EditorState.readOnly.of(true), EditorView.editable.of(false), links]),
      EditorView.contentAttributes.of({tabindex: '0', 'aria-label': document.title}),
      EditorView.lineWrapping, search({top: true}), keymap.of(searchKeymap),
      EditorState.phrases.of({
        Find: '検索', next: '次へ', previous: '前へ', all: 'すべて',
        'match case': '大文字と小文字を区別', regexp: '正規表現', 'by word': '単語単位', close: '検索を閉じる',
      }),
      EditorView.theme({
        '&': {height: 'calc(100dvh - var(--bar))', fontSize: '16px', background: 'Canvas', color: 'CanvasText'},
        '.cm-scroller': {overflow: 'auto'},
        '.cm-content': {padding: '12px', fontFamily: 'system-ui, sans-serif'},
        'a[data-url]': {color: 'LinkText', cursor: 'pointer', textDecoration: 'underline'},
        '.cm-panels': {font: '14px system-ui', maxHeight: '45vh', overflow: 'auto'},
        '.cm-button, .cm-textfield': {minHeight: '32px', fontSize: '14px'},
        '.cm-textfield': {maxWidth: '42vw'},
      }, {dark: matchMedia('(prefers-color-scheme: dark)').matches}),
      showPanel.of(view => {
        const dom = document.createElement('div');
        const label = document.createElement('bdi');
        label.textContent = label.title = document.title;
        label.style.cssText = 'flex:1;min-width:0;text-overflow:ellipsis;white-space:nowrap;overflow:hidden';
        const row = document.createElement('div');
        row.style.cssText = 'display:flex;align-items:center;flex-wrap:wrap;gap:4px;padding:6px';
        row.append(label);
        function button(name: string, onClick: () => void) {
          const el = document.createElement('button');
          el.className = 'cm-button';
          el.textContent = name;
          el.onclick = onClick;
          row.append(el);
          return el;
        }
        button('検索', () => openSearchPanel(view));
        button('縮小', () => preview.zoom?.(1 / 1.2));
        button('拡大', () => preview.zoom?.(1.2));
        const share = canShareOriginal() ? button('共有', shareOriginal) : null;
        if (!note && preview.destination) {
          const edit = button('編集', () => {
            edit.remove();
            share?.remove();
            close.remove();
            view.dispatch({effects: mode.reconfigure([])});
            beginEdit(async () => new Blob([
              bom ? '\uFEFF' : '',
              view.state.doc.sliceString(0, undefined, text.includes('\r\n') ? '\r\n' : '\n'),
            ], {type: 'text/plain;charset=utf-8'}), 'UTF-8で保存します');
            view.focus();
          });
        }
        const close = button('閉じる', () => notify('mbg-preview-close'));
        dom.append(row, status);
        if (note) {
          const hint = document.createElement('div');
          hint.textContent = note;
          hint.style.cssText = 'padding:0 8px 6px;overflow-wrap:anywhere;font-size:13px';
          dom.append(hint);
        }
        return {dom, top: true};
      }),
    ],
  });
  const activate = (event: MouseEvent | KeyboardEvent) => {
    if (event instanceof KeyboardEvent && event.key !== 'Enter') return;
    const url = (event.target as HTMLElement).closest('a')?.dataset.url;
    if (url && !window.getSelection()?.toString()) {
      event.preventDefault();
      openLink(url);
    }
  };
  editor.contentDOM.addEventListener('click', activate, {signal});
  editor.contentDOM.addEventListener('keydown', activate, {signal});
  editor.contentDOM.addEventListener('copy', event => {
    const selected = window.getSelection()?.toString();
    if (selected) {
      event.preventDefault();
      void copy(selected).catch(() => {});
    }
  }, {capture: true, signal});
  let size = 16;
  preview.zoom = factor => {
    size = Math.max(8, Math.min(96, size * factor));
    editor.dom.style.fontSize = size + 'px';
    editor.requestMeasure();
  };
  signal.addEventListener('abort', () => editor.destroy(), {once: true});
  notify('mbg-preview-loaded');
}
