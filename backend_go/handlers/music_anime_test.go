package handlers

import (
	"testing"
)

func TestAnimeOpeningsCatalogAndIntent(t *testing.T) {
	if got := normalizeSearchSource("anime"); got != "anime" {
		t.Fatalf("normalizeSearchSource(anime) = %q, want anime", got)
	}

	for _, q := range []string{"атака титанов", "Токийский гуль опенинг", "магическая битва", "Chainsaw Man", "аниме"} {
		if !isAnimeIntentQuery(q) {
			t.Errorf("isAnimeIntentQuery(%q) = false, want true", q)
		}
	}

	if isAnimeIntentQuery("The Weeknd Blinding Lights") {
		t.Errorf("isAnimeIntentQuery(The Weeknd Blinding Lights) = true, want false")
	}

	matched := matchAnimeCatalogEntries("магическая битва", 5)
	if len(matched) < 2 {
		t.Fatalf("matchAnimeCatalogEntries(магическая битва) returned %d entries, want >= 2", len(matched))
	}

	fallback := getFallbackFeedTracks("anime", 6)
	if len(fallback) != 6 {
		t.Fatalf("getFallbackFeedTracks(anime, 6) len = %d, want 6", len(fallback))
	}
	for _, tr := range fallback {
		if tr.Source != "anime" {
			t.Fatalf("fallback track %q has source %q, want anime", tr.Title, tr.Source)
		}
	}
}
