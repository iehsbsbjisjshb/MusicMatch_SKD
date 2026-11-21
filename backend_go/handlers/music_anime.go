package handlers

import (
	"fmt"
	"strings"
	"sync"

	"musicmatch-backend/models"
)

type animeOpeningEntry struct {
	Title      string
	Artist     string
	AnimeLabel string
	Query      string
	Keywords   []string
	FallbackID string
	Duration   int
}

var animeOpeningCatalog = []animeOpeningEntry{
	{
		Title:      "Unravel",
		Artist:     "TK from Ling tosite sigure",
		AnimeLabel: "Tokyo Ghoul OP 1",
		Query:      "TK from Ling tosite sigure Unravel",
		Keywords:   []string{"unravel", "tokyo ghoul", "токийский гуль", "гуль", "канеки"},
		FallbackID: "7aMOurgDB-o",
		Duration:   238,
	},
	{
		Title:      "KICK BACK",
		Artist:     "Kenshi Yonezu",
		AnimeLabel: "Chainsaw Man OP",
		Query:      "Kenshi Yonezu KICK BACK",
		Keywords:   []string{"kick back", "chainsaw man", "человек бензопила", "бензопила", "денджи", "kenshi yonezu"},
		FallbackID: "M2cckDmNLMI",
		Duration:   193,
	},
	{
		Title:      "Idol",
		Artist:     "YOASOBI",
		AnimeLabel: "Oshi no Ko OP 1",
		Query:      "YOASOBI Idol",
		Keywords:   []string{"idol", "oshi no ko", "звездное дитя", "звёздное дитя", "yoasobi"},
		FallbackID: "ZRtdQ81jPUQ",
		Duration:   213,
	},
	{
		Title:      "Bling-Bang-Bang-Born",
		Artist:     "Creepy Nuts",
		AnimeLabel: "Mashle OP 2",
		Query:      "Creepy Nuts Bling Bang Bang Born",
		Keywords:   []string{"bling bang", "mashle", "магия и мускулы", "creepy nuts"},
		FallbackID: "mLW35YMzELE",
		Duration:   168,
	},
	{
		Title:      "Otonoke",
		Artist:     "Creepy Nuts",
		AnimeLabel: "Dandadan OP",
		Query:      "Creepy Nuts Otonoke",
		Keywords:   []string{"otonoke", "dandadan", "дандадан", "creepy nuts"},
		FallbackID: "a4na2opArGY",
		Duration:   186,
	},
	{
		Title:      "Gurenge",
		Artist:     "LiSA",
		AnimeLabel: "Demon Slayer OP 1",
		Query:      "LiSA Gurenge",
		Keywords:   []string{"gurenge", "demon slayer", "kimetsu", "клинок рассекающий демонов", "клинок", "lisa"},
		FallbackID: "pmanD_s7G3U",
		Duration:   238,
	},
	{
		Title:      "Kaikai Kitan",
		Artist:     "Eve",
		AnimeLabel: "Jujutsu Kaisen OP 1",
		Query:      "Eve Kaikai Kitan",
		Keywords:   []string{"kaikai kitan", "jujutsu kaisen", "магическая битва", "годжо", "eve"},
		FallbackID: "1tk1pqwrOys",
		Duration:   220,
	},
	{
		Title:      "SPECIALZ",
		Artist:     "King Gnu",
		AnimeLabel: "Jujutsu Kaisen OP 4",
		Query:      "King Gnu SPECIALZ",
		Keywords:   []string{"specialz", "jujutsu kaisen", "магическая битва", "сибуя", "king gnu"},
		FallbackID: "5yb2N3pnztU",
		Duration:   238,
	},
	{
		Title:      "Ao no Sumika",
		Artist:     "Tatsuya Kitani",
		AnimeLabel: "Jujutsu Kaisen OP 3",
		Query:      "Tatsuya Kitani Ao no Sumika",
		Keywords:   []string{"ao no sumika", "where our blue is", "jujutsu kaisen", "магическая битва"},
		FallbackID: "zuo1nX9F2L0",
		Duration:   198,
	},
	{
		Title:      "Guren no Yumiya",
		Artist:     "Linked Horizon",
		AnimeLabel: "Attack on Titan OP 1",
		Query:      "Linked Horizon Guren no Yumiya",
		Keywords:   []string{"guren no yumiya", "attack on titan", "shingeki", "атака титанов", "титаны"},
		FallbackID: "XMXgHfHxKVM",
		Duration:   314,
	},
	{
		Title:      "The Rumbling",
		Artist:     "SiM",
		AnimeLabel: "Attack on Titan Final OP",
		Query:      "SiM The Rumbling",
		Keywords:   []string{"rumbling", "attack on titan", "атака титанов", "эрен"},
		FallbackID: "OBqw818mQ1E",
		Duration:   220,
	},
	{
		Title:      "Silhouette",
		Artist:     "KANA-BOON",
		AnimeLabel: "Naruto Shippuden OP 16",
		Query:      "KANA-BOON Silhouette",
		Keywords:   []string{"silhouette", "naruto", "наруто", "силуэт", "kana-boon"},
		FallbackID: "dlFA0Zq1k2A",
		Duration:   240,
	},
	{
		Title:      "Blue Bird",
		Artist:     "Ikimonogakari",
		AnimeLabel: "Naruto Shippuden OP 3",
		Query:      "Ikimonogakari Blue Bird",
		Keywords:   []string{"blue bird", "naruto", "наруто", "синяя птица"},
		FallbackID: "aJRu5ltxXjc",
		Duration:   217,
	},
	{
		Title:      "A Cruel Angel's Thesis",
		Artist:     "Yoko Takahashi",
		AnimeLabel: "Evangelion OP",
		Query:      "Yoko Takahashi Cruel Angels Thesis",
		Keywords:   []string{"cruel angel", "evangelion", "евангелион", "ева"},
		FallbackID: "nU21rCWkuJw",
		Duration:   245,
	},
	{
		Title:      "Sono Chi no Sadame",
		Artist:     "Hiroaki TOMMY Tominaga",
		AnimeLabel: "JoJo's Bizarre Adventure OP 1",
		Query:      "Sono Chi no Sadame JoJo",
		Keywords:   []string{"sono chi no sadame", "jojo", "джоджо"},
		FallbackID: "hmpJqJLsR48",
		Duration:   263,
	},
	{
		Title:      "the WORLD",
		Artist:     "Nightmare",
		AnimeLabel: "Death Note OP 1",
		Query:      "Nightmare the WORLD Death Note",
		Keywords:   []string{"the world", "death note", "тетрадь смерти", "лайт"},
		FallbackID: "8QE9cmfxx4s",
		Duration:   228,
	},
	{
		Title:      "Crossing Field",
		Artist:     "LiSA",
		AnimeLabel: "Sword Art Online OP 1",
		Query:      "LiSA Crossing Field",
		Keywords:   []string{"crossing field", "sword art online", "sao", "мастера меча онлайн", "сао"},
		FallbackID: "KId6eunoiWk",
		Duration:   248,
	},
	{
		Title:      "Inferno",
		Artist:     "Mrs. GREEN APPLE",
		AnimeLabel: "Fire Force OP 1",
		Query:      "Mrs GREEN APPLE Inferno",
		Keywords:   []string{"inferno", "fire force", "пламенная бригада"},
		FallbackID: "wfCcs0vLysk",
		Duration:   213,
	},
}

func resolveAnimeOpeningTrack(entry animeOpeningEntry) (models.Track, bool) {
	// Приоритет SoundCloud: скачивается в локальный кэш напрямую без ограничений YouTube.
	if scTracks, err := searchSoundCloud(entry.Query, 4); err == nil && len(scTracks) > 0 {
		for _, t := range scTracks {
			if t.DurationSeconds >= 70 && t.DurationSeconds <= 420 {
				t.Title = fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel)
				t.Artist = entry.Artist
				t.Artists = []models.TrackArtist{{Name: entry.Artist}}
				t.Album = &models.TrackAlbum{Name: entry.AnimeLabel}
				t.Source = "anime"
				return t, true
			}
		}
	}

	if ytTracks, err := searchYouTubeMusic(entry.Query, 2); err == nil && len(ytTracks) > 0 {
		t := ytTracks[0]
		t.Title = fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel)
		t.Artist = entry.Artist
		t.Artists = []models.TrackArtist{{Name: entry.Artist}}
		t.Album = &models.TrackAlbum{Name: entry.AnimeLabel}
		t.Source = "anime"
		return t, true
	}

	if ytTracks, err := searchYouTubeFallback(entry.Query, 2); err == nil && len(ytTracks) > 0 {
		t := ytTracks[0]
		t.Title = fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel)
		t.Artist = entry.Artist
		t.Artists = []models.TrackArtist{{Name: entry.Artist}}
		t.Album = &models.TrackAlbum{Name: entry.AnimeLabel}
		t.Source = "anime"
		return t, true
	}

	return models.Track{}, false
}

func getFallbackAnimeTracks(limit int) []models.Track {
	out := make([]models.Track, 0, len(animeOpeningCatalog))
	for _, entry := range animeOpeningCatalog {
		out = append(out, models.Track{
			ID:              entry.FallbackID,
			VideoID:         entry.FallbackID,
			Title:           fmt.Sprintf("%s • %s", entry.Title, entry.AnimeLabel),
			Artist:          entry.Artist,
			Artists:         []models.TrackArtist{{Name: entry.Artist}},
			Album:           &models.TrackAlbum{Name: entry.AnimeLabel},
			DurationSeconds: entry.Duration,
			Source:          "anime",
		})
		if limit > 0 && len(out) >= limit {
			break
		}
	}
	return out
}

// Топ аниме-опенингов (с кэшированием в SQLite и предзагрузкой аудиофайлов)
func getAnimeOpeningsFeed(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("anime", limit, func() ([]models.Track, error) {
		n := len(animeOpeningCatalog)
		results := make([]models.Track, n)
		found := make([]bool, n)

		sem := make(chan struct{}, 4)
		var wg sync.WaitGroup
		for i, entry := range animeOpeningCatalog {
			wg.Add(1)
			go func(idx int, item animeOpeningEntry) {
				defer wg.Done()
				sem <- struct{}{}
				defer func() { <-sem }()
				if t, ok := resolveAnimeOpeningTrack(item); ok {
					results[idx] = t
					found[idx] = true
				}
			}(i, entry)
		}
		wg.Wait()

		var tracks []models.Track
		for i := 0; i < n; i++ {
			if found[i] {
				tracks = append(tracks, results[i])
			}
		}
		if len(tracks) == 0 {
			return nil, fmt.Errorf("anime openings feed unavailable")
		}
		return tracks, nil
	})
}

func isAnimeIntentQuery(q string) bool {
	low := strings.ToLower(strings.TrimSpace(q))
	if low == "" {
		return false
	}
	for _, marker := range []string{"аниме", "опенинг", "anime", "opening", "эндинг"} {
		if strings.Contains(low, marker) {
			return true
		}
	}
	for _, entry := range animeOpeningCatalog {
		for _, kw := range entry.Keywords {
			if strings.Contains(low, kw) {
				return true
			}
		}
	}
	return false
}

func matchAnimeCatalogEntries(q string, limit int) []animeOpeningEntry {
	low := strings.ToLower(strings.TrimSpace(q))
	if low == "" || low == "аниме" || low == "опенинг" || low == "аниме опенинг" || low == "anime" || low == "anime opening" {
		if limit > 0 && limit < len(animeOpeningCatalog) {
			return animeOpeningCatalog[:limit]
		}
		return animeOpeningCatalog
	}

	var matched []animeOpeningEntry
	for _, entry := range animeOpeningCatalog {
		hit := strings.Contains(strings.ToLower(entry.Title), low) ||
			strings.Contains(strings.ToLower(entry.Artist), low) ||
			strings.Contains(strings.ToLower(entry.AnimeLabel), low)
		if !hit {
			for _, kw := range entry.Keywords {
				if strings.Contains(low, kw) || strings.Contains(kw, low) {
					hit = true
					break
				}
			}
		}
		if hit {
			matched = append(matched, entry)
			if limit > 0 && len(matched) >= limit {
				break
			}
		}
	}
	return matched
}

func searchAnimeCatalogTracks(q string, limit int) []models.Track {
	entries := matchAnimeCatalogEntries(q, limit)
	if len(entries) == 0 {
		return nil
	}

	// Сначала пробуем взять уже закэшированные треки из ленты anime (мгновенно).
	cachedFeed, _ := getCachedHomeFeed("anime", len(animeOpeningCatalog))
	if len(cachedFeed) > 0 {
		var fromCache []models.Track
		for _, entry := range entries {
			prefix := strings.ToLower(entry.Title + " •")
			for _, t := range cachedFeed {
				if strings.HasPrefix(strings.ToLower(t.Title), prefix) {
					fromCache = append(fromCache, t)
					break
				}
			}
		}
		if len(fromCache) > 0 {
			return fromCache
		}
	}

	// Иначе быстро резолвим до 4 совпавших записей.
	maxResolve := len(entries)
	if maxResolve > 4 {
		maxResolve = 4
	}
	out := make([]models.Track, 0, maxResolve)
	var mu sync.Mutex
	var wg sync.WaitGroup
	for i := 0; i < maxResolve; i++ {
		wg.Add(1)
		go func(item animeOpeningEntry) {
			defer wg.Done()
			if t, ok := resolveAnimeOpeningTrack(item); ok {
				mu.Lock()
				out = append(out, t)
				mu.Unlock()
			}
		}(entries[i])
	}
	wg.Wait()
	return out
}
