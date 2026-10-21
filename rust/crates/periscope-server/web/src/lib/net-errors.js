// What went wrong reaching a host, in words a person can act on, as the
// app's net_errors.dart (the same rules, tests/net-errors.test.mjs and
// test/net_errors_test.dart): from the text of an error, as the server
// passes it on from the Rust core ("Connection refused (os error 111)").
// Null when it isn't one of the common network failures (shown as is).
import { t } from './i18n.js';

const osCode = (lower) => Number(lower.match(/os error (\d+)/)?.[1] ?? NaN);

export function describeNetworkError(error, host, port) {
  const lower = String(error ?? '').toLowerCase();
  const code = osCode(lower);
  const endpoint = `${host}:${port}`;
  // An agent reached, then cut off: a router on the way drops the rest.
  if (lower.includes('stopped after its first packets')) return t('netCutShort', { host });
  if (lower.includes('connection refused') || code === 111 || code === 10061) return t('netRefused', { host, port: String(port) });
  if (lower.includes('timed out') || lower.includes('timeout') || lower.includes("didn't answer in time") || code === 110 || code === 10060) {
    return t('netTimedOut', { endpoint });
  }
  if (['failed host lookup', 'no address associated', 'name or service not known', 'could not resolve', 'did not resolve'].some((p) => lower.includes(p))) {
    return t('netNotFound', { host });
  }
  if (lower.includes('no route to host') || lower.includes('network is unreachable') || code === 113 || code === 101) return t('netUnreachable', { host });
  if (lower.includes('connection reset') || code === 104) return t('netReset', { host });
  return null;
}
