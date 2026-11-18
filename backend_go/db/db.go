package db

import (
	"database/sql"
	"fmt"
	"log"
	"time"

	_ "modernc.org/sqlite"
)

var DB *sql.DB

// InitDB инициализирует SQLite базу данных
func InitDB(dataSourceName string) error {
	var err error
	DB, err = sql.Open("sqlite", dataSourceName)
	if err != nil {
		return fmt.Errorf("ошибка открытия БД: %w", err)
	}

	// Оптимизация SQLite для многопоточного чтения и записи (WAL mode)
	if _, err := DB.Exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;"); err != nil {
		log.Printf("Предупреждение PRAGMA WAL: %v", err)
	}

	createTableQuery := `
	CREATE TABLE IF NOT EXISTS users (
		id TEXT PRIMARY KEY,
		email TEXT UNIQUE NOT NULL,
		username TEXT UNIQUE NOT NULL,
		hashed_password TEXT NOT NULL,
		public_key TEXT DEFAULT '',
		created_at DATETIME DEFAULT CURRENT_TIMESTAMP
	);
	CREATE INDEX IF NOT EXISTS idx_users_email ON users(email);
	CREATE INDEX IF NOT EXISTS idx_users_username ON users(username);

	CREATE TABLE IF NOT EXISTS messages (
		id TEXT PRIMARY KEY,
		sender_id TEXT NOT NULL,
		recipient_id TEXT NOT NULL,
		payload TEXT NOT NULL,
		timestamp TEXT NOT NULL,
		is_delivered INTEGER DEFAULT 0
	);
	CREATE INDEX IF NOT EXISTS idx_messages_recipient ON messages(recipient_id, is_delivered);
	CREATE INDEX IF NOT EXISTS idx_messages_chat ON messages(sender_id, recipient_id);

	CREATE TABLE IF NOT EXISTS stream_cache (
		video_id TEXT PRIMARY KEY,
		direct_url TEXT NOT NULL,
		expires_at INTEGER NOT NULL
	);
	CREATE INDEX IF NOT EXISTS idx_stream_cache_exp ON stream_cache(expires_at);

	CREATE TABLE IF NOT EXISTS playlists (
		id TEXT PRIMARY KEY,
		user_id TEXT NOT NULL,
		title TEXT NOT NULL,
		description TEXT DEFAULT '',
		is_system INTEGER DEFAULT 0,
		created_at DATETIME DEFAULT CURRENT_TIMESTAMP
	);
	CREATE INDEX IF NOT EXISTS idx_playlists_user ON playlists(user_id);

	CREATE TABLE IF NOT EXISTS playlist_tracks (
		id TEXT PRIMARY KEY,
		playlist_id TEXT NOT NULL,
		track_id TEXT NOT NULL,
		track_title TEXT NOT NULL,
		artist TEXT NOT NULL,
		album TEXT DEFAULT '',
		thumbnail_url TEXT DEFAULT '',
		duration_seconds INTEGER DEFAULT 0,
		youtube_id TEXT DEFAULT '',
		source TEXT DEFAULT 'youtube',
		added_at DATETIME DEFAULT CURRENT_TIMESTAMP,
		UNIQUE(playlist_id, track_id)
	);
	CREATE INDEX IF NOT EXISTS idx_playlist_tracks_playlist ON playlist_tracks(playlist_id, added_at DESC);
	CREATE INDEX IF NOT EXISTS idx_playlist_tracks_track ON playlist_tracks(track_id);
	`

	if _, err := DB.Exec(createTableQuery); err != nil {
		return fmt.Errorf("ошибка создания таблиц: %w", err)
	}

	// Миграция: добавляем колонку normalized_email для защиты от накрутки через email-алиасы
	var hasNormalizedEmail int
	_ = DB.QueryRow("SELECT COUNT(*) FROM pragma_table_info('users') WHERE name='normalized_email'").Scan(&hasNormalizedEmail)
	if hasNormalizedEmail == 0 {
		_, _ = DB.Exec("ALTER TABLE users ADD COLUMN normalized_email TEXT DEFAULT ''")
		_, _ = DB.Exec("CREATE INDEX IF NOT EXISTS idx_users_normalized_email ON users(normalized_email)")
		_, _ = DB.Exec("UPDATE users SET normalized_email = LOWER(email) WHERE normalized_email = '' OR normalized_email IS NULL")
	}

	// Миграция: добавляем display_name, avatar_url, bio для кастомизации профиля
	var hasDisplayName int
	_ = DB.QueryRow("SELECT COUNT(*) FROM pragma_table_info('users') WHERE name='display_name'").Scan(&hasDisplayName)
	if hasDisplayName == 0 {
		_, _ = DB.Exec("ALTER TABLE users ADD COLUMN display_name TEXT DEFAULT ''")
		_, _ = DB.Exec("ALTER TABLE users ADD COLUMN avatar_url TEXT DEFAULT ''")
		_, _ = DB.Exec("ALTER TABLE users ADD COLUMN bio TEXT DEFAULT ''")
		_, _ = DB.Exec("UPDATE users SET display_name = username WHERE display_name = '' OR display_name IS NULL")
	}

	// Миграция: очистка пустых youtube_id в playlist_tracks
	_, _ = DB.Exec("UPDATE playlist_tracks SET youtube_id = track_id WHERE youtube_id = '' OR youtube_id IS NULL")

	return nil
}

// GetCachedStreamURL возвращает прямой URL аудиопотока из БД, если он ещё не истёк
func GetCachedStreamURL(videoID string) (string, bool) {
	if DB == nil {
		return "", false
	}
	now := time.Now().Unix()
	var url string
	var expiresAt int64
	err := DB.QueryRow("SELECT direct_url, expires_at FROM stream_cache WHERE video_id = ?", videoID).Scan(&url, &expiresAt)
	if err != nil {
		return "", false
	}
	if expiresAt <= now {
		// Истёкший кеш
		return "", false
	}
	return url, true
}

// SetCachedStreamURL сохраняет прямой URL в БД
func SetCachedStreamURL(videoID, directURL string, expiresAt int64) {
	if DB == nil || videoID == "" || directURL == "" {
		return
	}
	_, _ = DB.Exec(
		"INSERT INTO stream_cache (video_id, direct_url, expires_at) VALUES (?, ?, ?) ON CONFLICT(video_id) DO UPDATE SET direct_url = excluded.direct_url, expires_at = excluded.expires_at",
		videoID, directURL, expiresAt,
	)
}

// LoadValidStreamCache загружает все активные кешированные ссылки в память при старте
func LoadValidStreamCache(now int64) map[string]struct {
	URL       string
	ExpiresAt int64
} {
	result := make(map[string]struct {
		URL       string
		ExpiresAt int64
	})
	if DB == nil {
		return result
	}
	rows, err := DB.Query("SELECT video_id, direct_url, expires_at FROM stream_cache WHERE expires_at > ?", now)
	if err != nil {
		return result
	}
	defer rows.Close()

	for rows.Next() {
		var id, url string
		var exp int64
		if err := rows.Scan(&id, &url, &exp); err == nil {
			result[id] = struct {
				URL       string
				ExpiresAt int64
			}{URL: url, ExpiresAt: exp}
		}
	}
	return result
}
