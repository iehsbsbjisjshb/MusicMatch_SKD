package handlers

import (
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
	"strings"
	"time"

	"musicmatch-backend/db"
	"musicmatch-backend/models"
)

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
		cleanAuthor := strings.TrimSpace(oembedAuthor)
		if idx := strings.Index(strings.ToLower(cleanAuthor), " - topic"); idx > 0 {
			cleanAuthor = strings.TrimSpace(cleanAuthor[:idx])
		}
		if cleanAuthor != "" && !strings.Contains(strings.ToLower(oembedTitle), strings.ToLower(cleanAuthor)) {
			add(cleanAuthor + " " + oembedTitle)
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
		// Ищем до 5 вариантов на SoundCloud и пропускаем короткие превью (<= 40с) и DRM-защищённые треки
		candidates, sErr := searchSoundCloud(q, 5)
		if sErr == nil && len(candidates) > 0 {
			var ordered []models.Track
			var short []models.Track
			for _, c := range candidates {
				if c.DurationSeconds == 0 || c.DurationSeconds > 40 {
					ordered = append(ordered, c)
				} else {
					short = append(short, c)
				}
			}
			ordered = append(ordered, short...)

			tried := 0
			for _, cand := range ordered {
				rawID := strings.TrimPrefix(cand.ID, "sc_")
				if rawID == "" {
					continue
				}
				tried++
				if tried > 4 {
					break
				}
				target := fmt.Sprintf("https://api.soundcloud.com/tracks/%s", rawID)
				if scRes, err := downloadAndCacheAudio(videoID, target); err == nil {
					log.Printf("[Stream] SoundCloud fallback успешен для %s (%s) по запросу %q", videoID, cand.ID, q)
					return scRes, nil
				} else {
					lastErr = err
				}
			}
		}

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
	cacheDir := getAudioCacheDir()
	if err := os.MkdirAll(cacheDir, 0755); err != nil {
		return "", err
	}
	localPath := filepath.Join(cacheDir, videoID+".m4a")
	if fi, err := os.Stat(localPath); err == nil && fi.Size() > 10000 {
		resURL := "local:" + localPath
		exp := time.Now().Add(336 * time.Hour)
		streamCacheMu.Lock()
		streamCache[videoID] = streamCacheItem{url: resURL, expiresAt: exp}
		streamCacheMu.Unlock()
		db.SetCachedStreamURL(videoID, resURL, exp.Unix())
		db.MarkTrackLocalCached(videoID, true)
		return resURL, nil
	}

	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()

	tmpPath := filepath.Join(cacheDir, fmt.Sprintf("tmp_%s_%d.raw", videoID, time.Now().UnixNano()))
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
			aacTmp := filepath.Join(cacheDir, fmt.Sprintf("aac_%s_%d.m4a", videoID, time.Now().UnixNano()))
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
	exp := time.Now().Add(336 * time.Hour)
	streamCacheMu.Lock()
	streamCache[videoID] = streamCacheItem{url: resURL, expiresAt: exp}
	streamCacheMu.Unlock()
	db.SetCachedStreamURL(videoID, resURL, exp.Unix())
	db.MarkTrackLocalCached(videoID, true)
	return resURL, nil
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
		localPath := filepath.Join(getAudioCacheDir(), filepath.Base(strings.TrimPrefix(audioURL, "local:")))
		now := time.Now()
		_ = os.Chtimes(localPath, now, now)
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
				localPath := filepath.Join(getAudioCacheDir(), filepath.Base(strings.TrimPrefix(refreshedURL, "local:")))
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
				localPath := filepath.Join(getAudioCacheDir(), filepath.Base(strings.TrimPrefix(scRes, "local:")))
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
