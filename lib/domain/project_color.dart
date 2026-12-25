import 'package:anchor_mobile/domain/types.dart';

/// Resolves a valid project color, falling back deterministically by hashing [id].
String resolveProjectColor(String? raw, String id) {
  if (raw != null && kProjectColors.contains(raw)) {
    return raw;
  }
  var hash = 0;
  for (var i = 0; i < id.length; i++) {
    hash = ((hash * 31) + id.codeUnitAt(i)) & 0x7fffffff;
  }
  return kProjectColors[hash % kProjectColors.length];
}
