const vm: any = require('node:vm');
const {scripts, scenario, url}: any = JSON.parse(require('node:fs').readFileSync(process.argv[2], 'utf8'));
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
class Element {
  [key: string]: any;
  constructor(tagName) {
    this.tagName = tagName;
    this.children = [];
    this.style = {};
    this.listeners = {};
    this.attributes = {};
    this.parentNode = null;
    this.text = '';
  }
  set textContent(value) {
    for (const child of this.children) child.parentNode = null;
    this.children = [];
    this.text = value;
  }
  get textContent() {
    return this.text + this.children.map(child => child.textContent).join('');
  }
  appendChild(child) {
    child.parentNode = this;
    this.children.push(child);
    return child;
  }
  remove() {
    if (!this.parentNode) return;
    const siblings = this.parentNode.children;
    siblings.splice(siblings.indexOf(this), 1);
    this.parentNode = null;
  }
  setAttribute(name, value) { this.attributes[name] = value; }
  hasAttribute(name) { return Object.hasOwn(this.attributes, name); }
  getAttribute(name) { return this.attributes[name] ?? null; }
  getClientRects() { return this.hidden ? [] : [{}]; }
  matches(selector) { return selector === ':disabled' && !!this.disabled; }
  closest(selector) {
    if (selector !== '[id^="mbg-"],[class*="mbg-"]') throw new Error(selector);
    for (let node = this; node; node = node.parentNode) {
      if (node.id?.startsWith('mbg-') || node.className?.includes('mbg-')) return node;
    }
    return null;
  }
  addEventListener(name, callback) {
    (this.listeners[name] ||= []).push(callback);
  }
  click() {
    for (const callback of this.listeners.click || []) callback();
  }
}
function descendants(element?: any) {
  return element.children.flatMap(child => [child, ...descendants(child)]);
}
function createDocument() {
  const body: any = new Element('body');
  return {
    body,
    createElement: tagName => new Element(tagName),
    createElementNS: (_, tagName) => new Element(tagName),
    addEventListener: (name, callback) => body.addEventListener(name, callback),
    contains: element => descendants(body).includes(element),
    querySelectorAll: selector => descendants(body).filter(element =>
      selector.split(', ').some(part => part === '[contenteditable]'
        ? element.hasAttribute('contenteditable') : element.tagName === part)),
    getElementById: id => descendants(body).find(element => element.id === id) || null
  };
}
const doc: any = createDocument();
const openCalls: any = [], listeners: any = [];
const originalResult: any = {originalPopup: true};
let receivedArgs, receivedThis;
function originalOpen(name?: any) {
  return function(...args) {
    receivedArgs = args;
    receivedThis = this;
    openCalls.push({window: name, args});
    return originalResult;
  };
}
function createFrameWindow() {
  return {document: createDocument(), open: originalOpen('frame'),
    alert: () => { throw new Error('Unexpected frame alert'); },
    location: {href: origin + '/campusweb/campussquare.do?_flowId=flow'}};
}
const frameDocument: any = createDocument();
let frameWindow: any = createFrameWindow();
let denyFrame = scenario === 'frameDenied';
const frame: any = {
  get contentWindow() { return frameWindow; },
  addEventListener(name, callback) {
    if (name !== 'load') throw new Error('Unexpected event: ' + name);
    listeners.push(callback);
  }
};
Object.defineProperty(frameWindow, 'document', {
  configurable: true,
  get() {
    if (denyFrame) throw new Error('Access denied');
    return frameDocument;
  }
});
const getElementById = doc.getElementById;
doc.getElementById = id => id === 'main-frame-if' && scenario !== 'noFrame'
  ? frame : getElementById(id);
const querySelectorAll = doc.querySelectorAll;
doc.querySelectorAll = selector => selector === 'iframe, frame' && scenario !== 'noFrame'
  ? [...querySelectorAll(selector), frame] : querySelectorAll(selector);
const alerts: any = [];
const originalAlert = function(...args) { alerts.push({args, sameReceiver: this === context}); };
const messages: string[] = [];
const intervals = new Map<number, () => void>();
let nextInterval = 0;
const context: any = {document: doc, open: originalOpen('top'), alert: originalAlert,
  URL, location: {href: origin + '/campusweb/campusportal.do?page=main'},
  setInterval(callback, ms) {
    if (ms !== 2000) throw new Error('Unexpected interval: ' + ms);
    const id = ++nextInterval;
    intervals.set(id, callback);
    return id;
  },
  clearInterval(id) { intervals.delete(id); }
};
if (scenario !== 'missingChannel') {
  context.MbgSessionExpired = scenario === 'missingPostMessage' ? {}
    : {postMessage: message => messages.push(message)};
}
function tick() {
  for (const callback of Array.from(intervals.values())) callback();
}
if (scenario === 'iframeBlank' || scenario === 'iframeInvalidBase') {
  frameWindow.location.href = 'about:blank';
}
if (scenario === 'iframeInvalidBase') context.location.href = 'about:blank';
context.window = context;
context.top = context.parent = context;
vm.createContext(context);
let extendCalls = 0, extendThisIsWindow = false, extendThisIsFrame = false;
context.recordExtend = function(receiver) {
  extendCalls += 1;
  extendThisIsWindow = receiver === vm.runInContext('window', context);
  extendThisIsFrame = receiver === frameWindow;
};
if (scenario !== 'extendMissing' && scenario !== 'iframeOwnExtend') {
  vm.runInContext(scenario === 'extendNotFunction'
    ? 'window.extendSession = true;'
    : 'window.extendSession = function() { recordExtend(this); };', context);
}
if (scenario.startsWith('iframeOwnExtend')) {
  frameWindow.extendSession = function() { context.recordExtend(this); };
}
let topWrapper, frameWrapper;
for (const script of scripts) {
  vm.runInContext(script, context);
  if (!topWrapper) {
    topWrapper = context.open;
    frameWrapper = frameWindow.open;
  }
}
const sameTopWrapper = context.open === topWrapper;
const sameFrameWrapper = frameWindow.open === frameWrapper;
if (scenario === 'iframeReload') {
  frameWindow = createFrameWindow();
  for (const listener of listeners) listener();
}
if (scenario === 'frameDeniedOnLoad') {
  denyFrame = true;
  for (const listener of listeners) listener();
}
const warningUrl = '/campusweb/theme/default/TimeoutAlert.html';
const expiredUrl = '/campusweb/theme/default/Timeout.html';
const passthrough = scenario === 'passthrough' || scenario === 'iframePassthrough';
const target = scenario.startsWith('iframe') ? frameWindow : context;
let dirtyControl: any;
if (['dirtyTop', 'clearedTop', 'iframeDirty', 'manualDirty', 'selectedFile', 'injectedInput'].includes(scenario)) {
  dirtyControl = new Element(scenario === 'selectedFile' || scenario === 'injectedInput'
    ? 'input' : 'textarea');
  dirtyControl.type = scenario === 'selectedFile' ? 'file'
    : scenario === 'injectedInput' ? 'text' : 'textarea';
  dirtyControl.defaultValue = scenario === 'clearedTop' ? 'Saved answer' : '';
  dirtyControl.value = scenario === 'clearedTop' ? '' : 'User input';
  if (scenario === 'selectedFile') dirtyControl.files = [{}];
  if (scenario === 'injectedInput') dirtyControl.id = 'mbg-injected';
  (scenario === 'iframeDirty' ? frameDocument : doc).body.appendChild(dirtyControl);
}
const args: any = [url ?? (passthrough ? '/campusweb/report.do'
  : scenario === 'closeExpired' || scenario === 'expiredThenWarning' ? expiredUrl : warningUrl),
  'report-window', 'width=750,height=240', true];
if (scenario === 'timeoutAlertDialog') context.alert('タイムアウトしました。');
if (scenario === 'iframeTimeoutAlertDialog') frameWindow.alert('タイムアウトしました。');
if (scenario === 'otherAlertDialog') context.alert('保存しました。');
const bannerAfterAlert = !!doc.getElementById('mbg-timeout-banner');
const result: any = target.open(...args);
const messagesImmediately = [...messages];
const bannerBeforeClose = !!doc.getElementById('mbg-timeout-banner');
let stub = null;
if (!passthrough && result !== originalResult) {
  const closedBefore = result.closed;
  const focusResult: any = result.focus();
  const blurResult: any = result.blur();
  if (scenario === 'popupClose' || scenario === 'iframePopupClose') {
    result.close();
    result.close();
  }
  stub = {closedBefore, closedAfter: result.closed,
    focusResult: focusResult ?? null, blurResult: blurResult ?? null,
    document: result.document, location: result.location};
}
const firstBanner: any = doc.getElementById('mbg-timeout-banner');
if (scenario === 'warningThenExpired') context.open(expiredUrl);
if (scenario === 'staleClose') {
  context.open(expiredUrl);
  result.close();
}
if (scenario === 'expiredThenWarning') context.open(warningUrl);
if (scenario === 'expiredThenExpired') context.open(expiredUrl);
if (scenario === 'detachedThenExpired') {
  firstBanner.remove();
  context.open(expiredUrl);
  result.close();
}
if (scenario === 'detachedExpired') firstBanner.remove();
if (['extend', 'extendMissing', 'extendNotFunction', 'iframeExtend'].includes(scenario) ||
    scenario.startsWith('iframeOwnExtend')) {
  firstBanner.children.find(child => child.textContent === '延長する').click();
}
if (scenario === 'closeWarning' || scenario === 'closeExpired') {
  firstBanner.children.find(child => child.attributes['aria-label'] === '閉じる').click();
}
if (scenario === 'manualDirty' || scenario === 'missingChannel' || scenario === 'missingPostMessage') {
  firstBanner.children.find(child => child.textContent === 'ログインし直す').click();
}
tick();
const messagesAfterTick = [...messages];
if (scenario === 'dirtyTop' || scenario === 'clearedTop' || scenario === 'iframeDirty') {
  dirtyControl.value = dirtyControl.defaultValue;
  tick();
}
const banner: any = doc.getElementById('mbg-timeout-banner');
process.stdout.write(JSON.stringify({
  openCalls, stub, extendCalls, extendThisIsWindow, extendThisIsFrame, bannerBeforeClose,
  messagesImmediately, messagesAfterTick, messages, intervalCount: intervals.size,
  bannerCount: descendants(doc.body).filter(element => element.id === 'mbg-timeout-banner').length,
  frameBannerCount: scenario === 'frameDenied' || scenario === 'frameDeniedOnLoad' ? null
    : descendants(frameWindow.document.body).filter(element => element.id === 'mbg-timeout-banner').length,
  message: banner ? banner.children[0].textContent : null,
  buttons: banner ? banner.children.filter(child => child.tagName === 'button')
    .map(child => child.attributes['aria-label'] || child.textContent) : [],
  sameBanner: banner === firstBanner,
  sameTopWrapper, sameFrameWrapper, listenerCount: listeners.length,
  loginObserverCount: doc.body.listeners.submit?.length ?? 0,
  sameReturnValue: result === originalResult,
  sameArguments: !!receivedArgs && receivedArgs.length === args.length && receivedArgs.every((arg, i) => arg === args[i]),
  sameReceiver: receivedThis === target,
  alerts, bannerAfterAlert
}));

