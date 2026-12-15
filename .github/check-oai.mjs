// Exercise the Worker against the current deployed catalog when Cloudflare
// blocks the hosted runner. This does not test the public Worker binding.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import worker from '../cloudflare/oai.js';

const raw = readFileSync(process.argv[2], 'utf8');
const catalog = JSON.parse(raw);
const origin = 'https://www.doctrineofdiscovery.org';
assert.equal(catalog.baseURL, origin + '/oai');
assert.ok(catalog.records.length > 0);
const originalFetch = globalThis.fetch;
try {
  globalThis.fetch = async url => {
    assert.equal(String(url), origin + '/oai/records.json');
    return new Response(raw);
  };
  const get = await worker.fetch(new Request(origin + '/oai?verb=Identify'));
  assert.equal(get.status, 200);
  assert.ok((await get.text()).includes('<baseURL>' + catalog.baseURL + '</baseURL>'));
  const post = await worker.fetch(new Request('https://doctrineofdiscovery.org/oai', {
    method: 'POST',
    body: new URLSearchParams({ verb: 'ListIdentifiers', metadataPrefix: 'oai_dc' }),
  }));
  assert.equal(post.status, 200);
  assert.equal((await post.text()).split('<identifier>').length - 1, catalog.records.length);
  console.log('Worker code passed GET and POST for ' + catalog.records.length + ' deployed records.');
} finally {
  globalThis.fetch = originalFetch;
}
