ALTER TABLE areas ADD COLUMN lineage_id TEXT NOT NULL DEFAULT '';
ALTER TABLE areas ADD COLUMN version INTEGER NOT NULL DEFAULT 1;

UPDATE areas
SET lineage_id = id
WHERE lineage_id = '';

CREATE INDEX IF NOT EXISTS idx_areas_lineage_id ON areas(lineage_id);