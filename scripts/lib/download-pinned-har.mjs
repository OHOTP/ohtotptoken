import { setTimeout as sleep } from 'node:timers/promises';

const REDIRECTS = new Set([301, 302, 303, 307, 308]);
const RETRY_DELAYS_MS = [2000, 5000, 10000];

class UnsafeDownloadError extends Error {}

function requireHttps(url) {
  if (url.protocol !== 'https:' || url.username || url.password) {
    throw new UnsafeDownloadError('Refusing non-HTTPS or credential-bearing HAR URL.');
  }
  return url;
}

async function downloadOnce(source, fetchImpl) {
  // One timeout covers redirects AND the response body, not just the headers.
  const signal = AbortSignal.timeout(60000);
  let url = requireHttps(new URL(source));
  for (let hop = 0; hop <= 5; hop++) {
    const response = await fetchImpl(url, { signal, redirect: 'manual' });
    if (REDIRECTS.has(response.status)) {
      const location = response.headers.get('location');
      await response.body?.cancel();
      if (!location || hop === 5) throw new UnsafeDownloadError('Invalid HAR redirect chain.');
      try {
        url = requireHttps(new URL(location, url));
      } catch (_) {
        throw new UnsafeDownloadError('Refusing invalid or non-HTTPS HAR redirect.');
      }
      continue;
    }
    if (!response.ok) {
      await response.body?.cancel();
      // Report status and host only; CDN redirects may contain signed queries.
      throw new Error('HTTP ' + response.status + ' from ' + url.hostname);
    }
    return Buffer.from(await response.arrayBuffer());
  }
  throw new UnsafeDownloadError('HAR redirect limit exceeded.');
}

// The caller must verify the returned bytes against the lockfile before use.
// Restart each attempt at OHPM so stale CDN redirects are not reused.
export async function downloadPinnedHar(source, {
  fetchImpl = fetch,
  wait = sleep,
  warn = console.warn,
} = {}) {
  for (let attempt = 0; ; attempt++) {
    try {
      return await downloadOnce(source, fetchImpl);
    } catch (error) {
      if (error instanceof UnsafeDownloadError) throw error;
      const reason = error?.message?.startsWith('HTTP ')
        ? error.message
        : error?.cause?.code ?? error?.name ?? 'network error';
      const total = RETRY_DELAYS_MS.length + 1;
      if (attempt === total - 1) {
        throw new Error('Pinned JSZip HAR download failed after ' + total + ' attempts: ' + reason);
      }
      warn('Pinned JSZip HAR download attempt ' + (attempt + 1) + '/' + total +
        ' failed (' + reason + '); retrying from OHPM.');
      await wait(RETRY_DELAYS_MS[attempt]);
    }
  }
}
