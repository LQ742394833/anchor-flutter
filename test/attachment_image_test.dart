import 'dart:convert';

import 'package:anchor_mobile/domain/doc_sync.dart';
import 'package:anchor_mobile/domain/types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Image attachment detection & graceful fallback (P2)', () {
    test('recognizes all PC-aligned image extensions including .bmp and .avif', () {
      const expected = <String, String>{
        'attachments/2026/photo.png': 'image/png',
        'attachments/2026/photo.JPG': 'image/jpeg',
        'attachments/2026/photo.jpeg?v=1': 'image/jpeg',
        'attachments/2026/anim.gif#top': 'image/gif',
        'attachments/2026/hero.webp': 'image/webp',
        'attachments/2026/vector.svg': 'image/svg+xml',
        'attachments/2026/scan.bmp': 'image/bmp',
        'attachments/2026/modern.AVIF': 'image/avif',
      };

      for (final entry in expected.entries) {
        expect(isImageAttachmentPath(entry.key), isTrue, reason: entry.key);
        expect(inferImageMimeFromPath(entry.key), entry.value, reason: entry.key);
        expect(isImageAttachment(pathOrName: entry.key), isTrue, reason: entry.key);
      }

      expect(isImageAttachmentPath('docs/notes.md'), isFalse);
      expect(isImageAttachmentPath('attachments/report.pdf'), isFalse);
      expect(inferImageMimeFromPath('attachments/archive.zip'), isNull);
    });

    test('recognizes image/bmp, image/x-ms-bmp, and image/avif MIME types', () {
      expect(isImageAttachmentMime('image/bmp'), isTrue);
      expect(isImageAttachmentMime('image/x-ms-bmp'), isTrue);
      expect(isImageAttachmentMime('image/avif'), isTrue);
      expect(isImageAttachmentMime('IMAGE/AVIF; charset=binary'), isTrue);
      expect(isImageAttachmentMime('application/pdf'), isFalse);
      expect(isImageAttachmentMime(null), isFalse);
      expect(isImageAttachmentMime(''), isFalse);
    });

    test('distinguishes natively decodable images from graceful-fallback formats', () {
      // Natively decodable by Flutter raster codecs
      expect(isNativelyDecodableImage(pathOrName: 'a.png'), isTrue);
      expect(isNativelyDecodableImage(pathOrName: 'a.jpg'), isTrue);
      expect(isNativelyDecodableImage(pathOrName: 'a.jpeg'), isTrue);
      expect(isNativelyDecodableImage(pathOrName: 'a.gif'), isTrue);
      expect(isNativelyDecodableImage(pathOrName: 'a.webp'), isTrue);
      expect(isNativelyDecodableImage(pathOrName: 'a.bmp', mimeType: 'image/bmp'), isTrue);
      expect(isNativelyDecodableImage(mimeType: 'image/x-ms-bmp'), isTrue);

      // Graceful fallback required (.avif / .svg)
      expect(isNativelyDecodableImage(pathOrName: 'hero.avif'), isFalse);
      expect(isNativelyDecodableImage(mimeType: 'image/avif'), isFalse);
      expect(isNativelyDecodableImage(pathOrName: 'hero.avif', mimeType: 'image/avif'), isFalse);
      expect(isNativelyDecodableImage(pathOrName: 'diagram.svg', mimeType: 'image/svg+xml'), isFalse);

      expect(describeImageFallbackLabel(pathOrName: 'hero.avif', mimeType: 'image/avif'), 'AVIF');
      expect(describeImageFallbackLabel(pathOrName: 'diagram.svg'), 'SVG');
      expect(describeImageFallbackLabel(mimeType: 'image/bmp'), 'BMP');
    });

    test('round-trips att-<nanos>-<pid>-<seq> attachment IDs for .bmp and .avif in Task & Note', () {
      const bmpId = 'att-1735112807123456789-4210-1';
      const avifId = 'att-1735112807987654321-4210-2';

      final bmpAtt = Attachment(
        id: bmpId,
        kind: 'image',
        name: 'screenshot.bmp',
        relPath: 'attachments/2026-12/att-1735112807123456789-4210-1.bmp',
        mimeType: 'image/bmp',
        size: 204800,
        createdAt: 1735112807123,
      );
      final avifAtt = Attachment(
        id: avifId,
        kind: 'image',
        name: 'banner.avif',
        relPath: 'attachments/2026-12/att-1735112807987654321-4210-2.avif',
        mimeType: 'image/avif',
        size: 48120,
        createdAt: 1735112807987,
      );

      final task = Task(
        id: 'task-att-roundtrip',
        title: 'Verify agent image attachments',
        attachments: <Attachment>[bmpAtt, avifAtt],
        createdAt: 1735112807000,
        updatedAt: 1735112808000,
      );
      final note = Note(
        id: 'note-att-roundtrip',
        text: 'Note with AVIF and BMP',
        attachments: <Attachment>[avifAtt],
        createdAt: 1735112807000,
        updatedAt: 1735112808000,
      );

      final encodedTask = jsonDecode(jsonEncode(task.toJson())) as Map<String, dynamic>;
      final decodedTask = Task.fromJson(encodedTask);
      expect(decodedTask.attachments.length, 2);
      expect(decodedTask.attachments[0].id, bmpId);
      expect(decodedTask.attachments[0].mimeType, 'image/bmp');
      expect(decodedTask.attachments[0].relPath, bmpAtt.relPath);
      expect(decodedTask.attachments[1].id, avifId);
      expect(decodedTask.attachments[1].mimeType, 'image/avif');
      expect(decodedTask.attachments[1].relPath, avifAtt.relPath);
      expect(
        (encodedTask['attachments'] as List).first.containsKey('dataUrl'),
        isFalse,
      );

      final encodedNote = jsonDecode(jsonEncode(note.toJson())) as Map<String, dynamic>;
      final decodedNote = Note.fromJson(encodedNote);
      expect(decodedNote.attachments.single.id, avifId);
      expect(
        isImageAttachment(
          pathOrName: decodedNote.attachments.single.relPath,
          mimeType: decodedNote.attachments.single.mimeType,
          kind: decodedNote.attachments.single.kind,
        ),
        isTrue,
      );
      expect(
        isNativelyDecodableImage(
          pathOrName: decodedNote.attachments.single.relPath,
          mimeType: decodedNote.attachments.single.mimeType,
        ),
        isFalse,
      );
    });
  });
}
