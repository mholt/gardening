package storage

import (
	"context"
	"database/sql"
	"errors"
	"testing"
	"time"

	_ "github.com/mattn/go-sqlite3"
)

func TestRepositoryCreateAndListArea(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateArea(context.Background(), Area{
		ID:           "area-1",
		LineageID:    "lineage-1",
		Name:         "North Bed",
		AreaType:     "bed",
		GeometryJSON: `{"type":"Polygon"}`,
	})
	if err != nil {
		t.Fatalf("CreateArea failed: %v", err)
	}

	areas, err := repo.ListAreas(context.Background())
	if err != nil {
		t.Fatalf("ListAreas failed: %v", err)
	}
	if len(areas) != 1 {
		t.Fatalf("expected 1 area, got %d", len(areas))
	}
	if areas[0].LineageID != "lineage-1" {
		t.Fatalf("expected lineage-1, got %s", areas[0].LineageID)
	}
	if areas[0].Version != 1 {
		t.Fatalf("expected version 1, got %d", areas[0].Version)
	}
}

func TestRepositoryUpdateArea(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateArea(context.Background(), Area{
		ID:           "area-2",
		Name:         "Old Name",
		AreaType:     "bed",
		GeometryJSON: `{"type":"Polygon"}`,
	})
	if err != nil {
		t.Fatalf("CreateArea failed: %v", err)
	}

	updated, err := repo.UpdateArea(context.Background(), Area{
		ID:           "area-2",
		Version:      1,
		Name:         "New Name",
		AreaType:     "zone",
		GeometryJSON: `{"type":"Polygon","updated":true}`,
	})
	if err != nil {
		t.Fatalf("UpdateArea failed: %v", err)
	}
	if updated.Name != "New Name" {
		t.Fatalf("expected updated name, got %s", updated.Name)
	}
	if updated.Version != 2 {
		t.Fatalf("expected version 2 after update, got %d", updated.Version)
	}
}

func TestRepositoryUpdateAreaVersionConflict(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateArea(context.Background(), Area{
		ID:           "area-4",
		Name:         "Conflict Target",
		AreaType:     "bed",
		GeometryJSON: `{"type":"Polygon"}`,
	})
	if err != nil {
		t.Fatalf("CreateArea failed: %v", err)
	}

	_, err = repo.UpdateArea(context.Background(), Area{
		ID:           "area-4",
		Version:      99,
		Name:         "Stale Update",
		AreaType:     "bed",
		GeometryJSON: `{"type":"Polygon","stale":true}`,
	})
	if !errors.Is(err, ErrVersionConflict) {
		t.Fatalf("expected ErrVersionConflict, got %v", err)
	}
}

func TestRepositoryDeleteArea(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateArea(context.Background(), Area{
		ID:           "area-3",
		Name:         "Delete Me",
		AreaType:     "bed",
		GeometryJSON: `{"type":"Polygon"}`,
	})
	if err != nil {
		t.Fatalf("CreateArea failed: %v", err)
	}

	if err := repo.DeleteArea(context.Background(), "area-3"); err != nil {
		t.Fatalf("DeleteArea failed: %v", err)
	}

	areas, err := repo.ListAreas(context.Background())
	if err != nil {
		t.Fatalf("ListAreas failed: %v", err)
	}
	if len(areas) != 0 {
		t.Fatalf("expected 0 areas after delete, got %d", len(areas))
	}
}

func TestRepositoryCreateAndListActivityEvent(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateActivityEvent(context.Background(), ActivityEvent{
		ID:          "evt-1",
		EventType:   "till",
		PayloadJSON: `{"depthInches":6}`,
		OccurredAt:  time.Now().UTC(),
	})
	if err != nil {
		t.Fatalf("CreateActivityEvent failed: %v", err)
	}

	events, err := repo.ListActivityEvents(context.Background(), "")
	if err != nil {
		t.Fatalf("ListActivityEvents failed: %v", err)
	}
	if len(events) != 1 {
		t.Fatalf("expected 1 event, got %d", len(events))
	}
}

func TestRepositoryCreateAndListIrrigationZone(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateIrrigationZone(context.Background(), IrrigationZone{
		ID:           "zone-1",
		Name:         "North Loop",
		GeometryJSON: `{"type":"LineString"}`,
		ScheduleJSON: `{"weekday":["Mon","Thu"]}`,
	})
	if err != nil {
		t.Fatalf("CreateIrrigationZone failed: %v", err)
	}

	zones, err := repo.ListIrrigationZones(context.Background())
	if err != nil {
		t.Fatalf("ListIrrigationZones failed: %v", err)
	}
	if len(zones) != 1 {
		t.Fatalf("expected 1 zone, got %d", len(zones))
	}
	if zones[0].Version != 1 {
		t.Fatalf("expected zone version 1, got %d", zones[0].Version)
	}
}

func TestRepositoryUpdateIrrigationZone(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateIrrigationZone(context.Background(), IrrigationZone{
		ID:           "zone-2",
		Name:         "Original",
		GeometryJSON: `{"type":"LineString"}`,
		ScheduleJSON: `{"weekday":["Tue"]}`,
	})
	if err != nil {
		t.Fatalf("CreateIrrigationZone failed: %v", err)
	}

	updated, err := repo.UpdateIrrigationZone(context.Background(), IrrigationZone{
		ID:           "zone-2",
		Version:      1,
		Name:         "Updated",
		GeometryJSON: `{"type":"LineString","updated":true}`,
		ScheduleJSON: `{"weekday":["Tue","Fri"]}`,
	})
	if err != nil {
		t.Fatalf("UpdateIrrigationZone failed: %v", err)
	}
	if updated.Version != 2 {
		t.Fatalf("expected zone version 2, got %d", updated.Version)
	}
}

func TestRepositoryUpdateIrrigationZoneVersionConflict(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateIrrigationZone(context.Background(), IrrigationZone{
		ID:           "zone-3",
		Name:         "Conflict Zone",
		GeometryJSON: `{"type":"LineString"}`,
		ScheduleJSON: `{"weekday":["Wed"]}`,
	})
	if err != nil {
		t.Fatalf("CreateIrrigationZone failed: %v", err)
	}

	_, err = repo.UpdateIrrigationZone(context.Background(), IrrigationZone{
		ID:           "zone-3",
		Version:      99,
		Name:         "Stale",
		GeometryJSON: `{"type":"LineString"}`,
		ScheduleJSON: `{"weekday":["Wed"]}`,
	})
	if !errors.Is(err, ErrVersionConflict) {
		t.Fatalf("expected ErrVersionConflict, got %v", err)
	}
}

func TestRepositoryCreateAndListHarvest(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateHarvest(context.Background(), Harvest{
		ID:           "harvest-1",
		AreaID:       "",
		ProduceCount: 12,
		Unit:         "count",
		Note:         "First tomato pull",
		OccurredAt:   time.Now().UTC(),
	})
	if err != nil {
		t.Fatalf("CreateHarvest failed: %v", err)
	}

	harvests, err := repo.ListHarvests(context.Background(), "")
	if err != nil {
		t.Fatalf("ListHarvests failed: %v", err)
	}
	if len(harvests) != 1 {
		t.Fatalf("expected 1 harvest, got %d", len(harvests))
	}
	if harvests[0].Version != 1 {
		t.Fatalf("expected harvest version 1, got %d", harvests[0].Version)
	}
}

func TestRepositoryUpdateHarvest(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateHarvest(context.Background(), Harvest{
		ID:           "harvest-2",
		ProduceCount: 7,
		Unit:         "count",
		OccurredAt:   time.Now().UTC(),
	})
	if err != nil {
		t.Fatalf("CreateHarvest failed: %v", err)
	}

	updated, err := repo.UpdateHarvest(context.Background(), Harvest{
		ID:           "harvest-2",
		Version:      1,
		ProduceCount: 9,
		Unit:         "count",
		OccurredAt:   time.Now().UTC(),
	})
	if err != nil {
		t.Fatalf("UpdateHarvest failed: %v", err)
	}
	if updated.Version != 2 {
		t.Fatalf("expected harvest version 2, got %d", updated.Version)
	}
}

func TestRepositoryUpdateHarvestVersionConflict(t *testing.T) {
	db := openTestDB(t)
	repo := NewSQLiteRepository(db)

	_, err := repo.CreateHarvest(context.Background(), Harvest{
		ID:           "harvest-3",
		ProduceCount: 3,
		Unit:         "count",
		OccurredAt:   time.Now().UTC(),
	})
	if err != nil {
		t.Fatalf("CreateHarvest failed: %v", err)
	}

	_, err = repo.UpdateHarvest(context.Background(), Harvest{
		ID:           "harvest-3",
		Version:      99,
		ProduceCount: 10,
		Unit:         "count",
		OccurredAt:   time.Now().UTC(),
	})
	if !errors.Is(err, ErrVersionConflict) {
		t.Fatalf("expected ErrVersionConflict, got %v", err)
	}
}

func openTestDB(t *testing.T) *sql.DB {
	t.Helper()
	db, err := sql.Open("sqlite3", ":memory:")
	if err != nil {
		t.Fatalf("open db: %v", err)
	}
	if _, err := db.Exec(`PRAGMA foreign_keys=ON;`); err != nil {
		t.Fatalf("enable foreign keys: %v", err)
	}
	if _, err := db.Exec(`
		CREATE TABLE areas (
			id TEXT PRIMARY KEY,
			lineage_id TEXT NOT NULL,
			version INTEGER NOT NULL DEFAULT 1,
			name TEXT NOT NULL,
			area_type TEXT NOT NULL,
			geometry_json TEXT NOT NULL,
			created_at TEXT NOT NULL,
			updated_at TEXT NOT NULL,
			deleted_at TEXT
		);

		CREATE TABLE activity_events (
			id TEXT PRIMARY KEY,
			area_id TEXT,
			event_type TEXT NOT NULL,
			payload_json TEXT NOT NULL,
			note TEXT,
			occurred_at TEXT NOT NULL,
			created_at TEXT NOT NULL,
			updated_at TEXT NOT NULL,
			deleted_at TEXT,
			FOREIGN KEY (area_id) REFERENCES areas(id)
		);

		CREATE TABLE irrigation_zones (
			id TEXT PRIMARY KEY,
			version INTEGER NOT NULL DEFAULT 1,
			name TEXT NOT NULL,
			geometry_json TEXT NOT NULL,
			schedule_json TEXT NOT NULL,
			created_at TEXT NOT NULL,
			updated_at TEXT NOT NULL,
			deleted_at TEXT
		);

		CREATE TABLE harvests (
			id TEXT PRIMARY KEY,
			version INTEGER NOT NULL DEFAULT 1,
			area_id TEXT,
			planting_id TEXT,
			produce_count INTEGER NOT NULL,
			unit TEXT NOT NULL DEFAULT 'count',
			note TEXT,
			occurred_at TEXT NOT NULL,
			created_at TEXT NOT NULL,
			updated_at TEXT NOT NULL,
			deleted_at TEXT,
			FOREIGN KEY (area_id) REFERENCES areas(id)
		);
	`); err != nil {
		t.Fatalf("create schema: %v", err)
	}
	return db
}
