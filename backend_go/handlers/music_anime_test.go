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

	if len(animeOpeningCatalog) < 75 {
		t.Fatalf("len(animeOpeningCatalog) = %d, want >= 75", len(animeOpeningCatalog))
	}
	if len(animeFeedQueries) < 30 {
		t.Fatalf("len(animeFeedQueries) = %d, want >= 30", len(animeFeedQueries))
	}

	fallback := getFallbackFeedTracks("anime", 60)
	if len(fallback) != 60 {
		t.Fatalf("getFallbackFeedTracks(anime, 60) len = %d, want 60", len(fallback))
	}
	for _, tr := range fallback {
		if tr.Source != "anime" {
			t.Fatalf("fallback track %q has source %q, want anime", tr.Title, tr.Source)
		}
	}
}
