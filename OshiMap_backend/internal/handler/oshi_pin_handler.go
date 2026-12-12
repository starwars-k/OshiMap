package handler

import (
	"context"
	"net/http"
	"strconv"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
)

type OshiPinHandler struct {
	Pool *pgxpool.Pool
}

// 1. グループ＆メンバー一覧取得
func (h *OshiPinHandler) GetGroups(c *gin.Context) {
	ctx := context.Background()
	rows, err := h.Pool.Query(ctx, `SELECT id, name, agency_category, theme_color_hex FROM oshi_groups ORDER BY id ASC`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch groups"})
		return
	}
	defer rows.Close()

	var result []gin.H
	for rows.Next() {
		var id int64
		var name, color string
		var category *string
		if err := rows.Scan(&id, &name, &category, &color); err == nil {
			result = append(result, gin.H{
				"id":              id,
				"name":            name,
				"agency_category": category,
				"theme_color_hex": color,
			})
		}
	}
	c.JSON(http.StatusOK, result)
}

// 2. 推し登録（上限枠チェック付き）
type AddOshiRequest struct {
	GroupID   int64  `json:"group_id" binding:"required"`
	MemberID  *int64 `json:"member_id"`
	StartedAt string `json:"started_at"` // YYYY-MM-DD
	IsPrimary bool   `json:"is_primary"`
}

func (h *OshiPinHandler) AddUserOshi(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req AddOshiRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}

	ctx := context.Background()
	var currentCount, maxSlots int
	err := h.Pool.QueryRow(ctx,
		`SELECT (SELECT COUNT(*) FROM user_oshis WHERE user_id = $1), max_oshi_slots FROM users WHERE id = $1`, userID,
	).Scan(&currentCount, &maxSlots)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to verify oshi slots"})
		return
	}
	if currentCount >= maxSlots {
		c.JSON(http.StatusForbidden, gin.H{"error": "Oshi slot limit reached. Earn points to unlock more!"})
		return
	}

	startedAt := time.Now().Format("2006-01-02")
	if req.StartedAt != "" {
		startedAt = req.StartedAt
	}

	_, err = h.Pool.Exec(ctx,
		`INSERT INTO user_oshis (user_id, group_id, member_id, started_at, is_primary) VALUES ($1, $2, $3, $4, $5)`,
		userID, req.GroupID, req.MemberID, startedAt, req.IsPrimary,
	)
	if err != nil {
		c.JSON(http.StatusConflict, gin.H{"error": "Already registered or invalid group/member"})
		return
	}

	c.JSON(http.StatusCreated, gin.H{"message": "Oshi registered successfully"})
}

// 3. 推しグループ対抗ユーザー数チャート
func (h *OshiPinHandler) GetGroupRankings(c *gin.Context) {
	rows, err := h.Pool.Query(context.Background(), `
		SELECT g.id, g.name, g.theme_color_hex, COUNT(DISTINCT uo.user_id) AS fan_count
		FROM oshi_groups g
		LEFT JOIN user_oshis uo ON g.id = uo.group_id
		GROUP BY g.id, g.name, g.theme_color_hex
		ORDER BY fan_count DESC, g.id ASC
	`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch rankings"})
		return
	}
	defer rows.Close()

	var rankings []gin.H
	for rows.Next() {
		var id, fanCount int64
		var name, color string
		if err := rows.Scan(&id, &name, &color, &fanCount); err == nil {
			rankings = append(rankings, gin.H{
				"group_id":        id,
				"group_name":      name,
				"theme_color_hex": color,
				"fan_count":       fanCount,
			})
		}
	}
	c.JSON(http.StatusOK, rankings)
}

// 4. 地図ピン一覧取得（同じ推しの公開ピン ＋ 自分のピン）
func (h *OshiPinHandler) GetPins(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	groupIDStr := c.Query("group_id")
	if groupIDStr == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "group_id query parameter is required"})
		return
	}
	groupID, _ := strconv.ParseInt(groupIDStr, 10, 64)

	rows, err := h.Pool.Query(context.Background(), `
		SELECT p.id, p.user_id, u.username, p.place_name, p.latitude, p.longitude,
		       p.status, p.memo, p.is_public, p.likes_count,
		       COALESCE((SELECT array_agg(image_url ORDER BY display_order) FROM pin_photos WHERE pin_id = p.id), '{}')
		FROM map_pins p
		JOIN users u ON p.user_id = u.id
		WHERE p.group_id = $1 AND (p.is_public = TRUE OR p.user_id = $2)
		ORDER BY p.created_at DESC
	`, groupID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch pins"})
		return
	}
	defer rows.Close()

	var pins []gin.H
	for rows.Next() {
		var id, ownerID int64
		var likesCount int
		var username, placeName, status string
		var memo *string
		var lat, lng float64
		var isPublic bool
		var photos []string

		if err := rows.Scan(&id, &ownerID, &username, &placeName, &lat, &lng, &status, &memo, &isPublic, &likesCount, &photos); err == nil {
			pins = append(pins, gin.H{
				"id":          id,
				"user_id":     ownerID,
				"username":    username,
				"place_name":  placeName,
				"latitude":    lat,
				"longitude":   lng,
				"status":      status,
				"memo":        memo,
				"is_public":   isPublic,
				"likes_count": likesCount,
				"photos":      photos,
			})
		}
	}
	c.JSON(http.StatusOK, pins)
}

// 5. 新規ピン登録（写真URL配列も同時保存）
type CreatePinRequest struct {
	GroupID        int64    `json:"group_id" binding:"required"`
	OfficialSpotID *int64   `json:"official_spot_id"`
	PlaceName      string   `json:"place_name" binding:"required"`
	Latitude       float64  `json:"latitude" binding:"required"`
	Longitude      float64  `json:"longitude" binding:"required"`
	Status         string   `json:"status" binding:"required"` // VISITED or WANT_TO_GO
	VisitedDate    *string  `json:"visited_date"`
	Memo           *string  `json:"memo"`
	IsPublic       bool     `json:"is_public"`
	PhotoURLs      []string `json:"photo_urls"`
}

func (h *OshiPinHandler) CreatePin(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req CreatePinRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}

	ctx := context.Background()
	tx, err := h.Pool.Begin(ctx)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Transaction error"})
		return
	}
	defer tx.Rollback(ctx)

	var pinID int64
	err = tx.QueryRow(ctx, `
		INSERT INTO map_pins (user_id, group_id, official_spot_id, place_name, latitude, longitude, status, visited_date, memo, is_public)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING id
	`, userID, req.GroupID, req.OfficialSpotID, req.PlaceName, req.Latitude, req.Longitude, req.Status, req.VisitedDate, req.Memo, req.IsPublic).Scan(&pinID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create pin"})
		return
	}

	for i, url := range req.PhotoURLs {
		_, err := tx.Exec(ctx, `INSERT INTO pin_photos (pin_id, image_url, display_order) VALUES ($1, $2, $3)`, pinID, url, i)
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to save pin photo"})
			return
		}
	}

	if err := tx.Commit(ctx); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to commit pin"})
		return
	}

	c.JSON(http.StatusCreated, gin.H{"id": pinID, "message": "Pin created successfully"})
}

// 6. いいねトグル（登録/解除とキャッシュ更新）
func (h *OshiPinHandler) ToggleLike(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	pinID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid pin ID"})
		return
	}

	ctx := context.Background()
	tx, err := h.Pool.Begin(ctx)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Transaction error"})
		return
	}
	defer tx.Rollback(ctx)

	tag, err := tx.Exec(ctx, `DELETE FROM pin_likes WHERE pin_id = $1 AND user_id = $2`, pinID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to toggle like"})
		return
	}

	liked := false
	if tag.RowsAffected() > 0 {
		_, _ = tx.Exec(ctx, `UPDATE map_pins SET likes_count = GREATEST(likes_count - 1, 0) WHERE id = $1`, pinID)
	} else {
		_, err = tx.Exec(ctx, `INSERT INTO pin_likes (pin_id, user_id) VALUES ($1, $2)`, pinID, userID)
		if err != nil {
			c.JSON(http.StatusNotFound, gin.H{"error": "Pin not found"})
			return
		}
		_, _ = tx.Exec(ctx, `UPDATE map_pins SET likes_count = likes_count + 1 WHERE id = $1`, pinID)
		liked = true
	}

	if err := tx.Commit(ctx); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to commit like"})
		return
	}

	c.JSON(http.StatusOK, gin.H{"liked": liked})
}