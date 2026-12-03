const assert = require('node:assert/strict');
const vm = require('node:vm');

for (const attribute of process.argv[3] === 'day-only' ? [] : ['onclick', 'href']) {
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

if (process.argv[3] === 'day-only') {
  const targetLabel = process.argv[4] ?? '5 (3件)';
  for (const day of ['5', '05', "'05'", '"05"']) {
    const clicks: string[] = [];
    function link(label: string, handler: string) {
      return {
        innerText: label,
        getAttribute(name: string) { return name === 'onclick' ? handler : null; },
        click() { clicks.push(label); },
      };
    }
    const document = {
      body: { innerText: '2026年7月' },
      querySelectorAll() {
        return [
          link('15 (5件)', 'MySchListReload(5)'),
          link('5 (1件)', 'MySchListReload(15)'),
          link('5 (2件)', "MySchListReload('2026/08/05')"),
          link('5 (4件)', `MySchListReload('05")`),
          link('7月15日 (3件)', 'MySchListReload(5)'),
          link(targetLabel, `MySchListReload(${day})`),
        ];
      },
    };
    const result = JSON.parse(vm.runInNewContext(process.argv[2], {
      window: { document, frames: [] },
    }));
    assert.deepEqual(clicks, [targetLabel]);
    assert.deepEqual(result, { status: 'clicked', label: targetLabel, date: '2026/07/05' });
  }
}
