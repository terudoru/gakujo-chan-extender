import { mkdir, copyFile } from 'node:fs/promises';
import { join } from 'node:path';
import { getWorkerBundleDir, writeRootConfig, writeWorkerConfig } from '@cloudflare/build-output-utils';
import { googleEnabled } from './src/google-config.js';

// Both Google bindings are runtime secrets. Never serialize them in the bundle.
googleEnabled(process.env);

const root = process.cwd();
const { MBG_CONNECTOR_ORIGIN: origin, MBG_D1_ID: db, MBG_KV_ID: kv } = process.env;
if (!/^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(origin) || !db || !kv) {
  throw new Error('Set MBG_CONNECTOR_ORIGIN, MBG_D1_ID and MBG_KV_ID before packaging.');
}
const directory = getWorkerBundleDir(root);
await mkdir(directory, { recursive: true });
await copyFile('dist/worker.js', join(directory, 'worker.js'));
await writeWorkerConfig({
  root,
  config: {
    name: 'mbg-connector',
    compatibilityDate: '2026-12-17',
    compatibilityFlags: ['nodejs_compat', 'global_fetch_strictly_public'],
    previewUrls: false,
    ...(!origin.endsWith('.workers.dev') && { domains: [new URL(origin).hostname] }),
    observability: { enabled: true, headSamplingRate: 1, redactQueryString: true, logs: { invocationLogs: false } },
    env: {
      ORIGIN: { type: 'text', value: origin },
      OAUTH_KV: { type: 'kv', id: kv },
      DB: { type: 'd1', id: db },
      LIMIT: { type: 'rate-limit', namespace: '94001', simple: { limit: 30, period: 60 } },
      IP_LIMIT: { type: 'rate-limit', namespace: '94002', simple: { limit: 300, period: 60 } },
      BURST_LIMIT: { type: 'rate-limit', namespace: '94003', simple: { limit: 120, period: 60 } },
    },
    triggers: [{ type: 'scheduled', schedule: '15 * * * *' }],
  },
  manifest: { type: 'complete', mainModule: 'worker.js', modules: { 'worker.js': { type: 'esm' } } },
});
await writeRootConfig({ root, buildContext: { isPreview: false } });
