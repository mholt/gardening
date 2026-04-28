package httpapi

import (
	"database/sql"
	"encoding/json"
	"log/slog"
	"net/http"
	"strings"

	"gardening/backend/internal/storage"
)

type Server struct {
	mux    *http.ServeMux
	repo   storage.Repository
	logger *slog.Logger
}

func NewServer(repo storage.Repository, logger *slog.Logger) *Server {
	s := &Server{
		mux:    http.NewServeMux(),
		repo:   repo,
		logger: logger,
	}
	s.registerRoutes()
	return s
}

func (s *Server) Handler() http.Handler {
	return s.withCORS(s.withJSONContentType(s.mux))
}

func (s *Server) registerRoutes() {
	s.mux.HandleFunc("GET /", s.handleWebApp)
	s.mux.HandleFunc("GET /healthz", s.handleHealth)
	s.mux.HandleFunc("POST /api/v1/auth/register", s.handleRegister)
	s.mux.HandleFunc("POST /api/v1/auth/login", s.handleLogin)
	s.mux.HandleFunc("GET /api/v1/auth/me", s.handleMe)
	s.mux.HandleFunc("POST /api/v1/auth/logout", s.handleLogout)
	s.mux.HandleFunc("GET /api/v1/areas", s.handleListAreas)
	s.mux.HandleFunc("POST /api/v1/areas", s.handleCreateArea)
	s.mux.HandleFunc("PATCH /api/v1/areas/{id}", s.handleUpdateArea)
	s.mux.HandleFunc("DELETE /api/v1/areas/{id}", s.handleDeleteArea)
	s.mux.HandleFunc("GET /api/v1/activity-events", s.handleListActivityEvents)
	s.mux.HandleFunc("POST /api/v1/activity-events", s.handleCreateActivityEvent)
	s.mux.HandleFunc("GET /api/v1/irrigation-zones", s.handleListIrrigationZones)
	s.mux.HandleFunc("POST /api/v1/irrigation-zones", s.handleCreateIrrigationZone)
	s.mux.HandleFunc("PATCH /api/v1/irrigation-zones/{id}", s.handleUpdateIrrigationZone)
	s.mux.HandleFunc("GET /api/v1/harvests", s.handleListHarvests)
	s.mux.HandleFunc("POST /api/v1/harvests", s.handleCreateHarvest)
	s.mux.HandleFunc("PATCH /api/v1/harvests/{id}", s.handleUpdateHarvest)
}

func (s *Server) withJSONContentType(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/api/") || r.URL.Path == "/healthz" {
			w.Header().Set("Content-Type", "application/json")
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")
		if origin != "" && isAllowedDevOrigin(origin) {
			allowHeaders := r.Header.Get("Access-Control-Request-Headers")
			if allowHeaders == "" {
				allowHeaders = "Authorization, Content-Type"
			}

			w.Header().Set("Access-Control-Allow-Origin", origin)
			w.Header().Add("Vary", "Origin")
			w.Header().Add("Vary", "Access-Control-Request-Headers")
			w.Header().Add("Vary", "Access-Control-Request-Method")
			w.Header().Set("Access-Control-Allow-Headers", allowHeaders)
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PATCH, DELETE, OPTIONS")
			w.Header().Set("Access-Control-Max-Age", "600")
		}

		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}

		next.ServeHTTP(w, r)
	})
}

func isAllowedDevOrigin(origin string) bool {
	return strings.HasPrefix(origin, "http://localhost:") ||
		strings.HasPrefix(origin, "http://127.0.0.1:")
}

func (s *Server) handleHealth(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"status": "ok"})
}

type createAreaRequest struct {
	ID           string `json:"id"`
	LineageID    string `json:"lineageId"`
	Name         string `json:"name"`
	AreaType     string `json:"areaType"`
	GeometryJSON string `json:"geometryJson"`
}

func (s *Server) handleCreateArea(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	var body createAreaRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if strings.TrimSpace(body.ID) == "" || strings.TrimSpace(body.Name) == "" || strings.TrimSpace(body.GeometryJSON) == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "id, name, and geometryJson are required.")
		return
	}
	if strings.TrimSpace(body.AreaType) == "" {
		body.AreaType = "generic"
	}

	area, err := s.repo.CreateArea(r.Context(), storage.Area{
		ID:           body.ID,
		LineageID:    body.LineageID,
		Name:         body.Name,
		AreaType:     body.AreaType,
		GeometryJSON: body.GeometryJSON,
	})
	if err != nil {
		s.logger.Error("create area failed", "error", err)
		writeError(w, http.StatusInternalServerError, "create_area_failed", "Could not create area.")
		return
	}

	writeJSON(w, http.StatusCreated, area)
}

func (s *Server) handleListAreas(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	areas, err := s.repo.ListAreas(r.Context())
	if err != nil {
		s.logger.Error("list areas failed", "error", err)
		writeError(w, http.StatusInternalServerError, "list_areas_failed", "Could not list areas.")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": areas})
}

type updateAreaRequest struct {
	Version      int    `json:"version"`
	Name         string `json:"name"`
	AreaType     string `json:"areaType"`
	GeometryJSON string `json:"geometryJson"`
}

func (s *Server) handleUpdateArea(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	areaID := strings.TrimSpace(r.PathValue("id"))
	if areaID == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "Area id is required.")
		return
	}

	var body updateAreaRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if strings.TrimSpace(body.Name) == "" || strings.TrimSpace(body.GeometryJSON) == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "name and geometryJson are required.")
		return
	}
	if body.Version <= 0 {
		writeError(w, http.StatusBadRequest, "validation_error", "version must be > 0 for optimistic concurrency.")
		return
	}
	if strings.TrimSpace(body.AreaType) == "" {
		body.AreaType = "generic"
	}

	area, err := s.repo.UpdateArea(r.Context(), storage.Area{
		ID:           areaID,
		Version:      body.Version,
		Name:         body.Name,
		AreaType:     body.AreaType,
		GeometryJSON: body.GeometryJSON,
	})
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusNotFound, "area_not_found", "Area was not found.")
			return
		}
		if err == storage.ErrVersionConflict {
			writeError(w, http.StatusConflict, "area_version_conflict", "Area has been modified since last read.")
			return
		}
		s.logger.Error("update area failed", "error", err)
		writeError(w, http.StatusInternalServerError, "update_area_failed", "Could not update area.")
		return
	}

	writeJSON(w, http.StatusOK, area)
}

func (s *Server) handleDeleteArea(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	areaID := strings.TrimSpace(r.PathValue("id"))
	if areaID == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "Area id is required.")
		return
	}

	err := s.repo.DeleteArea(r.Context(), areaID)
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusNotFound, "area_not_found", "Area was not found.")
			return
		}
		s.logger.Error("delete area failed", "error", err)
		writeError(w, http.StatusInternalServerError, "delete_area_failed", "Could not delete area.")
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{"id": areaID, "deleted": true})
}

type createActivityEventRequest struct {
	ID          string `json:"id"`
	AreaID      string `json:"areaId"`
	EventType   string `json:"eventType"`
	PayloadJSON string `json:"payloadJson"`
	Note        string `json:"note"`
	OccurredAt  string `json:"occurredAt"`
}

func (s *Server) handleCreateActivityEvent(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	var body createActivityEventRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if strings.TrimSpace(body.ID) == "" || strings.TrimSpace(body.EventType) == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "id and eventType are required.")
		return
	}
	if strings.TrimSpace(body.PayloadJSON) == "" {
		body.PayloadJSON = "{}"
	}

	event := storage.ActivityEvent{
		ID:          body.ID,
		AreaID:      body.AreaID,
		EventType:   body.EventType,
		PayloadJSON: body.PayloadJSON,
		Note:        body.Note,
	}
	if strings.TrimSpace(body.OccurredAt) != "" {
		t, err := parseRFC3339(body.OccurredAt)
		if err != nil {
			writeError(w, http.StatusBadRequest, "validation_error", "occurredAt must be RFC3339.")
			return
		}
		event.OccurredAt = t
	}

	saved, err := s.repo.CreateActivityEvent(r.Context(), event)
	if err != nil {
		s.logger.Error("create activity event failed", "error", err)
		writeError(w, http.StatusInternalServerError, "create_activity_event_failed", "Could not create activity event.")
		return
	}
	writeJSON(w, http.StatusCreated, saved)
}

func (s *Server) handleListActivityEvents(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	areaID := r.URL.Query().Get("areaId")
	events, err := s.repo.ListActivityEvents(r.Context(), areaID)
	if err != nil {
		s.logger.Error("list activity events failed", "error", err)
		writeError(w, http.StatusInternalServerError, "list_activity_events_failed", "Could not list activity events.")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": events})
}

type createIrrigationZoneRequest struct {
	ID           string `json:"id"`
	Version      int    `json:"version"`
	Name         string `json:"name"`
	GeometryJSON string `json:"geometryJson"`
	ScheduleJSON string `json:"scheduleJson"`
}

func (s *Server) handleCreateIrrigationZone(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	var body createIrrigationZoneRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if strings.TrimSpace(body.ID) == "" || strings.TrimSpace(body.Name) == "" || strings.TrimSpace(body.GeometryJSON) == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "id, name, and geometryJson are required.")
		return
	}
	if strings.TrimSpace(body.ScheduleJSON) == "" {
		body.ScheduleJSON = "{}"
	}

	zone, err := s.repo.CreateIrrigationZone(r.Context(), storage.IrrigationZone{
		ID:           body.ID,
		Version:      body.Version,
		Name:         body.Name,
		GeometryJSON: body.GeometryJSON,
		ScheduleJSON: body.ScheduleJSON,
	})
	if err != nil {
		s.logger.Error("create irrigation zone failed", "error", err)
		writeError(w, http.StatusInternalServerError, "create_irrigation_zone_failed", "Could not create irrigation zone.")
		return
	}

	writeJSON(w, http.StatusCreated, zone)
}

type updateIrrigationZoneRequest struct {
	Version      int    `json:"version"`
	Name         string `json:"name"`
	GeometryJSON string `json:"geometryJson"`
	ScheduleJSON string `json:"scheduleJson"`
}

func (s *Server) handleUpdateIrrigationZone(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	zoneID := strings.TrimSpace(r.PathValue("id"))
	if zoneID == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "Irrigation zone id is required.")
		return
	}

	var body updateIrrigationZoneRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if body.Version <= 0 || strings.TrimSpace(body.Name) == "" || strings.TrimSpace(body.GeometryJSON) == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "version, name, and geometryJson are required.")
		return
	}
	if strings.TrimSpace(body.ScheduleJSON) == "" {
		body.ScheduleJSON = "{}"
	}

	zone, err := s.repo.UpdateIrrigationZone(r.Context(), storage.IrrigationZone{
		ID:           zoneID,
		Version:      body.Version,
		Name:         body.Name,
		GeometryJSON: body.GeometryJSON,
		ScheduleJSON: body.ScheduleJSON,
	})
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusNotFound, "irrigation_zone_not_found", "Irrigation zone was not found.")
			return
		}
		if err == storage.ErrVersionConflict {
			writeError(w, http.StatusConflict, "irrigation_zone_version_conflict", "Irrigation zone has been modified since last read.")
			return
		}
		s.logger.Error("update irrigation zone failed", "error", err)
		writeError(w, http.StatusInternalServerError, "update_irrigation_zone_failed", "Could not update irrigation zone.")
		return
	}

	writeJSON(w, http.StatusOK, zone)
}

func (s *Server) handleListIrrigationZones(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	zones, err := s.repo.ListIrrigationZones(r.Context())
	if err != nil {
		s.logger.Error("list irrigation zones failed", "error", err)
		writeError(w, http.StatusInternalServerError, "list_irrigation_zones_failed", "Could not list irrigation zones.")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": zones})
}

type createHarvestRequest struct {
	ID           string `json:"id"`
	Version      int    `json:"version"`
	AreaID       string `json:"areaId"`
	PlantingID   string `json:"plantingId"`
	ProduceCount int    `json:"produceCount"`
	Unit         string `json:"unit"`
	Note         string `json:"note"`
	OccurredAt   string `json:"occurredAt"`
}

func (s *Server) handleCreateHarvest(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	var body createHarvestRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if strings.TrimSpace(body.ID) == "" || body.ProduceCount < 0 {
		writeError(w, http.StatusBadRequest, "validation_error", "id is required and produceCount must be >= 0.")
		return
	}
	if strings.TrimSpace(body.Unit) == "" {
		body.Unit = "count"
	}

	harvest := storage.Harvest{
		ID:           body.ID,
		Version:      body.Version,
		AreaID:       body.AreaID,
		PlantingID:   body.PlantingID,
		ProduceCount: body.ProduceCount,
		Unit:         body.Unit,
		Note:         body.Note,
	}
	if strings.TrimSpace(body.OccurredAt) != "" {
		t, err := parseRFC3339(body.OccurredAt)
		if err != nil {
			writeError(w, http.StatusBadRequest, "validation_error", "occurredAt must be RFC3339.")
			return
		}
		harvest.OccurredAt = t
	}

	saved, err := s.repo.CreateHarvest(r.Context(), harvest)
	if err != nil {
		s.logger.Error("create harvest failed", "error", err)
		writeError(w, http.StatusInternalServerError, "create_harvest_failed", "Could not create harvest.")
		return
	}
	writeJSON(w, http.StatusCreated, saved)
}

type updateHarvestRequest struct {
	Version      int    `json:"version"`
	AreaID       string `json:"areaId"`
	PlantingID   string `json:"plantingId"`
	ProduceCount int    `json:"produceCount"`
	Unit         string `json:"unit"`
	Note         string `json:"note"`
	OccurredAt   string `json:"occurredAt"`
}

func (s *Server) handleUpdateHarvest(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	harvestID := strings.TrimSpace(r.PathValue("id"))
	if harvestID == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "Harvest id is required.")
		return
	}

	var body updateHarvestRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	if body.Version <= 0 || body.ProduceCount < 0 {
		writeError(w, http.StatusBadRequest, "validation_error", "version is required and produceCount must be >= 0.")
		return
	}
	if strings.TrimSpace(body.Unit) == "" {
		body.Unit = "count"
	}

	harvest := storage.Harvest{
		ID:           harvestID,
		Version:      body.Version,
		AreaID:       body.AreaID,
		PlantingID:   body.PlantingID,
		ProduceCount: body.ProduceCount,
		Unit:         body.Unit,
		Note:         body.Note,
	}
	if strings.TrimSpace(body.OccurredAt) != "" {
		t, err := parseRFC3339(body.OccurredAt)
		if err != nil {
			writeError(w, http.StatusBadRequest, "validation_error", "occurredAt must be RFC3339.")
			return
		}
		harvest.OccurredAt = t
	}

	saved, err := s.repo.UpdateHarvest(r.Context(), harvest)
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusNotFound, "harvest_not_found", "Harvest was not found.")
			return
		}
		if err == storage.ErrVersionConflict {
			writeError(w, http.StatusConflict, "harvest_version_conflict", "Harvest has been modified since last read.")
			return
		}
		s.logger.Error("update harvest failed", "error", err)
		writeError(w, http.StatusInternalServerError, "update_harvest_failed", "Could not update harvest.")
		return
	}

	writeJSON(w, http.StatusOK, saved)
}

func (s *Server) handleListHarvests(w http.ResponseWriter, r *http.Request) {
	if _, _, ok := s.requireAuthenticatedUser(w, r); !ok {
		return
	}

	areaID := r.URL.Query().Get("areaId")
	harvests, err := s.repo.ListHarvests(r.Context(), areaID)
	if err != nil {
		s.logger.Error("list harvests failed", "error", err)
		writeError(w, http.StatusInternalServerError, "list_harvests_failed", "Could not list harvests.")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": harvests})
}
