import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/theme/tokens.dart';
import '../model/host_os.dart';

/// A logo for an os-release `ID` (or `windows`, `macos`...): the Simple
/// Icons file under assets/os/ and its brand color. Anything not here is
/// shown as Linux's penguin, or as a generic computer for non-Linux systems.
const Map<String, (String, int)> _logos = <String, (String, int)>{
  'arch': ('archlinux', 0xFF1793D1),
  'archarm': ('archlinux', 0xFF1793D1),
  'ubuntu': ('ubuntu', 0xFFE95420),
  'kubuntu': ('kubuntu', 0xFF0079C1),
  'debian': ('debian', 0xFFA81D33),
  'fedora': ('fedora', 0xFF51A2DA),
  'linuxmint': ('linuxmint', 0xFF86BE43),
  'pop': ('popos', 0xFF48B9C7),
  'opensuse': ('opensuse', 0xFF73BA25),
  'opensuse-leap': ('opensuse', 0xFF73BA25),
  'opensuse-tumbleweed': ('opensuse', 0xFF73BA25),
  'opensuse-microos': ('opensuse', 0xFF73BA25),
  'manjaro': ('manjaro', 0xFF35BFA4),
  'manjaro-arm': ('manjaro', 0xFF35BFA4),
  'endeavouros': ('endeavouros', 0xFF7F7FFF),
  'raspbian': ('raspberrypi', 0xFFA22846),
  'kali': ('kalilinux', 0xFF557C94),
  'gentoo': ('gentoo', 0xFF54487A),
  'nixos': ('nixos', 0xFF5277C3),
  'alpine': ('alpinelinux', 0xFF0D597F),
  'rhel': ('redhat', 0xFFEE0000),
  'centos': ('centos', 0xFF262577),
  'rocky': ('rockylinux', 0xFF10B981),
  'almalinux': ('almalinux', 0xFF1A1A1A),
  'elementary': ('elementary', 0xFF64BAFF),
  'zorin': ('zorin', 0xFF15A6F0),
  'deepin': ('deepin', 0xFF007CFF),
  'void': ('voidlinux', 0xFF478061),
  'garuda': ('garudalinux', 0xFF8839EF),
  'cachyos': ('cachyos', 0xFF00AA88),
  'steamos': ('steam', 0xFF1A1A1A),
  'slackware': ('slackware', 0xFF1A1A1A),
  'unraid': ('unraid', 0xFFF15A2C),
  'unraid-os': ('unraid', 0xFFF15A2C),
  'truenas': ('truenas', 0xFF0095D5),
  'openwrt': ('openwrt', 0xFF00B5E2),
  'freebsd': ('freebsd', 0xFFAB2B28),
  'openbsd': ('openbsd', 0xFFB8961F),
  'macos': ('apple', 0xFF1A1A1A),
  'linux': ('linux', 0xFF1A1A1A),
  'turrisos': ('openwrt', 0xFF00B5E2),
  // Routers and NAS boxes, by maker.
  'asus': ('asus', 0xFF1A1A1A),
  'ubiquiti': ('ubiquiti', 0xFF0559C9),
  'mikrotik': ('mikrotik', 0xFF293239),
  'pfsense': ('pfsense', 0xFF212121),
  'opnsense': ('opnsense', 0xFFE44A20),
  'synology': ('synology', 0xFF4A4A4A),
  'qnap': ('qnap', 0xFF0C2E82),
  'tplink': ('tplink', 0xFF2BA3B3),
  'netgear': ('netgear', 0xFF2C262D),
  'linksys': ('linksys', 0xFF1A1A1A),
  'avm': ('avm', 0xFFE2001A),
  'gldotinet': ('gldotinet', 0xFF636363),
  'firewalla': ('firewalla', 0xFFC8332D),
  'cisco': ('cisco', 0xFF1BA0D7),
  'fortinet': ('fortinet', 0xFFEE3124),
  'huawei': ('huawei', 0xFFE60012),
  'xiaomi': ('xiaomi', 0xFFFF6900),
};

/// A small round logo for what a host runs, with its name on hover or long
/// press. Drawn on white so every brand color reads on any preview.
class OsBadge extends StatelessWidget {
  const OsBadge({required this.os, this.size = 26, super.key});

  final HostOs os;
  final double size;

  @override
  Widget build(BuildContext context) {
    final inner = size * 0.62;
    final Widget logo;
    final known = _logos[os.id];
    if (os.id == 'ddwrt') {
      // No DD-WRT logo to use; a router says what it is.
      logo = Icon(PsIcons.wifiHighFill, size: inner, color: const Color(0xFF1A1A1A));
    } else if (os.id == 'android') {
      // A phone being helped (Get Help).
      logo = Icon(PsIcons.androidLogoFill, size: inner, color: const Color(0xFF3DDC84));
    } else if (os.id == 'windows') {
      // Simple Icons carries no Microsoft logos; Material's window is close
      // enough to say Windows without using theirs.
      logo = Icon(PsIcons.appWindow, size: inner, color: const Color(0xFF0078D4));
    } else if (known != null) {
      logo = SvgPicture.asset(
        'assets/os/${known.$1}.svg',
        width: inner,
        height: inner,
        colorFilter: ColorFilter.mode(Color(known.$2), BlendMode.srcIn),
      );
    } else {
      // An unknown distro is still Linux as long as the kernel says so.
      final linux = (os.kernel ?? '').startsWith('Linux');
      logo = linux
          ? SvgPicture.asset(
              'assets/os/linux.svg',
              width: inner,
              height: inner,
              colorFilter: const ColorFilter.mode(
                Color(0xFF1A1A1A),
                BlendMode.srcIn,
              ),
            )
          : Icon(PsIcons.monitor, size: inner, color: Colors.black87);
    }
    return Tooltip(
      message: os.name,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: Tk.shadow(context, Elevation.sm),
        ),
        child: logo,
      ),
    );
  }
}
