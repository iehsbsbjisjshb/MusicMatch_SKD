package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"musicmatch-backend/models"
)

func TestExtractPlainChatTextAndMarkers(t *testing.T) {
	if got := extractPlainChatText("  привет бот  "); got != "привет бот" {
		t.Fatalf("unexpected plain text: %q", got)
	}

	rich := `::mm_msg::{"kind":"text","text":"посоветуй похожее","reply_to":{"id":"1","sender_name":"MusicMatch Bot","preview":"Привет!"}}`
	gotRich := extractPlainChatText(rich)
	if !strings.Contains(gotRich, "посоветуй похожее") || !strings.Contains(gotRich, "Привет!") {
		t.Fatalf("unexpected rich text extraction: %q", gotRich)
	}

	rawAI := "Вот пара крутых треков для ночи:\n[TRACK: The Weeknd - Blinding Lights]\n[TRACK: Kavinsky - Nightcall]\n[TRACK: Extra - Ignored]"
	clean, qs := parseAITrackMarkers(rawAI)
	if strings.Contains(clean, "[TRACK:") {
		t.Fatalf("expected track markers stripped from clean text: %q", clean)
	}
	if len(qs) != 2 || qs[0] != "The Weeknd - Blinding Lights" || qs[1] != "Kavinsky - Nightcall" {
		t.Fatalf("unexpected parsed track queries: %+v", qs)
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
		if req.Prompt != "Посоветуй синтвейв" || len(req.History) != 1 {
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
	})
	if err != nil {
		t.Fatalf("requestAIReply failed: %v", err)
	}
	if !strings.Contains(ans, "Kavinsky - Nightcall") {
		t.Fatalf("unexpected AI answer: %q", ans)
	}
}
