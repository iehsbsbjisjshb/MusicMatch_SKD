package handlers

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestDecodeWindows1251(t *testing.T) {
	// "Музыка ВКонтакте — Ёлка" in Windows-1251 bytes:
	// М=CC, у=F3, з=E7, ы=FB, к=EA, а=E0, space=20, В=C2, К=CA, о=EE, н=ED, т=F2, а=E0, к=EA, т=F2, е=E5,
	// space=20, emdash=97, space=20, Ё=A8, л=EB, к=EA, а=E0
	raw := []byte{
		0xCC, 0xF3, 0xE7, 0xFB, 0xEA, 0xE0, 0x20,
		0xC2, 0xCA, 0xEE, 0xED, 0xF2, 0xE0, 0xEA, 0xF2, 0xE5,
		0x20, 0x97, 0x20,
		0xA8, 0xEB, 0xEA, 0xE0,
	}
	got := decodeWindows1251(raw)
	want := "Музыка ВКонтакте \u2014 Ёлка"
	if got != want {
		t.Fatalf("decodeWindows1251 mismatch: got %q, want %q", got, want)
	}
}

func TestIsVKMusicURLAndNormalize(t *testing.T) {
	valid := []string{
		"https://vk.com/music/playlist/-147845620_5",
		"http://m.vk.com/music/album/-2000496350_14496350?access_hash=abc",
		"https://vk.ru/audio-2001389534_124389534",
		"https://www.vk.com/audios12345",
	}
	for _, u := range valid {
		if !isVKMusicURL(u) {
			t.Errorf("expected isVKMusicURL(%q) == true", u)
		}
		norm, err := normalizeVKPublicURL(u)
		if err != nil {
			t.Errorf("normalizeVKPublicURL(%q) unexpected error: %v", u, err)
		}
		if !strings.HasPrefix(norm, "https://vk.com/") {
			t.Errorf("expected normalized host https://vk.com/, got %q", norm)
		}
	}

	invalid := []string{
		"",
		"not a url",
		"https://vk.com.evil.com/music/playlist/-1_1",
		"https://evilvk.com/music/playlist/-1_1",
		"file:///etc/passwd",
		"https://vk.com/durov",
		"https://youtube.com/watch?v=dQw4w9WgXcQ",
	}
	for _, u := range invalid {
		if isVKMusicURL(u) {
			t.Errorf("expected isVKMusicURL(%q) == false", u)
		}
		if _, err := normalizeVKPublicURL(u); err == nil {
			t.Errorf("expected normalizeVKPublicURL(%q) to fail", u)
		}
	}
}

func TestParseVKPublicPlaylistHTML(t *testing.T) {
	sampleHTML := `<!doctype html><html><head>
<title>Выбор редакции слушать онлайн бесплатно через Музыку ВКонтакте</title>
</head><body>
<div data-audio="[456474357,-147845620,&quot;&quot;,&quot;Just the Two of Us&quot;,&quot;Grover Washington, Jr.&quot;,439,-1,0,&quot;&quot;,1,67,&quot;album_page&quot;,&quot;[]&quot;,&quot;&quot;,&quot;https:\/\/sun9-8.vkuserphoto.ru\/small.jpg,https:\/\/sun9-8.vkuserphoto.ru\/large.jpg&quot;]"></div>
<div data-audio="[456474358,-147845620,&quot;&quot;,&quot;Driftin&#39;&quot;,&quot;Herbie Hancock&quot;,416,-1,0,&quot;&quot;,0,98,&quot;album_page&quot;,&quot;[]&quot;,&quot;&quot;,&quot;&quot;]"></div>
<div data-audio="[456474359,-147845620,&quot;&quot;,&quot;Driftin&#39;&quot;,&quot;Herbie Hancock&quot;,416,-1,0,&quot;&quot;,0,98,&quot;album_page&quot;,&quot;[]&quot;,&quot;&quot;,&quot;&quot;]"></div>
</body></html>`

	title, entries := parseVKPublicPlaylistHTML(sampleHTML)
	if title != "Выбор редакции" {
		t.Fatalf("unexpected playlist title: got %q", title)
	}
	if len(entries) != 2 {
		t.Fatalf("expected 2 deduplicated entries, got %d", len(entries))
	}
	if entries[0].Title != "Just the Two of Us" || entries[0].Artist != "Grover Washington, Jr." || entries[0].DurationSeconds != 439 {
		t.Fatalf("unexpected first entry: %+v", entries[0])
	}
	if entries[0].ThumbnailURL != "https://sun9-8.vkuserphoto.ru/large.jpg" {
		t.Fatalf("unexpected thumb url: %q", entries[0].ThumbnailURL)
	}
	if entries[1].Title != "Driftin'" || entries[1].Artist != "Herbie Hancock" {
		t.Fatalf("unexpected second entry (HTML unescape check): %+v", entries[1])
	}

	ogHTML := `<html><head><title>ВКонтакте</title><meta property="og:title" content="Юта — Струна"></head></html>`
	ogTitle, ogEntries := parseVKPublicPlaylistHTML(ogHTML)
	if ogTitle != "" {
		t.Fatalf("expected empty title when page title is generic 'ВКонтакте', got %q", ogTitle)
	}
	if len(ogEntries) != 1 || ogEntries[0].Artist != "Юта" || ogEntries[0].Title != "Струна" {
		t.Fatalf("unexpected og fallback entries: %+v", ogEntries)
	}
}

func TestMusicVKResolveHandlerRejectsInvalidURL(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/music/vk/resolve?url=https://evil.com/music/playlist/1_1", nil)
	rec := httptest.NewRecorder()
	MusicVKResolveHandler(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 Bad Request, got %d (%s)", rec.Code, rec.Body.String())
	}
}
