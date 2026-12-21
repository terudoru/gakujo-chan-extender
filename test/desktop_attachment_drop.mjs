import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';

class Element {
  constructor(tag, doc) {
    this.tagName = tag;
    this.ownerDocument = doc;
    this.listeners = {};
    this.attributes = new Set();
    this.children = [];
    this.style = {};
    this.isConnected = true;
    this.type = tag;
    this.files = [];
    this.accept = '';
  }
  setAttribute(name) { this.attributes.add(name); }
  addEventListener(name, callback) { (this.listeners[name] ||= []).push(callback); }
  querySelector(selector) {
    return this.children.find(child => child.attributes.has(selector.slice(1, -1))) ?? null;
  }
  prepend(child) { this.children.unshift(child); }
  click() { this.clicks = (this.clicks || 0) + 1; }
  append(...children) { children.forEach(child => this.appendChild(child)); }
  appendChild(child) { child.parentNode = this; this.children.push(child); return child; }
  after(child) {
    const index = this.parentNode.children.indexOf(this);
    child.parentNode = this.parentNode;
    child.previousSibling = this;
    this.parentNode.children.splice(index + 1, 0, child);
  }
  matches(selector) { return selector === ':disabled' && this.disabled; }
  dispatchEvent(event) { for (const fn of this.listeners[event.type] || []) fn(event); }
}
class Transfer {
  files = [];
  items = {add: file => this.files.push(file)};
}
const doc = {
  documentElement: {},
  createElement: tag => new Element(tag, doc),
  createElementNS: (_, tag) => new Element(tag, doc),
  addEventListener(...args) { root.addEventListener(...args); },
  querySelectorAll: selector => selector === 'input[type="file"]:not([data-mbg-drop-receiver])' ? [single, multi] : [],
};
const root = new Element('body', doc);
const single = root.appendChild(doc.createElement('file'));
const multi = root.appendChild(doc.createElement('file'));
const capture = new Map();
multi.multiple = true;
single.accept = multi.accept = '.pdf';
const view = {
  document: doc, frames: [], DataTransfer: Transfer,
  Event: class { constructor(type) { this.type = type; } },
  setInterval() { return 1; },
  addEventListener(type, listener, useCapture) {
    if (!useCapture) return;
    if (!capture.has(type)) capture.set(type, new Set());
    capture.get(type).add(listener);
  },
};
doc.defaultView = view;
vm.runInNewContext(await readFile(process.argv[2], 'utf8'), {
  window: view, document: doc, File, atob, crypto,
});
const zones = root.children.filter(child => child.tagName === 'span').map(span =>
  span.querySelector('[data-mbg-attachment-drop]'));
assert.equal(zones.filter(Boolean).length, 2);
const linux = process.argv[3] === 'linux';
const receivers = zones.map(zone => zone.querySelector('[data-mbg-drop-receiver]'));
assert.equal(receivers.filter(Boolean).length, linux ? 2 : 0);
const files = ['1.pdf', '2.pdf'].map(name => new File(['payload'], name, {type:'application/pdf'}));
const other = new File(['x'], 'wrong.png', {type:'image/png'});
let events = [];
single.addEventListener('input', () => events.push('input'));
single.addEventListener('change', () => events.push('change'));
multi.addEventListener('change', () => events.push('multi'));

function drag(target, type, draggedFiles, types = ['Files'], items = []) {
  const event = {
    type, dataTransfer: {types, files: draggedFiles, items}, defaultPrevented: false,
    preventDefault() { this.defaultPrevented = true; },
    stopPropagation() {},
  };
  target.dispatchEvent(event);
  return event;
}

zones[0].dispatchEvent({type:'click'});
assert.equal(single.clicks, 1);
for (const key of ['Enter', ' ']) zones[0].dispatchEvent({type:'keydown', key, preventDefault() {}});
assert.equal(single.clicks, 3);
assert.equal(single.style.display, 'none');

assert.equal(drag(zones[0], 'dragover', []).dataTransfer.dropEffect, 'copy');
assert.equal(drag(zones[0], 'drop', files).defaultPrevented, true);
assert.deepEqual(single.files, []);
assert.match(zones[0].children[1].textContent, /1つ/);
assert.equal(drag(zones[0], 'drop', [files[0]]).defaultPrevented, true);
assert.deepEqual(Array.from(single.files), [files[0]]);
assert.deepEqual(events, ['input', 'change']);
assert.equal(await single.files[0].text(), 'payload');

assert.equal(drag(zones[0], 'drop', [other]).defaultPrevented, true);
assert.deepEqual(Array.from(single.files), [files[0]]);
assert.match(zones[0].children[1].textContent, /形式/);
assert.equal(drag(zones[0], 'drop', [], ['text/uri-list']).defaultPrevented, false);
assert.equal(drag(root, 'drop', [files[1]]).defaultPrevented, true);
assert.deepEqual(Array.from(single.files), [files[0]]);
assert.deepEqual(events, ['input', 'change']);

drag(zones[1], 'drop', [files[0]]);
drag(zones[1], 'drop', [files[1]]);
assert.deepEqual(Array.from(multi.files), files);
drag(zones[1], 'drop', files, ['Files'], [{webkitGetAsEntry: () => ({isDirectory:true})}]);
assert.deepEqual(Array.from(multi.files), files);
single.disabled = true;
assert.equal(drag(zones[0], 'dragover', []).dataTransfer.dropEffect, 'none');
drag(zones[0], 'drop', [files[1]]);
assert.deepEqual(Array.from(single.files), [files[0]]);
view.__MBG_ASSIGNMENT_ATTACHMENT.setShared(true);
assert.equal(root.children.length, 4, 're-injection does not duplicate targets');
assert.equal(zones[0].hidden, true);
assert.deepEqual(events, ['input', 'change', 'multi', 'multi']);

if (linux) {
  const [receiver, many] = receivers;
  assert.equal(receiver.multiple, true);
  assert.equal(receiver.tabIndex, -1);
  assert.equal(receiver.attributes.has('form'), true);
  assert.equal(receiver.name, undefined);
  assert.equal(receiver.accept, '');
  function emit(target, type) {
    let stopped = false;
    assert.equal(capture.get(type).size, 1);
    for (const fn of capture.get(type)) {
      fn({type, target, stopImmediatePropagation() { stopped = true; }});
    }
    return stopped;
  }
  function nativeDrop(target, batch) {
    target.files = batch;
    target.value = 'selected';
    assert.equal(emit(target, 'input'), true);
    assert.equal(emit(target, 'change'), true);
    assert.equal(target.value, '');
  }
  assert.equal(emit(single, 'change'), false);
  assert.equal(emit(single, 'input'), false);
  nativeDrop(receiver, [files[1]]);
  assert.equal(single.files[0], files[0], 'disabled field');
  single.disabled = false;
  view.__MBG_ASSIGNMENT_ATTACHMENT.setShared(true);
  nativeDrop(receiver, files);
  assert.match(zones[0].children[1].textContent, /1つ/);
  nativeDrop(receiver, [other]);
  assert.match(zones[0].children[1].textContent, /形式/);
  nativeDrop(receiver, [new File([], 'empty.pdf')]);
  assert.match(zones[0].children[1].textContent, /空のファイル/);
  nativeDrop(many, [files[1], new File([], 'directory')]);
  assert.deepEqual(Array.from(multi.files), files);
  assert.equal(single.files[0], files[0]);
  assert.equal(events.length, 4);
  nativeDrop(receiver, [files[1]]);
  assert.equal(single.files[0], files[1]);
  nativeDrop(many, [files[0]]);
  assert.deepEqual(Array.from(multi.files), [...files, files[0]]);
  assert.deepEqual(events.slice(4), ['input', 'change', 'multi']);
  receiver.isConnected = false;
  nativeDrop(receiver, [files[0]]);
  assert.equal(single.files[0], files[1]);
}

const api = view.__MBG_ASSIGNMENT_ATTACHMENT;
const edit = zones[0].parentNode.querySelector('[data-mbg-edited-attachment]');
assert.equal(edit.hidden, true);
let request;
view.setTimeout = () => 1;
view.clearTimeout = () => {};
view.MbgAssignmentAttachment = {postMessage(message) { request = JSON.parse(message); }};
single.disabled = false;
api.setShared(false, true);
assert.equal(edit.hidden, false);
edit.dispatchEvent({type: 'click', isTrusted: false});
assert.equal(request, undefined);
edit.dispatchEvent({type: 'click', isTrusted: true});
assert.equal(request.kind, 'edited');
assert.equal(api.pending(request.id), true);
assert.equal(api.begin(request.id, '答案.pdf', 'application/pdf', 3), false);
api.cancel(request.id);
single.files = [];
const field = {name: 'assignment', value: 'one'};
single.form = {querySelectorAll: () => [field]};
function transfer() {
  edit.dispatchEvent({type: 'click', isTrusted: true});
  assert.equal(api.pending(request.id), true);
  assert.equal(api.begin(request.id, '答案.pdf', 'application/pdf', 3), true);
  assert.equal(api.chunk(request.id, 0, btoa('pdf')), true);
}
transfer();
field.value = 'two';
assert.equal(api.finish(request.id), false);
assert.deepEqual(single.files, []);
for (const [element, key, value] of [
  [single.form, 'action', '/different-assignment'], [single.form, 'method', 'post'],
  [single, 'name', 'other-upload'], [single, 'multiple', true],
]) {
  const original = element[key];
  transfer();
  element[key] = value;
  assert.equal(api.finish(request.id), false, key);
  assert.deepEqual(single.files, []);
  element[key] = original;
}
transfer();
assert.equal(api.finish(request.id), true);
assert.equal(single.files[0].name, '答案.pdf');
assert.equal(await single.files[0].text(), 'pdf');
assert.equal(api.finish(request.id), false);
assert.deepEqual(events.slice(-2), ['input', 'change']);
