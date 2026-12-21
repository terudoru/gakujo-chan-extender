import MarkdownIt from 'markdown-it';
import Papa from 'papaparse';
import 'github-markdown-css/github-markdown.css';
import './formatted.css';
import {httpLink} from './actions.js';

// Parsing is strictly one-way. The source in CodeMirror remains authoritative
// for edits, sharing, search and reattachment, including a CSV's exact quoting.
function table(source: string, delimiter: string) {
  const grid = document.createElement('table');
  const body = grid.createTBody();
  let rows = 0, cells = 0;
  const tooLarge = () => { throw new RangeError('表が大きすぎます。原文で確認してください'); };
  // Bound even the first row before the parser can allocate millions of fields.
  let separators = 0;
  for (const char of source) if (char === delimiter && ++separators > 100000) tooLarge();
  Papa.parse<string[]>(source.replace(/(?:\r\n|\r|\n)$/, ''), {
    delimiter, fastMode: false, dynamicTyping: false,
    step(result) {
      if (result.errors.length) throw new Error('引用符の閉じ方を確認してください');
      if (++rows > 10000 || result.data.length > 512 || (cells += result.data.length) > 100000) tooLarge();
      const row = body.insertRow();
      for (const value of result.data) row.insertCell().textContent = value;
    },
  });
  grid.className = 'delimited';
  return grid;
}

function markdown(source: string) {
  const tooLarge = () => { throw new RangeError('文書が大きすぎます。原文で確認してください'); };
  if (source.length > 512 * 1024) tooLarge();
  const md = new MarkdownIt({html: false, linkify: true});
  // Never request an image or navigate from the loopback viewer. Route only
  // explicit HTTP(S) links through the same native action as the source view.
  md.validateLink = url => httpLink(url) !== null;
  md.renderer.rules.link_open = (tokens, index) => {
    const url = httpLink(String(tokens[index].attrGet('href') ?? ''));
    return url ? '<a role="link" tabindex="0" data-url="' + md.utils.escapeHtml(url) + '">' : '<a>';
  };
  md.renderer.rules.image = (tokens, index) =>
    '<span class="image-alt">画像：' + md.utils.escapeHtml(tokens[index].content || '説明なし') + '</span>';
  const article = document.createElement('article');
  const tokens = md.parse(source, {});
  let count = tokens.length;
  for (const token of tokens) {
    count += token.children?.length ?? 0;
    if (count > 100000) tooLarge();
  }
  article.innerHTML = md.renderer.render(tokens, md.options, {});
  return article;
}

export function render(source: string, format: string) {
  return format === 'md' ? markdown(source) : table(source, format === 'tsv' ? '\t' : ',');
}
