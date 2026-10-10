// A system's name says its version once, as on the web console.
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host_os.dart';

void main() {
  test('a name that already has its version keeps it once', () {
    expect(systemName('Ubuntu 24.04.3 LTS', '24.04'), 'Ubuntu 24.04.3 LTS');
    expect(systemName('Fedora Linux 40 (Workstation Edition)', '40'), 'Fedora Linux 40 (Workstation Edition)');
  });

  test('a name without its version gets it', () {
    expect(systemName('Debian GNU/Linux', '12'), 'Debian GNU/Linux 12');
    expect(systemName('Windows 11 Pro', '24H2'), 'Windows 11 Pro 24H2');
    expect(systemName('Arch Linux', null), 'Arch Linux');
    expect(systemName(null, null), '');
  });
}
