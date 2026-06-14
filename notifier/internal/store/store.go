// Package store persists APNs device tokens in SQLite.
package store

import (
	"database/sql"
	"errors"
	"time"

	_ "modernc.org/sqlite" // pure-Go SQLite driver, registered as "sqlite"
)

// maxSnapshots caps the persisted snapshot table so blobs can't grow without
// bound; the oldest are pruned past this on each write.
const maxSnapshots = 256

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
	if _, err := db.Exec(`
		CREATE TABLE IF NOT EXISTS snapshots (
			review_id TEXT PRIMARY KEY,
			data      BLOB NOT NULL,
			nonce     TEXT NOT NULL,
			stored_at INTEGER NOT NULL
		)`); err != nil {
		db.Close()
		return nil, err
	}
	return &Store{db: db}, nil
}

// PutSnapshot persists (or replaces) an alert snapshot keyed by review id, then
// prunes the table to the most-recent maxSnapshots. Unlike the previous
// in-memory cache, these survive a notifier restart so a push opened after an
// add-on update / reboot keeps its thumbnail.
func (s *Store) PutSnapshot(reviewID string, data []byte, nonce string, storedAt time.Time) error {
	if _, err := s.db.Exec(`
		INSERT INTO snapshots (review_id, data, nonce, stored_at)
		VALUES (?, ?, ?, ?)
		ON CONFLICT(review_id) DO UPDATE SET
			data = excluded.data, nonce = excluded.nonce, stored_at = excluded.stored_at`,
		reviewID, data, nonce, storedAt.Unix()); err != nil {
		return err
	}
	_, err := s.db.Exec(`
		DELETE FROM snapshots WHERE review_id NOT IN (
			SELECT review_id FROM snapshots ORDER BY stored_at DESC LIMIT ?
		)`, maxSnapshots)
	return err
}

// GetSnapshot returns the persisted snapshot for a review id. ok is false (with
// a nil error) when there's no such row.
func (s *Store) GetSnapshot(reviewID string) (data []byte, nonce string, storedAt time.Time, ok bool, err error) {
	var sec int64
	row := s.db.QueryRow(`SELECT data, nonce, stored_at FROM snapshots WHERE review_id = ?`, reviewID)
	if scanErr := row.Scan(&data, &nonce, &sec); scanErr != nil {
		if errors.Is(scanErr, sql.ErrNoRows) {
			return nil, "", time.Time{}, false, nil
		}
		return nil, "", time.Time{}, false, scanErr
	}
	return data, nonce, time.Unix(sec, 0), true, nil
}

// snapshotCount reports the number of persisted snapshots; for tests.
func (s *Store) snapshotCount() (int, error) {
	var n int
	err := s.db.QueryRow(`SELECT COUNT(*) FROM snapshots`).Scan(&n)
	return n, err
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
