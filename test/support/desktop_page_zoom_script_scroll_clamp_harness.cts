const vm: any = require('node:vm');
const win: any = {frames: [], innerWidth: 900, innerHeight: 700,
  scrollX: 0, scrollY: 3200, __MBG_PAGE_EFFECTIVE_ZOOM: 1.4,
  addEventListener() {}, clearTimeout() {}, setTimeout() {},
  scrollTo(x,y) { this.scrollX=x; this.scrollY=y; }};
if (process.argv[3] === 'first') delete win.__MBG_PAGE_EFFECTIVE_ZOOM;
if (process.argv[3] === 'fresh') {
  delete win.__MBG_PAGE_EFFECTIVE_ZOOM;
  win.scrollY = 0;
}
const style: any = new Proxy({}, {set(target,key,value) {
  if (key === 'transform' && value === 'none') win.scrollY=Math.min(win.scrollY,2900);
  target[key]=value; return true;
}});
win.document = {addEventListener() {}, body:{style,scrollWidth:900,offsetWidth:900,scrollHeight:3600,offsetHeight:3600},
  documentElement:{style:{},clientWidth:900,scrollWidth:900,offsetWidth:900,scrollHeight:3600,offsetHeight:3600}};
vm.runInNewContext(process.argv[2], {window:win});
if (process.argv[3] === 'zoom') {
  const restored = style.transform;
  win.__MBG_SET_PAGE_ZOOM(99);
  process.stdout.write(JSON.stringify([restored, style.transform]));
} else {
  process.stdout.write(JSON.stringify(win.scrollY));
}

