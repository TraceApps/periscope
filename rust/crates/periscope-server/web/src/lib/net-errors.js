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

// Whether [error] is a machine not answering at all (timed out, no route to
// it), which a sleeping machine does, so waking it may help: Wake and
// Connect is offered then, as the app's mayBeAsleep. Not a refusal (a machine
// that refuses a connection is awake), and not a name that doesn't resolve.
export function mayBeAsleep(error) {
  const lower = String(error ?? '').toLowerCase();
  const code = osCode(lower);
  return ['timed out', 'timeout', "didn't answer in time", 'no route to host', 'host is unreachable'].some((p) => lower.includes(p))
    || [110, 10060, 113, 10065].includes(code);
}

// An RDP failure's code (periscope-rdp's failure.rs, sent by the server as
// `code`) in plain words with the way forward: the same strings as the app's
// describeRdpError. Null for no code, or one this page doesn't know.
const RDP_WORDS = {
  'nla-required': (host) => t('rdpErrNlaRequired', { host }),
  'tls-required': (host) => t('rdpErrTlsRequired', { host }),
  'old-security-only': (host) => t('rdpErrOldSecurityOnly', { host }),
  'entra-required': (host) => t('rdpErrEntraRequired', { host }),
  'client-certificate': (host) => t('rdpErrClientCertificate', { host }),
  'no-server-certificate': (host) => t('rdpErrNoServerCertificate', { host }),
  'wrong-password': (host) => t('rdpErrWrongPassword', { host }),
  'password-expired': (host) => t('rdpErrPasswordExpired', { host }),
  'account-locked': (host) => t('rdpErrAccountLocked', { host }),
  'account-disabled': (host) => t('rdpErrAccountDisabled', { host }),
  'not-allowed': (host) => t('rdpErrNotAllowed', { host }),
  'licensing': (host) => t('rdpErrLicensing', { host }),
  'tls': (host) => t('rdpErrTls', { host }),
  'gateway': (host) => t('rdpErrGateway', { host }),
  'gateway-sign-in': (host) => t('rdpErrGatewaySignIn', { host }),
  'gateway-denied': (host) => t('rdpErrGatewayDenied', { host }),
  'gateway-unreachable': (host) => t('rdpErrGatewayUnreachable', { host }),
  'ended-other-connection': (host) => t('rdpEndOtherConnection', { host }),
  'ended-idle': (host) => t('rdpEndIdle', { host }),
  'ended-time-limit': (host) => t('rdpEndTimeLimit', { host }),
  'ended-signed-out': (host) => t('rdpEndSignedOut', { host }),
  'ended-by-admin': (host) => t('rdpEndByAdmin', { host }),
  'ended-shutdown': (host) => t('rdpEndShutdown', { host }),
};

export function describeRdpError(code, host) {
  const words = code && Object.hasOwn(RDP_WORDS, code) ? RDP_WORDS[code] : null;
  return words ? words(host) : null;
}
