package httpapi

import (
	"database/sql"
	"net/http"
	"strings"
	"time"

	"gardening/backend/internal/auth"
	"gardening/backend/internal/storage"
)

type authRequest struct {
	Email    string `json:"email"`
	Name     string `json:"name"`
	Password string `json:"password"`
}

func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	var body authRequest
	if err := decodeJSON(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	body.Email = strings.TrimSpace(strings.ToLower(body.Email))
	body.Name = strings.TrimSpace(body.Name)
	if body.Email == "" || body.Name == "" || len(body.Password) < 8 {
		writeError(w, http.StatusBadRequest, "validation_error", "email, name, and password(min 8 chars) are required.")
		return
	}

	if _, err := s.repo.GetUserByEmail(r.Context(), body.Email); err == nil {
		writeError(w, http.StatusConflict, "email_taken", "An account with that email already exists.")
		return
	} else if err != sql.ErrNoRows {
		s.logger.Error("check existing user failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}

	hash, err := auth.HashPassword(body.Password)
	if err != nil {
		s.logger.Error("hash password failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}
	userID, err := auth.NewID()
	if err != nil {
		s.logger.Error("generate user id failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}

	user, err := s.repo.CreateUser(r.Context(), storage.User{
		ID:           userID,
		Email:        body.Email,
		Name:         body.Name,
		PasswordHash: hash,
	})
	if err != nil {
		s.logger.Error("create user failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}

	token, err := auth.NewSessionToken()
	if err != nil {
		s.logger.Error("generate token failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}
	sessionID, err := auth.NewID()
	if err != nil {
		s.logger.Error("generate session id failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}

	_, err = s.repo.CreateSession(r.Context(), storage.Session{
		ID:        sessionID,
		UserID:    user.ID,
		Token:     token,
		ExpiresAt: time.Now().UTC().Add(30 * 24 * time.Hour),
	})
	if err != nil {
		s.logger.Error("create session failed", "error", err)
		writeError(w, http.StatusInternalServerError, "register_failed", "Could not register account.")
		return
	}

	writeJSON(w, http.StatusCreated, map[string]any{
		"token": token,
		"user":  mapUserResponse(user),
	})
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	var body authRequest
	if err := decodeJSON(r, &body); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_json", "Request body is not valid JSON.")
		return
	}
	body.Email = strings.TrimSpace(strings.ToLower(body.Email))
	if body.Email == "" || body.Password == "" {
		writeError(w, http.StatusBadRequest, "validation_error", "email and password are required.")
		return
	}

	user, err := s.repo.GetUserByEmail(r.Context(), body.Email)
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusUnauthorized, "invalid_credentials", "Invalid email or password.")
			return
		}
		s.logger.Error("get user by email failed", "error", err)
		writeError(w, http.StatusInternalServerError, "login_failed", "Could not login.")
		return
	}
	if !auth.VerifyPassword(user.PasswordHash, body.Password) {
		writeError(w, http.StatusUnauthorized, "invalid_credentials", "Invalid email or password.")
		return
	}

	token, err := auth.NewSessionToken()
	if err != nil {
		s.logger.Error("generate token failed", "error", err)
		writeError(w, http.StatusInternalServerError, "login_failed", "Could not login.")
		return
	}
	sessionID, err := auth.NewID()
	if err != nil {
		s.logger.Error("generate session id failed", "error", err)
		writeError(w, http.StatusInternalServerError, "login_failed", "Could not login.")
		return
	}

	_, err = s.repo.CreateSession(r.Context(), storage.Session{
		ID:        sessionID,
		UserID:    user.ID,
		Token:     token,
		ExpiresAt: time.Now().UTC().Add(30 * 24 * time.Hour),
	})
	if err != nil {
		s.logger.Error("create session failed", "error", err)
		writeError(w, http.StatusInternalServerError, "login_failed", "Could not login.")
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"token": token,
		"user":  mapUserResponse(user),
	})
}

func (s *Server) handleMe(w http.ResponseWriter, r *http.Request) {
	user, _, ok := s.requireAuthenticatedUser(w, r)
	if !ok {
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"user": mapUserResponse(user)})
}

func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request) {
	_, token, ok := s.requireAuthenticatedUser(w, r)
	if !ok {
		return
	}
	if err := s.repo.DeleteSessionByToken(r.Context(), token); err != nil {
		s.logger.Error("delete session failed", "error", err)
		writeError(w, http.StatusInternalServerError, "logout_failed", "Could not logout.")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"loggedOut": true})
}

func (s *Server) requireAuthenticatedUser(w http.ResponseWriter, r *http.Request) (storage.User, string, bool) {
	token := bearerToken(r.Header.Get("Authorization"))
	if token == "" {
		writeError(w, http.StatusUnauthorized, "auth_required", "Authorization bearer token is required.")
		return storage.User{}, "", false
	}
	session, err := s.repo.GetSessionByToken(r.Context(), token)
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusUnauthorized, "invalid_session", "Session is missing or expired.")
			return storage.User{}, "", false
		}
		s.logger.Error("get session failed", "error", err)
		writeError(w, http.StatusInternalServerError, "auth_failed", "Could not validate session.")
		return storage.User{}, "", false
	}
	user, err := s.repo.GetUserByID(r.Context(), session.UserID)
	if err != nil {
		if err == sql.ErrNoRows {
			writeError(w, http.StatusUnauthorized, "invalid_session", "Session user no longer exists.")
			return storage.User{}, "", false
		}
		s.logger.Error("get user by id failed", "error", err)
		writeError(w, http.StatusInternalServerError, "auth_failed", "Could not validate session.")
		return storage.User{}, "", false
	}
	return user, token, true
}

func bearerToken(authHeader string) string {
	const prefix = "Bearer "
	if !strings.HasPrefix(authHeader, prefix) {
		return ""
	}
	return strings.TrimSpace(strings.TrimPrefix(authHeader, prefix))
}

func mapUserResponse(user storage.User) map[string]any {
	return map[string]any{
		"id":    user.ID,
		"email": user.Email,
		"name":  user.Name,
	}
}
