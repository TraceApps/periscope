import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/about_facts.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();

  test('Windows disks show their letter and name (System is a tag)', () {
    expect(
      diskName(l, {'path': r'C:\', 'label': 'Windows', 'system': true}),
      'C: Windows',
    );
    expect(diskName(l, {'path': r'D:\', 'label': 'Games'}), 'D: Games');
    // From an agent before it said the name: the letter alone.
    expect(diskName(l, {'path': r'E:\'}), 'E:');
  });

  test('Linux keeps the system disk and the home one', () {
    expect(diskName(l, {'path': '/'}), 'System Disk');
    expect(diskName(l, {'path': '/home/jay'}), 'Home Disk');
  });
}
