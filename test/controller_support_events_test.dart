import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/events.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  String line(String kind, Map<String, Object?> detail) => describeEvent(l, <String, Object?>{
    'kind': kind,
    'actor': 'Jay',
    'detail': detail,
  }, device: 'WIN-DESKTOP').text;

  test('controller support events read the same as the web console', () {
    expect(line('controller_support', {'action': 'install'}), 'Jay asked WIN-DESKTOP to install controller support');
    expect(line('controller_support', {'action': 'update'}), 'Jay asked WIN-DESKTOP to update controller support');
    expect(line('controller_support_done', {'note': 'Restart Windows to finish.'}), 'WIN-DESKTOP installed controller support. Restart Windows to finish.');
    expect(line('controller_support_failed', {'why': 'the administrator approval at the computer was declined'}),
        'Installing controller support on WIN-DESKTOP failed: the administrator approval at the computer was declined');
  });
}
