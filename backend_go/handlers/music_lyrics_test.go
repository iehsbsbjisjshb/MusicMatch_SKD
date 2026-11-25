package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"

	"musicmatch-backend/db"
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

func TestExtractDuckDuckGoResultURLsAndHTML(t *testing.T) {
	ddgHTML := `
		<a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fnot-lyrics">Noise</a>
		<a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fgenius.com%2FKavinsky-nightcall-lyrics">Genius</a>
		<a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Ftekst-pesni.online%2Fsong">Tekst</a>
	`
	urls := extractDuckDuckGoResultURLs(ddgHTML)
	if len(urls) != 2 || urls[0] != "https://genius.com/Kavinsky-nightcall-lyrics" {
		t.Fatalf("unexpected DDG URLs: %+v", urls)
	}

	geniusHTML := `
		<html><body>
			<div data-lyrics-container="true">I'm giving you a night call to tell you how I feel<br/>We'll go all, all, all night long<br/>There's something inside you<br/>It's hard to explain<br/>They're talking about you, boy<br/>But you're still the same</div>
		</body></html>
	`
	lyrics := extractLyricsFromHTML(geniusHTML)
	if lyrics == "" {
		t.Fatal("expected lyrics to be extracted from Genius HTML")
	}
}

func TestExtractAllArtistsAndPageTitleMatch(t *testing.T) {
	artists := extractAllArtists("Miyagi & Эндшпиль, Рем Дигга")
	if len(artists) != 3 || artists[0] != "Miyagi" || artists[1] != "Эндшпиль" || artists[2] != "Рем Дигга" {
		t.Fatalf("unexpected artists: %+v", artists)
	}

	goodPage := `<html><head><title>Kavinsky - Nightcall текст песни | Genius</title></head></html>`
	if !pageTitleMatchesTrack(goodPage, "Nightcall", "Kavinsky") {
		t.Error("expected matching page title to pass")
	}

	wrongPage := `<html><head><title>Совершенно другая песня — Другой артист</title></head></html>`
	if pageTitleMatchesTrack(wrongPage, "Nightcall", "Kavinsky") {
		t.Error("expected unrelated page title to be rejected")
	}
}

func TestTransliterationAndSQLiteLyricsStore(t *testing.T) {
	if got := transliterateRuToLat("Кишлак"); got != "kishlak" {
		t.Fatalf("transliterateRuToLat(Кишлак) = %q, want kishlak", got)
	}
	if got := transliterateLatToRu("kishlak"); got != "кишлак" {
		t.Fatalf("transliterateLatToRu(kishlak) = %q, want кишлак", got)
	}

	dbPath := filepath.Join(t.TempDir(), "test_lyrics.db")
	if err := db.InitDB(dbPath); err != nil {
		t.Fatalf("InitDB failed: %v", err)
	}
	defer db.DB.Close()

	want := LyricsResponse{
		Found:         true,
		Synced:        true,
		Lines:         []LyricsLine{{TimeMs: 1000, Text: "Hello world"}},
		Plain:         "Hello world",
		Source:        "lrclib",
		MatchedTitle:  "Test",
		MatchedArtist: "Artist",
	}
	saveLyricsToDB("artist|test", want)
	got, ok := loadLyricsFromDB("artist|test")
	if !ok || !got.Synced || len(got.Lines) != 1 || got.Lines[0].Text != "Hello world" {
		t.Fatalf("loadLyricsFromDB mismatch: ok=%v got=%+v", ok, got)
	}
}

func TestLyricsSubmitSpamAndPendingModeration(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "test_lyrics_sub.db")
	if err := db.InitDB(dbPath); err != nil {
		t.Fatalf("InitDB failed: %v", err)
	}
	defer db.DB.Close()

	t.Setenv("GEMINI_API_KEY", "") // Без ключа ИИ — должно уходить в pending на ручную модерацию
	token, _ := createToken("u_lyrics_1", "user@test.local")

	// 1. Спам со ссылкой -> rejected
	spamBody := `{"title":"My Song","artist":"Artist","plain":"Купите подписку на https://spam.example.com\nСтрока два\nСтрока три\nСтрока четыре и ещё много текста для прохождения длины"}`
	reqSpam := httptest.NewRequest(http.MethodPost, "/music/lyrics/submit", strings.NewReader(spamBody))
	reqSpam.Header.Set("Authorization", "Bearer "+token)
	recSpam := httptest.NewRecorder()
	MusicLyricsSubmitHandler(recSpam, reqSpam)
	if recSpam.Code != http.StatusOK {
		t.Fatalf("expected 200 for spam verdict, got %d: %s", recSpam.Code, recSpam.Body.String())
	}
	var spamResp map[string]interface{}
	_ = json.NewDecoder(recSpam.Body).Decode(&spamResp)
	if spamResp["status"] != "rejected" {
		t.Fatalf("expected spam to be rejected, got %+v", spamResp)
	}

	// 2. Нормальный текст без ИИ-ключа -> pending (очередь владельца)
	goodBody := `{"title":"My Song","artist":"Artist","plain":"Первая строка красивой песни\nВторая строка красивой песни\nТретья строка красивой песни\nЧетвёртая строка красивой песни"}`
	reqGood := httptest.NewRequest(http.MethodPost, "/music/lyrics/submit", strings.NewReader(goodBody))
	reqGood.Header.Set("Authorization", "Bearer "+token)
	recGood := httptest.NewRecorder()
	MusicLyricsSubmitHandler(recGood, reqGood)
	if recGood.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", recGood.Code, recGood.Body.String())
	}
	var goodResp map[string]interface{}
	_ = json.NewDecoder(recGood.Body).Decode(&goodResp)
	if goodResp["status"] != "pending" {
		t.Fatalf("expected pending without GEMINI_API_KEY, got %+v", goodResp)
	}
}
