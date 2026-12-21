import {Compartment, EditorState} from '@codemirror/state';
import {Decoration, EditorView, keymap, MatchDecorator, showPanel, ViewPlugin} from '@codemirror/view';
import {closeSearchPanel, openSearchPanel, search, searchKeymap} from '@codemirror/search';
import {copy, httpLink, openLink} from './actions.js';
import {beginEdit, canShareOriginal, notify, preview, shareOriginal, signal} from './preview.js';

// Only decorate visible source lines. Navigation stays in the native app.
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
  const format = !note && document.title.match(/\.(csv|tsv|md)$/i)?.[1].toLowerCase();
  const output = document.createElement('section');
  output.className = 'markdown-body';
  output.tabIndex = 0;
  output.hidden = true;
  const label = format === 'md' ? 'プレビュー' : '表で表示';
  output.setAttribute('aria-label', label);
  let toggle: HTMLButtonElement | undefined;
  let styles: Promise<void> | undefined;
  let editing = false;
  let generation = 0;
  function source(view: EditorView) {
    generation++;
    if (toggle) {
      toggle.textContent = label;
      toggle.disabled = false;
    }
    output.hidden = true;
    output.replaceChildren();
    view.scrollDOM.style.removeProperty('display');
    view.requestMeasure();
    status.textContent = '';
  }
  async function switchView(view: EditorView) {
    if (!toggle || !format) return;
    if (!output.hidden) {
      source(view);
      view.focus();
      return;
    }
    const ticket = ++generation;
    toggle.disabled = true;
    status.textContent = '読み込み中…';
    try {
      styles ??= new Promise<void>((resolve, reject) => {
        const link = document.createElement('link');
        link.rel = 'stylesheet';
        link.href = 'formatted.css';
        link.onload = () => resolve();
        link.onerror = () => { styles = undefined; link.remove(); reject(); };
        document.head.append(link);
      });
      const [renderer] = await Promise.all([import('./formatted.js'), styles]);
      if (signal.aborted || ticket !== generation) return;
      output.replaceChildren(renderer.render(view.state.doc.toString(), format));
      closeSearchPanel(view);
      // CodeMirror's base theme sets display: flex !important on this node.
      view.scrollDOM.style.setProperty('display', 'none', 'important');
      output.hidden = false;
      output.scrollTo(0, 0);
      toggle.textContent = editing ? '編集に戻る' : '原文';
      status.textContent = '';
      output.focus({preventScroll: true});
    } catch (error) {
      if (ticket === generation) status.textContent = error instanceof RangeError ? error.message :
        format === 'md' ? 'プレビューを表示できません' : '表を表示できません。区切り文字と引用符を確認してください';
    } finally {
      if (ticket === generation) toggle.disabled = false;
    }
  }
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
        '@media (max-width: 600px)': {
          '.cm-panels bdi': {flexBasis: '100% !important'},
          '.cm-panels .cm-button': {padding: '4px 6px'},
        },
        '.cm-textfield': {maxWidth: '42vw'},
      }, {dark: matchMedia('(prefers-color-scheme: dark)').matches}),
      showPanel.of(view => {
        const dom = document.createElement('div');
        const filename = document.createElement('bdi');
        filename.textContent = filename.title = document.title;
        filename.style.cssText = 'flex:1;min-width:0;text-overflow:ellipsis;white-space:nowrap;overflow:hidden';
        const row = document.createElement('div');
        row.style.cssText = 'display:flex;align-items:center;flex-wrap:wrap;gap:4px;padding:6px';
        row.append(filename);
        function button(name: string, onClick: () => void) {
          const el = document.createElement('button');
          el.className = 'cm-button';
          el.textContent = name;
          el.onclick = onClick;
          row.append(el);
          return el;
        }
        if (format) toggle = button(label, () => void switchView(view));
        button('検索', () => {
          if (format) source(view);
          openSearchPanel(view);
        });
        button('縮小', () => preview.zoom?.(1 / 1.2));
        button('拡大', () => preview.zoom?.(1.2));
        const share = canShareOriginal() ? button('共有', shareOriginal) : null;
        if (!note && preview.destination) {
          const edit = button('編集', () => {
            editing = true;
            if (format) source(view);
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
  if (format) {
    editor.scrollDOM.after(output);
    editor.dom.addEventListener('keydown', event => {
      if (!output.hidden && (event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'f') {
        event.preventDefault();
        source(editor);
        openSearchPanel(editor);
      }
    }, {capture: true, signal});
  }
  const activate = (event: MouseEvent | KeyboardEvent) => {
    if (event instanceof KeyboardEvent && event.key !== 'Enter') return;
    const url = (event.target as HTMLElement).closest('a')?.dataset.url;
    if (url && !window.getSelection()?.toString()) {
      event.preventDefault();
      openLink(url);
    }
  };
  editor.dom.addEventListener('click', activate, {signal});
  editor.dom.addEventListener('keydown', activate, {signal});
  editor.dom.addEventListener('copy', event => {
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
    output.style.fontSize = size + 'px';
    editor.requestMeasure();
  };
  signal.addEventListener('abort', () => editor.destroy(), {once: true});
  notify('mbg-preview-loaded');
}
