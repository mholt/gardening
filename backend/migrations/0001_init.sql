CREATE TABLE IF NOT EXISTS areas (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    area_type TEXT NOT NULL,
    geometry_json TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    deleted_at TEXT
);

CREATE TABLE IF NOT EXISTS activity_events (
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

CREATE TABLE IF NOT EXISTS irrigation_zones (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    geometry_json TEXT NOT NULL,
    schedule_json TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    deleted_at TEXT
);

CREATE TABLE IF NOT EXISTS harvests (
    id TEXT PRIMARY KEY,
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

CREATE INDEX IF NOT EXISTS idx_activity_events_area_id ON activity_events(area_id);
CREATE INDEX IF NOT EXISTS idx_activity_events_occurred_at ON activity_events(occurred_at);
CREATE INDEX IF NOT EXISTS idx_harvests_area_id ON harvests(area_id);
