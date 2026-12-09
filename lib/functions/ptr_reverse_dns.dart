class PtrReverseDnsInfo {
  final String? restoredIp;
  final bool isIpv6;

  const PtrReverseDnsInfo({
    this.restoredIp,
    required this.isIpv6,
  });
}

/// Parses IPv4 (`.in-addr.arpa`) and IPv6 (`.ip6.arpa`) PTR reverse DNS queries
/// and restores the target IP address for human-readable display.
///
/// NOTE: Never substitute [restoredIp] for the original `.arpa` query domain
/// when creating AdGuard Home allow/block rules; rules must target the raw
/// `.arpa` hostname.
PtrReverseDnsInfo? parsePtrReverseDns(
  String? domain, {
  String? queryType,
}) {
  final normalizedType = (queryType ?? '').trim().toUpperCase();
  final raw = (domain ?? '').trim();
  if (raw.isEmpty) {
    return normalizedType == 'PTR'
        ? const PtrReverseDnsInfo(isIpv6: false)
        : null;
  }

  final lower = raw.endsWith('.')
      ? raw.substring(0, raw.length - 1).toLowerCase()
      : raw.toLowerCase();

  if (lower == 'in-addr.arpa' || lower.endsWith('.in-addr.arpa')) {
    return PtrReverseDnsInfo(
      restoredIp: _restoreIpv4Arpa(lower),
      isIpv6: false,
    );
  }

  if (lower == 'ip6.arpa' || lower.endsWith('.ip6.arpa')) {
    return PtrReverseDnsInfo(
      restoredIp: _restoreIpv6Arpa(lower),
      isIpv6: true,
    );
  }

  if (normalizedType == 'PTR') {
    return const PtrReverseDnsInfo(isIpv6: false);
  }

  return null;
}

String? _restoreIpv4Arpa(String lower) {
  const suffix = '.in-addr.arpa';
  if (!lower.endsWith(suffix)) return null;
  final prefix = lower.substring(0, lower.length - suffix.length);
  if (prefix.isEmpty) return null;

  final labels = prefix.split('.');
  if (labels.isEmpty || labels.length > 4) return null;

  final octets = <String>[];
  for (var i = labels.length - 1; i >= 0; i--) {
    final label = labels[i];
    if (label.isEmpty || (label.length > 1 && label.startsWith('0'))) {
      return null;
    }
    final value = int.tryParse(label);
    if (value == null || value < 0 || value > 255) {
      return null;
    }
    octets.add(value.toString());
  }

  if (octets.length == 4) {
    return octets.join('.');
  }
  return '${octets.join('.')}.*';
}

String? _restoreIpv6Arpa(String lower) {
  const suffix = '.ip6.arpa';
  if (!lower.endsWith(suffix)) return null;
  final prefix = lower.substring(0, lower.length - suffix.length);
  if (prefix.isEmpty) return null;

  final labels = prefix.split('.');
  if (labels.isEmpty || labels.length > 32) return null;

  final nibbles = <String>[];
  for (var i = labels.length - 1; i >= 0; i--) {
    final label = labels[i];
    if (label.length != 1 || !_isHexChar(label.codeUnitAt(0))) {
      return null;
    }
    nibbles.add(label);
  }

  if (nibbles.length == 32) {
    final groups = List<int>.generate(8, (idx) {
      final hex = nibbles.sublist(idx * 4, idx * 4 + 4).join();
      return int.parse(hex, radix: 16);
    });
    return _formatCanonicalIpv6(groups);
  }

  // Partial IPv6 reverse prefix: group complete 4-nibble hextets + trailing nibbles.
  final parts = <String>[];
  for (var i = 0; i < nibbles.length; i += 4) {
    final end = (i + 4 <= nibbles.length) ? i + 4 : nibbles.length;
    parts.add(nibbles.sublist(i, end).join());
  }
  return '${parts.join(':')}:*';
}

bool _isHexChar(int codeUnit) {
  return (codeUnit >= 0x30 && codeUnit <= 0x39) ||
      (codeUnit >= 0x61 && codeUnit <= 0x66);
}

/// Formats 8 16-bit IPv6 groups according to RFC 5952 zero-compression rules.
String _formatCanonicalIpv6(List<int> groups) {
  var bestStart = -1;
  var bestLen = 0;
  var curStart = -1;
  var curLen = 0;

  for (var i = 0; i < groups.length; i++) {
    if (groups[i] == 0) {
      if (curStart == -1) {
        curStart = i;
        curLen = 1;
      } else {
        curLen++;
      }
      if (curLen > bestLen) {
        bestStart = curStart;
        bestLen = curLen;
      }
    } else {
      curStart = -1;
      curLen = 0;
    }
  }

  // RFC 5952: do not shorten a single 16-bit 0 field.
  if (bestLen < 2) {
    bestStart = -1;
    bestLen = 0;
  }

  final buf = StringBuffer();
  for (var i = 0; i < groups.length; i++) {
    if (i == bestStart) {
      buf.write('::');
      i += bestLen - 1;
      continue;
    }
    if (i > 0 && i != bestStart + bestLen) {
      buf.write(':');
    }
    buf.write(groups[i].toRadixString(16));
  }
  return buf.toString();
}
