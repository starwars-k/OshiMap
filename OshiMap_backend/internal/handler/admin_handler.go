package handler

import (
	"crypto/subtle"
	"net/http"
	"os"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
)

type AdminHandler struct {
	Pool *pgxpool.Pool
}

func AdminKeyMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		if !validAdminKey(c.GetHeader("X-Admin-Key")) {
			abortAdminUnauthorized(c)
			return
		}
		c.Next()
	}
}

func validAdminKey(provided string) bool {
	expected := os.Getenv("ADMIN_API_KEY")
	if expected == "" || provided == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(provided), []byte(expected)) == 1
}

func abortAdminUnauthorized(c *gin.Context) {
	c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
}

func (h *AdminHandler) GetDashboardStats(c *gin.Context) {
	ctx := c.Request.Context()
	var totalUsers, totalPins, totalOfficialSpots int
	if err := h.Pool.QueryRow(ctx, `SELECT COUNT(*) FROM users`).Scan(&totalUsers); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}
	if err := h.Pool.QueryRow(ctx, `SELECT COUNT(*) FROM map_pins`).Scan(&totalPins); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}
	if err := h.Pool.QueryRow(ctx, `SELECT COUNT(*) FROM official_spots`).Scan(&totalOfficialSpots); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}

	dailyUsers := make([]gin.H, 0)
	rows, err := h.Pool.Query(ctx, `SELECT TO_CHAR(DATE(created_at), 'YYYY-MM-DD') AS d, COUNT(*) FROM users WHERE created_at >= NOW() - INTERVAL '14 days' GROUP BY d ORDER BY d ASC`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}
	for rows.Next() {
		var date string
		var count int
		if err := rows.Scan(&date, &count); err != nil {
			rows.Close()
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
			return
		}
		dailyUsers = append(dailyUsers, gin.H{"date": date, "count": count})
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}
	rows.Close()

	monthlyUsers := make([]gin.H, 0)
	rows, err = h.Pool.Query(ctx, `SELECT TO_CHAR(created_at, 'YYYY-MM') AS m, COUNT(*) FROM users WHERE created_at >= NOW() - INTERVAL '6 months' GROUP BY m ORDER BY m ASC`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}
	for rows.Next() {
		var month string
		var count int
		if err := rows.Scan(&month, &count); err != nil {
			rows.Close()
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
			return
		}
		monthlyUsers = append(monthlyUsers, gin.H{"month": month, "count": count})
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch dashboard stats"})
		return
	}
	rows.Close()

	c.JSON(http.StatusOK, gin.H{
		"total_users": totalUsers, "total_pins": totalPins,
		"total_official_spots": totalOfficialSpots,
		"daily_users":          dailyUsers, "monthly_users": monthlyUsers,
	})
}

func (h *AdminHandler) GetSettings(c *gin.Context) {
	rows, err := h.Pool.Query(c.Request.Context(), `SELECT key, value_bool FROM app_settings`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch settings"})
		return
	}
	defer rows.Close()
	settings := make(map[string]bool)
	for rows.Next() {
		var key string
		var value bool
		if err := rows.Scan(&key, &value); err == nil {
			settings[key] = value
		}
	}
	c.JSON(http.StatusOK, settings)
}

func (h *AdminHandler) UpdateSettings(c *gin.Context) {
	var req struct {
		ShowGroupRankingChart *bool `json:"show_group_ranking_chart"`
		ShowGroupRankingCount *bool `json:"show_group_ranking_count"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}

	ctx := c.Request.Context()
	if req.ShowGroupRankingChart != nil {
		if _, err := h.Pool.Exec(ctx,
			`INSERT INTO app_settings (key, value_bool, updated_at) VALUES ('show_group_ranking_chart', $1, NOW())
			 ON CONFLICT (key) DO UPDATE SET value_bool = EXCLUDED.value_bool, updated_at = NOW()`,
			*req.ShowGroupRankingChart,
		); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update settings"})
			return
		}
	}
	if req.ShowGroupRankingCount != nil {
		if _, err := h.Pool.Exec(ctx,
			`INSERT INTO app_settings (key, value_bool, updated_at) VALUES ('show_group_ranking_count', $1, NOW())
			 ON CONFLICT (key) DO UPDATE SET value_bool = EXCLUDED.value_bool, updated_at = NOW()`,
			*req.ShowGroupRankingCount,
		); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update settings"})
			return
		}
	}
	h.GetSettings(c)
}

func (h *AdminHandler) CreateGroup(c *gin.Context) {
	var req struct {
		Name          string `json:"name" binding:"required"`
		ThemeColorHex string `json:"theme_color_hex" binding:"required"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	var id int64
	if err := h.Pool.QueryRow(c.Request.Context(),
		`INSERT INTO oshi_groups (name, theme_color_hex) VALUES ($1, $2) RETURNING id`,
		req.Name, req.ThemeColorHex,
	).Scan(&id); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create group"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id})
}

func (h *AdminHandler) CreateMember(c *gin.Context) {
	var req struct {
		GroupID        int64  `json:"group_id" binding:"required"`
		Name           string `json:"name" binding:"required"`
		MemberColorHex string `json:"member_color_hex" binding:"required"`
		DisplayOrder   int    `json:"display_order"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	var id int64
	if err := h.Pool.QueryRow(c.Request.Context(),
		`INSERT INTO oshi_members (group_id, name, member_color_hex, display_order) VALUES ($1, $2, $3, $4) RETURNING id`,
		req.GroupID, req.Name, req.MemberColorHex, req.DisplayOrder,
	).Scan(&id); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create member"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id})
}

func (h *AdminHandler) GetGroups(c *gin.Context) {
	rows, err := h.Pool.Query(c.Request.Context(),
		`SELECT id, name, theme_color_hex FROM oshi_groups ORDER BY id ASC`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch groups"})
		return
	}
	defer rows.Close()

	groups := make([]gin.H, 0)
	for rows.Next() {
		var id int64
		var name, themeColorHex string
		if err := rows.Scan(&id, &name, &themeColorHex); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch groups"})
			return
		}
		groups = append(groups, gin.H{
			"id": id, "name": name, "theme_color_hex": themeColorHex,
		})
	}
	c.JSON(http.StatusOK, groups)
}

func (h *AdminHandler) GetOfficialSpots(c *gin.Context) {
	rows, err := h.Pool.Query(c.Request.Context(),
		`SELECT s.id, s.group_id, g.name, s.spot_type, s.title, COALESCE(s.description, ''), s.latitude, s.longitude FROM official_spots s JOIN oshi_groups g ON s.group_id = g.id ORDER BY s.id DESC`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch official spots"})
		return
	}
	defer rows.Close()

	spots := make([]gin.H, 0)
	for rows.Next() {
		var id, groupID int64
		var groupName, spotType, title, description string
		var latitude, longitude float64
		if err := rows.Scan(&id, &groupID, &groupName, &spotType, &title, &description, &latitude, &longitude); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch official spots"})
			return
		}
		spots = append(spots, gin.H{
			"id":          id,
			"group_id":    groupID,
			"group_name":  groupName,
			"spot_type":   spotType,
			"title":       title,
			"description": description,
			"latitude":    latitude,
			"longitude":   longitude,
		})
	}
	c.JSON(http.StatusOK, spots)
}

func (h *AdminHandler) DeleteOfficialSpot(c *gin.Context) {
	if _, err := h.Pool.Exec(c.Request.Context(), `DELETE FROM official_spots WHERE id = $1`, c.Param("id")); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete official spot"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"deleted": true})
}
