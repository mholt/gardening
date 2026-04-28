# Gardening Tracker

Visual-first gardening tracker with offline-capable Flutter client and a self-hostable Go backend.

**:warning: This app is vibe-coded, mainly "for fun" although I'm not having much fun. The main motivation for me is to learn about the technology and be better at recognizing what may be vibe-coded when I do code reviews and help with issues. Anyway, don't use this.**

## Stack

- Client: Flutter (Android, iOS, web)
- Backend: Go net/http + database/sql + github.com/mattn/go-sqlite3
- Database: SQLite on server and client

## Repository Layout

- app-client: Flutter application and offline-first data layers
- backend: Go API server, migrations, deployment files
- docs: architecture and API notes

## Quick Start (Backend)

1. cd backend
2. go mod tidy
3. go run ./cmd/server

Server defaults:

- LISTEN_ADDR=:8080
- DATABASE_PATH=./data/gardening.sqlite
- MIGRATIONS_DIR=./migrations

## Quick Test

1. cd backend
2. go test ./...

## MVP Tryout (End-to-End)

This repository now includes a minimal web MVP served directly by the Go backend.

1. Start the backend:
	1. cd backend
	2. go run ./cmd/server
2. Open your browser to:
	1. http://localhost:8080/
3. In the Account panel:
	1. Enter email, name, and password
	2. Click Register (this also creates a session token)
4. In Draw Area:
	1. Click at least 3 points on the canvas
	2. Enter area name
	3. Click Save Area
	4. Click List Areas and copy an area ID
5. In Log Entry:
	1. Paste area ID
	2. Set event type/payload
	3. Click Create Event
	4. Click List Events

Notes:

- All `/api/v1/*` resource endpoints now require auth via bearer token.
- Auth endpoints are:
  - POST /api/v1/auth/register
  - POST /api/v1/auth/login
  - GET /api/v1/auth/me
  - POST /api/v1/auth/logout

## Flutter Tryout

You can also run the Flutter client against the local Go backend.

1. Start backend:
	1. cd backend
	2. go run ./cmd/server
2. In a second terminal start Flutter web-server:
	1. cd app-client
	2. flutter pub get
	3. flutter run -d web-server --target lib/main.dart
3. Open the URL printed by Flutter, for example:
	1. http://localhost:34031
4. Use the Flutter app to:
	1. Register or login
	2. Draw an area in Layout
	3. Save the area
	4. Go to Log and create an event

Notes:

- The Flutter app defaults to calling http://localhost:8080 for the backend.
- To override backend URL, run Flutter with:
  flutter run -d web-server --target lib/main.dart --dart-define=BACKEND_BASE_URL=http://localhost:8080
- Android and iOS platform folders are now included under `app-client/android` and `app-client/ios`.
- Trace and Walk Border use satellite imagery directly under the main drawing canvas.
- Walk Border requires device geolocation permissions on Android or iOS; the project files include the required permission declarations.
