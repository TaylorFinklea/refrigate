// Package store persists APNs device tokens in SQLite.
package store

import (
	"database/sql"
	"time"

	_ "modernc.org/sqlite" // pure-Go SQLite driver, registered as "sqlite"
)

// Device is one registered APNs device token.
type Device struct {
	Token       string
	Environment string // "sandbox" or "production"
	CreatedAt   time.Time
	LastSeen    time.Time
}

// Store is a SQLite-backed device-token store.
type Store struct {
	db *sql.DB
}

// Open opens (creating if needed) the SQLite store at path and migrates it.
//
// SQLite serializes writers; with WAL journaling, readers proceed without
// blocking the writer and a busy_timeout absorbs the rare contention without
// surfacing SQLITE_BUSY to callers. foreign_keys=on for future schema work.
func Open(path string) (*Store, error) {
	dsn := path + "?_pragma=journal_mode(WAL)&_pragma=busy_timeout(5000)&_pragma=foreign_keys(on)"
	db, err := sql.Open("sqlite", dsn)
	if err != nil {
		return nil, err
	}
	if _, err := db.Exec(`
		CREATE TABLE IF NOT EXISTS devices (
			token       TEXT PRIMARY KEY,
			environment TEXT NOT NULL,
			created_at  INTEGER NOT NULL,
			last_seen   INTEGER NOT NULL
		)`); err != nil {
		db.Close()
		return nil, err
	}
	return &Store{db: db}, nil
}

// UpdateEnvironment swaps a token's stored APNs environment. Used by the
// dispatcher when Apple's BadDeviceToken response says the token belongs to
// the other environment than what the device claimed at registration.
func (s *Store) UpdateEnvironment(token, environment string) error {
	_, err := s.db.Exec(`UPDATE devices SET environment = ? WHERE token = ?`, environment, token)
	return err
}

// Close releases the database handle.
func (s *Store) Close() error { return s.db.Close() }

// Upsert inserts a device token, or updates the environment + last_seen of an
// existing one. created_at is preserved on update.
func (s *Store) Upsert(token, environment string, now time.Time) error {
	_, err := s.db.Exec(`
		INSERT INTO devices (token, environment, created_at, last_seen)
		VALUES (?, ?, ?, ?)
		ON CONFLICT(token) DO UPDATE SET
			environment = excluded.environment,
			last_seen   = excluded.last_seen`,
		token, environment, now.Unix(), now.Unix())
	return err
}

// Delete removes a device token. Removing a missing token is not an error.
func (s *Store) Delete(token string) error {
	_, err := s.db.Exec(`DELETE FROM devices WHERE token = ?`, token)
	return err
}

// All returns every registered device.
func (s *Store) All() ([]Device, error) {
	rows, err := s.db.Query(`SELECT token, environment, created_at, last_seen FROM devices`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var devices []Device
	for rows.Next() {
		var d Device
		var created, seen int64
		if err := rows.Scan(&d.Token, &d.Environment, &created, &seen); err != nil {
			return nil, err
		}
		d.CreatedAt = time.Unix(created, 0)
		d.LastSeen = time.Unix(seen, 0)
		devices = append(devices, d)
	}
	return devices, rows.Err()
}
