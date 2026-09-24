import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_editor.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/hosts/ui/status_dot.dart';

/// UI labels use Chicago-style title case. Body prose, helper text, hints,
/// errors and toasts stay in sentence case.
///
/// These assertions cover the labels that live in code rather than in widget
/// trees, which are the ones most likely to be added later without thinking
/// about casing.
void main() {
  // Lowercase in title case: articles, coordinating conjunctions, prepositions
  // and infinitive "to". Never first or last word.
  const minorWords = <String>{
    'a',
    'an',
    'the',
    'and',
    'but',
    'or',
    'for',
    'nor',
    'so',
    'yet',
    'of',
    'on',
    'in',
    'to',
    'at',
    'by',
    'from',
    'with',
    'as',
    'per',
    'via',
  };

  /// Acronyms and product names keep their own stylisation.
  const preserved = <String>{
    'SSH',
    'VNC',
    'RDP',
    'TLS',
    'NLA',
    'CredSSP',
    'IP',
    'MAC',
    'LAN',
  };

  void expectTitleCase(String label, {String? reason}) {
    final words = label
        .split(RegExp(r'[\s/]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final bare = word.replaceAll(RegExp(r'[^A-Za-z-]'), '');
      if (bare.isEmpty || preserved.contains(bare)) continue;

      final isMinor = minorWords.contains(bare.toLowerCase());
      final isEdge = i == 0 || i == words.length - 1;

      if (isMinor && !isEdge) {
        expect(
          bare[0],
          equals(bare[0].toLowerCase()),
          reason: reason ?? '"$label": minor word "$bare" should be lowercase',
        );
      } else {
        expect(
          bare[0],
          equals(bare[0].toUpperCase()),
          reason: reason ?? '"$label": "$bare" should be capitalised',
        );
      }
    }
  }

  test('protocol labels are title case', () {
    for (final p in Protocol.values) {
      expectTitleCase(p.label);
    }
  });

  test('auth mode labels are title case', () {
    final l = lookupAppLocalizations(const Locale('en'));
    for (final m in AuthMode.values) {
      expectTitleCase(authModeLabel(m, l));
    }
    // Regression: this shipped as "TLS only".
    expect(authModeLabel(AuthMode.tlsOnly, l), 'TLS Only');
  });

  test('reachability labels are title case', () {
    for (final r in Reachability.values) {
      expectTitleCase(r.label);
    }
    // Regression: this shipped as "Not checked".
    expect(Reachability.unknown.label, 'Not Checked');
  });

  group('the checker itself', () {
    test('accepts correct title case, including minor words', () {
      expectTitleCase('Add Host');
      expectTitleCase('Back to Sign In');
      expectTitleCase('Test the Connection');
      expectTitleCase('Wake-on-LAN');
    });

    test('rejects a lowercase significant word', () {
      expect(() => expectTitleCase('Add host'), throwsA(isA<TestFailure>()));
    });

    test('rejects a capitalised minor word in the middle', () {
      expect(
        () => expectTitleCase('Back To Sign In'),
        throwsA(isA<TestFailure>()),
      );
    });
  });
}
