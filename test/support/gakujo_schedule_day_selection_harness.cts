const assert = require('node:assert/strict');
const vm = require('node:vm');

for (const attribute of ['onclick', 'href']) {
  const clicks: string[] = [];
  function link(date: string) {
    return {
      innerText: '2',
      getAttribute(name: string) {
        if (name !== attribute) return null;
        const handler = `MySchListReload('${date}')`;
        return attribute === 'href' ? `javascript:${handler}` : handler;
      },
      click() { clicks.push(date); },
    };
  }
  const document = {
    body: { innerText: '2026年7月' },
    querySelectorAll() { return [link('2026/08/02'), link('2026/07/02')]; },
  };

  const result = JSON.parse(vm.runInNewContext(process.argv[2], {
    window: { document, frames: [] },
  }));
  assert.deepEqual(clicks, ['2026/07/02']);
  assert.deepEqual(result, { status: 'clicked', label: '2', date: '2026/07/02' });
}
