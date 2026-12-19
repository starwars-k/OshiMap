package handler

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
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
	Identifier string `json:"identifier"`
	Email      string `json:"email"`
	Username   string `json:"username"`
	Password   string `json:"password" binding:"required"`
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
		c.JSON(http.StatusBadRequest, gin.H{"error": "入力内容が正しくありません"})
		return
	}
	req.Username = strings.TrimSpace(req.Username)
	req.Email = strings.TrimSpace(req.Email)
	if req.Username == "" || req.Email == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "ユーザーネームとメールアドレスは必須です"})
		return
	}
	if strings.Contains(req.Username, "@") {
		c.JSON(http.StatusBadRequest, gin.H{"error": "ユーザーネームに @ は使用できません"})
		return
	}

	var exists int
	if err := h.Pool.QueryRow(context.Background(),
		`SELECT 1 FROM users WHERE LOWER(username) = LOWER($1) OR LOWER(email) = LOWER($1) LIMIT 1`,
		req.Username,
	).Scan(&exists); err == nil {
		c.JSON(http.StatusConflict, gin.H{"error": "このユーザーネームは既に使用されています"})
		return
	}
	if err := h.Pool.QueryRow(context.Background(),
		`SELECT 1 FROM users WHERE LOWER(email) = LOWER($1) LIMIT 1`,
		req.Email,
	).Scan(&exists); err == nil {
		c.JSON(http.StatusConflict, gin.H{"error": "このメールアドレスは既に使用されています"})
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
		c.JSON(http.StatusConflict, gin.H{"error": "このメールアドレスまたはユーザーネームは既に使用されています"})
		return
	}

	token, err := generateToken(userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to generate token"})
		return
	}

	c.JSON(http.StatusCreated, gin.H{"token": token, "user_id": userID, "username": req.Username, "app_theme_color": "#EC4899"})
}

func (h *AuthHandler) Login(c *gin.Context) {
	var req LoginRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	identifier := strings.TrimSpace(req.Identifier)
	if identifier == "" {
		identifier = strings.TrimSpace(req.Email)
	}
	if identifier == "" {
		identifier = strings.TrimSpace(req.Username)
	}
	if identifier == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "メールアドレスまたはユーザーネームを入力してください"})
		return
	}

	var userID int64
	var username, passwordHash, appThemeColor string
	err := h.Pool.QueryRow(c.Request.Context(),
		`SELECT id, username, password_hash, COALESCE(app_theme_color, '#EC4899') FROM users WHERE LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($1)`,
		identifier,
	).Scan(&userID, &username, &passwordHash, &appThemeColor)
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

	c.JSON(http.StatusOK, gin.H{"token": token, "user_id": userID, "username": username, "app_theme_color": appThemeColor})
}

type ForgotPasswordRequest struct {
	Email string `json:"email" binding:"required,email"`
}

type ResetPasswordRequest struct {
	Email       string `json:"email" binding:"required,email"`
	Code        string `json:"code" binding:"required"`
	NewPassword string `json:"new_password" binding:"required,min=6"`
}

func codeHash(code string) string {
	sum := sha256.Sum256([]byte(code))
	return hex.EncodeToString(sum[:])
}

func (h *AuthHandler) ForgotPassword(c *gin.Context) {
	var req ForgotPasswordRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	apiKey := strings.TrimSpace(os.Getenv("RESEND_API_KEY"))
	if apiKey == "" {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "メール送信設定（RESEND_API_KEY）が未構成です"})
		return
	}
	from := strings.TrimSpace(os.Getenv("RESEND_FROM_EMAIL"))
	if from == "" {
		from = "OshiMap <onboarding@resend.dev>"
	}
	var userID int64
	err := h.Pool.QueryRow(c.Request.Context(), `SELECT id FROM users WHERE LOWER(TRIM(email)) = $1`, email).Scan(&userID)
	if err == nil {
		var randomBytes [3]byte
		if _, err := rand.Read(randomBytes[:]); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "確認コードの生成に失敗しました"})
			return
		}
		codeNumber := int(randomBytes[0])<<16 | int(randomBytes[1])<<8 | int(randomBytes[2])
		code := fmt.Sprintf("%06d", codeNumber%1000000)
		if len(code) != 6 {
			code = "000000"
		}
		hash := codeHash(code)
		var resetID int64
		if err := h.Pool.QueryRow(c.Request.Context(),
			`INSERT INTO password_reset_codes (user_id, email, code_hash, expires_at) VALUES ($1, $2, $3, NOW() + INTERVAL '15 minutes') RETURNING id`,
			userID, email, hash,
		).Scan(&resetID); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "確認コードの保存に失敗しました"})
			return
		}
		payload, _ := json.Marshal(map[string]string{
			"from":    from,
			"to":      email,
			"subject": "OshiMap パスワード再設定コード",
			"html":    fmt.Sprintf("<p>OshiMapのパスワード再設定コードは <strong>%s</strong> です。15分以内にご入力ください。</p>", code),
		})
		reqResend, err := http.NewRequest(http.MethodPost, "https://api.resend.com/emails", bytes.NewReader(payload))
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "確認メールの作成に失敗しました"})
			return
		}
		reqResend.Header.Set("Authorization", "Bearer "+apiKey)
		reqResend.Header.Set("Content-Type", "application/json")
		client := &http.Client{Timeout: 15 * time.Second}
		res, err := client.Do(reqResend)
		if err != nil {
			_, _ = h.Pool.Exec(c.Request.Context(), `DELETE FROM password_reset_codes WHERE id = $1`, resetID)
			c.JSON(http.StatusBadGateway, gin.H{"error": fmt.Sprintf("確認メールの送信に失敗しました（ネットワークエラー: %v）", err)})
			return
		}
		defer res.Body.Close()
		if res.StatusCode < 200 || res.StatusCode >= 300 {
			body, _ := io.ReadAll(io.LimitReader(res.Body, 2048))
			detail := strings.TrimSpace(string(body))
			_, _ = h.Pool.Exec(c.Request.Context(), `DELETE FROM password_reset_codes WHERE id = $1`, resetID)
			log.Printf("Resend password reset email failed: status=%d body=%s", res.StatusCode, detail)
			c.JSON(http.StatusBadGateway, gin.H{"error": fmt.Sprintf("確認メールの送信に失敗しました（Resendステータス %d: %s）", res.StatusCode, detail)})
			return
		}
	}

	c.JSON(http.StatusOK, gin.H{"message": "入力されたメールアドレスにアカウントが存在する場合、パスワード再設定用の確認コードを送信しました"})
}

func (h *AuthHandler) ResetPassword(c *gin.Context) {
	var req ResetPasswordRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	email := strings.TrimSpace(req.Email)
	code := strings.TrimSpace(req.Code)
	if len(code) != 6 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "確認コードは6桁で入力してください"})
		return
	}
	var resetID, userID int64
	err := h.Pool.QueryRow(c.Request.Context(), `
		SELECT r.id, r.user_id
		FROM password_reset_codes r
		JOIN users u ON u.id = r.user_id
		WHERE LOWER(r.email) = LOWER($1) AND r.used = FALSE AND r.expires_at > NOW()
		  AND r.code_hash = $2
		ORDER BY r.created_at DESC LIMIT 1`,
		email, codeHash(code),
	).Scan(&resetID, &userID)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "確認コードが無効または期限切れです"})
		return
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(req.NewPassword), bcrypt.DefaultCost)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "パスワードの更新に失敗しました"})
		return
	}
	tx, err := h.Pool.Begin(c.Request.Context())
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "パスワードの更新に失敗しました"})
		return
	}
	defer tx.Rollback(c.Request.Context())
	if _, err := tx.Exec(c.Request.Context(), `UPDATE users SET password_hash = $1 WHERE id = $2`, string(hash), userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "パスワードの更新に失敗しました"})
		return
	}
	if _, err := tx.Exec(c.Request.Context(), `UPDATE password_reset_codes SET used = TRUE WHERE id = $1`, resetID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "パスワードの更新に失敗しました"})
		return
	}
	if err := tx.Commit(c.Request.Context()); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "パスワードの更新に失敗しました"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"message": "パスワードを変更しました"})
}

func (h *AuthHandler) GetMe(c *gin.Context) {
	userID, ok := c.Get("user_id")
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "ユーザー情報が見つかりません。再度ログインしてください。"})
		return
	}
	id, ok := userID.(int64)
	if !ok || id <= 0 {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "ユーザー情報が見つかりません。再度ログインしてください。"})
		return
	}

	var username, email, appThemeColor string
	var points, maxSlots int
	var wallpaperURL *string
	var homeLat, homeLng *float64
	err := h.Pool.QueryRow(context.Background(),
		`SELECT username, email, points, max_oshi_slots, wallpaper_url, home_latitude, home_longitude, COALESCE(app_theme_color, '#EC4899') FROM users WHERE id = $1`, id,
	).Scan(&username, &email, &points, &maxSlots, &wallpaperURL, &homeLat, &homeLng, &appThemeColor)
	if err == sql.ErrNoRows || err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "ユーザー情報が見つかりません。再度ログインしてください。"})
		return
	}
	username = strings.TrimSpace(username)
	email = strings.TrimSpace(email)
	if username == "" || email == "" {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "ユーザー情報が見つかりません。再度ログインしてください。"})
		return
	}

	c.JSON(http.StatusOK, gin.H{
		"id":              id,
		"username":        username,
		"email":           email,
		"points":          points,
		"max_oshi_slots":  maxSlots,
		"wallpaper_url":   wallpaperURL,
		"home_latitude":   homeLat,
		"home_longitude":  homeLng,
		"app_theme_color": appThemeColor,
	})
}

func (h *AuthHandler) UpdateThemeColor(c *gin.Context) {
	var req struct {
		AppThemeColor string `json:"app_theme_color"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid request"})
		return
	}
	color := strings.TrimSpace(req.AppThemeColor)
	if len(color) != 7 || !strings.HasPrefix(color, "#") {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid app theme color"})
		return
	}
	if _, err := hex.DecodeString(strings.TrimPrefix(color, "#")); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid app theme color"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	if _, err := h.Pool.Exec(c.Request.Context(),
		`UPDATE users SET app_theme_color=$1 WHERE id=$2`, strings.ToUpper(color), userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update app theme color"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"app_theme_color": strings.ToUpper(color)})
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

func (h *AuthHandler) UpdateProfile(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req struct {
		Username string `json:"username"`
		Email    string `json:"email"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	req.Username = strings.TrimSpace(req.Username)
	req.Email = strings.TrimSpace(req.Email)
	if req.Username == "" || req.Email == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "ユーザーネームとメールアドレスは必須です"})
		return
	}
	if strings.Contains(req.Username, "@") {
		c.JSON(http.StatusBadRequest, gin.H{"error": "ユーザーネームに @ は使用できません"})
		return
	}

	var exists int
	if err := h.Pool.QueryRow(c.Request.Context(),
		`SELECT 1 FROM users WHERE id != $1 AND (LOWER(username) = LOWER($2) OR LOWER(email) = LOWER($3)) LIMIT 1`,
		userID, req.Username, req.Email,
	).Scan(&exists); err == nil {
		c.JSON(http.StatusConflict, gin.H{"error": "ユーザーネームまたはメールアドレスが既に使用されています"})
		return
	}

	var username, email string
	err := h.Pool.QueryRow(c.Request.Context(),
		`UPDATE users SET username = $1, email = $2 WHERE id = $3 RETURNING username, email`,
		req.Username, req.Email, userID,
	).Scan(&username, &email)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "プロフィールの更新に失敗しました"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"id": userID, "username": username, "email": email})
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
