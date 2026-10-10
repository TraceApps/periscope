// The Computers search, the same on both sides: these cases are the web
// console's (rust/crates/periscope-server/web/tests/filter.test.mjs and
// lib/filter.js).
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/data/host_query.dart';

void main() {
  const desk = SearchTarget(
    name: 'Studio PC',
    status: 'in-use',
    group: 'Home Lab',
    owner: 'Alex Morgan',
    tags: <String>['Office', 'gpu'],
    os: 'ubuntu Ubuntu 24.04',
    agent: 'behind',
    agentVersion: '0.9.2',
  );
  const laptop = SearchTarget(
    name: 'Kitchen Laptop',
    status: 'asleep',
    group: 'Family',
    owner: 'Jordan Lee',
    mine: false,
    agent: 'current',
  );
  const pi = SearchTarget(
    name: 'Pi-hole',
    status: 'offline',
    tags: <String>['network'],
    text: <String>['pi@192.168.1.53', 'SSH'],
  );
  bool m(String q, SearchTarget t) => HostQuery.parse(q).matches(t);

  test('words match name, system, owner, group, tags and the rest', () {
    expect(m('studio', desk), isTrue);
    expect(m('ubuntu', desk), isTrue);
    expect(m('morgan', desk), isTrue);
    expect(m('home lab', desk), isTrue);
    expect(m('192.168.1.53', pi), isTrue);
    expect(m('-studio', desk), isFalse);
  });

  test('tags match whole and in any case; either of a list', () {
    expect(m('tag:office', desk), isTrue);
    expect(m('tag:off', desk), isFalse);
    expect(m('tag:network,gpu', desk), isTrue);
    expect(m('-tag:office', desk), isFalse);
    expect(m('tag:"Office"', desk), isTrue);
  });

  test('status: online counts in use; asleep and offline are apart', () {
    expect(m('status:online', desk), isTrue);
    expect(m('status:in-use', desk), isTrue);
    expect(m('status:asleep', laptop), isTrue);
    expect(m('status:offline', laptop), isFalse);
    expect(m('status:offline', pi), isTrue);
    expect(m('status:shared', laptop), isTrue);
    expect(m('status:mine', laptop), isFalse);
  });

  test('group, os, owner; agent only for a computer', () {
    expect(m('group:"home lab"', desk), isTrue);
    expect(m('os:ubuntu', desk), isTrue);
    expect(m('owner:jordan', laptop), isTrue);
    expect(m('agent:old', desk), isTrue);
    expect(m('agent:current', laptop), isTrue);
    expect(m('agent:0.9', desk), isTrue);
    expect(m('agent:old', pi), isFalse);
    expect(m('-agent:old', pi), isTrue);
  });

  test('a key it does not know is a word', () {
    expect(m('12:30', desk), isFalse);
    expect(HostQuery.parse('').isEmpty, isTrue);
  });

  test('tag tokens toggle in and out of the search', () {
    expect(tagToken('home lab'), 'tag:"home lab"');
    expect(toggleToken('studio', 'tag:gpu'), 'studio tag:gpu');
    expect(toggleToken('studio tag:gpu', 'tag:gpu'), 'studio');
    expect(hasToken('studio TAG:GPU', 'tag:gpu'), isTrue);
  });
}
