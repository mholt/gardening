# Architecture

## Principles

- Visual-first UX: users draw/paint areas first, then tap areas to log actions.
- Offline-first behavior: client writes local-first and syncs when online.
- Self-host simplicity: one Go service and one SQLite database file.

## Backend Constraints

- HTTP: net/http with ServeMux
- Data access: database/sql with github.com/mattn/go-sqlite3
- Testing: standard testing package
- SQL: hand-written queries

## Domain Focus (Current Scaffold)

- Areas: named geometries used for action logging.
- Activity events: tilling, amendments, planting, irrigation actions, harvest, etc.
- Irrigation zones: API and storage scaffolding added for manual zone/schedule entry.
- Harvests: schema scaffolding added for next implementation step.

## Sync Strategy (Planned)

- Local mutation queue on client
- Push mutations to server
- Pull changes using cursor
- Tombstones for deletes
- Stable identifiers for geometry records and logs
