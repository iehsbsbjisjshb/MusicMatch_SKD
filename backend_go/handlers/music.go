package handlers

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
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

// Парсинг строки длительности "3:45" или "1:02:30" в секунды
func parseDurationString(s string) int {
	s = strings.TrimSpace(s)
	parts := strings.Split(s, ":")
	if len(parts) == 2 {
		m, _ := strconv.Atoi(parts[0])
		sec, _ := strconv.Atoi(parts[1])
		return m*60 + sec
	} else if len(parts) == 3 {
		h, _ := strconv.Atoi(parts[0])
		m, _ := strconv.Atoi(parts[1])
		sec, _ := strconv.Atoi(parts[2])
		return h*3600 + m*60 + sec
	}
	return 0
}

// Поиск треков СПЕЦИАЛЬНО через YouTube Music API (фильтр: Songs / Песни)
func searchYouTubeMusic(query string, limit int) ([]models.Track, error) {
	reqBody := map[string]interface{}{
		"context": map[string]interface{}{
			"client": map[string]interface{}{
				"clientName":    "WEB_REMIX",
				"clientVersion": "1.20240101.01.00",
				"hl":            "ru",
				"gl":            "RU",
			},
		},
		"query":  query,
		"params": "EgWKAQIIAWoKEAUQAxAEEAkQBQ==", // Протобуф фильтра "Песни" (Songs) в YouTube Music
	}

	jsonBytes, err := json.Marshal(reqBody)
	if err != nil {
		return nil, err
	}

	req, err := http.NewRequest("POST", "https://music.youtube.com/youtubei/v1/search", bytes.NewReader(jsonBytes))
	if err != nil {
		return nil, err
	}

	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
	req.Header.Set("Referer", "https://music.youtube.com/")

	resp, err := ytmHTTPClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("ошибка запроса к YouTube Music: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("YouTube Music статус ответа: %d", resp.StatusCode)
	}

	var root struct {
		Contents struct {
			TabbedSearchResultsRenderer struct {
				Tabs []struct {
					TabRenderer struct {
						Content struct {
							SectionListRenderer struct {
								Contents []struct {
									MusicShelfRenderer struct {
										Contents []struct {
											MusicResponsiveListItemRenderer struct {
												PlaylistItemData struct {
													VideoID string `json:"videoId"`
												} `json:"playlistItemData"`
												FlexColumns []struct {
													MusicResponsiveListItemFlexColumnRenderer struct {
														Text struct {
															Runs []struct {
																Text string `json:"text"`
															} `json:"runs"`
														} `json:"text"`
													} `json:"musicResponsiveListItemFlexColumnRenderer"`
												} `json:"flexColumns"`
												Thumbnail struct {
													MusicThumbnailRenderer struct {
														Thumbnail struct {
															Thumbnails []struct {
																URL    string `json:"url"`
																Width  int    `json:"width"`
																Height int    `json:"height"`
															} `json:"thumbnails"`
														} `json:"thumbnail"`
													} `json:"musicThumbnailRenderer"`
												} `json:"thumbnail"`
											} `json:"musicResponsiveListItemRenderer"`
										} `json:"contents"`
									} `json:"musicShelfRenderer"`
								} `json:"contents"`
							} `json:"sectionListRenderer"`
						} `json:"content"`
					} `json:"tabRenderer"`
				} `json:"tabs"`
			} `json:"tabbedSearchResultsRenderer"`
		} `json:"contents"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&root); err != nil {
		return nil, fmt.Errorf("ошибка декодирования ответа YouTube Music: %w", err)
	}

	var tracks []models.Track
	tabs := root.Contents.TabbedSearchResultsRenderer.Tabs
	if len(tabs) == 0 {
		return nil, fmt.Errorf("вкладки поиска не найдены")
	}

	sections := tabs[0].TabRenderer.Content.SectionListRenderer.Contents
	for _, section := range sections {
		shelf := section.MusicShelfRenderer
		if len(shelf.Contents) == 0 {
			continue
		}

		for _, item := range shelf.Contents {
			renderer := item.MusicResponsiveListItemRenderer
			videoID := renderer.PlaylistItemData.VideoID
			if videoID == "" {
				continue
			}

			// 1. Название трека
			title := "Unknown Track"
			if len(renderer.FlexColumns) > 0 {
				runs := renderer.FlexColumns[0].MusicResponsiveListItemFlexColumnRenderer.Text.Runs
				if len(runs) > 0 && runs[0].Text != "" {
					title = runs[0].Text
				}
			}

			// 2. Исполнители, Альбом, Длительность
			artist := "Unknown Artist"
			album := ""
			durationSec := 0

			if len(renderer.FlexColumns) > 1 {
				runs := renderer.FlexColumns[1].MusicResponsiveListItemFlexColumnRenderer.Text.Runs
				var artistParts []string
				var albumParts []string
				var durationStr string
				sectionIndex := 0

				for _, run := range runs {
					t := run.Text
					if strings.TrimSpace(t) == "•" {
						sectionIndex++
						continue
					}
					if sectionIndex == 0 {
						artistParts = append(artistParts, t)
					} else if sectionIndex == 1 {
						albumParts = append(albumParts, t)
					} else if sectionIndex >= 2 {
						durationStr = t
					}
				}

				if len(artistParts) > 0 {
					artist = strings.TrimSpace(strings.Join(artistParts, ""))
				}

				albumCandidate := strings.TrimSpace(strings.Join(albumParts, ""))
				if strings.Contains(albumCandidate, ":") && durationStr == "" {
					durationStr = albumCandidate
					album = ""
				} else {
					album = albumCandidate
				}

				if durationStr != "" {
					durationSec = parseDurationString(durationStr)
				}
			}

			// 3. Обложка высокого качества (заменяем =w60-h60 на =w544-h544)
			thumbURL := ""
			var thumbs []models.TrackThumbnail
			rawThumbs := renderer.Thumbnail.MusicThumbnailRenderer.Thumbnail.Thumbnails
			for _, t := range rawThumbs {
				u := t.URL
				if strings.Contains(u, "=w") {
					u = reSizeRegex.ReplaceAllString(u, "=w544-h544")
				}
				thumbs = append(thumbs, models.TrackThumbnail{
					URL:    u,
					Width:  t.Width,
					Height: t.Height,
				})
				thumbURL = u
			}

			var trackAlbum *models.TrackAlbum
			if album != "" {
				trackAlbum = &models.TrackAlbum{Name: album}
			}

			tracks = append(tracks, models.Track{
				ID:              videoID,
				VideoID:         videoID,
				Title:           title,
				Artist:          artist,
				Artists:         []models.TrackArtist{{Name: artist}},
				Album:           trackAlbum,
				Thumbnails:      thumbs,
				ThumbnailURL:    thumbURL,
				DurationSeconds: durationSec,
				Genres:          []string{},
				Source:          "youtube",
			})

			if limit > 0 && len(tracks) >= limit {
				return tracks, nil
			}
		}
	}

	return tracks, nil
}

// Запасной поиск через yt-dlp если YouTube Music API временно недоступен
func searchYouTubeFallback(query string, limit int) ([]models.Track, error) {
	if limit <= 0 || limit > 50 {
		limit = 20
	}

	searchTarget := fmt.Sprintf("ytsearch%d:%s", limit, query)
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()

	cmd := exec.CommandContext(ctx, ytdlpPath, searchTarget, "--dump-json", "--flat-playlist", "--no-warnings")
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}

	if err := cmd.Start(); err != nil {
		return nil, err
	}

	var tracks []models.Track
	scanner := bufio.NewScanner(stdout)

	for scanner.Scan() {
		line := scanner.Bytes()
		var item struct {
			ID         string `json:"id"`
			Title      string `json:"title"`
			Uploader   string `json:"uploader"`
			Channel    string `json:"channel"`
			Duration   int    `json:"duration"`
			Thumbnails []struct {
				URL    string `json:"url"`
				Width  int    `json:"width"`
				Height int    `json:"height"`
			} `json:"thumbnails"`
		}

		if err := json.Unmarshal(line, &item); err != nil {
			continue
		}
		if item.ID == "" || strings.HasPrefix(item.ID, "UC") {
			continue
		}

		artist := item.Uploader
		if artist == "" {
			artist = item.Channel
		}
		if artist == "" {
			artist = "Unknown"
		}

		thumbURL := ""
		var thumbs []models.TrackThumbnail
		for _, t := range item.Thumbnails {
			thumbs = append(thumbs, models.TrackThumbnail{
				URL:    t.URL,
				Width:  t.Width,
				Height: t.Height,
			})
			thumbURL = t.URL
		}

		tracks = append(tracks, models.Track{
			ID:              item.ID,
			VideoID:         item.ID,
			Title:           item.Title,
			Artist:          artist,
			Artists:         []models.TrackArtist{{Name: artist}},
			Thumbnails:      thumbs,
			ThumbnailURL:    thumbURL,
			DurationSeconds: item.Duration,
			Genres:          []string{},
			Source:          "youtube",
		})
	}

	cmd.Wait()
	return tracks, nil
}

// Поиск треков через SoundCloud API (через yt-dlp scsearch)
func searchSoundCloud(query string, limit int) ([]models.Track, error) {
	if limit <= 0 || limit > 50 {
		limit = 15
	}

	searchTarget := fmt.Sprintf("scsearch%d:%s", limit, query)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	cmd := exec.CommandContext(ctx, ytdlpPath, searchTarget, "--dump-json", "--flat-playlist", "--no-warnings")
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}

	if err := cmd.Start(); err != nil {
		return nil, err
	}

	var tracks []models.Track
	scanner := bufio.NewScanner(stdout)
	buf := make([]byte, 256*1024)
	scanner.Buffer(buf, 2*1024*1024)

	for scanner.Scan() {
		line := scanner.Bytes()
		var item struct {
			ID         interface{} `json:"id"`
			Title      string      `json:"title"`
			Uploader   string      `json:"uploader"`
			Artist     string      `json:"artist"`
			Duration   float64     `json:"duration"`
			Thumbnails []struct {
				URL    string `json:"url"`
				Width  int    `json:"width"`
				Height int    `json:"height"`
			} `json:"thumbnails"`
		}

		if err := json.Unmarshal(line, &item); err != nil {
			continue
		}

		rawID := strings.TrimSpace(fmt.Sprintf("%v", item.ID))
		if rawID == "" || rawID == "<nil>" {
			continue
		}

		trackID := "sc_" + rawID
		artist := strings.TrimSpace(item.Artist)
		if artist == "" {
			artist = strings.TrimSpace(item.Uploader)
		}
		if artist == "" {
			artist = "SoundCloud"
		}

		thumbURL := ""
		var thumbs []models.TrackThumbnail
		for _, t := range item.Thumbnails {
			thumbs = append(thumbs, models.TrackThumbnail{
				URL:    t.URL,
				Width:  t.Width,
				Height: t.Height,
			})
			if t.URL != "" && (thumbURL == "" || strings.Contains(t.URL, "t500x500") || strings.Contains(t.URL, "t300x300") || strings.Contains(t.URL, "large")) {
				thumbURL = t.URL
			}
		}
		if thumbURL == "" && len(thumbs) > 0 {
			thumbURL = thumbs[len(thumbs)-1].URL
		}
		if strings.Contains(thumbURL, "default_avatar") {
			thumbURL = ""
		}

		tracks = append(tracks, models.Track{
			ID:              trackID,
			VideoID:         trackID,
			Title:           item.Title,
			Artist:          artist,
			Artists:         []models.TrackArtist{{Name: artist}},
			Thumbnails:      thumbs,
			ThumbnailURL:    thumbURL,
			DurationSeconds: int(item.Duration),
			Genres:          []string{},
			Source:          "soundcloud",
		})
	}

	_ = cmd.Wait()
	return tracks, nil
}

// Главная функция поиска музыки (поддерживает source: all, youtube, soundcloud + RAM-кэш + таймаут SoundCloud)
func searchMusicWithSource(query, source string, limit int) ([]models.Track, error) {
	if limit <= 0 || limit > 50 {
		limit = 20
	}
	source = strings.ToLower(strings.TrimSpace(source))
	if source != "youtube" && source != "soundcloud" {
		source = "all"
	}

	cacheKey := source + ":" + strings.ToLower(strings.TrimSpace(query))
	searchCacheMu.RLock()
	cachedItem, hasCached := searchCache[cacheKey]
	searchCacheMu.RUnlock()
	if hasCached && len(cachedItem.tracks) > 0 && time.Now().Before(cachedItem.expiresAt) {
		return sliceLimitTracks(cachedItem.tracks, limit), nil
	}

	var (
		ytTracks []models.Track
		scTracks []models.Track
		ytDone   = make(chan struct{})
		scDone   = make(chan struct{})
	)

	if source == "all" || source == "youtube" {
		go func() {
			defer close(ytDone)
			tracks, err := searchYouTubeMusic(query, limit)
			if err != nil || len(tracks) == 0 {
				tracks, _ = searchYouTubeFallback(query, limit)
			}
			for i := range tracks {
				if tracks[i].Source == "" {
					tracks[i].Source = "youtube"
				}
			}
			ytTracks = tracks
		}()
	} else {
		close(ytDone)
	}

	if source == "all" || source == "soundcloud" {
		go func() {
			defer close(scDone)
			scLimit := limit
			if scLimit > 10 {
				scLimit = 10
			}
			if source == "all" {
				scLimit = limit / 2
				if scLimit < 5 {
					scLimit = 5
				}
			}
			tracks, err := searchSoundCloud(query, scLimit)
			if err == nil {
				scTracks = tracks
			} else {
				log.Printf("[Music] Ошибка поиска SoundCloud: %v", err)
			}
		}()
	} else {
		close(scDone)
	}

	<-ytDone
	if source == "all" && len(ytTracks) > 0 {
		// Если YouTube уже ответил, ждём SoundCloud максимум 6 секунд, чтобы не ронять весь поиск
		select {
		case <-scDone:
		case <-time.After(6 * time.Second):
			log.Printf("[Music] SoundCloud не успел за 6s для %q — отдаём YouTube", query)
		}
	} else {
		<-scDone
	}

	// Чередование результатов для баланса двух платформ (1: YouTube, 2: SoundCloud, ...)
	var combined []models.Track
	maxLen := len(ytTracks)
	if len(scTracks) > maxLen {
		maxLen = len(scTracks)
	}

	for i := 0; i < maxLen; i++ {
		if i < len(ytTracks) {
			combined = append(combined, ytTracks[i])
		}
		if i < len(scTracks) {
			combined = append(combined, scTracks[i])
		}
	}

	if len(combined) == 0 {
		return nil, fmt.Errorf("треки не найдены")
	}

	searchCacheMu.Lock()
	searchCache[cacheKey] = homeFeedCacheItem{
		tracks:    combined,
		expiresAt: time.Now().Add(15 * time.Minute),
	}
	searchCacheMu.Unlock()

	if limit > 0 && len(combined) > limit {
		combined = combined[:limit]
	}

	return combined, nil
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

// Извлечение прямой ссылки на аудиопоток с двухуровневым кешем (RAM + SQLite) и Singleflight
func extractAudioURL(videoID string) (string, error) {
	return extractAudioURLWithHint(videoID, "", "")
}

func extractAudioURLWithHint(videoID, titleHint, artistHint string) (string, error) {
	videoID = strings.TrimSpace(videoID)
	if !validVideoIDRegex.MatchString(videoID) {
		return "", fmt.Errorf("недопустимый формат идентификатора трека")
	}

	// 1. Проверяем сверхбыстрый RAM кеш (0 миллисекунд)
	streamCacheMu.RLock()
	item, ok := streamCache[videoID]
	streamCacheMu.RUnlock()
	if ok && time.Now().Before(item.expiresAt) {
		if strings.HasPrefix(item.url, "local:") {
			p := strings.TrimPrefix(item.url, "local:")
			if fi, err := os.Stat(p); err == nil && fi.Size() > 10000 {
				return item.url, nil
			}
		} else {
			return item.url, nil
		}
	}

	// 2. Проверяем персистентный SQLite кеш (0.5 миллисекунды)
	if dbURL, found := db.GetCachedStreamURL(videoID); found && dbURL != "" {
		if strings.HasPrefix(dbURL, "local:") {
			p := strings.TrimPrefix(dbURL, "local:")
			if fi, err := os.Stat(p); err == nil && fi.Size() > 10000 {
				streamCacheMu.Lock()
				streamCache[videoID] = streamCacheItem{
					url:       dbURL,
					expiresAt: time.Now().Add(72 * time.Hour),
				}
				streamCacheMu.Unlock()
				return dbURL, nil
			}
		} else {
			streamCacheMu.Lock()
			streamCache[videoID] = streamCacheItem{
				url:       dbURL,
				expiresAt: time.Now().Add(4 * time.Hour),
			}
			streamCacheMu.Unlock()
			return dbURL, nil
		}
	}

	// 3. Защита от дублирующих параллельных запусков yt-dlp (Singleflight)
	inflightMu.Lock()
	if c, inProgress := inflight[videoID]; inProgress {
		inflightMu.Unlock()
		c.wg.Wait()
		return c.val, c.err
	}
	c := &callGroup{}
	c.wg.Add(1)
	inflight[videoID] = c
	inflightMu.Unlock()

	defer func() {
		inflightMu.Lock()
		delete(inflight, videoID)
		inflightMu.Unlock()
		c.wg.Done()
	}()

	// 4. SoundCloud треки (загружаем и кешируем локально для мгновенного стриминга и поддержки перемотки)
	if strings.HasPrefix(videoID, "sc_") {
		rawID := strings.TrimPrefix(videoID, "sc_")
		resURL, err := downloadAndCacheAudio(videoID, fmt.Sprintf("https://api.soundcloud.com/tracks/%s", rawID))
		if err != nil {
			c.err = err
			return "", err
		}
		c.val = resURL
		return resURL, nil
	}

	// 5. Оптимизированный запуск yt-dlp (ограничен семафором для защиты CPU/RAM)
	videoURL := fmt.Sprintf("https://www.youtube.com/watch?v=%s", videoID)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()

	select {
	case ytdlpSem <- struct{}{}:
	case <-ctx.Done():
		c.err = fmt.Errorf("сервер перегружен, попробуйте позже")
		return "", c.err
	}

	cmd := exec.CommandContext(ctx, ytdlpPath,
		"--no-playlist",
		"--no-warnings",
		"-f", "140/251/ba/b",
		"--extractor-args", "youtube:player_client=tv,android_vr,web_safari",
		"-g",
		videoURL,
	)
	var out bytes.Buffer
	var errBuf bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &errBuf

	runErr := cmd.Run()
	<-ytdlpSem

	directURL := ""
	if runErr == nil {
		raw := strings.TrimSpace(out.String())
		lines := strings.Split(raw, "\n")
		if len(lines) > 0 {
			directURL = strings.TrimSpace(lines[0])
		}
	}

	// Обязательно проверяем, что прямая ссылка googlevideo реально отдаёт 200/206 с текущего IP (а не 403)
	probeOK := false
	if runErr == nil && directURL != "" {
		probeOK = probeDirectAudioURL(directURL)
		if !probeOK {
			log.Printf("[Stream] googlevideo probe failed (403/unavailable) для %s, включаем SoundCloud fallback", videoID)
		}
	} else {
		log.Printf("[Stream] yt-dlp YouTube fallback для %s: err=%v, stderr=%s", videoID, runErr, strings.TrimSpace(errBuf.String()))
	}

	if !probeOK {
		if scRes, scErr := fallbackYouTubeToSoundCloud(videoID, titleHint, artistHint); scErr == nil {
			c.val = scRes
			return scRes, nil
		} else {
			log.Printf("[Stream] SoundCloud fallback для %s не удался: %v", videoID, scErr)
		}
		if runErr != nil {
			c.err = fmt.Errorf("ошибка yt-dlp: %w", runErr)
		} else {
			c.err = fmt.Errorf("источник аудио недоступен (403)")
		}
		return "", c.err
	}

	exp := time.Now().Add(5 * time.Hour)

	// Сохраняем в RAM кеш
	streamCacheMu.Lock()
	streamCache[videoID] = streamCacheItem{
		url:       directURL,
		expiresAt: exp,
	}
	streamCacheMu.Unlock()

	// Сохраняем в SQLite кеш (для мгновенного старта после перезапусков)
	db.SetCachedStreamURL(videoID, directURL, exp.Unix())

	c.val = directURL
	return directURL, nil
}

func probeDirectAudioURL(directURL string) bool {
	if directURL == "" {
		return false
	}
	if strings.HasPrefix(directURL, "local:") {
		return true
	}
	if strings.Contains(directURL, "mime=video") {
		return false
	}
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()

	// Важно: тестируем именно обычный GET без Range (как при проксировании без Range и скачивании для Telegram),
	// потому что ряд googlevideo-ссылок отдаёт 206 по bytes=0-1023, но падает с 403 при полном GET/HEAD.
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, directURL, nil)
	if err != nil {
		return false
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")

	resp, err := audioProxyClient.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return false
	}
	ct := strings.ToLower(resp.Header.Get("Content-Type"))
	if strings.HasPrefix(ct, "video/") || strings.Contains(ct, "text/html") {
		return false
	}
	var peek [16]byte
	n, _ := io.ReadAtLeast(resp.Body, peek[:], 1)
	return n > 0
}

func fetchYouTubeOEmbedInfo(videoID string) (title string, author string) {
	oembedURL := "https://www.youtube.com/oembed?url=" + url.QueryEscape("https://www.youtube.com/watch?v="+videoID) + "&format=json"
	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Get(oembedURL)
	if err != nil {
		return "", ""
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", ""
	}
	var data struct {
		Title      string `json:"title"`
		AuthorName string `json:"author_name"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 64*1024)).Decode(&data); err != nil {
		return "", ""
	}
	return strings.TrimSpace(data.Title), strings.TrimSpace(data.AuthorName)
}

func buildSoundCloudFallbackQueries(titleHint, artistHint, oembedTitle, oembedAuthor string) []string {
	seen := make(map[string]struct{})
	var queries []string
	add := func(q string) {
		clean := strings.TrimSpace(q)
		if clean == "" {
			return
		}
		key := strings.ToLower(clean)
		if _, exists := seen[key]; exists {
			return
		}
		seen[key] = struct{}{}
		queries = append(queries, clean)
	}

	if artistHint != "" && titleHint != "" {
		add(artistHint + " " + titleHint)
		// Если в артисте перечислено несколько имён через запятую или " и ", пробуем первого артиста
		primaryArtist := artistHint
		for _, sep := range []string{",", " и ", " & ", " feat", " ft."} {
			if idx := strings.Index(strings.ToLower(primaryArtist), sep); idx > 0 {
				primaryArtist = primaryArtist[:idx]
				break
			}
		}
		primaryArtist = strings.TrimSpace(primaryArtist)
		if primaryArtist != "" && primaryArtist != artistHint {
			add(primaryArtist + " " + titleHint)
		}
	}
	if oembedTitle != "" {
		if oembedAuthor != "" && !strings.Contains(strings.ToLower(oembedTitle), strings.ToLower(oembedAuthor)) && !strings.Contains(strings.ToLower(oembedAuthor), "topic") {
			add(oembedAuthor + " " + oembedTitle)
		}
		add(oembedTitle)
	}
	if titleHint != "" {
		add(titleHint)
	}
	return queries
}

func fallbackYouTubeToSoundCloud(videoID, titleHint, artistHint string) (string, error) {
	oTitle, oAuthor := fetchYouTubeOEmbedInfo(videoID)
	queries := buildSoundCloudFallbackQueries(titleHint, artistHint, oTitle, oAuthor)
	if len(queries) == 0 {
		return "", fmt.Errorf("не удалось определить название трека для SoundCloud fallback")
	}

	var lastErr error
	for _, q := range queries {
		if scRes, err := downloadAndCacheAudio(videoID, "scsearch1:"+q); err == nil {
			log.Printf("[Stream] SoundCloud fallback успешен для %s по запросу %q", videoID, q)
			return scRes, nil
		} else {
			lastErr = err
		}
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("трек не найден в SoundCloud")
	}
	return "", lastErr
}

func isMP4OrMP3Header(head []byte) bool {
	if len(head) >= 8 && string(head[4:8]) == "ftyp" {
		return true
	}
	if len(head) >= 3 && string(head[:3]) == "ID3" {
		return true
	}
	if len(head) >= 2 && head[0] == 0xFF && (head[1]&0xE0) == 0xE0 {
		return true
	}
	return false
}

func downloadAndCacheAudio(videoID, ytdlpTarget string) (string, error) {
	if err := os.MkdirAll("audio_cache", 0755); err != nil {
		return "", err
	}
	localPath := filepath.Join("audio_cache", videoID+".m4a")
	if fi, err := os.Stat(localPath); err == nil && fi.Size() > 10000 {
		resURL := "local:" + localPath
		exp := time.Now().Add(72 * time.Hour)
		streamCacheMu.Lock()
		streamCache[videoID] = streamCacheItem{url: resURL, expiresAt: exp}
		streamCacheMu.Unlock()
		db.SetCachedStreamURL(videoID, resURL, exp.Unix())
		return resURL, nil
	}

	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()

	tmpPath := filepath.Join("audio_cache", fmt.Sprintf("tmp_%s_%d.raw", videoID, time.Now().UnixNano()))
	cmd := exec.CommandContext(ctx, ytdlpPath,
		"--no-playlist",
		"--no-warnings",
		"-f", "bestaudio[ext=m4a]/bestaudio[ext=mp3]/bestaudio/best",
		"-o", tmpPath,
		ytdlpTarget,
	)
	var errBuf bytes.Buffer
	cmd.Stderr = &errBuf

	if err := cmd.Run(); err != nil {
		_ = os.Remove(tmpPath)
		return "", fmt.Errorf("ошибка загрузки аудио (%s): %w (%s)", ytdlpTarget, err, strings.TrimSpace(errBuf.String()))
	}

	if fi, err := os.Stat(tmpPath); err != nil || fi.Size() < 5000 {
		_ = os.Remove(tmpPath)
		return "", fmt.Errorf("не удалось сохранить аудиопоток")
	}

	// Проверяем заголовок: если yt-dlp скачал webm/opus, перекодируем в AAC .m4a для полной совместимости с Telegram/iOS/Safari
	finalTmp := tmpPath
	head := make([]byte, 16)
	if f, err := os.Open(tmpPath); err == nil {
		n, _ := f.Read(head)
		_ = f.Close()
		if n > 0 && !isMP4OrMP3Header(head[:n]) {
			aacTmp := filepath.Join("audio_cache", fmt.Sprintf("aac_%s_%d.m4a", videoID, time.Now().UnixNano()))
			ffCtx, ffCancel := context.WithTimeout(context.Background(), 35*time.Second)
			ffCmd := exec.CommandContext(ffCtx, "ffmpeg",
				"-y", "-v", "error",
				"-i", tmpPath,
				"-vn", "-c:a", "aac", "-b:a", "128k",
				"-movflags", "+faststart",
				aacTmp,
			)
			ffErr := ffCmd.Run()
			ffCancel()
			if ffErr == nil {
				if fi, err := os.Stat(aacTmp); err == nil && fi.Size() > 5000 {
					_ = os.Remove(tmpPath)
					finalTmp = aacTmp
				} else {
					_ = os.Remove(aacTmp)
				}
			} else {
				_ = os.Remove(aacTmp)
			}
		}
	}

	_ = os.Remove(localPath)
	if err := os.Rename(finalTmp, localPath); err != nil {
		localPath = finalTmp
	}

	resURL := "local:" + localPath
	exp := time.Now().Add(72 * time.Hour)
	streamCacheMu.Lock()
	streamCache[videoID] = streamCacheItem{url: resURL, expiresAt: exp}
	streamCacheMu.Unlock()
	db.SetCachedStreamURL(videoID, resURL, exp.Unix())
	return resURL, nil
}

// GET /music/search?q=...&source=all|youtube|soundcloud&min_dur=...&max_dur=...&sort=...&limit=20
func MusicSearchHandler(w http.ResponseWriter, r *http.Request) {
	q := sanitizeServerPayload(r.URL.Query().Get("q"))
	if q == "" {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusBadRequest)
		json.NewEncoder(w).Encode(map[string]string{"detail": "Параметр q обязателен"})
		return
	}
	if len(q) > 120 {
		q = q[:120]
	}

	limit := 20
	if l := r.URL.Query().Get("limit"); l != "" {
		if val, err := strconv.Atoi(l); err == nil && val > 0 && val <= 50 {
			limit = val
		}
	}

	source := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("source")))
	tracks, err := searchMusicWithSource(q, source, limit)
	if err != nil {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusInternalServerError)
		json.NewEncoder(w).Encode(map[string]string{"detail": fmt.Sprintf("Ошибка поиска: %s", err.Error())})
		return
	}

	// Фильтр по длительности (min_dur / max_dur в секундах)
	minDur, _ := strconv.Atoi(r.URL.Query().Get("min_dur"))
	maxDur, _ := strconv.Atoi(r.URL.Query().Get("max_dur"))
	if minDur > 0 || maxDur > 0 {
		filtered := make([]models.Track, 0, len(tracks))
		for _, t := range tracks {
			if minDur > 0 && t.DurationSeconds < minDur {
				continue
			}
			if maxDur > 0 && t.DurationSeconds > maxDur {
				continue
			}
			filtered = append(filtered, t)
		}
		tracks = filtered
	}

	// Сортировка результатов
	sortParam := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("sort")))
	switch sortParam {
	case "duration_asc":
		sort.SliceStable(tracks, func(i, j int) bool {
			return tracks[i].DurationSeconds < tracks[j].DurationSeconds
		})
	case "duration_desc":
		sort.SliceStable(tracks, func(i, j int) bool {
			return tracks[i].DurationSeconds > tracks[j].DurationSeconds
		})
	case "title":
		sort.SliceStable(tracks, func(i, j int) bool {
			return strings.ToLower(tracks[i].Title) < strings.ToLower(tracks[j].Title)
		})
	}

	// Сразу в фоне прогреваем первые 3 трека из результатов поиска
	PrewarmTracks(tracks, 3)

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"query":   q,
		"source":  source,
		"results": tracks,
	})
}

// GET /music/stream-url?video_id=...
func MusicStreamURLHandler(w http.ResponseWriter, r *http.Request) {
	videoID := r.URL.Query().Get("video_id")
	if videoID == "" {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusBadRequest)
		json.NewEncoder(w).Encode(map[string]string{"detail": "video_id обязателен"})
		return
	}

	audioURL, err := extractAudioURL(videoID)
	if err != nil {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusInternalServerError)
		json.NewEncoder(w).Encode(map[string]string{"detail": err.Error()})
		return
	}

	if strings.HasPrefix(audioURL, "local:") {
		audioURL = fmt.Sprintf("/music/stream/%s", videoID)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{
		"url": audioURL,
	})
}

// GET /music/prewarm?video_id=...
func MusicPrewarmHandler(w http.ResponseWriter, r *http.Request) {
	videoID := r.URL.Query().Get("video_id")
	if videoID != "" && validVideoIDRegex.MatchString(videoID) {
		go func(id string) {
			_, _ = extractAudioURL(id)
		}(videoID)
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	json.NewEncoder(w).Encode(map[string]bool{"queued": true})
}

// GET /music/stream/{video_id}
func serveLocalAudioFile(w http.ResponseWriter, r *http.Request, videoID, localPath string) {
	if w.Header().Get("Access-Control-Allow-Origin") == "" {
		w.Header().Set("Access-Control-Allow-Origin", "*")
	}
	w.Header().Set("Cross-Origin-Resource-Policy", "cross-origin")
	w.Header().Set("Access-Control-Allow-Methods", "GET, HEAD, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Range, Origin, Accept")
	w.Header().Set("Access-Control-Expose-Headers", "Content-Length, Content-Range, Accept-Ranges, Content-Disposition")
	w.Header().Set("Accept-Ranges", "bytes")
	w.Header().Set("Cache-Control", "public, max-age=86400, immutable")
	w.Header().Set("Content-Type", "audio/mp4")
	if r.URL.Query().Get("download") == "1" || strings.HasPrefix(r.URL.Path, "/music/download/") {
		fname := sanitizeDownloadFilename(r.URL.Query().Get("title"))
		if fname == "file" {
			fname = videoID
		}
		if !strings.HasSuffix(strings.ToLower(fname), ".m4a") {
			fname += ".m4a"
		}
		w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, fname))
	}
	http.ServeFile(w, r, localPath)
}

func MusicStreamProxyHandler(w http.ResponseWriter, r *http.Request) {
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) < 3 || parts[2] == "" {
		http.Error(w, "video_id не указан", http.StatusBadRequest)
		return
	}
	videoID := parts[2]
	titleHint := strings.TrimSpace(r.URL.Query().Get("title"))

	audioURL, err := extractAudioURLWithHint(videoID, titleHint, "")
	if err != nil {
		http.Error(w, fmt.Sprintf("Ошибка получения аудио: %v", err), http.StatusInternalServerError)
		return
	}

	if strings.HasPrefix(audioURL, "local:") {
		localPath := filepath.Join("audio_cache", filepath.Base(strings.TrimPrefix(audioURL, "local:")))
		serveLocalAudioFile(w, r, videoID, localPath)
		return
	}

	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, audioURL, nil)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}

	if rangeHeader := r.Header.Get("Range"); rangeHeader != "" {
		req.Header.Set("Range", rangeHeader)
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")

	resp, err := audioProxyClient.Do(req)
	if err != nil {
		http.Error(w, fmt.Sprintf("Ошибка прокси: %v", err), http.StatusBadGateway)
		return
	}

	// Если прямая ссылка googlevideo протухла (403/410), сбрасываем кэш и переизвлекаем (включая SoundCloud fallback)
	if resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusGone {
		resp.Body.Close()
		streamCacheMu.Lock()
		delete(streamCache, videoID)
		streamCacheMu.Unlock()
		db.DeleteCachedStreamURL(videoID)

		if refreshedURL, refreshErr := extractAudioURLWithHint(videoID, titleHint, ""); refreshErr == nil && refreshedURL != "" {
			if strings.HasPrefix(refreshedURL, "local:") {
				localPath := filepath.Join("audio_cache", filepath.Base(strings.TrimPrefix(refreshedURL, "local:")))
				serveLocalAudioFile(w, r, videoID, localPath)
				return
			}
			if retryReq, reqErr := http.NewRequestWithContext(r.Context(), http.MethodGet, refreshedURL, nil); reqErr == nil {
				if rangeHeader := r.Header.Get("Range"); rangeHeader != "" {
					retryReq.Header.Set("Range", rangeHeader)
				}
				retryReq.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
				if retryResp, retryErr := audioProxyClient.Do(retryReq); retryErr == nil {
					resp = retryResp
				}
			}
		}

		if resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusGone {
			resp.Body.Close()
			if scRes, scErr := fallbackYouTubeToSoundCloud(videoID, titleHint, ""); scErr == nil && strings.HasPrefix(scRes, "local:") {
				localPath := filepath.Join("audio_cache", filepath.Base(strings.TrimPrefix(scRes, "local:")))
				serveLocalAudioFile(w, r, videoID, localPath)
				return
			}
			http.Error(w, "Аудиопоток временно недоступен от источника", http.StatusBadGateway)
			return
		}
	}
	defer resp.Body.Close()

	if w.Header().Get("Access-Control-Allow-Origin") == "" {
		w.Header().Set("Access-Control-Allow-Origin", "*")
	}
	w.Header().Set("Cross-Origin-Resource-Policy", "cross-origin")
	w.Header().Set("Access-Control-Allow-Methods", "GET, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Range, Origin, Accept")
	w.Header().Set("Access-Control-Expose-Headers", "Content-Length, Content-Range, Accept-Ranges, Content-Disposition")
	w.Header().Set("Accept-Ranges", "bytes")
	w.Header().Set("Cache-Control", "public, max-age=14400, immutable")

	if r.URL.Query().Get("download") == "1" || strings.HasPrefix(r.URL.Path, "/music/download/") {
		fname := sanitizeDownloadFilename(r.URL.Query().Get("title"))
		if fname == "file" {
			fname = videoID
		}
		if !strings.HasSuffix(strings.ToLower(fname), ".m4a") {
			fname += ".m4a"
		}
		w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, fname))
	}

	if ct := resp.Header.Get("Content-Type"); ct != "" {
		w.Header().Set("Content-Type", ct)
	} else {
		w.Header().Set("Content-Type", "audio/mp4")
	}

	if cr := resp.Header.Get("Content-Range"); cr != "" {
		w.Header().Set("Content-Range", cr)
	}
	if cl := resp.Header.Get("Content-Length"); cl != "" {
		w.Header().Set("Content-Length", cl)
	}

	w.WriteHeader(resp.StatusCode)

	// Немедленный сброс заголовков в сокет, чтобы плеер мгновенно начал декодирование
	if flusher, ok := w.(http.Flusher); ok {
		flusher.Flush()
	}

	// Потоковая передача данных с эффективным буфером 64 КБ
	buf := make([]byte, 64*1024)
	io.CopyBuffer(w, resp.Body, buf)
}

// Топ-хиты Spotify (мировые вирусные треки с тегом spotify)
func getSpotifyTopHits(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("spotify", limit, func() ([]models.Track, error) {
		tracks, err := searchYouTubeMusic("Spotify Top Hits", 20)
		if err != nil || len(tracks) == 0 {
			tracks, err = searchYouTubeFallback("Spotify Top Hits", 20)
		}
		if err != nil || len(tracks) == 0 {
			return nil, fmt.Errorf("spotify feed unavailable")
		}
		for i := range tracks {
			tracks[i].Source = "spotify"
		}
		return tracks, nil
	})
}

// Вирусные треки SoundCloud (фонк, ремиксы, эксклюзивы)
func getSoundCloudViral(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("soundcloud", limit, func() ([]models.Track, error) {
		tracks, err := searchSoundCloud("phonk viral remix", 12)
		if err != nil || len(tracks) == 0 {
			tracks, err = searchSoundCloud("top hits", 12)
		}
		if err != nil || len(tracks) == 0 {
			return nil, fmt.Errorf("soundcloud feed unavailable")
		}
		return tracks, nil
	})
}

// Чарты YouTube Music
func getYouTubeTopCharts(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("youtube", limit, func() ([]models.Track, error) {
		tracks, err := searchYouTubeMusic("топ чарт хиты", 20)
		if err != nil || len(tracks) == 0 {
			tracks, err = searchYouTubeFallback("мировые хиты чарт", 20)
		}
		if err != nil || len(tracks) == 0 {
			return nil, fmt.Errorf("youtube feed unavailable")
		}
		for i := range tracks {
			tracks[i].Source = "youtube"
		}
		return tracks, nil
	})
}

// Смешанные рекомендации из разных стримингов (Spotify + SoundCloud + YouTube Music)
func getMixedRecommendations(limit int) ([]models.Track, error) {
	return fetchHomeFeedSingleflight("mixed", limit, func() ([]models.Track, error) {
		var (
			spTracks []models.Track
			scTracks []models.Track
			ytTracks []models.Track
			wg       sync.WaitGroup
		)

		wg.Add(3)
		go func() {
			defer wg.Done()
			if t, err := getSpotifyTopHits(10); err == nil {
				spTracks = t
			}
		}()
		go func() {
			defer wg.Done()
			if t, err := getSoundCloudViral(10); err == nil {
				scTracks = t
			}
		}()
		go func() {
			defer wg.Done()
			if t, err := getYouTubeTopCharts(10); err == nil {
				ytTracks = t
			}
		}()
		wg.Wait()

		maxLen := len(spTracks)
		if len(scTracks) > maxLen {
			maxLen = len(scTracks)
		}
		if len(ytTracks) > maxLen {
			maxLen = len(ytTracks)
		}

		var combined []models.Track
		for i := 0; i < maxLen; i++ {
			if i < len(spTracks) {
				combined = append(combined, spTracks[i])
			}
			if i < len(scTracks) {
				combined = append(combined, scTracks[i])
			}
			if i < len(ytTracks) {
				combined = append(combined, ytTracks[i])
			}
		}

		if len(combined) == 0 {
			return nil, fmt.Errorf("не удалось загрузить смешанные рекомендации")
		}
		return combined, nil
	})
}

func loadFeedBySource(src string, limit int) ([]models.Track, error) {
	switch src {
	case "spotify":
		return getSpotifyTopHits(limit)
	case "soundcloud":
		return getSoundCloudViral(limit)
	case "youtube":
		return getYouTubeTopCharts(limit)
	default:
		return getMixedRecommendations(limit)
	}
}

// GET /music/recommendations?source=all|spotify|soundcloud|youtube&limit=24
func MusicRecommendationsHandler(w http.ResponseWriter, r *http.Request) {
	src := r.URL.Query().Get("source")
	limit := 24
	if l := r.URL.Query().Get("limit"); l != "" {
		if val, err := strconv.Atoi(l); err == nil && val > 0 && val <= 50 {
			limit = val
		}
	}

	tracks, err := loadFeedBySource(src, limit)
	if err != nil || len(tracks) == 0 {
		tracks = getFallbackFeedTracks(src, limit)
	} else {
		PrewarmTracks(tracks, 4)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"source": src,
		"tracks": tracks,
	})
}

// GET /music/trending?source=all|spotify|soundcloud|youtube&limit=15
func MusicTrendingHandler(w http.ResponseWriter, r *http.Request) {
	src := r.URL.Query().Get("source")
	limit := 15
	if l := r.URL.Query().Get("limit"); l != "" {
		if val, err := strconv.Atoi(l); err == nil && val > 0 && val <= 50 {
			limit = val
		}
	}

	tracks, err := loadFeedBySource(src, limit)
	if err != nil || len(tracks) == 0 {
		tracks = getFallbackFeedTracks(src, limit)
	} else {
		PrewarmTracks(tracks, 4)
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"source": src,
		"tracks": tracks,
	})
}

// GET /music/soundcloud-viral
func MusicSoundCloudViralHandler(w http.ResponseWriter, r *http.Request) {
	tracks, err := getSoundCloudViral(15)
	if err != nil {
		tracks = []models.Track{}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
	})
}

// GET /music/spotify-hits
func MusicSpotifyHitsHandler(w http.ResponseWriter, r *http.Request) {
	tracks, err := getSpotifyTopHits(15)
	if err != nil {
		tracks = []models.Track{}
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
	})
}

// GET /music/metadata
func MusicMetadataHandler(w http.ResponseWriter, r *http.Request) {
	artist := sanitizeServerPayload(r.URL.Query().Get("artist"))
	title := sanitizeServerPayload(r.URL.Query().Get("title"))
	if len(artist) > 120 {
		artist = artist[:120]
	}
	if len(title) > 120 {
		title = title[:120]
	}

	if artist == "" || title == "" {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{"found": false})
		return
	}

	apiURL := fmt.Sprintf(
		"https://musicbrainz.org/ws/2/recording?query=artist:%s+AND+recording:%s&fmt=json&limit=1",
		url.QueryEscape(artist),
		url.QueryEscape(title),
	)

	req, _ := http.NewRequest(http.MethodGet, apiURL, nil)
	req.Header.Set("User-Agent", "MusicMatch/1.0 (contact@musicmatch.app)")

	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{"found": false})
		return
	}
	defer resp.Body.Close()

	var mbData struct {
		Recordings []struct {
			ID           string `json:"id"`
			Title        string `json:"title"`
			ArtistCredit []struct {
				Artist struct {
					Name string `json:"name"`
				} `json:"artist"`
			} `json:"artist-credit"`
			Releases []struct {
				Title string `json:"title"`
				Date  string `json:"date"`
			} `json:"releases"`
			Tags []struct {
				Name  string `json:"name"`
				Count int    `json:"count"`
			} `json:"tags"`
		} `json:"recordings"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&mbData); err != nil || len(mbData.Recordings) == 0 {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{"found": false})
		return
	}

	rec := mbData.Recordings[0]
	year := ""
	release := ""
	if len(rec.Releases) > 0 {
		release = rec.Releases[0].Title
		if len(rec.Releases[0].Date) >= 4 {
			year = rec.Releases[0].Date[:4]
		}
	}

	var genres []string
	for _, t := range rec.Tags {
		if t.Count > 0 {
			genres = append(genres, t.Name)
		}
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"found":   true,
		"mbid":    rec.ID,
		"title":   rec.Title,
		"artist":  artist,
		"release": release,
		"year":    year,
		"genres":  genres,
	})
}

// POST /music/like — поставить/снять лайк треку (JWT обязателен)
func MusicLikeHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodPost {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}
	if db.DB == nil {
		sendJSONError(w, "База данных недоступна", http.StatusInternalServerError)
		return
	}

	var req struct {
		Track   models.Track `json:"track"`
		TrackID string       `json:"track_id,omitempty"`
		Liked   *bool        `json:"liked,omitempty"`
	}
	if err := decodeJSONLimited(w, r, &req, 32*1024); err != nil {
		sendJSONError(w, "Неверный JSON", http.StatusBadRequest)
		return
	}

	track := req.Track
	trackID := strings.TrimSpace(track.ID)
	if trackID == "" {
		trackID = strings.TrimSpace(track.VideoID)
	}
	if trackID == "" {
		trackID = strings.TrimSpace(req.TrackID)
	}
	if trackID == "" || len(trackID) > 128 {
		sendJSONError(w, "Некорректный ID трека", http.StatusBadRequest)
		return
	}

	track.ID = trackID
	if strings.TrimSpace(track.VideoID) == "" {
		track.VideoID = trackID
	}
	track.Title = sanitizeServerPayload(track.Title)
	if len(track.Title) > 200 {
		track.Title = track.Title[:200]
	}
	track.Artist = sanitizeServerPayload(track.Artist)
	if len(track.Artist) > 200 {
		track.Artist = track.Artist[:200]
	}
	if track.Source == "" {
		if strings.HasPrefix(trackID, "sc_") {
			track.Source = "soundcloud"
		} else {
			track.Source = "youtube"
		}
	}

	var exists int
	_ = db.DB.QueryRow(`SELECT COUNT(*) FROM liked_tracks WHERE user_id = ? AND track_id = ?`, callerID, trackID).Scan(&exists)

	targetLiked := exists == 0
	if req.Liked != nil {
		targetLiked = *req.Liked
	}

	if targetLiked {
		if track.Title == "" {
			track.Title = "Unknown Track"
		}
		if track.Artist == "" {
			track.Artist = "Unknown Artist"
		}
		rawBytes, err := json.Marshal(track)
		if err != nil {
			sendJSONError(w, "Ошибка сериализации трека", http.StatusInternalServerError)
			return
		}
		_, err = db.DB.Exec(
			`INSERT INTO liked_tracks (user_id, track_id, track_json, created_at)
			 VALUES (?, ?, ?, CURRENT_TIMESTAMP)
			 ON CONFLICT(user_id, track_id) DO UPDATE SET track_json=excluded.track_json, created_at=CURRENT_TIMESTAMP`,
			callerID, trackID, string(rawBytes),
		)
		if err != nil {
			sendJSONError(w, "Ошибка сохранения лайка", http.StatusInternalServerError)
			return
		}
	} else {
		if _, err := db.DB.Exec(`DELETE FROM liked_tracks WHERE user_id = ? AND track_id = ?`, callerID, trackID); err != nil {
			sendJSONError(w, "Ошибка удаления лайка", http.StatusInternalServerError)
			return
		}
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"liked":    targetLiked,
		"track_id": trackID,
	})
}

// GET /music/likes — список понравившихся треков текущего пользователя
func MusicLikesHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	callerID := extractBearerUserID(r)
	if callerID == "" {
		sendJSONError(w, "Требуется авторизация", http.StatusUnauthorized)
		return
	}
	if db.DB == nil {
		sendJSONError(w, "База данных недоступна", http.StatusInternalServerError)
		return
	}

	rows, err := db.DB.Query(`SELECT track_json FROM liked_tracks WHERE user_id = ? ORDER BY created_at DESC LIMIT 200`, callerID)
	if err != nil {
		sendJSONError(w, "Ошибка чтения лайков", http.StatusInternalServerError)
		return
	}
	defer rows.Close()

	tracks := make([]models.Track, 0)
	for rows.Next() {
		var raw string
		if err := rows.Scan(&raw); err != nil {
			continue
		}
		var t models.Track
		if err := json.Unmarshal([]byte(raw), &t); err == nil && t.ID != "" {
			tracks = append(tracks, t)
		}
	}

	json.NewEncoder(w).Encode(map[string]interface{}{
		"tracks": tracks,
	})
}
