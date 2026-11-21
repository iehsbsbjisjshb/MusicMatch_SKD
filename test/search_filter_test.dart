import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/domain/track.dart';
import 'package:musicmatch/features/player/presentation/widgets/search_filter_sheet.dart';

void main() {
  test('searchSourceOptions includes spotify and searchSourceLabel maps it', () {
    expect(
      searchSourceOptions.map((e) => e.$1),
      containsAll(['all', 'spotify', 'youtube', 'soundcloud']),
    );
    expect(searchSourceLabel('spotify'), 'Spotify');
    expect(searchSourceLabel('youtube'), 'YouTube Music');
    expect(searchSourceLabel('soundcloud'), 'SoundCloud');
    expect(searchSourceLabel('all'), 'Все');
  });

  test('SearchFilters.applyTo filters tracks by spotify source', () {
    const tracks = [
      Track(id: '1', title: 'A', artist: 'Art', duration: Duration(seconds: 180), source: 'youtube'),
      Track(id: '2', title: 'B', artist: 'Art', duration: Duration(seconds: 210), source: 'spotify'),
      Track(id: '3', title: 'C', artist: 'Art', duration: Duration(seconds: 240), source: 'soundcloud'),
    ];

    const filters = SearchFilters(source: 'spotify');
    expect(filters.activeCount, 1);

    final filtered = filters.applyTo(tracks);
    expect(filtered.length, 1);
    expect(filtered.first.id, '2');
    expect(filtered.first.source, 'spotify');
  });
}
