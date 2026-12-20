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

func defaultLayoutOptions() map[string]any {
	return map[string]any{
		"card_theme":    "notebook",
		"song_format":   "polaroid_grid",
		"live_format":   "ticket",
		"stat_format":   "stamp",
		"card_aspect":   "story",
		"section_order": []string{"header", "bio", "stats", "favorite_songs", "attended_lives", "favorite_lives"},
	}
}

func sanitizeLayoutOptions(raw map[string]any) map[string]any {
	out := defaultLayoutOptions()
	enumDefaults := map[string]string{
		"card_theme": "notebook", "song_format": "polaroid_grid",
		"live_format": "ticket", "stat_format": "stamp", "card_aspect": "story",
	}
	allowed := map[string]map[string]bool{
		"card_theme":  {"notebook": true, "polaroid": true, "ticket": true},
		"song_format": {"polaroid_grid": true, "cd_shelf": true, "list": true},
		"live_format": {"ticket": true, "stamp_list": true},
		"stat_format": {"stamp": true, "label": true},
		"card_aspect": {"story": true, "auto": true},
	}
	for key, fallback := range enumDefaults {
		if value, ok := raw[key].(string); ok && allowed[key][value] {
			out[key] = value
		} else {
			out[key] = fallback
		}
	}
	defaultOrder := []string{"header", "bio", "stats", "favorite_songs", "attended_lives", "favorite_lives"}
	seen := map[string]bool{}
	order := make([]string, 0, len(defaultOrder))
	if values, ok := raw["section_order"].([]any); ok {
		for _, value := range values {
			key, ok := value.(string)
			if ok && !seen[key] {
				valid := false
				for _, allowedKey := range defaultOrder {
					if key == allowedKey {
						valid = true
					}
				}
				if valid {
					seen[key] = true
					order = append(order, key)
				}
			}
		}
	}
	for _, key := range defaultOrder {
		if !seen[key] {
			order = append(order, key)
		}
	}
	out["section_order"] = order
	return out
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
	var displayJSON, songsJSON, livesJSON, attendedLivesJSON, layoutJSON []byte
	var bio string
	err := h.DB.QueryRow(`SELECT display_config, favorite_songs, favorite_lives, attended_lives, bio, layout_options FROM user_profiles WHERE user_id=$1`, userID).
		Scan(&displayJSON, &songsJSON, &livesJSON, &attendedLivesJSON, &bio, &layoutJSON)
	if err == sql.ErrNoRows {
		c.JSON(http.StatusOK, gin.H{"display_config": defaultProfileConfig(), "layout_options": defaultLayoutOptions(), "favorite_songs": []any{}, "favorite_lives": []any{}, "attended_lives": []any{}, "bio": ""})
		return
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "プロフィールを取得できませんでした"})
		return
	}
	var display map[string]bool
	var songs, lives, attendedLives []any
	var layout map[string]any
	_ = json.Unmarshal(displayJSON, &display)
	_ = json.Unmarshal(layoutJSON, &layout)
	_ = json.Unmarshal(songsJSON, &songs)
	_ = json.Unmarshal(livesJSON, &lives)
	_ = json.Unmarshal(attendedLivesJSON, &attendedLives)
	if len(attendedLives) > 100 {
		attendedLives = attendedLives[:100]
	}
	if display == nil {
		display = defaultProfileConfig()
	}
	c.JSON(http.StatusOK, gin.H{"display_config": display, "layout_options": sanitizeLayoutOptions(layout), "favorite_songs": songs, "favorite_lives": lives, "attended_lives": attendedLives, "bio": bio})
}

type profileInput struct {
	DisplayConfig map[string]bool `json:"display_config"`
	LayoutOptions map[string]any  `json:"layout_options"`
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
	input.LayoutOptions = sanitizeLayoutOptions(input.LayoutOptions)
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
	layoutJSON, _ := json.Marshal(input.LayoutOptions)
	songsJSON, _ := json.Marshal(input.FavoriteSongs)
	livesJSON, _ := json.Marshal(input.FavoriteLives)
	attendedLivesJSON, _ := json.Marshal(input.AttendedLives)
	_, err := h.DB.Exec(`
		INSERT INTO user_profiles (user_id, display_config, layout_options, favorite_songs, favorite_lives, attended_lives, bio, updated_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,NOW())
		ON CONFLICT (user_id) DO UPDATE SET
		  display_config=EXCLUDED.display_config,
		  layout_options=EXCLUDED.layout_options,
		  favorite_songs=EXCLUDED.favorite_songs,
		  favorite_lives=EXCLUDED.favorite_lives,
		  attended_lives=EXCLUDED.attended_lives,
		  bio=EXCLUDED.bio,
		  updated_at=NOW()
	`, userID, displayJSON, layoutJSON, songsJSON, livesJSON, attendedLivesJSON, input.Bio)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "プロフィールを保存できませんでした"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"display_config": input.DisplayConfig, "layout_options": input.LayoutOptions, "favorite_songs": input.FavoriteSongs, "favorite_lives": input.FavoriteLives, "attended_lives": input.AttendedLives, "bio": input.Bio})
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
	layout := defaultLayoutOptions()
	var songs, lives, attendedLives []any
	var bio string
	var displayJSON, songsJSON, livesJSON, attendedLivesJSON, layoutJSON []byte
	err = h.DB.QueryRow(`SELECT display_config, favorite_songs, favorite_lives, attended_lives, bio, layout_options FROM user_profiles WHERE user_id=$1`, userID).
		Scan(&displayJSON, &songsJSON, &livesJSON, &attendedLivesJSON, &bio, &layoutJSON)
	if err == nil {
		_ = json.Unmarshal(displayJSON, &display)
		var rawLayout map[string]any
		_ = json.Unmarshal(layoutJSON, &rawLayout)
		layout = sanitizeLayoutOptions(rawLayout)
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
	result["layout_options"] = layout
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
