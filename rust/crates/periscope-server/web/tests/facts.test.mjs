// node --test: About This Computer's groups (the app's test,
// test/about_facts_test.dart, expects the same).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { aboutSections, computerWakeBy, computerWakeTarget, diskName, encoderText, isPublic, momentText, msNumber, msText, pingSummary, uptimeText } from '../src/lib/facts.js';

// Noon on October 11, 2026, here (the app's test uses the same moment).
const noon = new Date(2026, 9, 11, 12);
const at = (date) => Math.floor(date / 1000);

const GB = 2 ** 30;

// A Windows desktop with a service agent, as the server sends it.
const desktop = {
  online: true,
  manage: true,
  address: '203.0.113.98',
  last_seen: at(new Date(2026, 9, 11, 6, 34)),
  about: {
    id: 'windows', name: 'Windows 11 Pro', version: '25H2', kernel: 'Windows build 26200', host: 'WIN-DESKTOP',
    arch: 'x86_64', gpu: 'NVIDIA GeForce GTX 1080', encoder: 'H.264 on the graphics card',
  },
  machine: {
    boot: at(new Date(2026, 9, 9, 9, 0)),
    model: 'EVGA 000-XX-0000', cpu: 'Intel(R) Core(TM) i7-6700K CPU @ 4.00GHz', cores: 8, user: 'SYSTEM',
    memory: 16 * GB, memory_free: 6 * GB,
    disks: [
      { path: 'D:\\', label: 'GAMES', size: 1024 * GB, free: 242 * GB },
      { path: 'C:\\', label: 'OS', size: 239 * GB, free: 20 * GB, system: true },
    ],
    addresses: [{ network: 'Ethernet', kind: 'wired', address: '192.0.2.106', mac: '00:00:5e:00:53:13' }],
  },
};

const flat = (sections) => sections.map((s) => [s.title, s.facts.map((f) => [f.label, f.value, f.tag ?? null, f.share == null ? null : Math.round(f.share * 100)])]);

test("a Windows computer's facts, grouped", () => {
  assert.deepEqual(flat(aboutSections(desktop, noon)), [
    ['Software', [
      ['System', 'Windows 11 Pro 25H2', null, null],
      ['Build', '26200', null, null],
      ['Computer Name', 'WIN-DESKTOP', null, null],
      ['Up For', '2 days, 3 h', null, null],
    ]],
    ['Hardware', [
      ['Model', 'EVGA 000-XX-0000', null, null],
      ['Processor', 'Intel(R) Core(TM) i7-6700K CPU @ 4.00GHz, 8 cores', null, null],
      ['Architecture', 'x86_64', null, null],
      ['Graphics', 'NVIDIA GeForce GTX 1080', null, null],
      ['Memory', '6.0 GB free of 16.0 GB', null, 63],
    ]],
    ['Storage', [
      ['C: OS', '20.0 GB free of 239 GB', 'System', 92],
      ['D: GAMES', '242 GB free of 1.0 TB', null, 76],
    ]],
    ['Network', [
      ['Ethernet', '192.0.2.106', 'Wired', null],
      ['Public Address', '203.0.113.98', null, null],
      ['Last Seen', 'Now', null, null],
    ]],
    ['Streaming', [
      ['Video Encoder', 'H.264 on the graphics card', null, null],
    ]],
  ]);
});

test('who is signed in: the person, no one, never the service account', () => {
  const signedIn = (machine) => aboutSections({ ...desktop, machine: { ...desktop.machine, ...machine } }, noon)[0].facts.find((f) => f.label === 'Signed In')?.value;
  assert.equal(signedIn({}), undefined);
  assert.equal(signedIn({ user: 'root' }), undefined);
  assert.equal(signedIn({ user: 'sam' }), 'sam');
  assert.equal(signedIn({ signed_in: 'Sam' }), 'Sam');
  assert.equal(signedIn({ signed_in: '' }), 'No One');
});

test('times as both sides say them', () => {
  assert.equal(uptimeText(at(new Date(2026, 9, 10, 11)), noon), '1 day, 1 h');
  assert.equal(uptimeText(at(new Date(2026, 9, 11, 9, 15)), noon), '2 h 45 min');
  assert.equal(uptimeText(at(new Date(2026, 9, 11, 11, 50)), noon), '10 min');
  assert.equal(momentText(at(new Date(2026, 9, 11, 6, 34)), noon), 'Oct 11, 6:34 AM');
  assert.equal(momentText(at(new Date(2025, 11, 31, 18, 5)), noon), 'Dec 31, 2025, 6:05 PM');
  const offline = flat(aboutSections({ ...desktop, online: false }, noon));
  assert.deepEqual(offline[3][1].at(-1), ['Last Seen', 'Oct 11, 6:34 AM', null, null]);
});

test('the encoder in use, in words', () => {
  assert.equal(encoderText({ video_encoder: ['h264_nvenc', 'hevc_nvenc'] }), 'H.264 and H.265 on the graphics card (NVIDIA NVENC)');
  assert.equal(encoderText({ video_encoder: ['h264_mf_software'] }), 'H.264 in software (Media Foundation)');
  assert.equal(encoderText({ video_encoder: ['h264_vaapi'] }), 'H.264 on the graphics card (VA-API)');
  assert.equal(encoderText({ encoder: 'H.264' }), 'H.264');
  assert.equal(encoderText({}), null);
});

test("a Linux computer's disks by their labels, the system's first", () => {
  const linux = { ...desktop, about: { ...desktop.about, id: 'arch', kernel: 'Linux 7.2.7' }, machine: { ...desktop.machine, disks: [
    { path: '/mnt/Storage', label: 'Storage', size: 1024 * GB, free: 142 * GB },
    { path: '/', label: 'ArchLinux', size: 930 * GB, free: 506 * GB, system: true },
    { path: '/mnt/Virtual_Machines', label: 'Virtual_Machines', size: 224 * GB, free: 57 * GB },
  ] } };
  assert.deepEqual(flat(aboutSections(linux, noon))[2], ['Storage', [
    ['ArchLinux', '506 GB free of 930 GB', 'System', 46],
    ['Storage', '142 GB free of 1.0 TB', null, 86],
    ['Virtual_Machines', '57.0 GB free of 224 GB', null, 75],
  ]]);
  // From an agent before labels: the system's, the home folder's, or where it's at.
  assert.deepEqual(['/', '/home', '/mnt/backup'].map((path) => diskName({ path })), ['System Disk', 'Home Disk', 'backup']);
});

test('public addresses, and the ones only a network itself uses', () => {
  for (const ip of ['203.0.113.98', '172.59.64.98', '2001:db8::1']) assert.ok(isPublic(ip), ip);
  for (const ip of ['192.0.2.106', '192.168.1.2', '172.16.0.1', '100.64.0.1', '127.0.0.1', 'fe80::1', 'fd00::1', '1', '1.2.3', '1.2.3.400']) assert.ok(!isPublic(ip), ip);
});

test('response times, and Ping in words', () => {
  assert.equal(msText(null), 'No answer');
  assert.equal(msText(0.4), '0.4 ms');
  assert.equal(msText(3.25), '3.3 ms');
  assert.equal(msText(4), '4.0 ms');
  assert.equal(msNumber(0.3), '0.3');
  assert.equal(msText(23.6), '24 ms');
  assert.deepEqual(pingSummary([21, 24, null, 30]), { summary: 'Lowest 21 ms, average 25 ms, highest 30 ms', lost: '1 of 4 lost' });
  assert.deepEqual(pingSummary([0.2, 0.3]), { summary: 'Lowest 0.2 ms, average 0.3 ms, highest 0.3 ms', lost: 'None lost' });
  assert.deepEqual(pingSummary([null, null]), { summary: null, lost: '2 of 2 lost' });
  const online = { ...desktop, latency: [[1, 20], [2, null], [3, 31]] };
  const rt = aboutSections(online, noon)[3].facts.find((f) => f.label === 'Response Time');
  assert.equal(rt.value, '31 ms');
  assert.equal(rt.chart.length, 3);
  // Offline: no times, Check From the Network instead.
  const off = aboutSections({ ...online, online: false }, noon)[3].facts.find((f) => f.label === 'Response Time');
  assert.deepEqual([off.value, off.chart, off.probe], ['Not connected', undefined, '192.0.2.106']);
});

test('an offline computer can be checked from its network, at its wired address', () => {
  const offline = { ...desktop, online: false, machine: { ...desktop.machine, addresses: [
    { network: 'Wi-Fi', kind: 'wifi', address: '192.0.2.7' },
    { network: 'Ethernet', kind: 'wired', address: '192.0.2.106' },
    { network: 'Ethernet', kind: 'wired', address: 'fe80::1' },
  ] } };
  const rt = aboutSections(offline, noon)[3].facts.find((f) => f.label === 'Response Time');
  assert.deepEqual([rt.value, rt.probe], ['Not connected', '192.0.2.106']);
  // Someone it's only shared with sees it isn't connected, without Check.
  const shared = aboutSections({ ...offline, manage: false }, noon)[3].facts.find((f) => f.label === 'Response Time');
  assert.deepEqual([shared.value, shared.probe], ['Not connected', undefined]);
  const noAddress = { ...offline, machine: { ...offline.machine, addresses: [] } };
  assert.ok(!aboutSections(noAddress, noon)[3].facts.some((f) => f.label === 'Response Time'));
});

// The same cases as the app's (test/wake_flow_test.dart).
test('a computer is woken where the server says, else as reported', () => {
  const machine = { addresses: [{ kind: 'wifi', address: '198.51.100.202', mac: '22:22:22:22:22:22' }] };
  // Last on Wi-Fi alone: the server still wakes its wired card.
  assert.deepEqual(computerWakeTarget({ machine, wake: { address: '192.0.2.159', mac: '33:33:33:33:33:33' } }),
    { address: '192.0.2.159', mac: '33:33:33:33:33:33' });
  // An older server says nothing: chosen from what was reported.
  assert.deepEqual(computerWakeTarget({ machine }), { address: '198.51.100.202', mac: '22:22:22:22:22:22' });
  assert.deepEqual(computerWakeTarget({ machine, wake: { address: null, mac: null } }), { address: '198.51.100.202', mac: '22:22:22:22:22:22' });
  assert.deepEqual(computerWakeTarget(null), { address: null, mac: null });
});

// The app's computer page says the same (manage_screens_test.dart).
test('who can wake an asleep computer, with or without its owner\'s name', () => {
  assert.equal(computerWakeBy('Jay'), 'Asleep. Jay or an admin can wake it.');
  assert.equal(computerWakeBy(''), 'Asleep. Its owner or an admin can wake it.');
  assert.equal(computerWakeBy(null), 'Asleep. Its owner or an admin can wake it.');
});
