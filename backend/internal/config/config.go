package config

import "os"

// Config stores runtime options for the backend server.
type Config struct {
	ListenAddr   string
	DatabasePath string
	MigrationsDir string
}

func Load() Config {
	port := getenv("PORT", "8080")
	return Config{
		ListenAddr:   getenv("LISTEN_ADDR", ":"+port),
		DatabasePath: getenv("DATABASE_PATH", "./data/gardening.sqlite"),
		MigrationsDir: getenv("MIGRATIONS_DIR", "./migrations"),
	}
}

func getenv(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}
