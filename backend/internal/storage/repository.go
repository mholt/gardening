package storage

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"
)

var ErrVersionConflict = errors.New("version conflict")

// Area is a named geometry users can tap for logging actions.
type Area struct {
	ID           string    `json:"id"`
	LineageID    string    `json:"lineageId"`
	Version      int       `json:"version"`
	Name         string    `json:"name"`
	AreaType     string    `json:"areaType"`
	GeometryJSON string    `json:"geometryJson"`
	CreatedAt    time.Time `json:"createdAt"`
	UpdatedAt    time.Time `json:"updatedAt"`
}

// ActivityEvent tracks area-based work like tilling, planting, and harvests.
type ActivityEvent struct {
	ID          string    `json:"id"`
	AreaID      string    `json:"areaId,omitempty"`
	EventType   string    `json:"eventType"`
	PayloadJSON string    `json:"payloadJson"`
	Note        string    `json:"note,omitempty"`
	OccurredAt  time.Time `json:"occurredAt"`
	CreatedAt   time.Time `json:"createdAt"`
	UpdatedAt   time.Time `json:"updatedAt"`
}

// IrrigationZone represents a drawn irrigation coverage zone and schedule.
type IrrigationZone struct {
	ID           string    `json:"id"`
	Version      int       `json:"version"`
	Name         string    `json:"name"`
	GeometryJSON string    `json:"geometryJson"`
	ScheduleJSON string    `json:"scheduleJson"`
	CreatedAt    time.Time `json:"createdAt"`
	UpdatedAt    time.Time `json:"updatedAt"`
}

// Harvest captures produce outcomes linked to an area or planting.
type Harvest struct {
	ID           string    `json:"id"`
	Version      int       `json:"version"`
	AreaID       string    `json:"areaId,omitempty"`
	PlantingID   string    `json:"plantingId,omitempty"`
	ProduceCount int       `json:"produceCount"`
	Unit         string    `json:"unit"`
	Note         string    `json:"note,omitempty"`
	OccurredAt   time.Time `json:"occurredAt"`
	CreatedAt    time.Time `json:"createdAt"`
	UpdatedAt    time.Time `json:"updatedAt"`
}

// User is a household account that can authenticate with email and password.
type User struct {
	ID           string    `json:"id"`
	Email        string    `json:"email"`
	Name         string    `json:"name"`
	PasswordHash string    `json:"-"`
	CreatedAt    time.Time `json:"createdAt"`
	UpdatedAt    time.Time `json:"updatedAt"`
}

// Session is an opaque token-based login record.
type Session struct {
	ID        string    `json:"id"`
	UserID    string    `json:"userId"`
	Token     string    `json:"token"`
	CreatedAt time.Time `json:"createdAt"`
	ExpiresAt time.Time `json:"expiresAt"`
}

type Repository interface {
	CreateArea(ctx context.Context, area Area) (Area, error)
	ListAreas(ctx context.Context) ([]Area, error)
	UpdateArea(ctx context.Context, area Area) (Area, error)
	DeleteArea(ctx context.Context, areaID string) error
	CreateActivityEvent(ctx context.Context, event ActivityEvent) (ActivityEvent, error)
	ListActivityEvents(ctx context.Context, areaID string) ([]ActivityEvent, error)
	CreateIrrigationZone(ctx context.Context, zone IrrigationZone) (IrrigationZone, error)
	ListIrrigationZones(ctx context.Context) ([]IrrigationZone, error)
	UpdateIrrigationZone(ctx context.Context, zone IrrigationZone) (IrrigationZone, error)
	CreateHarvest(ctx context.Context, harvest Harvest) (Harvest, error)
	ListHarvests(ctx context.Context, areaID string) ([]Harvest, error)
	UpdateHarvest(ctx context.Context, harvest Harvest) (Harvest, error)
	CreateUser(ctx context.Context, user User) (User, error)
	GetUserByEmail(ctx context.Context, email string) (User, error)
	GetUserByID(ctx context.Context, userID string) (User, error)
	CreateSession(ctx context.Context, session Session) (Session, error)
	GetSessionByToken(ctx context.Context, token string) (Session, error)
	DeleteSessionByToken(ctx context.Context, token string) error
}

type sqliteRepository struct {
	db *sql.DB
}

func NewSQLiteRepository(db *sql.DB) Repository {
	return &sqliteRepository{db: db}
}

func (r *sqliteRepository) CreateArea(ctx context.Context, area Area) (Area, error) {
	now := time.Now().UTC()
	if area.LineageID == "" {
		area.LineageID = area.ID
	}
	if area.Version <= 0 {
		area.Version = 1
	}
	area.CreatedAt = now
	area.UpdatedAt = now
	if _, err := r.db.ExecContext(ctx, `
		INSERT INTO areas (id, lineage_id, version, name, area_type, geometry_json, created_at, updated_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	`, area.ID, area.LineageID, area.Version, area.Name, area.AreaType, area.GeometryJSON, area.CreatedAt.Format(time.RFC3339Nano), area.UpdatedAt.Format(time.RFC3339Nano)); err != nil {
		return Area{}, fmt.Errorf("insert area: %w", err)
	}
	return area, nil
}

func (r *sqliteRepository) ListAreas(ctx context.Context) ([]Area, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT id, lineage_id, version, name, area_type, geometry_json, created_at, updated_at
		FROM areas
		WHERE deleted_at IS NULL
		ORDER BY created_at ASC
	`)
	if err != nil {
		return nil, fmt.Errorf("list areas: %w", err)
	}
	defer func() { _ = rows.Close() }()

	areas := make([]Area, 0)
	for rows.Next() {
		var area Area
		var createdAt string
		var updatedAt string
		if err := rows.Scan(&area.ID, &area.LineageID, &area.Version, &area.Name, &area.AreaType, &area.GeometryJSON, &createdAt, &updatedAt); err != nil {
			return nil, fmt.Errorf("scan area: %w", err)
		}
		area.CreatedAt, err = time.Parse(time.RFC3339Nano, createdAt)
		if err != nil {
			return nil, fmt.Errorf("parse area created_at: %w", err)
		}
		area.UpdatedAt, err = time.Parse(time.RFC3339Nano, updatedAt)
		if err != nil {
			return nil, fmt.Errorf("parse area updated_at: %w", err)
		}
		areas = append(areas, area)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate areas: %w", err)
	}
	return areas, nil
}

func (r *sqliteRepository) UpdateArea(ctx context.Context, area Area) (Area, error) {
	if area.Version <= 0 {
		return Area{}, fmt.Errorf("update area: version must be > 0")
	}

	now := time.Now().UTC()
	area.UpdatedAt = now
	result, err := r.db.ExecContext(ctx, `
		UPDATE areas
		SET name = ?, area_type = ?, geometry_json = ?, version = version + 1, updated_at = ?
		WHERE id = ? AND version = ? AND deleted_at IS NULL
	`, area.Name, area.AreaType, area.GeometryJSON, area.UpdatedAt.Format(time.RFC3339Nano), area.ID, area.Version)
	if err != nil {
		return Area{}, fmt.Errorf("update area: %w", err)
	}
	affected, err := result.RowsAffected()
	if err != nil {
		return Area{}, fmt.Errorf("rows affected for update area: %w", err)
	}
	if affected == 0 {
		var currentVersion int
		err := r.db.QueryRowContext(ctx, `
			SELECT version
			FROM areas
			WHERE id = ? AND deleted_at IS NULL
		`, area.ID).Scan(&currentVersion)
		if err == sql.ErrNoRows {
			return Area{}, sql.ErrNoRows
		}
		if err != nil {
			return Area{}, fmt.Errorf("check area version for conflict: %w", err)
		}
		return Area{}, ErrVersionConflict
	}
	if err := r.db.QueryRowContext(ctx, `
		SELECT lineage_id, version
		FROM areas
		WHERE id = ?
	`, area.ID).Scan(&area.LineageID, &area.Version); err != nil {
		return Area{}, fmt.Errorf("read updated area version: %w", err)
	}
	return area, nil
}

func (r *sqliteRepository) DeleteArea(ctx context.Context, areaID string) error {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	result, err := r.db.ExecContext(ctx, `
		UPDATE areas
		SET deleted_at = ?, updated_at = ?
		WHERE id = ? AND deleted_at IS NULL
	`, now, now, areaID)
	if err != nil {
		return fmt.Errorf("delete area: %w", err)
	}
	affected, err := result.RowsAffected()
	if err != nil {
		return fmt.Errorf("rows affected for delete area: %w", err)
	}
	if affected == 0 {
		return sql.ErrNoRows
	}
	return nil
}

func (r *sqliteRepository) CreateActivityEvent(ctx context.Context, event ActivityEvent) (ActivityEvent, error) {
	now := time.Now().UTC()
	event.CreatedAt = now
	event.UpdatedAt = now
	if event.OccurredAt.IsZero() {
		event.OccurredAt = now
	}
	if _, err := r.db.ExecContext(ctx, `
		INSERT INTO activity_events (
			id, area_id, event_type, payload_json, note, occurred_at, created_at, updated_at
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	`, event.ID, nullString(event.AreaID), event.EventType, event.PayloadJSON, nullString(event.Note), event.OccurredAt.Format(time.RFC3339Nano), event.CreatedAt.Format(time.RFC3339Nano), event.UpdatedAt.Format(time.RFC3339Nano)); err != nil {
		return ActivityEvent{}, fmt.Errorf("insert activity event: %w", err)
	}
	return event, nil
}

func (r *sqliteRepository) ListActivityEvents(ctx context.Context, areaID string) ([]ActivityEvent, error) {
	query := `
		SELECT id, COALESCE(area_id, ''), event_type, payload_json, COALESCE(note, ''), occurred_at, created_at, updated_at
		FROM activity_events
		WHERE deleted_at IS NULL
	`
	args := []any{}
	if areaID != "" {
		query += " AND area_id = ?"
		args = append(args, areaID)
	}
	query += " ORDER BY occurred_at DESC"

	rows, err := r.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("list activity events: %w", err)
	}
	defer func() { _ = rows.Close() }()

	events := make([]ActivityEvent, 0)
	for rows.Next() {
		var event ActivityEvent
		var occurredAt string
		var createdAt string
		var updatedAt string
		if err := rows.Scan(&event.ID, &event.AreaID, &event.EventType, &event.PayloadJSON, &event.Note, &occurredAt, &createdAt, &updatedAt); err != nil {
			return nil, fmt.Errorf("scan activity event: %w", err)
		}
		event.OccurredAt, err = time.Parse(time.RFC3339Nano, occurredAt)
		if err != nil {
			return nil, fmt.Errorf("parse activity event occurred_at: %w", err)
		}
		event.CreatedAt, err = time.Parse(time.RFC3339Nano, createdAt)
		if err != nil {
			return nil, fmt.Errorf("parse activity event created_at: %w", err)
		}
		event.UpdatedAt, err = time.Parse(time.RFC3339Nano, updatedAt)
		if err != nil {
			return nil, fmt.Errorf("parse activity event updated_at: %w", err)
		}
		events = append(events, event)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate activity events: %w", err)
	}
	return events, nil
}

func (r *sqliteRepository) CreateIrrigationZone(ctx context.Context, zone IrrigationZone) (IrrigationZone, error) {
	now := time.Now().UTC()
	if zone.Version <= 0 {
		zone.Version = 1
	}
	zone.CreatedAt = now
	zone.UpdatedAt = now
	if _, err := r.db.ExecContext(ctx, `
		INSERT INTO irrigation_zones (id, version, name, geometry_json, schedule_json, created_at, updated_at)
		VALUES (?, ?, ?, ?, ?, ?, ?)
	`, zone.ID, zone.Version, zone.Name, zone.GeometryJSON, zone.ScheduleJSON, zone.CreatedAt.Format(time.RFC3339Nano), zone.UpdatedAt.Format(time.RFC3339Nano)); err != nil {
		return IrrigationZone{}, fmt.Errorf("insert irrigation zone: %w", err)
	}
	return zone, nil
}

func (r *sqliteRepository) ListIrrigationZones(ctx context.Context) ([]IrrigationZone, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT id, version, name, geometry_json, schedule_json, created_at, updated_at
		FROM irrigation_zones
		WHERE deleted_at IS NULL
		ORDER BY created_at ASC
	`)
	if err != nil {
		return nil, fmt.Errorf("list irrigation zones: %w", err)
	}
	defer func() { _ = rows.Close() }()

	zones := make([]IrrigationZone, 0)
	for rows.Next() {
		var zone IrrigationZone
		var createdAt string
		var updatedAt string
		if err := rows.Scan(&zone.ID, &zone.Version, &zone.Name, &zone.GeometryJSON, &zone.ScheduleJSON, &createdAt, &updatedAt); err != nil {
			return nil, fmt.Errorf("scan irrigation zone: %w", err)
		}
		zone.CreatedAt, err = time.Parse(time.RFC3339Nano, createdAt)
		if err != nil {
			return nil, fmt.Errorf("parse irrigation zone created_at: %w", err)
		}
		zone.UpdatedAt, err = time.Parse(time.RFC3339Nano, updatedAt)
		if err != nil {
			return nil, fmt.Errorf("parse irrigation zone updated_at: %w", err)
		}
		zones = append(zones, zone)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate irrigation zones: %w", err)
	}
	return zones, nil
}

func (r *sqliteRepository) UpdateIrrigationZone(ctx context.Context, zone IrrigationZone) (IrrigationZone, error) {
	if zone.Version <= 0 {
		return IrrigationZone{}, fmt.Errorf("update irrigation zone: version must be > 0")
	}

	now := time.Now().UTC()
	zone.UpdatedAt = now
	result, err := r.db.ExecContext(ctx, `
		UPDATE irrigation_zones
		SET name = ?, geometry_json = ?, schedule_json = ?, version = version + 1, updated_at = ?
		WHERE id = ? AND version = ? AND deleted_at IS NULL
	`, zone.Name, zone.GeometryJSON, zone.ScheduleJSON, zone.UpdatedAt.Format(time.RFC3339Nano), zone.ID, zone.Version)
	if err != nil {
		return IrrigationZone{}, fmt.Errorf("update irrigation zone: %w", err)
	}
	affected, err := result.RowsAffected()
	if err != nil {
		return IrrigationZone{}, fmt.Errorf("rows affected for update irrigation zone: %w", err)
	}
	if affected == 0 {
		var currentVersion int
		err := r.db.QueryRowContext(ctx, `
			SELECT version
			FROM irrigation_zones
			WHERE id = ? AND deleted_at IS NULL
		`, zone.ID).Scan(&currentVersion)
		if err == sql.ErrNoRows {
			return IrrigationZone{}, sql.ErrNoRows
		}
		if err != nil {
			return IrrigationZone{}, fmt.Errorf("check irrigation zone version for conflict: %w", err)
		}
		return IrrigationZone{}, ErrVersionConflict
	}
	zone.Version++
	return zone, nil
}

func (r *sqliteRepository) CreateHarvest(ctx context.Context, harvest Harvest) (Harvest, error) {
	now := time.Now().UTC()
	if harvest.Version <= 0 {
		harvest.Version = 1
	}
	harvest.CreatedAt = now
	harvest.UpdatedAt = now
	if harvest.OccurredAt.IsZero() {
		harvest.OccurredAt = now
	}
	if harvest.Unit == "" {
		harvest.Unit = "count"
	}
	if _, err := r.db.ExecContext(ctx, `
		INSERT INTO harvests (
			id, version, area_id, planting_id, produce_count, unit, note, occurred_at, created_at, updated_at
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, harvest.ID, harvest.Version, nullString(harvest.AreaID), nullString(harvest.PlantingID), harvest.ProduceCount, harvest.Unit, nullString(harvest.Note), harvest.OccurredAt.Format(time.RFC3339Nano), harvest.CreatedAt.Format(time.RFC3339Nano), harvest.UpdatedAt.Format(time.RFC3339Nano)); err != nil {
		return Harvest{}, fmt.Errorf("insert harvest: %w", err)
	}
	return harvest, nil
}

func (r *sqliteRepository) ListHarvests(ctx context.Context, areaID string) ([]Harvest, error) {
	query := `
		SELECT id, version, COALESCE(area_id, ''), COALESCE(planting_id, ''), produce_count, unit, COALESCE(note, ''), occurred_at, created_at, updated_at
		FROM harvests
		WHERE deleted_at IS NULL
	`
	args := []any{}
	if areaID != "" {
		query += " AND area_id = ?"
		args = append(args, areaID)
	}
	query += " ORDER BY occurred_at DESC"

	rows, err := r.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("list harvests: %w", err)
	}
	defer func() { _ = rows.Close() }()

	harvests := make([]Harvest, 0)
	for rows.Next() {
		var harvest Harvest
		var occurredAt string
		var createdAt string
		var updatedAt string
		if err := rows.Scan(&harvest.ID, &harvest.Version, &harvest.AreaID, &harvest.PlantingID, &harvest.ProduceCount, &harvest.Unit, &harvest.Note, &occurredAt, &createdAt, &updatedAt); err != nil {
			return nil, fmt.Errorf("scan harvest: %w", err)
		}
		harvest.OccurredAt, err = time.Parse(time.RFC3339Nano, occurredAt)
		if err != nil {
			return nil, fmt.Errorf("parse harvest occurred_at: %w", err)
		}
		harvest.CreatedAt, err = time.Parse(time.RFC3339Nano, createdAt)
		if err != nil {
			return nil, fmt.Errorf("parse harvest created_at: %w", err)
		}
		harvest.UpdatedAt, err = time.Parse(time.RFC3339Nano, updatedAt)
		if err != nil {
			return nil, fmt.Errorf("parse harvest updated_at: %w", err)
		}
		harvests = append(harvests, harvest)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate harvests: %w", err)
	}
	return harvests, nil
}

func (r *sqliteRepository) UpdateHarvest(ctx context.Context, harvest Harvest) (Harvest, error) {
	if harvest.Version <= 0 {
		return Harvest{}, fmt.Errorf("update harvest: version must be > 0")
	}

	now := time.Now().UTC()
	harvest.UpdatedAt = now
	result, err := r.db.ExecContext(ctx, `
		UPDATE harvests
		SET area_id = ?, planting_id = ?, produce_count = ?, unit = ?, note = ?, occurred_at = ?, version = version + 1, updated_at = ?
		WHERE id = ? AND version = ? AND deleted_at IS NULL
	`, nullString(harvest.AreaID), nullString(harvest.PlantingID), harvest.ProduceCount, harvest.Unit, nullString(harvest.Note), harvest.OccurredAt.Format(time.RFC3339Nano), harvest.UpdatedAt.Format(time.RFC3339Nano), harvest.ID, harvest.Version)
	if err != nil {
		return Harvest{}, fmt.Errorf("update harvest: %w", err)
	}
	affected, err := result.RowsAffected()
	if err != nil {
		return Harvest{}, fmt.Errorf("rows affected for update harvest: %w", err)
	}
	if affected == 0 {
		var currentVersion int
		err := r.db.QueryRowContext(ctx, `
			SELECT version
			FROM harvests
			WHERE id = ? AND deleted_at IS NULL
		`, harvest.ID).Scan(&currentVersion)
		if err == sql.ErrNoRows {
			return Harvest{}, sql.ErrNoRows
		}
		if err != nil {
			return Harvest{}, fmt.Errorf("check harvest version for conflict: %w", err)
		}
		return Harvest{}, ErrVersionConflict
	}
	harvest.Version++
	return harvest, nil
}

func (r *sqliteRepository) CreateUser(ctx context.Context, user User) (User, error) {
	now := time.Now().UTC()
	user.CreatedAt = now
	user.UpdatedAt = now
	if _, err := r.db.ExecContext(ctx, `
		INSERT INTO users (id, email, name, password_hash, created_at, updated_at)
		VALUES (?, ?, ?, ?, ?, ?)
	`, user.ID, user.Email, user.Name, user.PasswordHash, user.CreatedAt.Format(time.RFC3339Nano), user.UpdatedAt.Format(time.RFC3339Nano)); err != nil {
		return User{}, fmt.Errorf("insert user: %w", err)
	}
	return user, nil
}

func (r *sqliteRepository) GetUserByEmail(ctx context.Context, email string) (User, error) {
	return r.getUserByQuery(ctx, `
		SELECT id, email, name, password_hash, created_at, updated_at
		FROM users
		WHERE lower(email) = lower(?)
	`, email)
}

func (r *sqliteRepository) GetUserByID(ctx context.Context, userID string) (User, error) {
	return r.getUserByQuery(ctx, `
		SELECT id, email, name, password_hash, created_at, updated_at
		FROM users
		WHERE id = ?
	`, userID)
}

func (r *sqliteRepository) getUserByQuery(ctx context.Context, query string, arg any) (User, error) {
	var user User
	var createdAt string
	var updatedAt string
	err := r.db.QueryRowContext(ctx, query, arg).Scan(
		&user.ID,
		&user.Email,
		&user.Name,
		&user.PasswordHash,
		&createdAt,
		&updatedAt,
	)
	if err != nil {
		if err == sql.ErrNoRows {
			return User{}, sql.ErrNoRows
		}
		return User{}, fmt.Errorf("query user: %w", err)
	}
	user.CreatedAt, err = time.Parse(time.RFC3339Nano, createdAt)
	if err != nil {
		return User{}, fmt.Errorf("parse user created_at: %w", err)
	}
	user.UpdatedAt, err = time.Parse(time.RFC3339Nano, updatedAt)
	if err != nil {
		return User{}, fmt.Errorf("parse user updated_at: %w", err)
	}
	return user, nil
}

func (r *sqliteRepository) CreateSession(ctx context.Context, session Session) (Session, error) {
	now := time.Now().UTC()
	session.CreatedAt = now
	if session.ExpiresAt.IsZero() {
		session.ExpiresAt = now.Add(30 * 24 * time.Hour)
	}
	if _, err := r.db.ExecContext(ctx, `
		INSERT INTO sessions (id, user_id, token, created_at, expires_at)
		VALUES (?, ?, ?, ?, ?)
	`, session.ID, session.UserID, session.Token, session.CreatedAt.Format(time.RFC3339Nano), session.ExpiresAt.Format(time.RFC3339Nano)); err != nil {
		return Session{}, fmt.Errorf("insert session: %w", err)
	}
	return session, nil
}

func (r *sqliteRepository) GetSessionByToken(ctx context.Context, token string) (Session, error) {
	var session Session
	var createdAt string
	var expiresAt string
	err := r.db.QueryRowContext(ctx, `
		SELECT id, user_id, token, created_at, expires_at
		FROM sessions
		WHERE token = ?
	`, token).Scan(&session.ID, &session.UserID, &session.Token, &createdAt, &expiresAt)
	if err != nil {
		if err == sql.ErrNoRows {
			return Session{}, sql.ErrNoRows
		}
		return Session{}, fmt.Errorf("query session: %w", err)
	}
	session.CreatedAt, err = time.Parse(time.RFC3339Nano, createdAt)
	if err != nil {
		return Session{}, fmt.Errorf("parse session created_at: %w", err)
	}
	session.ExpiresAt, err = time.Parse(time.RFC3339Nano, expiresAt)
	if err != nil {
		return Session{}, fmt.Errorf("parse session expires_at: %w", err)
	}
	if time.Now().UTC().After(session.ExpiresAt) {
		return Session{}, sql.ErrNoRows
	}
	return session, nil
}

func (r *sqliteRepository) DeleteSessionByToken(ctx context.Context, token string) error {
	if _, err := r.db.ExecContext(ctx, `DELETE FROM sessions WHERE token = ?`, token); err != nil {
		return fmt.Errorf("delete session: %w", err)
	}
	return nil
}

func nullString(value string) any {
	if value == "" {
		return nil
	}
	return value
}
