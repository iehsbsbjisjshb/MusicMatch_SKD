package handlers

import (
	"testing"

	"musicmatch-backend/models"
)

func TestParseSyncedLRC(t *testing.T) {
	raw := `
[ti:Test Song]
[00:12.50]Первая строка
[00:05.00]Интро строка
[01:02.125]Третья строка
[00:20.00]
[00:30.1]Четвёртая строка
`
	lines := parseSyncedLRC(raw)
	if len(lines) != 4 {
		t.Fatalf("expected 4 parsed lines, got %d: %+v", len(lines), lines)
	}
	if lines[0].TimeMs != 5000 || lines[0].Text != "Интро строка" {
		t.Errorf("unexpected line 0: %+v", lines[0])
	}
	if lines[1].TimeMs != 12500 || lines[1].Text != "Первая строка" {
		t.Errorf("unexpected line 1: %+v", lines[1])
	}
	if lines[2].TimeMs != 30100 || lines[2].Text != "Четвёртая строка" {
		t.Errorf("unexpected line 2: %+v", lines[2])
	}
	if lines[3].TimeMs != 62125 || lines[3].Text != "Третья строка" {
		t.Errorf("unexpected line 3: %+v", lines[3])
	}
}

func TestSplitCombinedTitleArtist(t *testing.T) {
	title, artist := splitCombinedTitleArtist("Kavinsky - Nightcall (Official Audio)", "SoundCloud")
	if title != "Nightcall" || artist != "Kavinsky" {
		t.Fatalf("got title=%q artist=%q, want Nightcall / Kavinsky", title, artist)
	}

	title2, artist2 := splitCombinedTitleArtist("Blinding Lights [Slowed + Reverb] feat. Someone", "The Weeknd - Topic")
	if title2 != "Blinding Lights" || artist2 != "The Weeknd" {
		t.Fatalf("got title=%q artist=%q, want Blinding Lights / The Weeknd", title2, artist2)
	}
}

func TestFilterRadioTracks(t *testing.T) {
	candidates := []models.Track{
		{ID: "t1", Title: "Already Played", DurationSeconds: 200},
		{ID: "t2", Title: "1 Hour Phonk Mix", DurationSeconds: 3600},
		{ID: "t3", Title: "Preview Track", DurationSeconds: 30, IsPreview: true},
		{ID: "t4", Title: "Fresh Song 1", DurationSeconds: 195},
		{ID: "t4", Title: "Fresh Song 1 Dup", DurationSeconds: 195},
		{ID: "t5", Title: "Fresh Song 2", DurationSeconds: 210},
	}
	exclude := map[string]struct{}{"t1": {}}
	got := filterRadioTracks(candidates, exclude, 5)
	if len(got) != 2 || got[0].ID != "t4" || got[1].ID != "t5" {
		t.Fatalf("unexpected radio tracks: %+v", got)
	}
}

func TestLyricsRecordMatches(t *testing.T) {
	good := lrcLibRecord{TrackName: "Nightcall", ArtistName: "Kavinsky", Duration: 258}
	if !lyricsRecordMatches(good, "Nightcall", "Kavinsky", 256) {
		t.Error("expected exact song to match")
	}

	wrongArtist := lrcLibRecord{TrackName: "Полина", ArtistName: "Совершенно Другой Артист", Duration: 180}
	if lyricsRecordMatches(wrongArtist, "Полина", "АКА, ШГШ", 180) {
		t.Error("expected different artist with same title to be rejected")
	}

	wrongTitle := lrcLibRecord{TrackName: "Completely Different Song", ArtistName: "Kavinsky", Duration: 258}
	if lyricsRecordMatches(wrongTitle, "Nightcall", "Kavinsky", 258) {
		t.Error("expected different title by same artist to be rejected")
	}

	wrongDuration := lrcLibRecord{TrackName: "Nightcall", ArtistName: "Kavinsky", Duration: 400}
	if lyricsRecordMatches(wrongDuration, "Nightcall", "Kavinsky", 258) {
		t.Error("expected >30s duration mismatch to be rejected")
	}
}

func TestExtractPrimaryArtist(t *testing.T) {
	if got := extractPrimaryArtist("Miyagi & Эндшпиль"); got != "Miyagi" {
		t.Errorf("got %q, want Miyagi", got)
	}
	if got := extractPrimaryArtist("АКА, ШГШ"); got != "АКА" {
		t.Errorf("got %q, want АКА", got)
	}
	if got := extractPrimaryArtist("Kavinsky"); got != "Kavinsky" {
		t.Errorf("got %q, want Kavinsky", got)
	}
}
