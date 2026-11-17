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
	`

	if _, err := DB.Exec(createTableQuery); err != nil {
		return fmt.Errorf("ошибка создания таблиц: %w", err)
	}

	return nil
}
