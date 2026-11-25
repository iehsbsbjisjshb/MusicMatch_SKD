package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

type LyricsLine struct {
	TimeMs int    `json:"time_ms"`
	Text   string `json:"text"`
}

type LyricsResponse struct {
	Found         bool         `json:"found"`
	Synced        bool         `json:"synced"`
	Lines         []LyricsLine `json:"lines,omitempty"`
	Plain         string       `json:"plain,omitempty"`
	Source        string       `json:"source,omitempty"`
	MatchedTitle  string       `json:"matched_title,omitempty"`
	MatchedArtist string       `json:"matched_artist,omitempty"`
	SearchURL     string       `json:"search_url,omitempty"`
}

type lyricsCacheItem struct {
	resp      LyricsResponse
	expiresAt time.Time
}

var (
	lyricsCache   = make(map[string]lyricsCacheItem)
	lyricsCacheMu sync.RWMutex

	lrcTimestampRe = regexp.MustCompile(`\[(\d{1,2}):(\d{2})(?:[.,](\d{1,3}))?\]`)
	bracketNoiseRe = regexp.MustCompile(`(?i)[\(\[\{][^)\]\}]*(official|video|audio|lyric|lyrics|mv|hd|4k|hq|remaster|slowed|reverb|sped up|nightcore|кавер|cover|remix|клип|live|version|explicit|clean|prod\.)[^)\]\}]*[\)\]\}]`)
	featNoiseRe    = regexp.MustCompile(`(?i)\b(feat\.?|ft\.?|featuring)\b.*$`)
	multiSpaceRe   = regexp.MustCompile(`\s+`)
)

func cleanLyricsQueryPart(s string) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return ""
	}
	s = bracketNoiseRe.ReplaceAllString(s, " ")
	s = featNoiseRe.ReplaceAllString(s, " ")
	s = strings.ReplaceAll(s, "—", "-")
	s = strings.ReplaceAll(s, "–", "-")
	s = multiSpaceRe.ReplaceAllString(s, " ")
	return strings.Trim(s, " -_|•")
}

// splitCombinedTitleArtist разделяет строки вида "Artist - Track Title" если artist общий/пустой.
func splitCombinedTitleArtist(title, artist string) (string, string) {
	cleanTitle := cleanLyricsQueryPart(title)
	cleanArtist := cleanLyricsQueryPart(artist)

	if strings.Contains(cleanTitle, " - ") {
		parts := strings.SplitN(cleanTitle, " - ", 2)
		left := strings.TrimSpace(parts[0])
		right := strings.TrimSpace(parts[1])
		if right != "" {
			if cleanArtist == "" ||
				strings.EqualFold(cleanArtist, "SoundCloud") ||
				strings.EqualFold(cleanArtist, "Unknown Artist") ||
				strings.Contains(strings.ToLower(cleanArtist), "fan music") ||
				strings.Contains(strings.ToLower(cleanArtist), "topic") {
				cleanArtist = left
			}
			cleanTitle = right
		}
	}
	// Убираем суффикс "- Topic" от YouTube Music
	cleanArtist = strings.TrimSpace(strings.TrimSuffix(cleanArtist, "- Topic"))
	cleanArtist = strings.TrimSpace(strings.TrimSuffix(cleanArtist, "Topic"))
	return cleanTitle, cleanArtist
}

// parseSyncedLRC разбирает LRC-формат "[01:23.45] Текст строки" в отсортированный список строк.
func parseSyncedLRC(raw string) []LyricsLine {
	if strings.TrimSpace(raw) == "" {
		return nil
	}
	rawLines := strings.Split(raw, "\n")
	var out []LyricsLine

	for _, line := range rawLines {
		matches := lrcTimestampRe.FindAllStringSubmatch(line, -1)
		if len(matches) == 0 {
			continue
		}
		text := strings.TrimSpace(lrcTimestampRe.ReplaceAllString(line, ""))
		if text == "" {
			continue
		}
		for _, m := range matches {
			mins, _ := strconv.Atoi(m[1])
			secs, _ := strconv.Atoi(m[2])
			ms := 0
			if len(m) > 3 && m[3] != "" {
				frac := m[3]
				switch len(frac) {
				case 1:
					val, _ := strconv.Atoi(frac)
					ms = val * 100
				case 2:
					val, _ := strconv.Atoi(frac)
					ms = val * 10
				default:
					val, _ := strconv.Atoi(frac[:3])
					ms = val
				}
			}
			totalMs := (mins*60+secs)*1000 + ms
			out = append(out, LyricsLine{
				TimeMs: totalMs,
				Text:   text,
			})
		}
	}

	sort.SliceStable(out, func(i, j int) bool {
		return out[i].TimeMs < out[j].TimeMs
	})
	return out
}

type lrcLibRecord struct {
	TrackName    string  `json:"trackName"`
	ArtistName   string  `json:"artistName"`
	Duration     float64 `json:"duration"`
	Instrumental bool    `json:"instrumental"`
	PlainLyrics  string  `json:"plainLyrics"`
	SyncedLyrics string  `json:"syncedLyrics"`
}

func recordToLyricsResponse(rec lrcLibRecord) (LyricsResponse, bool) {
	if rec.Instrumental {
		return LyricsResponse{Found: false, Source: "lrclib"}, false
	}
	if lines := parseSyncedLRC(rec.SyncedLyrics); len(lines) > 0 {
		return LyricsResponse{
			Found:         true,
			Synced:        true,
			Lines:         lines,
			Plain:         strings.TrimSpace(rec.PlainLyrics),
			Source:        "lrclib",
			MatchedTitle:  rec.TrackName,
			MatchedArtist: rec.ArtistName,
		}, true
	}
	if plain := strings.TrimSpace(rec.PlainLyrics); plain != "" {
		return LyricsResponse{
			Found:         true,
			Synced:        false,
			Plain:         plain,
			Source:        "lrclib",
			MatchedTitle:  rec.TrackName,
			MatchedArtist: rec.ArtistName,
		}, true
	}
	return LyricsResponse{Found: false}, false
}

var nonAlphaNumRe = regexp.MustCompile(`[^\p{L}\p{N}]+`)

func normalizeMatchTokens(s string) []string {
	cleaned := strings.ToLower(nonAlphaNumRe.ReplaceAllString(cleanLyricsQueryPart(s), " "))
	parts := strings.Fields(cleaned)
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		if len([]rune(p)) >= 2 {
			out = append(out, p)
		}
	}
	return out
}

func tokenOverlapRatio(a, b []string) float64 {
	if len(a) == 0 || len(b) == 0 {
		return 0
	}
	setB := make(map[string]struct{}, len(b))
	for _, t := range b {
		setB[t] = struct{}{}
	}
	matches := 0
	for _, t := range a {
		if _, ok := setB[t]; ok {
			matches++
		}
	}
	denom := len(a)
	if len(b) < denom {
		denom = len(b)
	}
	return float64(matches) / float64(denom)
}

func isGenericArtist(artist string) bool {
	low := strings.ToLower(strings.TrimSpace(artist))
	return low == "" ||
		low == "soundcloud" ||
		low == "unknown" ||
		low == "unknown artist" ||
		low == "various artists"
}

// lyricsRecordMatches строго проверяет, что найденная запись LRCLIB действительно
// относится к запрашиваемому треку (название + артист + длительность),
// чтобы не показывать текст совершенно другой песни.
func lyricsRecordMatches(rec lrcLibRecord, wantTitle, wantArtist string, wantDurationSec int) bool {
	normWantTitle := strings.Join(normalizeMatchTokens(wantTitle), " ")
	normRecTitle := strings.Join(normalizeMatchTokens(rec.TrackName), " ")
	if normWantTitle == "" || normRecTitle == "" {
		return false
	}

	titleMatch := normWantTitle == normRecTitle ||
		strings.Contains(normRecTitle, normWantTitle) ||
		strings.Contains(normWantTitle, normRecTitle) ||
		tokenOverlapRatio(normalizeMatchTokens(wantTitle), normalizeMatchTokens(rec.TrackName)) >= 0.7

	if !titleMatch {
		return false
	}

	// Если артист известен — требуем совпадения артиста (подстрока или общий токен)
	if !isGenericArtist(wantArtist) {
		normWantArtist := strings.Join(normalizeMatchTokens(wantArtist), " ")
		normRecArtist := strings.Join(normalizeMatchTokens(rec.ArtistName), " ")
		if normWantArtist != "" && normRecArtist != "" {
			artistMatch := normWantArtist == normRecArtist ||
				strings.Contains(normRecArtist, normWantArtist) ||
				strings.Contains(normWantArtist, normRecArtist) ||
				tokenOverlapRatio(normalizeMatchTokens(wantArtist), normalizeMatchTokens(rec.ArtistName)) >= 0.5
			if !artistMatch {
				return false
			}
		}
	}

	// Проверяем длительность: если разница > 30 сек, это скорее всего другой трек/ремикс
	if wantDurationSec > 0 && rec.Duration > 0 {
		diff := int(rec.Duration) - wantDurationSec
		if diff < 0 {
			diff = -diff
		}
		if diff > 30 {
			return false
		}
	}

	return true
}

var multiArtistSplitRe = regexp.MustCompile(`(?i)\s*(?:,|&|×|\bx\b|\band\b|\bи\b)\s*`)

func extractPrimaryArtist(artist string) string {
	parts := multiArtistSplitRe.Split(strings.TrimSpace(artist), -1)
	for _, p := range parts {
		if trimmed := strings.TrimSpace(p); trimmed != "" {
			return trimmed
		}
	}
	return strings.TrimSpace(artist)
}

func fetchLyricsFromLRCLIB(ctx context.Context, title, artist string, durationSec int) LyricsResponse {
	client := &http.Client{Timeout: 6 * time.Second}
	ua := "MusicMatch/1.0 (https://musicmatch.app)"

	allArtists := extractAllArtists(artist)
	primaryArtist := extractPrimaryArtist(artist)

	// ========================================================
	// ЭТАП 1 (Параллельно): Синхронизированные базы (LRCLIB + NetEase)
	// ========================================================
	var (
		lrcRes  LyricsResponse
		lrcOk   bool
		neRes   LyricsResponse
		neOk    bool
		stage1W sync.WaitGroup
	)

	stage1W.Add(2)
	go func() {
		defer stage1W.Done()
		// 1a. LRCLIB /api/get (полный артист -> каждый артист коллаба)
		if title != "" && !isGenericArtist(artist) {
			if res, ok := queryLRCLIBGet(ctx, client, ua, title, artist, durationSec); ok {
				lrcRes, lrcOk = res, true
				return
			}
			for _, a := range allArtists {
				if strings.EqualFold(a, artist) {
					continue
				}
				if res, ok := queryLRCLIBGet(ctx, client, ua, title, a, durationSec); ok {
					lrcRes, lrcOk = res, true
					return
				}
			}
		}
		// 1b. LRCLIB /api/search со строгой валидацией
		if !isGenericArtist(artist) && title != "" {
			if res, ok := queryLRCLIBSearch(ctx, client, ua, artist+" "+title, title, artist, durationSec); ok {
				lrcRes, lrcOk = res, true
				return
			}
			for _, a := range allArtists {
				if strings.EqualFold(a, artist) {
					continue
				}
				if res, ok := queryLRCLIBSearch(ctx, client, ua, a+" "+title, title, a, durationSec); ok {
					lrcRes, lrcOk = res, true
					return
				}
			}
		} else if title != "" {
			if res, ok := queryLRCLIBSearch(ctx, client, ua, title, title, artist, durationSec); ok {
				lrcRes, lrcOk = res, true
				return
			}
		}
	}()

	go func() {
		defer stage1W.Done()
		if title == "" {
			return
		}
		if res, ok := queryNetEaseLyrics(ctx, client, title, primaryArtist, durationSec); ok {
			neRes, neOk = res, true
		}
	}()

	stage1W.Wait()

	if lrcOk && lrcRes.Synced {
		return lrcRes
	}
	if neOk && neRes.Synced {
		return neRes
	}
	if lrcOk {
		return lrcRes
	}
	if neOk {
		return neRes
	}

	// ========================================================
	// ЭТАП 1.5: Повторный поиск в LRCLIB с транслитерацией (Кишлак ↔ Kishlak)
	// ========================================================
	if altTitle, altArtist, hasAlt := altScriptPair(title, primaryArtist); hasAlt {
		if res, ok := queryLRCLIBSearch(ctx, client, ua, altArtist+" "+altTitle, altTitle, altArtist, durationSec); ok {
			return res
		}
	}

	// ========================================================
	// ЭТАП 2 (Параллельно): Крупнейшие текстовые базы (Musixmatch + Genius + Lyrics.ovh + Lyrist)
	// ========================================================
	var (
		mmRes     LyricsResponse
		mmOk      bool
		geniusRes LyricsResponse
		geniusOk  bool
		ovhRes    LyricsResponse
		ovhOk     bool
		lyristRes LyricsResponse
		lyristOk  bool
		stage2W   sync.WaitGroup
	)

	stage2W.Add(4)
	go func() {
		defer stage2W.Done()
		if title == "" {
			return
		}
		if res, ok := queryMusixmatchLyrics(ctx, client, primaryArtist, title); ok {
			mmRes, mmOk = res, true
		}
	}()

	go func() {
		defer stage2W.Done()
		if title == "" {
			return
		}
		if res, ok := queryGeniusLyrics(ctx, client, primaryArtist, title); ok {
			geniusRes, geniusOk = res, true
			return
		}
		if len(allArtists) > 1 {
			if res, ok := queryGeniusLyrics(ctx, client, allArtists[1], title); ok {
				geniusRes, geniusOk = res, true
			}
		}
	}()

	go func() {
		defer stage2W.Done()
		if title == "" || isGenericArtist(primaryArtist) {
			return
		}
		if res, ok := queryLyricsOVH(ctx, client, ua, primaryArtist, title); ok {
			ovhRes, ovhOk = res, true
		}
	}()

	go func() {
		defer stage2W.Done()
		if title == "" {
			return
		}
		if res, ok := queryLyristLyrics(ctx, client, ua, primaryArtist, title); ok {
			lyristRes, lyristOk = res, true
		}
	}()

	stage2W.Wait()

	if mmOk {
		return mmRes
	}
	if geniusOk {
		return geniusRes
	}
	if ovhOk {
		return ovhRes
	}
	if lyristOk {
		return lyristRes
	}

	// ========================================================
	// ЭТАП 3: Внутренний поисковик через DuckDuckGo по 24 русским и мировым базам текстов
	// ========================================================
	if title != "" {
		if res, ok := queryDuckDuckGoLyrics(ctx, client, primaryArtist, title); ok {
			return res
		}
	}

	// ========================================================
	// ЭТАП 4: ИИ-поиск (Gemini + Google Search Grounding), если бесплатные базы не нашли
	// ========================================================
	if title != "" {
		if res, ok := queryGeminiLyrics(ctx, client, primaryArtist, title); ok {
			return res
		}
	}

	ddgQuery := strings.TrimSpace(primaryArtist + " " + title + " текст песни lyrics")
	return LyricsResponse{
		Found:     false,
		SearchURL: "https://duckduckgo.com/?q=" + url.QueryEscape(ddgQuery),
	}
}

var (
	ddgLinkRe            = regexp.MustCompile(`href="([^"]+)"`)
	htmlScriptStyleRe    = regexp.MustCompile(`(?is)<(script|style|noscript|svg|header|footer|nav)[^>]*>.*?</(script|style|noscript|svg|header|footer|nav)>`)
	geniusContainerRe    = regexp.MustCompile(`(?is)<div[^>]*data-lyrics-container="true"[^>]*>(.*?)</div>`)
	genericLyricsBlockRe = regexp.MustCompile(`(?is)<(?:div|section|article|pre)[^>]*(?:class|id)="[^"]*(?:lyrics|lyric-body|song-text|song_text|text-pesni|text_pesni|tekst)[^"]*"[^>]*>(.*?)</(?:div|section|article|pre)>`)
	htmlBrRe             = regexp.MustCompile(`(?i)<br\s*/?>|</p>|</div>|</li>`)
	htmlAnyTagRe         = regexp.MustCompile(`<[^>]+>`)
	blankLinesRe         = regexp.MustCompile(`\n{3,}`)
)

var allowedLyricsHosts = map[string]bool{
	"genius.com":           true,
	"azlyrics.com":         true,
	"lyricstranslate.com":  true,
	"amdm.ru":              true,
	"gl5.ru":               true,
	"pesni.guru":           true,
	"tekst-pesni.online":   true,
	"text-pesni.com":       true,
	"textpesni2.ru":        true,
	"megalyrics.ru":        true,
	"teksty-pesenok.ru":    true,
	"musixmatch.com":       true,
	"rumedia.su":           true,
	"txtsong.ru":           true,
	"musify.club":          true,
	"lyrsense.com":         true,
	"pesenok.ru":           true,
	"text-you.ru":          true,
	"muztext.com":          true,
	"textypesen.com":       true,
	"songspro.pro":         true,
	"altwall.net":          true,
	"lyrics.com":           true,
	"musictxt.ru":          true,
}

func isAllowedLyricsHost(rawURL string) bool {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil || u.Scheme != "https" {
		return false
	}
	host := strings.ToLower(strings.TrimPrefix(u.Hostname(), "www."))
	return allowedLyricsHosts[host]
}

func extractDuckDuckGoResultURLs(htmlBody string) []string {
	matches := ddgLinkRe.FindAllStringSubmatch(htmlBody, -1)
	seen := make(map[string]struct{})
	var urls []string

	for _, m := range matches {
		raw := html.UnescapeString(m[1])
		candidate := ""
		if strings.Contains(raw, "uddg=") {
			if parsed, err := url.Parse(raw); err == nil {
				if u := parsed.Query().Get("uddg"); u != "" {
					candidate = u
				}
			}
		} else if strings.HasPrefix(raw, "https://") {
			candidate = raw
		}
		if candidate == "" || !isAllowedLyricsHost(candidate) {
			continue
		}
		if _, dup := seen[candidate]; dup {
			continue
		}
		seen[candidate] = struct{}{}
		urls = append(urls, candidate)
		if len(urls) >= 3 {
			break
		}
	}
	return urls
}

func stripHTMLToLyrics(fragment string) string {
	s := htmlScriptStyleRe.ReplaceAllString(fragment, "")
	s = htmlBrRe.ReplaceAllString(s, "\n")
	s = htmlAnyTagRe.ReplaceAllString(s, "")
	s = html.UnescapeString(s)

	lines := strings.Split(s, "\n")
	clean := make([]string, 0, len(lines))
	for _, l := range lines {
		trimmed := strings.TrimSpace(l)
		if trimmed == "" {
			if len(clean) > 0 && clean[len(clean)-1] != "" {
				clean = append(clean, "")
			}
			continue
		}
		clean = append(clean, trimmed)
	}
	joined := strings.TrimSpace(strings.Join(clean, "\n"))
	joined = blankLinesRe.ReplaceAllString(joined, "\n\n")
	return joined
}

func extractLyricsFromHTML(body string) string {
	// 1. Genius: может быть несколько блоков data-lyrics-container="true"
	if gMatches := geniusContainerRe.FindAllStringSubmatch(body, -1); len(gMatches) > 0 {
		var parts []string
		for _, m := range gMatches {
			if txt := stripHTMLToLyrics(m[1]); txt != "" {
				parts = append(parts, txt)
			}
		}
		combined := strings.TrimSpace(strings.Join(parts, "\n\n"))
		if isPlausibleLyricsText(combined) {
			return combined
		}
	}

	// 2. Общие контейнеры с классом/id lyrics / song-text / text-pesni
	if matches := genericLyricsBlockRe.FindAllStringSubmatch(body, -1); len(matches) > 0 {
		best := ""
		for _, m := range matches {
			txt := stripHTMLToLyrics(m[1])
			if isPlausibleLyricsText(txt) && len(txt) > len(best) {
				best = txt
			}
		}
		if best != "" {
			return best
		}
	}

	return ""
}

func isPlausibleLyricsText(text string) bool {
	if len([]rune(text)) < 80 || len([]rune(text)) > 12000 {
		return false
	}
	nonEmptyLines := 0
	for _, l := range strings.Split(text, "\n") {
		if strings.TrimSpace(l) != "" {
			nonEmptyLines++
		}
	}
	if nonEmptyLines < 4 {
		return false
	}
	low := strings.ToLower(text)
	if strings.Contains(low, "captcha") ||
		strings.Contains(low, "cloudflare") ||
		strings.Contains(low, "enable javascript") {
		return false
	}
	return true
}

func queryDuckDuckGoLyrics(ctx context.Context, client *http.Client, artist, title string) (LyricsResponse, bool) {
	ddgCtx, cancel := context.WithTimeout(ctx, 6*time.Second)
	defer cancel()

	qParts := []string{}
	if !isGenericArtist(artist) {
		qParts = append(qParts, artist)
	}
	qParts = append(qParts, title, "текст песни lyrics")
	queryStr := strings.Join(qParts, " ")

	searchURL := "https://html.duckduckgo.com/html/?q=" + url.QueryEscape(queryStr)
	req, err := http.NewRequestWithContext(ddgCtx, http.MethodGet, searchURL, nil)
	if err != nil {
		return LyricsResponse{}, false
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0")
	req.Header.Set("Accept-Language", "ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7")

	resp, err := client.Do(req)
	if err != nil {
		return LyricsResponse{}, false
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return LyricsResponse{}, false
	}

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
	if err != nil {
		return LyricsResponse{}, false
	}
	candidates := extractDuckDuckGoResultURLs(string(bodyBytes))
	if len(candidates) == 0 {
		return LyricsResponse{}, false
	}

	for _, pageURL := range candidates {
		pageCtx, pageCancel := context.WithTimeout(ddgCtx, 4*time.Second)
		pReq, err := http.NewRequestWithContext(pageCtx, http.MethodGet, pageURL, nil)
		if err != nil {
			pageCancel()
			continue
		}
		pReq.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0")
		pResp, err := client.Do(pReq)
		if err != nil {
			pageCancel()
			continue
		}
		pBytes, err := io.ReadAll(io.LimitReader(pResp.Body, 512*1024))
		pResp.Body.Close()
		pageCancel()
		if err != nil || pResp.StatusCode != http.StatusOK {
			continue
		}

		pageHTML := string(pBytes)
		if !pageTitleMatchesTrack(pageHTML, title, artist) {
			continue
		}
		if lyrics := extractLyricsFromHTML(pageHTML); lyrics != "" {
			return LyricsResponse{
				Found:         true,
				Synced:        false,
				Plain:         lyrics,
				Source:        "duckduckgo",
				MatchedTitle:  title,
				MatchedArtist: artist,
				SearchURL:     pageURL,
			}, true
		}
	}

	return LyricsResponse{}, false
}

func queryLyricsOVH(ctx context.Context, client *http.Client, ua, artist, title string) (LyricsResponse, bool) {
	ovhCtx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()

	endpoint := fmt.Sprintf(
		"https://api.lyrics.ovh/v1/%s/%s",
		url.PathEscape(artist),
		url.PathEscape(title),
	)
	req, err := http.NewRequestWithContext(ovhCtx, http.MethodGet, endpoint, nil)
	if err != nil {
		return LyricsResponse{}, false
	}
	req.Header.Set("User-Agent", ua)
	resp, err := client.Do(req)
	if err != nil {
		return LyricsResponse{}, false
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return LyricsResponse{}, false
	}
	var payload struct {
		Lyrics string `json:"lyrics"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return LyricsResponse{}, false
	}
	plain := strings.TrimSpace(payload.Lyrics)
	if plain == "" {
		return LyricsResponse{}, false
	}
	// lyrics.ovh иногда добавляет первую строку "Paroles de la chanson X par Y"
	if strings.HasPrefix(plain, "Paroles de la chanson") {
		if nl := strings.IndexByte(plain, '\n'); nl >= 0 {
			plain = strings.TrimSpace(plain[nl+1:])
		}
	}
	if plain == "" {
		return LyricsResponse{}, false
	}
	return LyricsResponse{
		Found:         true,
		Synced:        false,
		Plain:         plain,
		Source:        "lyrics.ovh",
		MatchedTitle:  title,
		MatchedArtist: artist,
	}, true
}

func queryLRCLIBGet(ctx context.Context, client *http.Client, ua, title, artist string, durationSec int) (LyricsResponse, bool) {
	params := url.Values{}
	params.Set("track_name", title)
	params.Set("artist_name", artist)
	if durationSec > 0 {
		params.Set("duration", strconv.Itoa(durationSec))
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://lrclib.net/api/get?"+params.Encode(), nil)
	if err != nil {
		return LyricsResponse{}, false
	}
	req.Header.Set("User-Agent", ua)
	resp, err := client.Do(req)
	if err != nil {
		return LyricsResponse{}, false
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return LyricsResponse{}, false
	}
	var rec lrcLibRecord
	if err := json.NewDecoder(resp.Body).Decode(&rec); err != nil {
		return LyricsResponse{}, false
	}
	return recordToLyricsResponse(rec)
}

func queryLRCLIBSearch(ctx context.Context, client *http.Client, ua, q, wantTitle, wantArtist string, durationSec int) (LyricsResponse, bool) {
	params := url.Values{}
	params.Set("q", q)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://lrclib.net/api/search?"+params.Encode(), nil)
	if err != nil {
		return LyricsResponse{}, false
	}
	req.Header.Set("User-Agent", ua)
	resp, err := client.Do(req)
	if err != nil {
		return LyricsResponse{}, false
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return LyricsResponse{}, false
	}
	var records []lrcLibRecord
	if err := json.NewDecoder(resp.Body).Decode(&records); err != nil || len(records) == 0 {
		return LyricsResponse{}, false
	}

	// Предпочитаем запись с синхронизированным текстом, прошедшую строгую проверку совпадения
	var bestPlain *LyricsResponse
	for _, rec := range records {
		if !lyricsRecordMatches(rec, wantTitle, wantArtist, durationSec) {
			continue
		}
		parsed, ok := recordToLyricsResponse(rec)
		if !ok {
			continue
		}
		if parsed.Synced {
			return parsed, true
		}
		if bestPlain == nil {
			cp := parsed
			bestPlain = &cp
		}
	}
	if bestPlain != nil {
		return *bestPlain, true
	}
	return LyricsResponse{}, false
}

// GET /music/lyrics?title=...&artist=...&duration=215
func MusicLyricsHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodGet {
		sendJSONError(w, "Метод не поддерживается", http.StatusMethodNotAllowed)
		return
	}

	rawTitle := strings.TrimSpace(r.URL.Query().Get("title"))
	rawArtist := strings.TrimSpace(r.URL.Query().Get("artist"))
	durationSec, _ := strconv.Atoi(strings.TrimSpace(r.URL.Query().Get("duration")))

	title, artist := splitCombinedTitleArtist(rawTitle, rawArtist)
	if title == "" {
		json.NewEncoder(w).Encode(LyricsResponse{Found: false})
		return
	}

	cacheKey := strings.ToLower(fmt.Sprintf("%s|%s", artist, title))
	lyricsCacheMu.RLock()
	if item, ok := lyricsCache[cacheKey]; ok && time.Now().Before(item.expiresAt) {
		lyricsCacheMu.RUnlock()
		json.NewEncoder(w).Encode(item.resp)
		return
	}
	lyricsCacheMu.RUnlock()

	// Проверяем постоянную базу SQLite (переживает редеплои, ответ за ~1 мс)
	if stored, ok := loadLyricsFromDB(cacheKey); ok {
		lyricsCacheMu.Lock()
		lyricsCache[cacheKey] = lyricsCacheItem{resp: stored, expiresAt: time.Now().Add(24 * time.Hour)}
		lyricsCacheMu.Unlock()
		json.NewEncoder(w).Encode(stored)
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
	defer cancel()

	result := fetchLyricsFromLRCLIB(ctx, title, artist, durationSec)

	ttl := 24 * time.Hour
	if !result.Found {
		ttl = 20 * time.Minute
	} else {
		// Сохраняем найденный текст навсегда в нашу SQLite базу
		saveLyricsToDB(cacheKey, result)
	}
	lyricsCacheMu.Lock()
	if len(lyricsCache) > 600 {
		// Простая очистка при разрастании кэша
		now := time.Now()
		for k, v := range lyricsCache {
			if now.After(v.expiresAt) {
				delete(lyricsCache, k)
			}
		}
	}
	lyricsCache[cacheKey] = lyricsCacheItem{resp: result, expiresAt: time.Now().Add(ttl)}
	lyricsCacheMu.Unlock()

	json.NewEncoder(w).Encode(result)
}
