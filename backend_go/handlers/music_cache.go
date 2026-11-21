package handlers

import (
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

// Кеш для прямых ссылок на аудиопотоки
type streamCacheItem struct {
	url       string
	expiresAt time.Time
}

type callGroup struct {
	wg  sync.WaitGroup
	val string
	err error
}

var (
	streamCache       = make(map[string]streamCacheItem)
	streamCacheMu     sync.RWMutex
	ytdlpPath         string
	ytmHTTPClient     = &http.Client{Timeout: 15 * time.Second}
	reSizeRegex       = regexp.MustCompile(`=w\d+-h\d+`)
	validVideoIDRegex = regexp.MustCompile(`^[a-zA-Z0-9_:-]{3,64}$`)

	// Выделенный HTTP-клиент с пулом постоянных соединений (Keep-Alive, HTTP/2)
	audioProxyClient = &http.Client{
		Timeout: 120 * time.Second,
		Transport: &http.Transport{
			MaxIdleConns:        100,
			MaxIdleConnsPerHost: 20,
			IdleConnTimeout:     90 * time.Second,
			DisableCompression:  true,
			ForceAttemptHTTP2:   true,
		},
	}

	// Дедупликация одновременных запусков yt-dlp для одного и того же видео (Singleflight)
	inflightMu sync.Mutex
	inflight   = make(map[string]*callGroup)

	// Семафор для ограничения числа одновременных процессов yt-dlp (защита CPU/RAM)
	ytdlpSem = make(chan struct{}, 3)

	// Кеш ленты рекомендаций и трендов в RAM с TTL 30 минут
	homeFeedCache   = make(map[string]homeFeedCacheItem)
	homeFeedCacheMu sync.RWMutex

	// Singleflight для лент главной страницы (исключает дублирование тяжёлых запросов)
	feedInflightMu sync.Mutex
	feedInflight   = make(map[string]*feedCallGroup)

	// Кеш результатов поиска (TTL 15 минут)
	searchCache   = make(map[string]homeFeedCacheItem)
	searchCacheMu sync.RWMutex
)

type feedCallGroup struct {
	wg     sync.WaitGroup
	tracks []models.Track
	err    error
}

type homeFeedCacheItem struct {
	tracks    []models.Track
	expiresAt time.Time
}

func sliceLimitTracks(tracks []models.Track, limit int) []models.Track {
	if limit > 0 && len(tracks) > limit {
		return tracks[:limit]
	}
	return tracks
}

func getCachedHomeFeed(key string, limit int) ([]models.Track, bool) {
	homeFeedCacheMu.RLock()
	item, ok := homeFeedCache[key]
	homeFeedCacheMu.RUnlock()
	if !ok || len(item.tracks) == 0 || time.Now().After(item.expiresAt) {
		return nil, false
	}
	return sliceLimitTracks(item.tracks, limit), true
}

func getStaleHomeFeed(key string, limit int) ([]models.Track, bool) {
	homeFeedCacheMu.RLock()
	item, ok := homeFeedCache[key]
	homeFeedCacheMu.RUnlock()
	if !ok || len(item.tracks) == 0 {
		return nil, false
	}
	return sliceLimitTracks(item.tracks, limit), true
}

func setCachedHomeFeed(key string, tracks []models.Track) {
	if len(tracks) == 0 {
		return
	}
	homeFeedCacheMu.Lock()
	homeFeedCache[key] = homeFeedCacheItem{
		tracks:    tracks,
		expiresAt: time.Now().Add(30 * time.Minute),
	}
	homeFeedCacheMu.Unlock()
}

// Гарантированный резервный список треков (если внешние сервисы временно недоступны)
func getFallbackFeedTracks(key string, limit int) []models.Track {
	src := key
	if src == "mixed" || src == "" {
		src = "youtube"
	}
	seed := []models.Track{
		{
			ID:              "4NRXx6U8ABQ",
			VideoID:         "4NRXx6U8ABQ",
			Title:           "Blinding Lights",
			Artist:          "The Weeknd",
			Artists:         []models.TrackArtist{{Name: "The Weeknd"}},
			DurationSeconds: 201,
			Source:          src,
		},
		{
			ID:              "kJQP7kiw5Fk",
			VideoID:         "kJQP7kiw5Fk",
			Title:           "Despacito",
			Artist:          "Luis Fonsi",
			Artists:         []models.TrackArtist{{Name: "Luis Fonsi"}},
			DurationSeconds: 229,
			Source:          src,
		},
		{
			ID:              "fJ9rUzIMcZQ",
			VideoID:         "fJ9rUzIMcZQ",
			Title:           "Bohemian Rhapsody",
			Artist:          "Queen",
			Artists:         []models.TrackArtist{{Name: "Queen"}},
			DurationSeconds: 354,
			Source:          src,
		},
		{
			ID:              "5qap5aO4i9A",
			VideoID:         "5qap5aO4i9A",
			Title:           "Lofi Hip Hop Radio",
			Artist:          "Lofi Girl",
			Artists:         []models.TrackArtist{{Name: "Lofi Girl"}},
			DurationSeconds: 180,
			Source:          src,
		},
	}
	return sliceLimitTracks(seed, limit)
}

func fetchHomeFeedSingleflight(key string, limit int, loader func() ([]models.Track, error)) ([]models.Track, error) {
	if cached, ok := getCachedHomeFeed(key, limit); ok {
		return cached, nil
	}

	feedInflightMu.Lock()
	if grp, exists := feedInflight[key]; exists {
		feedInflightMu.Unlock()
		grp.wg.Wait()
		if len(grp.tracks) > 0 {
			return sliceLimitTracks(grp.tracks, limit), nil
		}
		if stale, ok := getStaleHomeFeed(key, limit); ok {
			return stale, nil
		}
		return getFallbackFeedTracks(key, limit), nil
	}
	grp := &feedCallGroup{}
	grp.wg.Add(1)
	feedInflight[key] = grp
	feedInflightMu.Unlock()

	defer func() {
		feedInflightMu.Lock()
		delete(feedInflight, key)
		feedInflightMu.Unlock()
		grp.wg.Done()
	}()

	tracks, err := loader()
	if err == nil && len(tracks) > 0 {
		setCachedHomeFeed(key, tracks)
		grp.tracks = tracks
		return sliceLimitTracks(tracks, limit), nil
	}

	if stale, ok := getStaleHomeFeed(key, limit); ok {
		grp.tracks = stale
		return stale, nil
	}
	fb := getFallbackFeedTracks(key, limit)
	grp.tracks = fb
	return fb, nil
}

// InitStreamCache загружает все активные ссылки на потоки из SQLite в RAM и запускает очистку старого аудиокэша
func InitStreamCache() {
	_ = os.MkdirAll("audio_cache", 0755)
	now := time.Now().Unix()
	dbItems := db.LoadValidStreamCache(now)
	streamCacheMu.Lock()
	loaded := 0
	for id, item := range dbItems {
		// Не переносим старые/эфемерные googlevideo ссылки из прошлых деплоев —
		// при первом запросе они перепроверятся и при 403 уйдут в надёжный локальный кэш.
		if !strings.HasPrefix(item.URL, "local:") && strings.Contains(item.URL, "googlevideo.com") {
			db.DeleteCachedStreamURL(id)
			continue
		}
		streamCache[id] = streamCacheItem{
			url:       item.URL,
			expiresAt: time.Unix(item.ExpiresAt, 0),
		}
		loaded++
	}
	streamCacheMu.Unlock()
	log.Printf("[Music Cache] Загружено %d валидных потоковых ссылок из SQLite", loaded)

	// Фоновая очистка файлов audio_cache старше 48 часов, чтобы не переполнять диск
	go func() {
		cleanupOldAudioCache()
		ticker := time.NewTicker(1 * time.Hour)
		defer ticker.Stop()
		for range ticker.C {
			cleanupOldAudioCache()
		}
	}()
}

func cleanupOldAudioCache() {
	entries, err := os.ReadDir("audio_cache")
	if err != nil {
		return
	}
	cutoff := time.Now().Add(-48 * time.Hour)
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		info, err := entry.Info()
		if err == nil && info.ModTime().Before(cutoff) {
			_ = os.Remove(filepath.Join("audio_cache", entry.Name()))
		}
	}
}

// WarmupTrending запускается в фоне при старте и периодически обновляет все категории,
// чтобы любой фильтр (Все, Spotify, SoundCloud, YouTube) открывался мгновенно из кэша
func WarmupTrending() {
	time.Sleep(1 * time.Second)
	refreshAll := func() {
		log.Println("[Music Warmup] Начало предварительного прогрева всех категорий...")
		tracks, _ := getMixedRecommendations(15)
		if len(tracks) > 0 {
			PrewarmTracks(tracks, 6)
		}
	}
	refreshAll()

	ticker := time.NewTicker(20 * time.Minute)
	defer ticker.Stop()
	for range ticker.C {
		homeFeedCacheMu.Lock()
		for k, v := range homeFeedCache {
			v.expiresAt = time.Now().Add(-1 * time.Second)
			homeFeedCache[k] = v
		}
		homeFeedCacheMu.Unlock()
		refreshAll()
	}
}

func init() {
	// 1. Явная переменная окружения YTDLP_PATH
	if envPath := strings.TrimSpace(os.Getenv("YTDLP_PATH")); envPath != "" {
		ytdlpPath = envPath
		return
	}

	// 2. Ищем yt-dlp / yt-dlp.exe рядом с бинарником
	exeDir, err := os.Executable()
	if err == nil {
		for _, binName := range []string{"yt-dlp.exe", "yt-dlp"} {
			localPath := filepath.Join(filepath.Dir(exeDir), binName)
			if _, err := os.Stat(localPath); err == nil {
				ytdlpPath = localPath
				return
			}
		}
	}

	// 3. Ищем в рабочей директории
	for _, binName := range []string{"yt-dlp.exe", "yt-dlp"} {
		if _, err := os.Stat(binName); err == nil {
			ytdlpPath = binName
			return
		}
	}

	// 4. Ищем в системном PATH (Linux / macOS / Windows)
	if p, err := exec.LookPath("yt-dlp"); err == nil {
		ytdlpPath = p
	} else {
		ytdlpPath = "yt-dlp"
	}
}

// PrewarmTracks асинхронно предзагружает ссылки на поток для первых N треков
func PrewarmTracks(tracks []models.Track, max int) {
	if len(tracks) == 0 {
		return
	}
	go func() {
		count := 0
		for _, t := range tracks {
			if count >= max {
				break
			}
			id := strings.TrimSpace(t.VideoID)
			if id == "" {
				id = strings.TrimSpace(t.ID)
			}
			if id == "" || !validVideoIDRegex.MatchString(id) {
				continue
			}

			// Проверяем RAM кеш
			streamCacheMu.RLock()
			item, ok := streamCache[id]
			streamCacheMu.RUnlock()
			if ok && time.Now().Before(item.expiresAt) {
				continue
			}

			// Проверяем SQLite кеш
			if dbURL, found := db.GetCachedStreamURL(id); found && dbURL != "" {
				streamCacheMu.Lock()
				streamCache[id] = streamCacheItem{
					url:       dbURL,
					expiresAt: time.Now().Add(4 * time.Hour),
				}
				streamCacheMu.Unlock()
				continue
			}

			// Извлекаем в фоне
			if _, err := extractAudioURL(id); err == nil {
				count++
			}
		}
	}()
}
