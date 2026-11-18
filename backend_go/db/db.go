package db

import (
	"database/sql"
	"fmt"
	"log"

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

	return nil
}
