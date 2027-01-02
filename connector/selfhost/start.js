import { mkdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { once } from 'node:events';
import { openStorage } from './storage.js';
import { createConnector, publicOrigin } from './server.js';

async function main() {
  process.umask(0o077);
  const origin = publicOrigin(process.env.MBG_CONNECTOR_ORIGIN);
  const host = process.env.MBG_BIND ?? '127.0.0.1';
  const port = Number(process.env.PORT ?? 8787);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error();
  const directory = resolve(process.env.MBG_DATA_DIR ?? 'data');
  mkdirSync(directory, { recursive: true, mode: 0o700 });
  const storage = openStorage(resolve(directory, 'connector.sqlite'), origin);
  const { server, cleanup } = createConnector(origin, storage, process.env.MBG_ADMIN_TOKEN, process.env);
  try {
    await cleanup();
    server.listen(port, host);
    await once(server, 'listening');
  } catch (error) {
    storage.close();
    throw error;
  }
  console.log('Connector listening behind HTTPS proxy on port', port);
  let pending;
  const timer = setInterval(() => {
    pending ??= cleanup()
      .catch(() => console.error('Cleanup failed, will retry'))
      .finally(() => { pending = undefined; });
  }, 3600_000);
  function stop() {
    clearInterval(timer);
    server.close(async () => {
      await pending;
      storage.close();
    });
  }
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
}

main().catch(() => {
  console.error('Startup failed. Check origin, admin token, Google client configuration, database, directory permissions and port.');
  process.exitCode = 1;
});
