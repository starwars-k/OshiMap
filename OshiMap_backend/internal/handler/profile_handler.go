package handler

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/gin-gonic/gin"
)

type ProfileHandler struct {
	DB *sql.DB
}

func parsePositiveInt64(value string) (int64, error) {
	id, err := strconv.ParseInt(value, 10, 64)
	if err != nil || id <= 0 {
		return 0, strconv.ErrSyntax
	}
	return id, nil
}

func computeOshiDays(groups []gin.H) int {
	var oldest time.Time
	for _, group := range groups {
		if raw, ok := group["started_at"].(time.Time); ok && !raw.IsZero() {
			if oldest.IsZero() || raw.Before(oldest) {
				oldest = raw
			}
		}
	}
	if oldest.IsZero() {
		return 0
	}
	days := int(time.Since(oldest).Hours() / 24)
	if days < 0 {
		return 0
	}
	return days + 1
}

func (h *ProfileHandler) SearchMusic(c *gin.Context) {
	q := strings.TrimSpace(c.Query("q"))
	if q == "" {
		c.JSON(http.StatusOK, []any{})
		return
	}
	endpoint := "https://itunes.apple.com/search?term=" + url.QueryEscape(q) + "&entity=song&country=JP&limit=15"
	client := &http.Client{Timeout: 8 * time.Second}
	resp, err := client.Get(endpoint)
	if err != nil {
		c.JSON(http.StatusBadGateway, gin.H{"error": "iTunesの検索に失敗しました"})
		return
	}
	defer resp.Body.Close()
	var payload struct {
		Results []struct {
			TrackID      int64  `json:"trackId"`
			Title        string `json:"trackName"`
			Artist       string `json:"artistName"`
			ArtworkURL   string `json:"artworkUrl100"`
			PreviewURL   string `json:"previewUrl"`
			TrackViewURL string `json:"trackViewUrl"`
		} `json:"results"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		c.JSON(http.StatusBadGateway, gin.H{"error": "iTunesの応答を解析できませんでした"})
		return
	}
	results := make([]gin.H, 0, len(payload.Results))
	for _, item := range payload.Results {
		results = append(results, gin.H{
			"track_id":       strconv.FormatInt(item.TrackID, 10),
			"title":          item.Title,
			"artist":         item.Artist,
			"artwork_url":    item.ArtworkURL,
			"preview_url":    item.PreviewURL,
			"track_view_url": item.TrackViewURL,
		})
	}
	c.JSON(http.StatusOK, results)
}

func defaultProfileConfig() map[string]bool {
	return map[string]bool{
		"show_username":       true,
		"show_groups":         true,
		"show_members":        true,
		"show_visited_count":  true,
		"show_want_count":     true,
		"show_live_count":     true,
		"show_attended_lives": true,
		"show_oshi_days":      true,
		"show_favorite_songs": true,
		"show_favorite_lives": true,
	}
}

func profileUserID(c *gin.Context) int64 {
	if v, ok := c.Get("user_id"); ok {
		switch value := v.(type) {
		case int64:
			return value
		case int:
			return int64(value)
		case float64:
			return int64(value)
		case string:
			var id int64
			_ = json.Unmarshal([]byte(value), &id)
			return id
		}
	}
	return 0
}

func (h *ProfileHandler) GetMyProfile(c *gin.Context) {
	userID := profileUserID(c)
	var displayJSON, songsJSON, livesJSON, attendedLivesJSON []byte
	var bio string
	err := h.DB.QueryRow(`SELECT display_config, favorite_songs, favorite_lives, attended_lives, bio FROM user_profiles WHERE user_id=$1`, userID).
		Scan(&displayJSON, &songsJSON, &livesJSON, &attendedLivesJSON, &bio)
	if err == sql.ErrNoRows {
		c.JSON(http.StatusOK, gin.H{"display_config": defaultProfileConfig(), "favorite_songs": []any{}, "favorite_lives": []any{}, "attended_lives": []any{}, "bio": ""})
		return
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "プロフィールを取得できませんでした"})
		return
	}
	var display map[string]bool
	var songs, lives, attendedLives []any
	_ = json.Unmarshal(displayJSON, &display)
	_ = json.Unmarshal(songsJSON, &songs)
	_ = json.Unmarshal(livesJSON, &lives)
	_ = json.Unmarshal(attendedLivesJSON, &attendedLives)
	if len(attendedLives) > 100 {
		attendedLives = attendedLives[:100]
	}
	if display == nil {
		display = defaultProfileConfig()
	}
	c.JSON(http.StatusOK, gin.H{"display_config": display, "favorite_songs": songs, "favorite_lives": lives, "attended_lives": attendedLives, "bio": bio})
}

type profileInput struct {
	DisplayConfig map[string]bool `json:"display_config"`
	FavoriteSongs []any           `json:"favorite_songs"`
	FavoriteLives []any           `json:"favorite_lives"`
	AttendedLives []any           `json:"attended_lives"`
	Bio           string          `json:"bio"`
}

func (h *ProfileHandler) UpdateMyProfile(c *gin.Context) {
	userID := profileUserID(c)
	var input profileInput
	if err := c.ShouldBindJSON(&input); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "入力形式が正しくありません"})
		return
	}
	if input.DisplayConfig == nil {
		input.DisplayConfig = defaultProfileConfig()
	}
	if len(input.FavoriteSongs) > 20 {
		input.FavoriteSongs = input.FavoriteSongs[:20]
	}
	if len(input.FavoriteLives) > 20 {
		input.FavoriteLives = input.FavoriteLives[:20]
	}
	if len(input.AttendedLives) > 100 {
		input.AttendedLives = input.AttendedLives[:100]
	}
	runes := []rune(input.Bio)
	if len(runes) > 200 {
		input.Bio = string(runes[:200])
	}
	displayJSON, _ := json.Marshal(input.DisplayConfig)
	songsJSON, _ := json.Marshal(input.FavoriteSongs)
	livesJSON, _ := json.Marshal(input.FavoriteLives)
	attendedLivesJSON, _ := json.Marshal(input.AttendedLives)
	_, err := h.DB.Exec(`
		INSERT INTO user_profiles (user_id, display_config, favorite_songs, favorite_lives, attended_lives, bio, updated_at)
		VALUES ($1,$2,$3,$4,$5,$6,NOW())
		ON CONFLICT (user_id) DO UPDATE SET
		  display_config=EXCLUDED.display_config,
		  favorite_songs=EXCLUDED.favorite_songs,
		  favorite_lives=EXCLUDED.favorite_lives,
		  attended_lives=EXCLUDED.attended_lives,
		  bio=EXCLUDED.bio,
		  updated_at=NOW()
	`, userID, displayJSON, songsJSON, livesJSON, attendedLivesJSON, input.Bio)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "プロフィールを保存できませんでした"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"display_config": input.DisplayConfig, "favorite_songs": input.FavoriteSongs, "favorite_lives": input.FavoriteLives, "attended_lives": input.AttendedLives, "bio": input.Bio})
}

func (h *ProfileHandler) GetPublicProfile(c *gin.Context) {
	userID, err := parsePositiveInt64(c.Param("user_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "不正なユーザーIDです"})
		return
	}
	var username, theme string
	err = h.DB.QueryRow(`SELECT username, app_theme_color FROM users WHERE id=$1`, userID).Scan(&username, &theme)
	if err == sql.ErrNoRows {
		c.JSON(http.StatusNotFound, gin.H{"error": "ユーザーが見つかりません"})
		return
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "ユーザーを取得できませんでした"})
		return
	}
	display := defaultProfileConfig()
	var songs, lives, attendedLives []any
	var bio string
	var displayJSON, songsJSON, livesJSON, attendedLivesJSON []byte
	err = h.DB.QueryRow(`SELECT display_config, favorite_songs, favorite_lives, attended_lives, bio FROM user_profiles WHERE user_id=$1`, userID).
		Scan(&displayJSON, &songsJSON, &livesJSON, &attendedLivesJSON, &bio)
	if err == nil {
		_ = json.Unmarshal(displayJSON, &display)
		_ = json.Unmarshal(songsJSON, &songs)
		_ = json.Unmarshal(livesJSON, &lives)
		_ = json.Unmarshal(attendedLivesJSON, &attendedLives)
		if len(attendedLives) > 100 {
			attendedLives = attendedLives[:100]
		}
		if display == nil {
			display = defaultProfileConfig()
		}
	} else if err != sql.ErrNoRows {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "プロフィールを取得できませんでした"})
		return
	}

	groups := make([]gin.H, 0)
	rows, err := h.DB.Query(`
		SELECT uo.group_id, g.name, uo.member_name, uo.started_at, uo.is_primary
		FROM user_oshis uo JOIN oshi_groups g ON g.id=uo.group_id
		WHERE uo.user_id=$1 ORDER BY uo.is_primary DESC, uo.started_at ASC
	`, userID)
	if err == nil {
		defer rows.Close()
		for rows.Next() {
			var groupID int64
			var groupName, memberName string
			var startedAt sql.NullTime
			var isPrimary bool
			if rows.Scan(&groupID, &groupName, &memberName, &startedAt, &isPrimary) == nil {
				groups = append(groups, gin.H{"group_id": groupID, "group_name": groupName, "member_name": memberName, "started_at": startedAt.Time, "is_primary": isPrimary})
			}
		}
	}
	var visited, want int
	_ = h.DB.QueryRow(`SELECT COUNT(*) FROM map_pins WHERE user_id=$1 AND status='VISITED'`, userID).Scan(&visited)
	_ = h.DB.QueryRow(`SELECT COUNT(*) FROM map_pins WHERE user_id=$1 AND status='WANT_TO_GO'`, userID).Scan(&want)

	result := gin.H{"user_id": userID, "theme_color": theme, "display_config": display, "bio": ""}
	if display["show_username"] {
		result["username"] = username
	}
	if display["show_groups"] {
		result["groups"] = groups
	}
	if display["show_members"] {
		result["oshis"] = groups
	}
	if display["show_visited_count"] {
		result["visited_count"] = visited
	}
	if display["show_want_count"] {
		result["want_count"] = want
	}
	if display["show_live_count"] {
		result["live_count"] = len(attendedLives)
	}
	if display["show_oshi_days"] {
		result["oshi_days"] = computeOshiDays(groups)
	}
	if display["show_favorite_songs"] {
		result["favorite_songs"] = songs
	}
	if display["show_favorite_lives"] {
		result["favorite_lives"] = lives
	}
	if display["show_attended_lives"] {
		result["attended_lives"] = attendedLives
	}
	result["bio"] = bio
	c.JSON(http.StatusOK, result)
}
