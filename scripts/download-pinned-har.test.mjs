import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { downloadPinnedHar } from './lib/download-pinned-har.mjs';

const source = 'https://registry.example/locked.har';
const cdn = 'https://cdn.example/locked.har?signature=private';
const redirect = (location = cdn) => new Response(null, { status: 302, headers: { location } });
const ok = () => new Response('locked bytes', { status: 200 });

function fixture(responses) {
  const calls = [];
  const waits = [];
  const warnings = [];
  const fetchImpl = async (url, options) => {
    calls.push(String(url));
    assert.equal(options.redirect, 'manual');
    assert.ok(options.signal instanceof AbortSignal);
    assert.ok(responses.length, 'unexpected fetch');
    const next = responses.shift();
    if (next instanceof Error) throw next;
    return next;
  };
  return { calls, waits, warnings, options: {
    fetchImpl, wait: async (ms) => { waits.push(ms); }, warn: (s) => warnings.push(s),
  } };
}

test('temporary CDN failure retries from registry and returns original bytes', async () => {
  const f = fixture([redirect(), new Response('unavailable', { status: 503 }), redirect(), ok()]);
  assert.deepEqual(await downloadPinnedHar(source, f.options), Buffer.from('locked bytes'));
  assert.deepEqual(f.calls, [source, cdn, source, cdn]);
  assert.deepEqual(f.waits, [2000]);
  assert.match(f.warnings[0], /HTTP 503 from cdn\.example/);
  assert.ok(!f.warnings[0].includes('signature'));
});

test('network and body errors are retried; successful response is returned', async () => {
  const brokenBody = new Response(new ReadableStream({ start(controller) {
    controller.error(new Error('connection reset during body'));
  }}));
  const f = fixture([new TypeError('fetch failed'), brokenBody, ok()]);
  assert.deepEqual(await downloadPinnedHar(source, f.options), Buffer.from('locked bytes'));
  assert.deepEqual(f.waits, [2000, 5000]);
  assert.equal(f.calls.length, 3);
});

test('permanent HTTP failure terminates after four attempts with status', async () => {
  const f = fixture(Array.from({ length: 4 }, () => new Response(null, { status: 404 })));
  await assert.rejects(downloadPinnedHar(source, f.options), /after 4 attempts: HTTP 404/);
  assert.deepEqual(f.waits, [2000, 5000, 10000]);
  assert.equal(f.calls.length, 4);
});

test('HTTPS downgrade is rejected immediately without fetching insecure URL', async () => {
  const f = fixture([redirect('http://cdn.example/locked.har')]);
  await assert.rejects(downloadPinnedHar(source, f.options), /non-HTTPS HAR redirect/);
  assert.deepEqual(f.calls, [source]);
  assert.deepEqual(f.waits, []);
});

test('redirect loop is bounded and is not retried', async () => {
  const f = fixture(Array.from({ length: 6 }, () => redirect(source)));
  await assert.rejects(downloadPinnedHar(source, f.options), /Invalid HAR redirect chain/);
  assert.equal(f.calls.length, 6);
  assert.deepEqual(f.waits, []);
});

test('production preparation rejects untrusted bytes and publishes no environment path', async () => {
  const root = await mkdtemp(join(tmpdir(), 'ohtotp-har-test-'));
  try {
    const envFile = join(root, 'github-env');
    await writeFile(envFile, '');
    const preload = 'data:text/javascript,' + encodeURIComponent(
      "globalThis.fetch = async () => new Response('not the pinned HAR', { status: 200 });"
    );
    const result = spawnSync(process.execPath, [
      '--import', preload,
      fileURLToPath(new URL('./prepare-icon-pack-jszip.mjs', import.meta.url)), '--github-env',
    ], { env: { ...process.env, GITHUB_ENV: envFile }, encoding: 'utf8', timeout: 10000 });
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stderr, /Pinned JSZip HAR integrity mismatch/);
    assert.equal(await readFile(envFile, 'utf8'), '');
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
