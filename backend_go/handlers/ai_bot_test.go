package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"unicode/utf8"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

func TestExtractPlainChatTextAndDirectives(t *testing.T) {
	if got := extractPlainChatText("  привет бот  "); got != "привет бот" {
		t.Fatalf("unexpected plain text: %q", got)
	}

	rich := `::mm_msg::{"kind":"text","text":"посоветуй похожее","reply_to":{"id":"1","sender_name":"MusicMatch Bot","preview":"Привет!"}}`
	gotRich := extractPlainChatText(rich)
	if !strings.Contains(gotRich, "посоветуй похожее") || !strings.Contains(gotRich, "Привет!") {
		t.Fatalf("unexpected rich text extraction: %q", gotRich)
	}

	plEnvelope := `::mm_msg::{"kind":"playlist","playlist":{"name":"Ночной вайб","track_count":4}}`
	if gotPl := extractPlainChatText(plEnvelope); !strings.Contains(gotPl, "Ночной вайб") {
		t.Fatalf("unexpected playlist summary: %q", gotPl)
	}

	rawAI := `Собрал тебе плейлист и включил первый трек!
[PLAYLIST: Ночная поездка | Синтвейв и электроника | Kavinsky - Nightcall ; The Weeknd - Blinding Lights ; M83 - Midnight City]
[PLAY: Kavinsky - Nightcall]
[CONTROL: shuffle]
[TRACK: Daft Punk - Instant Crush]
[NAVIGATE: /playlists]`

	d := parseAIDirectives(rawAI)
	if strings.Contains(d.CleanText, "[PLAYLIST:") || strings.Contains(d.CleanText, "[PLAY:") || strings.Contains(d.CleanText, "[CONTROL:") {
		t.Fatalf("expected directive tags stripped from clean text: %q", d.CleanText)
	}
	if d.Playlist == nil || d.Playlist.Name != "Ночная поездка" || len(d.Playlist.TrackQueries) != 3 {
		t.Fatalf("unexpected parsed playlist directive: %+v", d.Playlist)
	}
	if d.PlayQuery != "Kavinsky - Nightcall" {
		t.Fatalf("unexpected play query: %q", d.PlayQuery)
	}
	if d.ControlCmd != "shuffle" {
		t.Fatalf("unexpected control command: %q", d.ControlCmd)
	}
	if len(d.TrackQueries) != 1 || d.TrackQueries[0] != "Daft Punk - Instant Crush" {
		t.Fatalf("unexpected track queries: %+v", d.TrackQueries)
	}
	if d.NavigateRoute != "/playlists" {
		t.Fatalf("unexpected navigate route: %q", d.NavigateRoute)
	}

	card := buildTrackCardPayload(models.Track{
		ID:              "4NRXx6U8ABQ",
		VideoID:         "4NRXx6U8ABQ",
		Title:           "Blinding Lights",
		Artist:          "The Weeknd",
		DurationSeconds: 200,
		Source:          "youtube",
	})
	if !strings.HasPrefix(card, "::mm_msg::") || !strings.Contains(card, `"kind":"track"`) || !strings.Contains(card, `"Blinding Lights"`) {
		t.Fatalf("unexpected track card payload: %s", card)
	}
}

func TestParseExtendedAIDirectives(t *testing.T) {
	raw := `Собрал 100 опенингов и обновил вкусы!
[PLAYLIST_BULK: 100 Аниме Опенингов | Топ аниме | anime | 100]
[ADD_TO_PLAYLIST: Ночной вайб | Kenshi Yonezu - KICK BACK ; YOASOBI - Idol]
[PLAY_QUEUE: soundcloud | 30]
[LIKE: TK - Unravel]
[SET_PREFS: жанры=Anime,Phonk | артисты=YOASOBI,Kordhell]`

	d := parseAIDirectives(raw)
	if d.CleanText != "Собрал 100 опенингов и обновил вкусы!" {
		t.Fatalf("unexpected clean text: %q", d.CleanText)
	}
	if d.BulkPlaylist == nil || d.BulkPlaylist.Count != 100 || d.BulkPlaylist.SourceOrQ != "anime" {
		t.Fatalf("unexpected BulkPlaylist: %+v", d.BulkPlaylist)
	}
	if d.AddToPlaylist == nil || d.AddToPlaylist.PlaylistName != "Ночной вайб" || len(d.AddToPlaylist.TrackQueries) != 2 {
		t.Fatalf("unexpected AddToPlaylist: %+v", d.AddToPlaylist)
	}
	if d.PlayQueue == nil || d.PlayQueue.SourceOrQ != "soundcloud" || d.PlayQueue.Count != 30 {
		t.Fatalf("unexpected PlayQueue: %+v", d.PlayQueue)
	}
	if len(d.LikeQueries) != 1 || d.LikeQueries[0] != "TK - Unravel" {
		t.Fatalf("unexpected LikeQueries: %+v", d.LikeQueries)
	}
	if d.SetPrefs == nil || len(d.SetPrefs.Genres) != 2 || len(d.SetPrefs.Artists) != 2 {
		t.Fatalf("unexpected SetPrefs: %+v", d.SetPrefs)
	}
}

func TestRequestAIReplyAgainstMockWorker(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Worker-Secret") != "test-secret-123" {
			w.WriteHeader(http.StatusUnauthorized)
			_, _ = w.Write([]byte(`{"error":"Unauthorized"}`))
			return
		}
		var req aiProxyRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		if req.Prompt != "Посоветуй синтвейв" || len(req.History) != 1 || !strings.Contains(req.System, "Любимые жанры: synthwave") {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"answer":"Попробуй классику! [TRACK: Kavinsky - Nightcall]","model":"gemini-3.5-flash-lite"}`))
	}))
	defer srv.Close()

	origURL := os.Getenv("AI_PROXY_URL")
	origSecret := os.Getenv("AI_WORKER_SECRET")
	_ = os.Setenv("AI_PROXY_URL", srv.URL)
	_ = os.Setenv("AI_WORKER_SECRET", "test-secret-123")
	defer func() {
		_ = os.Setenv("AI_PROXY_URL", origURL)
		_ = os.Setenv("AI_WORKER_SECRET", origSecret)
	}()

	ans, err := requestAIReply(context.Background(), "Посоветуй синтвейв", []aiHistoryItem{
		{Role: "user", Text: "Привет"},
	}, "Любимые жанры: synthwave")
	if err != nil {
		t.Fatalf("requestAIReply failed: %v", err)
	}
	if !strings.Contains(ans, "Kavinsky - Nightcall") {
		t.Fatalf("unexpected AI answer: %q", ans)
	}
}

func TestBuildSmartLocalBotReplyPreservesCustomPlaylistQuery(t *testing.T) {
	reply := buildSmartLocalBotReply("Плейлист ШГШ")
	dirs := parseAIDirectives(reply)
	if dirs.BulkPlaylist == nil {
		t.Fatalf("expected BulkPlaylist directive, got reply=%q", reply)
	}
	if dirs.BulkPlaylist.SourceOrQ != "ШГШ" || dirs.BulkPlaylist.Name != "ШГШ" {
		t.Fatalf("expected custom query 'ШГШ', got %+v", dirs.BulkPlaylist)
	}
}

func TestCreateBulkPlaylistFromLikedTracksAndEmptyQuery(t *testing.T) {
	if err := db.InitDB(":memory:"); err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	defer db.DB.Close()

	// Insert 2 liked tracks for user u1
	tr1, _ := json.Marshal(models.Track{ID: "t1", Title: "Song One", Artist: "Artist A", Source: "vk"})
	tr2, _ := json.Marshal(models.Track{ID: "t2", Title: "Song Two", Artist: "Artist B", Source: "youtube"})
	_, _ = db.DB.Exec(`INSERT INTO liked_tracks (user_id, track_id, track_json) VALUES ('u1', 't1', ?), ('u1', 't2', ?)`, string(tr1), string(tr2))

	plPayload, err := createBulkPlaylistInDB("u1", &aiBulkPlaylistSpec{
		Name:        "Мои любимые",
		Description: "Избранное",
		SourceOrQ:   "liked",
		Count:       10,
	})
	if err != nil {
		t.Fatalf("expected liked bulk playlist to succeed, got %v", err)
	}
	if !strings.Contains(plPayload, `"track_count":2`) {
		t.Fatalf("expected 2 tracks in liked playlist payload, got %s", plPayload)
	}

	// Empty liked list must return error instead of padding random catalog tracks
	if _, err := createBulkPlaylistInDB("u_empty", &aiBulkPlaylistSpec{
		Name:      "Пусто",
		SourceOrQ: "liked",
		Count:     10,
	}); err == nil {
		t.Fatalf("expected error when user has 0 liked tracks")
	}
}

func TestParseAIDirectives_UTF8SafeTruncation(t *testing.T) {
	longCyrillicName := strings.Repeat("Плейлист🎵", 20)
	longCyrillicDesc := strings.Repeat("Описание🔥", 40)
	raw := "[PLAYLIST_BULK: " + longCyrillicName + " | " + longCyrillicDesc + " | anime | 20]"

	d := parseAIDirectives(raw)
	if d.BulkPlaylist == nil {
		t.Fatalf("expected BulkPlaylist to be parsed")
	}
	if !utf8.ValidString(d.BulkPlaylist.Name) || utf8.RuneCountInString(d.BulkPlaylist.Name) != 80 {
		t.Fatalf("expected valid UTF-8 name of 80 runes, got valid=%v runes=%d",
			utf8.ValidString(d.BulkPlaylist.Name), utf8.RuneCountInString(d.BulkPlaylist.Name))
	}
	if !utf8.ValidString(d.BulkPlaylist.Description) || utf8.RuneCountInString(d.BulkPlaylist.Description) != 220 {
		t.Fatalf("expected valid UTF-8 description of 220 runes, got valid=%v runes=%d",
			utf8.ValidString(d.BulkPlaylist.Description), utf8.RuneCountInString(d.BulkPlaylist.Description))
	}
}
