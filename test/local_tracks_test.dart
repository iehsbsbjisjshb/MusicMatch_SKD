import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/domain/track.dart';
import 'package:musicmatch/features/local_music/local_tracks_provider.dart';

void main() {
  test('parseAudioFilename splits artist and title cleanly', () {
    final a = parseAudioFilename('01. Kavinsky - Nightcall.mp3');
    expect(a.artist, 'Kavinsky');
    expect(a.title, 'Nightcall');

    final b = parseAudioFilename('Daft_Punk — Instant_Crush.flac');
    expect(b.artist, 'Daft Punk');
    expect(b.title, 'Instant Crush');

    final c = parseAudioFilename('my_demo_beat.wav');
    expect(c.artist, 'Моя медиатека');
    expect(c.title, 'my demo beat');
  });

  test('Track.isLocal and localPath work for local:// tracks', () {
    const t = Track(
      id: 'loc_1',
      title: 'Demo',
      artist: 'Me',
      duration: Duration(seconds: 120),
      youtubeId: 'local:///data/user/0/app/music/loc_1.mp3',
      source: 'local',
    );
    expect(t.isLocal, isTrue);
    expect(t.localPath, '/data/user/0/app/music/loc_1.mp3');
  });
}
