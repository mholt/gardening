package httpapi

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"gardening/backend/internal/storage"
)

type fakeRepository struct{}

func (fakeRepository) CreateArea(_ context.Context, area storage.Area) (storage.Area, error) {
	area.CreatedAt = time.Now().UTC()
	area.UpdatedAt = area.CreatedAt
	return area, nil
}

func (fakeRepository) CreateUser(_ context.Context, user storage.User) (storage.User, error) {
	user.CreatedAt = time.Now().UTC()
	user.UpdatedAt = user.CreatedAt
	return user, nil
}

func (fakeRepository) GetUserByEmail(_ context.Context, email string) (storage.User, error) {
	if email == "known@example.com" {
		return storage.User{ID: "user-1", Email: email, Name: "Known User", PasswordHash: "$2a$10$s6CFM3kBfN93fQW2QByM1uJQHq8YmxzM6QjQvQJ8r5J7r5gW4fXfG"}, nil
	}
	return storage.User{}, sql.ErrNoRows
}

func (fakeRepository) GetUserByID(_ context.Context, userID string) (storage.User, error) {
	if userID == "user-1" {
		return storage.User{ID: "user-1", Email: "test@example.com", Name: "Test User"}, nil
	}
	return storage.User{}, sql.ErrNoRows
}

func (fakeRepository) CreateSession(_ context.Context, session storage.Session) (storage.Session, error) {
	session.CreatedAt = time.Now().UTC()
	if session.ExpiresAt.IsZero() {
		session.ExpiresAt = session.CreatedAt.Add(24 * time.Hour)
	}
	if session.Token == "" {
		session.Token = "test-token"
	}
	return session, nil
}

func (fakeRepository) GetSessionByToken(_ context.Context, token string) (storage.Session, error) {
	if token == "test-token" {
		return storage.Session{ID: "session-1", UserID: "user-1", Token: token, ExpiresAt: time.Now().UTC().Add(24 * time.Hour)}, nil
	}
	return storage.Session{}, sql.ErrNoRows
}

func (fakeRepository) DeleteSessionByToken(_ context.Context, _ string) error {
	return nil
}

func (fakeRepository) ListAreas(_ context.Context) ([]storage.Area, error) {
	return []storage.Area{}, nil
}

func (fakeRepository) UpdateArea(_ context.Context, area storage.Area) (storage.Area, error) {
	if area.Version == 13 {
		return storage.Area{}, storage.ErrVersionConflict
	}
	area.UpdatedAt = time.Now().UTC()
	area.Version = area.Version + 1
	return area, nil
}

func (fakeRepository) DeleteArea(_ context.Context, _ string) error {
	return nil
}

func (fakeRepository) CreateActivityEvent(_ context.Context, event storage.ActivityEvent) (storage.ActivityEvent, error) {
	event.CreatedAt = time.Now().UTC()
	event.UpdatedAt = event.CreatedAt
	if event.OccurredAt.IsZero() {
		event.OccurredAt = event.CreatedAt
	}
	return event, nil
}

func (fakeRepository) ListActivityEvents(_ context.Context, _ string) ([]storage.ActivityEvent, error) {
	return []storage.ActivityEvent{}, nil
}

func (fakeRepository) CreateIrrigationZone(_ context.Context, zone storage.IrrigationZone) (storage.IrrigationZone, error) {
	if zone.Version <= 0 {
		zone.Version = 1
	}
	zone.CreatedAt = time.Now().UTC()
	zone.UpdatedAt = zone.CreatedAt
	return zone, nil
}

func (fakeRepository) ListIrrigationZones(_ context.Context) ([]storage.IrrigationZone, error) {
	return []storage.IrrigationZone{}, nil
}

func (fakeRepository) UpdateIrrigationZone(_ context.Context, zone storage.IrrigationZone) (storage.IrrigationZone, error) {
	if zone.Version == 13 {
		return storage.IrrigationZone{}, storage.ErrVersionConflict
	}
	zone.UpdatedAt = time.Now().UTC()
	zone.Version++
	return zone, nil
}

func (fakeRepository) CreateHarvest(_ context.Context, harvest storage.Harvest) (storage.Harvest, error) {
	if harvest.Version <= 0 {
		harvest.Version = 1
	}
	harvest.CreatedAt = time.Now().UTC()
	harvest.UpdatedAt = harvest.CreatedAt
	if harvest.OccurredAt.IsZero() {
		harvest.OccurredAt = harvest.CreatedAt
	}
	return harvest, nil
}

func (fakeRepository) ListHarvests(_ context.Context, _ string) ([]storage.Harvest, error) {
	return []storage.Harvest{}, nil
}

func (fakeRepository) UpdateHarvest(_ context.Context, harvest storage.Harvest) (storage.Harvest, error) {
	if harvest.Version == 13 {
		return storage.Harvest{}, storage.ErrVersionConflict
	}
	harvest.UpdatedAt = time.Now().UTC()
	harvest.Version++
	return harvest, nil
}

func TestHealthz(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	req := httptest.NewRequest(http.MethodGet, "/healthz", nil)
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", res.Code)
	}
}

func TestCORSPreflight(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	req := httptest.NewRequest(http.MethodOptions, "/api/v1/areas", nil)
	req.Header.Set("Origin", "http://localhost:34031")
	req.Header.Set("Access-Control-Request-Method", http.MethodPost)
	req.Header.Set("Access-Control-Request-Headers", "content-type,x-requested-with")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusNoContent {
		t.Fatalf("expected 204, got %d", res.Code)
	}
	if got := res.Header().Get("Access-Control-Allow-Origin"); got != "http://localhost:34031" {
		t.Fatalf("expected allow origin header, got %q", got)
	}
	if got := res.Header().Get("Access-Control-Allow-Headers"); got != "content-type,x-requested-with" {
		t.Fatalf("expected requested headers to be echoed, got %q", got)
	}
}

func TestCreateArea(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	payload := map[string]string{
		"id":           "area-1",
		"lineageId":    "lineage-1",
		"name":         "Back Bed",
		"areaType":     "bed",
		"geometryJson": `{"type":"Polygon"}`,
	}
	body, _ := json.Marshal(payload)
	req := httptest.NewRequest(http.MethodPost, "/api/v1/areas", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusCreated {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 201, got %d, body=%s", res.Code, string(raw))
	}
}

func TestUpdateArea(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	payload := map[string]string{
		"version":      "1",
		"name":         "Updated Bed",
		"areaType":     "zone",
		"geometryJson": `{"type":"Polygon","updated":true}`,
	}
	body, _ := json.Marshal(map[string]any{
		"version":      1,
		"name":         payload["name"],
		"areaType":     payload["areaType"],
		"geometryJson": payload["geometryJson"],
	})
	req := httptest.NewRequest(http.MethodPatch, "/api/v1/areas/area-1", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusOK {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 200, got %d, body=%s", res.Code, string(raw))
	}
}

func TestUpdateAreaConflict(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	body, _ := json.Marshal(map[string]any{
		"version":      13,
		"name":         "Conflicted Bed",
		"areaType":     "zone",
		"geometryJson": `{"type":"Polygon","updated":true}`,
	})
	req := httptest.NewRequest(http.MethodPatch, "/api/v1/areas/area-1", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusConflict {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 409, got %d, body=%s", res.Code, string(raw))
	}
}

func TestDeleteArea(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	req := httptest.NewRequest(http.MethodDelete, "/api/v1/areas/area-1", nil)
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusOK {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 200, got %d, body=%s", res.Code, string(raw))
	}
}

func TestCreateIrrigationZone(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	payload := map[string]string{
		"id":           "zone-1",
		"version":      "1",
		"name":         "Backline",
		"geometryJson": `{"type":"LineString"}`,
		"scheduleJson": `{"runMinutes":20}`,
	}
	body, _ := json.Marshal(map[string]any{
		"id":           payload["id"],
		"version":      1,
		"name":         payload["name"],
		"geometryJson": payload["geometryJson"],
		"scheduleJson": payload["scheduleJson"],
	})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/irrigation-zones", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusCreated {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 201, got %d, body=%s", res.Code, string(raw))
	}
}

func TestUpdateIrrigationZone(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	body, _ := json.Marshal(map[string]any{
		"version":      1,
		"name":         "Adjusted Backline",
		"geometryJson": `{"type":"LineString","updated":true}`,
		"scheduleJson": `{"runMinutes":25}`,
	})
	req := httptest.NewRequest(http.MethodPatch, "/api/v1/irrigation-zones/zone-1", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusOK {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 200, got %d, body=%s", res.Code, string(raw))
	}
}

func TestUpdateIrrigationZoneConflict(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	body, _ := json.Marshal(map[string]any{
		"version":      13,
		"name":         "Conflicted Zone",
		"geometryJson": `{"type":"LineString"}`,
		"scheduleJson": `{"runMinutes":25}`,
	})
	req := httptest.NewRequest(http.MethodPatch, "/api/v1/irrigation-zones/zone-1", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusConflict {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 409, got %d, body=%s", res.Code, string(raw))
	}
}

func TestCreateHarvest(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	payload := map[string]any{
		"id":           "harvest-1",
		"version":      1,
		"areaId":       "area-1",
		"produceCount": 10,
		"unit":         "count",
	}
	body, _ := json.Marshal(payload)
	req := httptest.NewRequest(http.MethodPost, "/api/v1/harvests", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusCreated {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 201, got %d, body=%s", res.Code, string(raw))
	}
}

func TestUpdateHarvest(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	body, _ := json.Marshal(map[string]any{
		"version":      1,
		"areaId":       "area-1",
		"produceCount": 11,
		"unit":         "count",
	})
	req := httptest.NewRequest(http.MethodPatch, "/api/v1/harvests/harvest-1", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusOK {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 200, got %d, body=%s", res.Code, string(raw))
	}
}

func TestUpdateHarvestConflict(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	body, _ := json.Marshal(map[string]any{
		"version":      13,
		"areaId":       "area-1",
		"produceCount": 11,
		"unit":         "count",
	})
	req := httptest.NewRequest(http.MethodPatch, "/api/v1/harvests/harvest-1", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer test-token")
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusConflict {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 409, got %d, body=%s", res.Code, string(raw))
	}
}

func TestRegister(t *testing.T) {
	s := NewServer(fakeRepository{}, slog.Default())
	body, _ := json.Marshal(map[string]any{
		"email":    "new@example.com",
		"name":     "New User",
		"password": "password123",
	})
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/register", bytes.NewReader(body))
	res := httptest.NewRecorder()

	s.Handler().ServeHTTP(res, req)
	if res.Code != http.StatusCreated {
		raw, _ := io.ReadAll(res.Body)
		t.Fatalf("expected 201, got %d, body=%s", res.Code, string(raw))
	}
}
