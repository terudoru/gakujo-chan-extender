import {build} from 'esbuild';
import {readFile, readdir, writeFile} from 'node:fs/promises';
import {basename, resolve} from 'node:path';

const here = import.meta.dirname;
const root = resolve(here, '../..');
const modules = resolve(here, '../node_modules');
const assets = 'assets/preview';
const check = process.argv.includes('--check');

async function publish(path, bytes) {
  const file = resolve(root, path);
  if (check) {
    if (!(await readFile(file)).equals(Buffer.from(bytes))) {
      throw new Error(`Stale generated file: ${path}. Run npm --prefix web_scripts run build`);
    }
  } else {
    await writeFile(file, bytes);
  }
}

// Bundle all lazy imports locally. Adapt link and clipboard commands at build
// time and keep the viewer stateless in a sandbox without IndexedDB access.
const viewers = ['preview', 'embedpdf', 'text', 'formatted', 'image', 'office', 'media'];
const bundle = await build({
  absWorkingDir: here,
  entryPoints: viewers.map(name => name + '.ts'),
  external: viewers.map(name => './' + name + '.js'),
  metafile: true,
  outdir: resolve(root, assets),
  bundle: true, write: false, minify: true, format: 'esm', target: 'es2022',
  charset: 'utf8', legalComments: 'eof',
  // Escape line breaks in strings: PDF cross-reference records must keep
  // their trailing space even when an editor trims source lines.
  supported: {'template-literal': false},
  inject: ['./actions.ts'],
  define: {indexedDB: 'undefined'},
  banner: {js: '// Generated from web_scripts/preview with native link and clipboard integration.'},
});
for (const file of bundle.outputFiles) {
  const [code, ...notices] = file.text.split('/*! Bundled license information:');
  const comments = notices.map(text => '/*! Bundled license information:' + text.replace(/[ \t]+$/gm, ''));
  await publish(`${assets}/${basename(file.path)}`, code + comments.join(''));
}
const css = await readFile(resolve(modules, 'photoswipe/dist/photoswipe.css'), 'utf8');
await publish(`${assets}/photoswipe.css`, css.replace(/\r\n/g, '\n').replace(/[ \t]+$/gm, ''));
const crop = await readFile(resolve(modules, 'cropperjs/dist/cropper.min.css'), 'utf8');
await publish(`${assets}/cropper.css`, crop.replace(/\r\n/g, '\n').replace(/[ \t]+$/gm, ''));
for (const file of ['embedpdf-worker.js', 'encoder-worker.js', 'embedpdf.wasm']) {
  await publish(`${assets}/${file}`, await readFile(resolve(modules, '@embedpdf/viewer/dist', file)));
}

const notices = [
  '@embedpdf/viewer/LICENSE', '@embedpdf/engine-runtime/NOTICE.md',
  '@embedpdf/engine-runtime-wasm32/NOTICE.md', '@embedpdf/core-fonts/THIRD_PARTY_NOTICES',
  '@embedpdf/default-fallback-fonts/NOTICE.md', '@embedpdf/default-signature-fonts/NOTICE.md',
  ...['Allura', 'Caveat', 'GreatVibes'].map(font => `@embedpdf/default-signature-fonts/licenses/${font}-OFL.txt`),
  '@embedpdf/core-signature/dist/THIRD-PARTY-NOTICES.txt', 'preact/LICENSE', 'zod/LICENSE',
];
async function licenseEntry(name, paths) {
  const licenses = await Promise.all(paths.map(async path => {
    const text = await readFile(resolve(modules, path), 'utf8');
    return path + '\n\n' + text.replace(/\r\n/g, '\n').replace(/[ \t]+$/gm, '')
      // An 80-dash rule inside a license would split it into a nameless package.
      .replace(/^-{80}$/gm, '-'.repeat(79)).trim();
  }));
  return name + '\n\n' + licenses.join('\n\n');
}
// Use the same package separators as Flutter's LicenseRegistry.
const entries = await Promise.all([
  licenseEntry('EmbedPDF', notices),
  licenseEntry('PhotoSwipe', ['photoswipe/LICENSE']),
  licenseEntry('CodeMirror', [
    '@codemirror/view', '@codemirror/state', '@codemirror/search', '@codemirror/commands',
    '@lezer/common', '@marijn/find-cluster-break', 'crelt', 'style-mod', 'w3c-keyname',
  ].map(pkg => pkg + '/LICENSE')),
]);
const packages = new Set();
for (const [name, output] of Object.entries(bundle.metafile.outputs)) {
  if (!['media.js', 'office.js', 'image.js', 'formatted.js', 'formatted.css'].includes(basename(name))) continue;
  for (const path of Object.keys(output.inputs)) {
    const pkg = path.match(/^\.\.\/node_modules\/((?:@[^/]+\/)?[^/]+)/)?.[1];
    if (pkg && pkg !== 'photoswipe') packages.add(pkg);
  }
}
for (const pkg of [...packages].sort()) {
  // @nodable/entities omits https://github.com/nodable/val-parsers/blob/main/LICENSE
  // from its npm tarball. Use the same MIT terms with its own attribution.
  if (pkg === '@nodable/entities') {
    const mit = await readFile(resolve(modules, 'fast-xml-parser/LICENSE'), 'utf8');
    entries.push(pkg + '\n\nMIT License\n\nCopyright (c) 2026 Nodable\n\n' +
      mit.slice(mit.indexOf('Permission is hereby granted')).replace(/\r\n/g, '\n').trim());
    continue;
  }
  const files = (await readdir(resolve(modules, pkg))).filter(file => /^(?:license(?:-mit)?|notice)(?:\.(md|markdown|txt))?$/i.test(file));
  if (!files.length) throw Error('Missing license for ' + pkg);
  entries.push(await licenseEntry(pkg, files.sort().map(file => pkg + '/' + file)));
}
await publish(`${assets}/NOTICES`, entries.join('\n' + '-'.repeat(80) + '\n') + '\n');
