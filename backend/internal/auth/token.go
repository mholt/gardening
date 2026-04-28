package auth

import (
	"crypto/rand"
	"encoding/hex"
)

func NewID() (string, error) {
	return randomHex(16)
}

func NewSessionToken() (string, error) {
	return randomHex(32)
}

func randomHex(size int) (string, error) {
	bytes := make([]byte, size)
	if _, err := rand.Read(bytes); err != nil {
		return "", err
	}
	return hex.EncodeToString(bytes), nil
}
