package handlers

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

const (
	maxAudioCacheBytes    int64 = 320 * 1024 * 1024 // 320 MB (безопасно на volume 500 MB)
	targetAudioCacheBytes int64 = 270 * 1024 * 1024
)

func getAudioCacheDir() string {
	dbPath := strings.TrimSpace(os.Getenv("DB_PATH"))
	if dbPath != "" {
		dir := filepath.Dir(dbPath)
		if dir != "" && dir != "." {
			return filepath.Join(dir, "audio_cache")
		}
	}
	return "audio_cache"
}

func tracksToCatalogRows(tracks []models.Track) []db.CatalogTrackRow {
	rows := make([]db.CatalogTrackRow, 0, len(tracks))
	cacheDir := getAudioCacheDir()
	for _, t := range tracks {
		vid := strings.TrimSpace(t.VideoID)
		if vid == "" {
			vid = strings.TrimSpace(t.ID)
		}
		if vid == "" {
			continue
		}
		_, statErr := os.Stat(filepath.Join(cacheDir, vid+".m4a"))
		rows = append(rows, db.CatalogTrackRow{
			VideoID:         vid,
			Title:           t.Title,
			Artist:          t.Artist,
			ThumbnailURL:    t.ThumbnailURL,
			DurationSeconds: t.DurationSeconds,
			Source:          t.Source,
			HasLocal:        statErr == nil,
		})
	}
	return rows
}

func catalogRowsToTracks(rows []db.CatalogTrackRow) []models.Track {
	tracks := make([]models.Track, 0, len(rows))
	for _, r := range rows {
		var thumbs []models.TrackThumbnail
		if r.ThumbnailURL != "" {
			thumbs = append(thumbs, models.TrackThumbnail{URL: r.ThumbnailURL, Width: 300, Height: 300})
		}
		tracks = append(tracks, models.Track{
			ID:              r.VideoID,
			VideoID:         r.VideoID,
			Title:           r.Title,
			Artist:          r.Artist,
			Artists:         []models.TrackArtist{{Name: r.Artist}},
			Thumbnails:      thumbs,
			ThumbnailURL:    r.ThumbnailURL,
			DurationSeconds: r.DurationSeconds,
			Genres:          []string{},
			Source:          r.Source,
		})
	}
	return tracks
}

func persistTrackCatalogAsync(tracks []models.Track) {
	if len(tracks) == 0 {
		return
	}
	rows := tracksToCatalogRows(tracks)
	if len(rows) > 0 {
		go db.UpsertTrackCatalog(rows)
	}
}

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
	minExpected := 1
	if limit >= 80 {
		minExpected = 80
	}
	homeFeedCacheMu.RLock()
	item, ok := homeFeedCache[key]
	homeFeedCacheMu.RUnlock()
	if ok && len(item.tracks) >= minExpected && time.Now().Before(item.expiresAt) {
		return sliceLimitTracks(item.tracks, limit), true
	}

	if raw, dbOK := db.GetFeedCache(key, false); dbOK {
		var tracks []models.Track
		if json.Unmarshal(raw, &tracks) == nil && len(tracks) >= minExpected {
			homeFeedCacheMu.Lock()
			homeFeedCache[key] = homeFeedCacheItem{
				tracks:    tracks,
				expiresAt: time.Now().Add(30 * time.Minute),
			}
			homeFeedCacheMu.Unlock()
			return sliceLimitTracks(tracks, limit), true
		}
	}
	return nil, false
}

func getStaleHomeFeed(key string, limit int) ([]models.Track, bool) {
	homeFeedCacheMu.RLock()
	item, ok := homeFeedCache[key]
	homeFeedCacheMu.RUnlock()
	if ok && len(item.tracks) > 0 {
		return sliceLimitTracks(item.tracks, limit), true
	}
	if raw, dbOK := db.GetFeedCache(key, true); dbOK {
		var tracks []models.Track
		if json.Unmarshal(raw, &tracks) == nil && len(tracks) > 0 {
			return sliceLimitTracks(tracks, limit), true
		}
	}
	return nil, false
}

func mergeUniqueFeedTracks(maxPool int, batches ...[]models.Track) []models.Track {
	if maxPool <= 0 {
		maxPool = 450
	}
	seenID := make(map[string]struct{}, maxPool)
	seenSig := make(map[string]struct{}, maxPool)
	out := make([]models.Track, 0, maxPool)

	for _, batch := range batches {
		for _, t := range batch {
			id := strings.TrimSpace(t.ID)
			if id == "" {
				id = strings.TrimSpace(t.VideoID)
			}
			if id == "" {
				continue
			}
			if _, ok := seenID[id]; ok {
				continue
			}
			sig := strings.ToLower(strings.TrimSpace(t.Artist) + "|" + strings.TrimSpace(t.Title))
			if sig != "|" {
				if _, ok := seenSig[sig]; ok {
					continue
				}
				seenSig[sig] = struct{}{}
			}
			seenID[id] = struct{}{}
			if t.ID == "" {
				t.ID = id
			}
			if t.VideoID == "" {
				t.VideoID = id
			}
			out = append(out, t)
			if len(out) >= maxPool {
				return out
			}
		}
	}
	return out
}

func setCachedHomeFeed(key string, tracks []models.Track) {
	if len(tracks) == 0 {
		return
	}
	homeFeedCacheMu.RLock()
	prev := homeFeedCache[key].tracks
	homeFeedCacheMu.RUnlock()

	var catalogTracks []models.Track
	if key != "" && key != "mixed" {
		catalogTracks = catalogRowsToTracks(db.GetCatalogTracksBySource(key, 400))
	}

	merged := mergeUniqueFeedTracks(450, tracks, prev, catalogTracks)

	homeFeedCacheMu.Lock()
	homeFeedCache[key] = homeFeedCacheItem{
		tracks:    merged,
		expiresAt: time.Now().Add(30 * time.Minute),
	}
	homeFeedCacheMu.Unlock()

	if raw, err := json.Marshal(merged); err == nil {
		go db.SetFeedCache(key, raw, 4*3600)
	}
	persistTrackCatalogAsync(tracks)
}

// Гарантированный резервный список треков (если внешние сервисы временно недоступны)
func getFallbackFeedTracks(key string, limit int) []models.Track {
	if key == "anime" {
		return getFallbackAnimeTracks(limit)
	}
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

// InitStreamCache загружает все активные ссылки на потоки и ленты из SQLite в RAM и запускает LRU-очистку аудиокэша
func InitStreamCache() {
	cacheDir := getAudioCacheDir()
	_ = os.MkdirAll(cacheDir, 0755)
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
		if strings.HasPrefix(item.URL, "local:") {
			localFile := filepath.Join(cacheDir, filepath.Base(strings.TrimPrefix(item.URL, "local:")))
			if fi, err := os.Stat(localFile); err != nil || fi.Size() < 10000 {
				db.DeleteCachedStreamURL(id)
				db.MarkTrackLocalCached(id, false)
				continue
			}
			db.MarkTrackLocalCached(id, true)
		}
		streamCache[id] = streamCacheItem{
			url:       item.URL,
			expiresAt: time.Unix(item.ExpiresAt, 0),
		}
		loaded++
	}
	streamCacheMu.Unlock()
	log.Printf("[Music Cache] Загружено %d валидных потоковых ссылок из SQLite (dir=%s)", loaded, cacheDir)

	// Мгновенно поднимаем сохранённые ленты главной страницы из SQLite после рестарта
	hydratedFeeds := 0
	for _, feedKey := range []string{"mixed", "vk", "spotify", "soundcloud", "youtube", "anime"} {
		if raw, ok := db.GetFeedCache(feedKey, true); ok {
			var tracks []models.Track
			if json.Unmarshal(raw, &tracks) == nil && len(tracks) > 0 {
				exp := time.Now().Add(20 * time.Minute)
				// Если в старом кэше меньше 80 треков, помечаем как просроченный, чтобы сразу догрузить базу 300+
				if len(tracks) < 80 {
					exp = time.Now().Add(-1 * time.Second)
				}
				homeFeedCacheMu.Lock()
				homeFeedCache[feedKey] = homeFeedCacheItem{
					tracks:    tracks,
					expiresAt: exp,
				}
				homeFeedCacheMu.Unlock()
				hydratedFeeds++
			}
		}
	}
	if hydratedFeeds > 0 {
		log.Printf("[Music Cache] Мгновенно восстановлено %d лент из SQLite", hydratedFeeds)
	}

	// Фоновый LRU-контроль размера audio_cache на диске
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
	cacheDir := getAudioCacheDir()
	entries, err := os.ReadDir(cacheDir)
	if err != nil {
		return
	}

	type cachedFile struct {
		name    string
		size    int64
		modTime time.Time
	}

	var files []cachedFile
	var totalSize int64
	staleTempCutoff := time.Now().Add(-15 * time.Minute)
	oldCutoff := time.Now().Add(-14 * 24 * time.Hour)

	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		info, err := entry.Info()
		if err != nil {
			continue
		}
		name := entry.Name()
		if (strings.HasPrefix(name, "tmp_") || strings.HasPrefix(name, "aac_")) && info.ModTime().Before(staleTempCutoff) {
			_ = os.Remove(filepath.Join(cacheDir, name))
			continue
		}
		if info.ModTime().Before(oldCutoff) {
			_ = os.Remove(filepath.Join(cacheDir, name))
			vid := strings.TrimSuffix(name, ".m4a")
			db.MarkTrackLocalCached(vid, false)
			continue
		}
		files = append(files, cachedFile{name: name, size: info.Size(), modTime: info.ModTime()})
		totalSize += info.Size()
	}

	if totalSize <= maxAudioCacheBytes {
		return
	}

	// LRU: удаляем самые давно неиспользуемые файлы, пока размер не опустится до targetAudioCacheBytes
	sort.Slice(files, func(i, j int) bool {
		return files[i].modTime.Before(files[j].modTime)
	})
	for _, f := range files {
		if totalSize <= targetAudioCacheBytes {
			break
		}
		if err := os.Remove(filepath.Join(cacheDir, f.name)); err == nil {
			totalSize -= f.size
			vid := strings.TrimSuffix(f.name, ".m4a")
			db.DeleteCachedStreamURL(vid)
			db.MarkTrackLocalCached(vid, false)
		}
	}
}

func precacheAudioLibrary(tracks []models.Track, maxDownloads int) {
	cacheDir := getAudioCacheDir()
	_ = os.MkdirAll(cacheDir, 0755)
	downloaded := 0

	tryCacheOne := func(vid, target string) {
		if downloaded >= maxDownloads || vid == "" || !validVideoIDRegex.MatchString(vid) {
			return
		}
		localPath := filepath.Join(cacheDir, vid+".m4a")
		if fi, err := os.Stat(localPath); err == nil && fi.Size() > 10000 {
			db.MarkTrackLocalCached(vid, true)
			return
		}
		if target == "" {
			if strings.HasPrefix(vid, "sc_") {
				return
			}
			target = "https://www.youtube.com/watch?v=" + vid
		}
		if _, err := downloadAndCacheAudio(vid, target); err == nil {
			downloaded++
			time.Sleep(1500 * time.Millisecond)
		}
	}

	for _, t := range tracks {
		if downloaded >= maxDownloads {
			break
		}
		vid := strings.TrimSpace(t.VideoID)
		if vid == "" {
			vid = strings.TrimSpace(t.ID)
		}
		target := ""
		if strings.HasPrefix(vid, "sc_") {
			q := strings.TrimSpace(t.Artist + " " + t.Title)
			if q != "" {
				target = "scsearch1:" + q
			}
		}
		tryCacheOne(vid, target)
	}

	// Также подкачиваем треки из лайков и плейлистов пользователей
	if downloaded < maxDownloads {
		for _, ref := range db.GetUserSavedTrackRefs(30) {
			if downloaded >= maxDownloads {
				break
			}
			target := ""
			if strings.HasPrefix(ref.VideoID, "sc_") && (ref.Artist != "" || ref.Title != "") {
				target = "scsearch1:" + strings.TrimSpace(ref.Artist+" "+ref.Title)
			}
			tryCacheOne(ref.VideoID, target)
		}
	}

	if downloaded > 0 {
		log.Printf("[Music Cache] В фоне сохранено %d аудиофайлов в локальную базу (%s)", downloaded, cacheDir)
	}
}

// WarmupTrending запускается в фоне при старте и периодически обновляет ленты и локальную базу аудио
func WarmupTrending() {
	time.Sleep(2 * time.Second)
	refreshAll := func() {
		log.Println("[Music Warmup] Начало обновления лент (300+ треков в каждой категории) и локальной базы музыки...")
		animeTracks, _ := getAnimeOpeningsFeed(350)
		vkTracks, _ := getVKTopHits(350)
		spTracks, _ := getSpotifyTopHits(350)
		scTracks, _ := getSoundCloudViral(350)
		ytTracks, _ := getYouTubeTopCharts(350)
		tracks, _ := getMixedRecommendations(400)

		log.Printf("[Music Warmup] Ленты готовы: anime=%d, vk=%d, spotify=%d, soundcloud=%d, youtube=%d, mixed=%d",
			len(animeTracks), len(vkTracks), len(spTracks), len(scTracks), len(ytTracks), len(tracks))

		combinedSeed := make([]models.Track, 0, 30)
		for i := 0; i < 8 && i < len(tracks); i++ {
			combinedSeed = append(combinedSeed, tracks[i])
		}
		for i := 0; i < 8 && i < len(animeTracks); i++ {
			combinedSeed = append(combinedSeed, animeTracks[i])
		}

		if len(combinedSeed) > 0 {
			PrewarmTracks(combinedSeed, 6)
			precacheAudioLibrary(combinedSeed, 14)
		} else {
			precacheAudioLibrary(nil, 8)
		}
	}
	refreshAll()

	ticker := time.NewTicker(4 * time.Hour)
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
