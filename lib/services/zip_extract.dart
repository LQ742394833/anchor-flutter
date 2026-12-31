import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/docs.dart';

const int _kZipEocdSignature = 0x06054b50;
const int _kZipCdHeaderSignature = 0x02014b50;
const int _kZipLocalHeaderSignature = 0x04034b50;
const int _kZipMethodStore = 0;
const int _kZipMethodDeflate = 8;

/// 零依赖纯 Dart ZIP 归档提取器（支持标准 EOCD + Central Directory、UTF-8 路径、
/// `STORE(0)` 与 `DEFLATE(8)`，直接复用 `dart:io` 内置 `ZLibDecoder(raw: true)`）。
///
/// 提取规则：
/// 1. 自动剥离压缩包首层仓库根目录名（如 `owner-repo-main/`）；
/// 2. 仅匹配 `docs/<relPath>` 且规范化 `<relPath>` 在 [wantedRelPaths] 内的 `.md` 条目；
/// 3. 跳过目录、图片、PDF 及所有非目标二进制文件，避免无谓的内存解压开销；
/// 4. 返回 `{relPath: utf8Content}`（key 为规范化后的相对路径，与 `docsTree` 一致）。
///
/// 当输入不是合法 ZIP 或遇到损坏的头/边界时抛出 [FormatException]。
Map<String, String> extractDocsMarkdownFromZip(
  Uint8List zipBytes,
  Set<String> wantedRelPaths,
) {
  if (zipBytes.length < 22) {
    throw const FormatException('Invalid ZIP archive: file too small');
  }

  final bd = ByteData.sublistView(zipBytes);
  final eocdOffset = _findEocdOffset(zipBytes, bd);
  if (eocdOffset < 0) {
    throw const FormatException('Invalid ZIP archive: EOCD signature not found');
  }

  final cdEntriesCount = bd.getUint16(eocdOffset + 10, Endian.little);
  final cdSize = bd.getUint32(eocdOffset + 12, Endian.little);
  final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);

  if (cdOffset > eocdOffset || cdSize > eocdOffset - cdOffset) {
    throw const FormatException('Invalid ZIP archive: central directory out of bounds');
  }

  if (wantedRelPaths.isEmpty) {
    return const <String, String>{};
  }

  final normalizedWanted = <String>{
    for (final raw in wantedRelPaths)
      if (isMarkdownDocPath(normalizeDocRelPath(raw))) normalizeDocRelPath(raw),
  };
  if (normalizedWanted.isEmpty) {
    return const <String, String>{};
  }

  final result = <String, String>{};
  final cdEnd = cdOffset + cdSize;
  var pos = cdOffset;
  var seenEntries = 0;

  while (pos < cdEnd) {
    if (pos + 46 > cdEnd) {
      throw const FormatException('Invalid ZIP archive: truncated central directory entry');
    }
    final sig = bd.getUint32(pos, Endian.little);
    if (sig != _kZipCdHeaderSignature) {
      throw const FormatException('Invalid ZIP archive: bad central directory signature');
    }

    final method = bd.getUint16(pos + 10, Endian.little);
    final compressedSize = bd.getUint32(pos + 20, Endian.little);
    final fileNameLen = bd.getUint16(pos + 28, Endian.little);
    final extraLen = bd.getUint16(pos + 30, Endian.little);
    final commentLen = bd.getUint16(pos + 32, Endian.little);
    final localHeaderOffset = bd.getUint32(pos + 42, Endian.little);

    final nextPos = pos + 46 + fileNameLen + extraLen + commentLen;
    if (nextPos > cdEnd) {
      throw const FormatException('Invalid ZIP archive: central directory entry exceeds bounds');
    }

    final nameBytes = Uint8List.sublistView(zipBytes, pos + 46, pos + 46 + fileNameLen);
    final rawName = utf8.decode(nameBytes, allowMalformed: true);
    final relPath = _extractWantedDocsRelPath(rawName, normalizedWanted);

    if (relPath != null && !result.containsKey(relPath)) {
      final rawContentBytes = _readLocalEntryBytes(
        zipBytes: zipBytes,
        bd: bd,
        localHeaderOffset: localHeaderOffset,
        compressionMethod: method,
        compressedSize: compressedSize,
      );
      var text = utf8.decode(rawContentBytes, allowMalformed: true);
      if (text.startsWith('\uFEFF')) {
        text = text.substring(1);
      }
      result[relPath] = text;
      if (result.length == normalizedWanted.length) {
        break;
      }
    }

    pos = nextPos;
    seenEntries++;
    if (cdEntriesCount != 0xFFFF && seenEntries >= cdEntriesCount) {
      break;
    }
  }

  return result;
}

int _findEocdOffset(Uint8List bytes, ByteData bd) {
  final minPos = math.max(0, bytes.length - 22 - 0xFFFF);
  for (var pos = bytes.length - 22; pos >= minPos; pos--) {
    if (bd.getUint32(pos, Endian.little) != _kZipEocdSignature) continue;
    final commentLen = bd.getUint16(pos + 20, Endian.little);
    if (pos + 22 + commentLen == bytes.length) {
      return pos;
    }
  }
  return -1;
}

String? _extractWantedDocsRelPath(String rawName, Set<String> normalizedWanted) {
  if (rawName.isEmpty) return null;
  var normalized = rawName.replaceAll('\\', '/');
  if (normalized.endsWith('/')) return null;
  while (normalized.startsWith('/')) {
    normalized = normalized.substring(1);
  }
  if (normalized.isEmpty) return null;

  // 自动剥离首层仓库根目录名（如 `repo-main/docs/a.md` -> `docs/a.md`），
  // 同时兼容无外层根目录直接以 `docs/` 开头的压缩包。
  String repoRel;
  if (normalized.startsWith('docs/')) {
    repoRel = normalized;
  } else {
    final firstSlash = normalized.indexOf('/');
    if (firstSlash < 0 || firstSlash + 1 >= normalized.length) return null;
    repoRel = normalized.substring(firstSlash + 1);
  }

  if (!repoRel.startsWith('docs/')) return null;
  final docRel = normalizeDocRelPath(repoRel.substring(5));
  if (docRel.isEmpty || !isMarkdownDocPath(docRel)) return null;
  return normalizedWanted.contains(docRel) ? docRel : null;
}

Uint8List _readLocalEntryBytes({
  required Uint8List zipBytes,
  required ByteData bd,
  required int localHeaderOffset,
  required int compressionMethod,
  required int compressedSize,
}) {
  if (localHeaderOffset + 30 > zipBytes.length) {
    throw const FormatException('Invalid ZIP archive: local file header out of bounds');
  }
  if (bd.getUint32(localHeaderOffset, Endian.little) != _kZipLocalHeaderSignature) {
    throw const FormatException('Invalid ZIP archive: bad local file header signature');
  }

  final localNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
  final localExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
  final dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
  final dataEnd = dataStart + compressedSize;
  if (dataStart < 0 || dataEnd > zipBytes.length) {
    throw const FormatException('Invalid ZIP archive: entry payload out of bounds');
  }

  final compressedSlice = Uint8List.sublistView(zipBytes, dataStart, dataEnd);
  if (compressionMethod == _kZipMethodStore) {
    return compressedSlice;
  }
  if (compressionMethod == _kZipMethodDeflate) {
    try {
      final inflated = ZLibDecoder(raw: true).convert(compressedSlice);
      return inflated is Uint8List ? inflated : Uint8List.fromList(inflated);
    } catch (e) {
      throw FormatException('Invalid ZIP archive: DEFLATE decompression failed ($e)');
    }
  }
  throw FormatException('Unsupported ZIP compression method: $compressionMethod');
}
