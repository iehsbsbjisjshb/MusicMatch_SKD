import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/features/chat/domain/chat_rich_payload.dart';
import 'package:musicmatch/features/chat/presentation/chat_provider.dart';

void main() {
  test('sanitizeMessageContent preserves large ::mm_msg:: playlist payloads', () {
    final tracks = List.generate(
      50,
      (i) => {
        'id': 'track_$i',
        'title': 'Very Long Track Title Number $i With Extra Details',
        'artist': 'Artist Name $i',
        'duration_seconds': 180 + i,
        'source': 'vk',
        'videoId': 'track_$i',
        'thumbnailUrl':
            'https://yt3.googleusercontent.com/example-very-long-thumbnail-url-segment-$i=w544-h544-l90-rj',
      },
    );
    final raw = '${ChatRichPayload.prefix}${json.encode({
          'kind': 'playlist',
          'playlist': {
            'id': 'pl-50',
            'name': 'Мой персональный микс',
            'description': 'Подборка из 50 треков',
            'cover_color': '#5865F2',
            'track_count': 50,
            'tracks': tracks,
          },
        })}';

    expect(raw.length, greaterThan(10000));

    final sanitized = sanitizeMessageContent(raw);
    expect(sanitized.length, equals(raw.length));

    final parsed = ChatRichPayload.tryParse(sanitized);
    expect(parsed.kind, equals('playlist'));
    expect((parsed.playlist?['tracks'] as List?)?.length, equals(50));
  });

  test('sanitizeMessageContent still truncates huge plain text to 10000 chars', () {
    final hugePlain = 'a' * 12000;
    final sanitized = sanitizeMessageContent(hugePlain);
    expect(sanitized.length, equals(10000));
  });
}
