package main

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
	"regexp"
	"strings"

	"musicmatch-backend/db"
	"musicmatch-backend/handlers"
	"musicmatch-backend/middleware"
)

// Список разрешенных Origin для предотвращения несанкционированного межсайтового доступа (CORS)
var allowedOriginPatterns = []*regexp.Regexp{
	regexp.MustCompile(`^https://musicmatch\.gribocekgrib810\.workers\.dev$`),
	regexp.MustCompile(`^https://[a-zA-Z0-9-]+\.pages\.dev$`),
	regexp.MustCompile(`^https://[a-zA-Z0-9-]+\.workers\.dev$`),
	regexp.MustCompile(`^https://[a-zA-Z0-9-]+\.trycloudflare\.com$`),
	regexp.MustCompile(`^http://localhost(:[0-9]+)?$`),
	regexp.MustCompile(`^http://127\.0\.0\.1(:[0-9]+)?$`),
}

func isOriginAllowed(origin string) bool {
	if origin == "" {
		return false
	}
	custom := os.Getenv("ALLOWED_ORIGIN")
	if custom != "" && (custom == "*" || custom == origin) {
		return true
	}
	for _, pattern := range allowedOriginPatterns {
		if pattern.MatchString(origin) {
			return true
		}
	}
	return false
}

// Security & CORS Middleware: запрещает сторонний доступ и выставляет строгие заголовки
func securityAndCORSMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Защитные заголовки от XSS, Clickjacking и сниффинга MIME
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("X-XSS-Protection", "1; mode=block")
		w.Header().Set("Referrer-Policy", "strict-origin-when-cross-origin")
		w.Header().Set("Strict-Transport-Security", "max-age=63072000; includeSubDomains; preload")
		w.Header().Set("Permissions-Policy", "geolocation=(), microphone=(), camera=()")

		origin := r.Header.Get("Origin")
		if isOriginAllowed(origin) {
			w.Header().Set("Access-Control-Allow-Origin", origin)
			w.Header().Set("Access-Control-Allow-Credentials", "true")
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
			w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization, Range, X-Requested-With")
			w.Header().Set("Access-Control-Expose-Headers", "Content-Length, Content-Range, Retry-After")
			w.Header().Set("Vary", "Origin")
		}

		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusOK)
			return
		}

		next.ServeHTTP(w, r)
	})
}

func main() {
	log.Println("========================================================")
	log.Println("  MusicMatch Go Backend (Ultra-fast & Lightweight)")
	log.Println("========================================================")

	// Инициализация SQLite
	if err := db.InitDB("musicmatch.db"); err != nil {
		log.Fatalf("Ошибка инициализации базы данных: %v", err)
	}
	log.Println("База данных SQLite подключена успешно.")

	mux := http.NewServeMux()

	// Rate Limiters:
	// - authLimiter: до 5 запросов сразу, затем 1 запрос в секунду (защита от брутфорса)
	// - apiLimiter: до 60 запросов, затем 25 запросов в секунду (защита от DoS)
	authLimiter := middleware.NewIPRateLimiter(1.0, 5.0)
	apiLimiter := middleware.NewIPRateLimiter(25.0, 60.0)

	// Health check
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]string{
			"status":  "ok",
			"version": "1.0.0-go",
		})
	})

	// Auth эндпоинты (защищены строгим rate limiting)
	mux.HandleFunc("/auth/register", authLimiter.Limit(handlers.RegisterHandler))
	mux.HandleFunc("/auth/login", authLimiter.Limit(handlers.LoginHandler))
	mux.HandleFunc("/auth/me", handlers.MeHandler)

	// WebSocket Чат (E2E Relay) - поддерживает как /messaging/ws, так и /messaging/ws/{user_id}
	mux.HandleFunc("/messaging/ws", handlers.WebSocketHandler)
	mux.HandleFunc("/messaging/ws/", handlers.WebSocketHandler)
	mux.HandleFunc("/chat/users", apiLimiter.Limit(handlers.ChatUsersHandler))
	mux.HandleFunc("/chat/status", apiLimiter.Limit(handlers.ChatStatusHandler))
	mux.HandleFunc("/chat/sync", apiLimiter.Limit(handlers.ChatSyncHandler))

	// Matching эндпоинты
	mux.HandleFunc("/matching/score", handlers.MatchScoreHandler)
	mux.HandleFunc("/matching/candidates/", handlers.MatchCandidatesHandler)

	// Music эндпоинты (защищены apiLimiter)
	mux.HandleFunc("/music/search", apiLimiter.Limit(handlers.MusicSearchHandler))
	mux.HandleFunc("/music/stream-url", apiLimiter.Limit(handlers.MusicStreamURLHandler))
	mux.HandleFunc("/music/recommendations", apiLimiter.Limit(handlers.MusicRecommendationsHandler))
	mux.HandleFunc("/music/trending", apiLimiter.Limit(handlers.MusicTrendingHandler))
	mux.HandleFunc("/music/metadata", apiLimiter.Limit(handlers.MusicMetadataHandler))

	// Роутер для /music/stream/{video_id}
	mux.HandleFunc("/music/stream/", func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/music/stream-url") {
			handlers.MusicStreamURLHandler(w, r)
			return
		}
		handlers.MusicStreamProxyHandler(w, r)
	})

	handler := securityAndCORSMiddleware(mux)

	addr := ":8000"
	log.Printf("Сервер запущен и слушает на http://localhost%s\n", addr)
	if err := http.ListenAndServe(addr, handler); err != nil {
		log.Fatalf("Ошибка работы сервера: %v", err)
	}
}
