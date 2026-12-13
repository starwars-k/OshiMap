package handler

import (
	"context"
	"net/http"
	"os"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"golang.org/x/crypto/bcrypt"
)

type AuthHandler struct {
	Pool *pgxpool.Pool
}

type SignupRequest struct {
	Username string `json:"username" binding:"required"`
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required,min=6"`
}

type LoginRequest struct {
	Email    string `json:"email" binding:"required,email"`
	Password string `json:"password" binding:"required"`
}

func generateToken(userID int64) (string, error) {
	claims := jwt.MapClaims{
		"user_id": userID,
		"exp":     time.Now().Add(72 * time.Hour).Unix(),
	}
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	return token.SignedString([]byte(os.Getenv("JWT_SECRET")))
}

func (h *AuthHandler) Signup(c *gin.Context) {
	var req SignupRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}

	hash, err := bcrypt.GenerateFromPassword([]byte(req.Password), bcrypt.DefaultCost)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to hash password"})
		return
	}

	var userID int64
	err = h.Pool.QueryRow(context.Background(),
		`INSERT INTO users (username, email, password_hash) VALUES ($1, $2, $3) RETURNING id`,
		req.Username, req.Email, string(hash),
	).Scan(&userID)
	if err != nil {
		c.JSON(http.StatusConflict, gin.H{"error": "Email already exists or invalid data"})
		return
	}

	token, err := generateToken(userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to generate token"})
		return
	}

	c.JSON(http.StatusCreated, gin.H{"token": token, "user_id": userID, "username": req.Username})
}

func (h *AuthHandler) Login(c *gin.Context) {
	var req LoginRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}

	var userID int64
	var username, passwordHash string
	err := h.Pool.QueryRow(context.Background(),
		`SELECT id, username, password_hash FROM users WHERE email = $1`, req.Email,
	).Scan(&userID, &username, &passwordHash)
	if err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "Invalid email or password"})
		return
	}

	if err := bcrypt.CompareHashAndPassword([]byte(passwordHash), []byte(req.Password)); err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "Invalid email or password"})
		return
	}

	token, err := generateToken(userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to generate token"})
		return
	}

	c.JSON(http.StatusOK, gin.H{"token": token, "user_id": userID, "username": username})
}

func (h *AuthHandler) GetMe(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)

	var username, email string
	var points, maxSlots int
	var wallpaperURL *string
	var homeLat, homeLng *float64
	err := h.Pool.QueryRow(context.Background(),
		`SELECT username, email, points, max_oshi_slots, wallpaper_url, home_latitude, home_longitude FROM users WHERE id = $1`, userID,
	).Scan(&username, &email, &points, &maxSlots, &wallpaperURL, &homeLat, &homeLng)
	if err != nil {
		c.JSON(http.StatusNotFound, gin.H{"error": "User not found"})
		return
	}

	c.JSON(http.StatusOK, gin.H{
		"id":             userID,
		"username":       username,
		"email":          email,
		"points":         points,
		"max_oshi_slots": maxSlots,
		"wallpaper_url":  wallpaperURL,
		"home_latitude":  homeLat,
		"home_longitude": homeLng,
	})
}

func (h *AuthHandler) DeleteMe(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	if _, err := h.Pool.Exec(context.Background(), `DELETE FROM users WHERE id = $1`, userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete account"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *AuthHandler) RedeemOshiSlot(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)

	var points, maxSlots int
	if err := h.Pool.QueryRow(context.Background(),
		`SELECT points, max_oshi_slots FROM users WHERE id = $1`, userID,
	).Scan(&points, &maxSlots); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch user points"})
		return
	}
	if maxSlots >= 5 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "推し枠は最大5枠まで拡張済みです"})
		return
	}
	if points < 100 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "ポイントが不足しています（100pt必要）"})
		return
	}

	var newPoints, newMaxSlots int
	if err := h.Pool.QueryRow(context.Background(),
		`UPDATE users SET points = points - 100, max_oshi_slots = max_oshi_slots + 1 WHERE id = $1 RETURNING points, max_oshi_slots`,
		userID,
	).Scan(&newPoints, &newMaxSlots); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to redeem oshi slot"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"points": newPoints, "max_oshi_slots": newMaxSlots})
}

func (h *AuthHandler) UpdateHomeLocation(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req struct {
		HomeLatitude  *float64 `json:"home_latitude"`
		HomeLongitude *float64 `json:"home_longitude"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	if _, err := h.Pool.Exec(context.Background(),
		`UPDATE users SET home_latitude = $1, home_longitude = $2 WHERE id = $3`,
		req.HomeLatitude, req.HomeLongitude, userID,
	); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update home location"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"home_latitude": req.HomeLatitude, "home_longitude": req.HomeLongitude})
}

func (h *AuthHandler) UpdateUsername(c *gin.Context) {
	var req struct {
		Username string `json:"username" binding:"required"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	userID := c.MustGet("user_id").(int64)
	if _, err := h.Pool.Exec(context.Background(), `UPDATE users SET username = $1 WHERE id = $2`, req.Username, userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update username"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"username": req.Username})
}

func (h *AuthHandler) UpdatePassword(c *gin.Context) {
	var req struct {
		CurrentPassword string `json:"current_password" binding:"required"`
		NewPassword     string `json:"new_password" binding:"required,min=6"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	userID := c.MustGet("user_id").(int64)
	var passwordHash string
	if err := h.Pool.QueryRow(context.Background(), `SELECT password_hash FROM users WHERE id = $1`, userID).Scan(&passwordHash); err != nil {
		c.JSON(http.StatusNotFound, gin.H{"error": "User not found"})
		return
	}
	if err := bcrypt.CompareHashAndPassword([]byte(passwordHash), []byte(req.CurrentPassword)); err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "Current password is incorrect"})
		return
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(req.NewPassword), bcrypt.DefaultCost)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to hash password"})
		return
	}
	if _, err := h.Pool.Exec(context.Background(), `UPDATE users SET password_hash = $1 WHERE id = $2`, string(hash), userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update password"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *AuthHandler) UpdateWallpaper(c *gin.Context) {
	var req struct {
		WallpaperURL *string `json:"wallpaper_url"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	userID := c.MustGet("user_id").(int64)
	if _, err := h.Pool.Exec(context.Background(), `UPDATE users SET wallpaper_url = $1 WHERE id = $2`, req.WallpaperURL, userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update wallpaper"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"wallpaper_url": req.WallpaperURL})
}
