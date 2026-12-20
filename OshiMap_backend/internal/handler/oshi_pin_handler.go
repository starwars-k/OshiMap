package handler

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type OshiPinHandler struct {
	Pool *pgxpool.Pool
}

func (h *OshiPinHandler) GetAppConfig(c *gin.Context) {
	config := gin.H{
		"show_group_ranking_chart": true,
		"show_group_ranking_count": false,
	}

	rows, err := h.Pool.Query(c.Request.Context(), `SELECT key, value_bool FROM app_settings`)
	if err == nil {
		defer rows.Close()
		for rows.Next() {
			var key string
			var value bool
			if err := rows.Scan(&key, &value); err == nil {
				if key == "show_group_ranking_chart" || key == "show_group_ranking_count" {
					config[key] = value
				}
			}
		}
	}

	c.JSON(http.StatusOK, config)
}

// 1. グループ＆メンバー一覧取得
func (h *OshiPinHandler) GetGroups(c *gin.Context) {
	ctx := context.Background()
	rows, err := h.Pool.Query(ctx, `SELECT id, name, agency_category, COALESCE(icon_url,'') FROM oshi_groups ORDER BY id ASC`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch groups"})
		return
	}
	defer rows.Close()

	result := make([]gin.H, 0)
	for rows.Next() {
		var id int64
		var name, iconURL string
		var category *string
		if err := rows.Scan(&id, &name, &category, &iconURL); err == nil {
			result = append(result, gin.H{
				"id":              id,
				"name":            name,
				"agency_category": category,
				"icon_url":        iconURL,
			})
		}
	}
	c.JSON(http.StatusOK, result)
}

type RealGroupCandidate struct {
	Name            string `json:"name"`
	Summary         string `json:"summary"`
	SourceURL       string `json:"source_url"`
	IconURL         string `json:"icon_url"`
	ExistingGroupID *int64 `json:"existing_group_id,omitempty"`
}

func fetchWikipediaThumbnail(ctx context.Context, name string) string {
	apiURL := "https://ja.wikipedia.org/w/api.php?action=query&format=json&prop=pageimages&piprop=thumbnail&pithumbsize=300&titles=" + url.QueryEscape(name)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, apiURL, nil)
	if err != nil {
		return ""
	}
	req.Header.Set("User-Agent", "OshiMap/1.0")
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		return ""
	}
	defer res.Body.Close()
	var data struct {
		Query struct {
			Pages map[string]struct {
				Thumbnail struct {
					Source string `json:"source"`
				} `json:"thumbnail"`
			} `json:"pages"`
		} `json:"query"`
	}
	body, _ := io.ReadAll(res.Body)
	if json.Unmarshal(body, &data) != nil {
		return ""
	}
	for _, page := range data.Query.Pages {
		if page.Thumbnail.Source != "" {
			return page.Thumbnail.Source
		}
	}
	return ""
}

func (h *OshiPinHandler) SearchRealGroups(c *gin.Context) {
	q := strings.TrimSpace(c.Query("q"))
	if q == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "q is required"})
		return
	}
	candidates := make([]RealGroupCandidate, 0)
	seen := map[string]bool{}
	rows, err := h.Pool.Query(c.Request.Context(),
		`SELECT id, name, COALESCE(summary,''), COALESCE(icon_url,'') FROM oshi_groups
		 WHERE LOWER(name) LIKE LOWER($1) OR LOWER(COALESCE(summary,'')) LIKE LOWER($1)
		 ORDER BY name LIMIT 8`, "%"+q+"%")
	if err == nil {
		defer rows.Close()
		for rows.Next() {
			var id int64
			var name, summary, iconURL string
			if rows.Scan(&id, &name, &summary, &iconURL) == nil {
				key := strings.ToLower(strings.TrimSpace(name))
				if !seen[key] {
					seen[key] = true
					candidates = append(candidates, RealGroupCandidate{Name: name, Summary: summary, IconURL: iconURL, SourceURL: "", ExistingGroupID: &id})
				}
			}
		}
		rows.Close()
	}

	apiURL := "https://ja.wikipedia.org/w/api.php?action=query&list=search&format=json&utf8=1&srlimit=8&srsearch=" + url.QueryEscape(q)
	req, err := http.NewRequestWithContext(c.Request.Context(), http.MethodGet, apiURL, nil)
	if err == nil {
		req.Header.Set("User-Agent", "OshiMap/1.0 (real-group verification)")
		res, err := http.DefaultClient.Do(req)
		if err == nil {
			defer res.Body.Close()
			var data struct {
				Query struct {
					Search []struct {
						Title   string `json:"title"`
						Snippet string `json:"snippet"`
					} `json:"search"`
				} `json:"query"`
			}
			body, _ := io.ReadAll(res.Body)
			if json.Unmarshal(body, &data) == nil {
				for _, item := range data.Query.Search {
					name := strings.TrimSpace(item.Title)
					key := strings.ToLower(name)
					if name == "" || seen[key] {
						continue
					}
					seen[key] = true
					summary := strings.ReplaceAll(item.Snippet, "<span class=\"searchmatch\">", "")
					summary = strings.ReplaceAll(summary, "</span>", "")
					candidates = append(candidates, RealGroupCandidate{
						Name: name, Summary: strings.TrimSpace(summary),
						SourceURL: "https://ja.wikipedia.org/wiki/" + url.PathEscape(name),
						IconURL:   fetchWikipediaThumbnail(c.Request.Context(), name),
					})
				}
			}
		}
	}
	c.JSON(http.StatusOK, gin.H{"candidates": candidates})
}

type CreateRealGroupRequest struct {
	Name    string `json:"name" binding:"required"`
	Summary string `json:"summary"`
	IconURL string `json:"icon_url"`
}

var curatedRealGroupNames = map[string]struct{}{
	"嵐": {}, "mrs green apple": {}, "fruits zipper": {}, "candy tune": {},
	"sweet steady": {}, "cutie street": {}, "sixtones": {}, "なにわ男子": {},
	"king prince": {}, "timelesz": {}, "hey say jump": {}, "west": {},
	"travis japan": {}, "a group": {}, "milk": {}, "超特急": {},
	"dish": {}, "super dragon": {}, "さくらしめじ": {}, "one n only": {},
	"原因は自分にある": {}, "buddiis": {}, "icex": {}, "lienel": {},
	"radwimps": {}, "sekai no owari": {}, "official髭男dism": {},
	"king gnu": {}, "back number": {}, "yoasobi": {}, "bump of chicken": {},
	"one ok rock": {}, "米津玄師": {}, "ado": {}, "あいみょん": {}, "vaundy": {},
	"藤井風": {}, "優里": {}, "乃木坂46": {}, "櫻坂46": {}, "日向坂46": {},
	"niziu": {}, "snow man": {}, "aimer": {}, "creepy nuts": {},
	"ずっと真夜中でいいのに": {}, "ヨルシカ": {}, "サザンオールスターズ": {},
	"スピッツ": {}, "perfume": {}, "twice": {}, "ive": {}, "le sserafim": {},
}

func normalizeRealGroupName(name string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsSpace(r) || unicode.IsPunct(r) || unicode.IsSymbol(r) {
			return -1
		}
		return unicode.ToLower(r)
	}, strings.TrimSpace(name))
}

func isPlausibleRealGroupName(name string) bool {
	name = strings.TrimSpace(name)
	runes := []rune(name)
	if len(runes) == 0 || len(runes) > 100 {
		return false
	}
	letters := 0
	for _, r := range runes {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			letters++
		}
	}
	if letters == 0 {
		return false
	}
	return !strings.ContainsAny(name, "<>{}[]|\\")
}

func (h *OshiPinHandler) CreateRealGroup(c *gin.Context) {
	var req CreateRealGroupRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Name is required"})
		return
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Name is required"})
		return
	}
	var existingID int64
	err := h.Pool.QueryRow(c.Request.Context(),
		`SELECT id FROM oshi_groups WHERE LOWER(TRIM(name))=LOWER(TRIM($1)) LIMIT 1`, name).Scan(&existingID)
	if err == nil {
		var existingName, existingSummary, existingIconURL string
		if err := h.Pool.QueryRow(c.Request.Context(),
			`SELECT name, COALESCE(summary,''), COALESCE(icon_url,'') FROM oshi_groups WHERE id=$1`,
			existingID).Scan(&existingName, &existingSummary, &existingIconURL); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch existing group"})
			return
		}
		group := gin.H{
			"id": existingID, "name": existingName, "summary": existingSummary,
			"icon_url": existingIconURL,
		}
		c.JSON(http.StatusOK, gin.H{"id": existingID, "name": existingName, "summary": existingSummary, "icon_url": existingIconURL, "group": group})
		return
	}

	apiURL := "https://ja.wikipedia.org/w/api.php?action=query&list=search&format=json&utf8=1&srlimit=8&srsearch=" + url.QueryEscape(name)
	httpReq, _ := http.NewRequestWithContext(c.Request.Context(), http.MethodGet, apiURL, nil)
	httpReq.Header.Set("User-Agent", "OshiMap/1.0 (real-group verification)")
	res, err := http.DefaultClient.Do(httpReq)
	verified := false
	normalizedName := normalizeRealGroupName(name)
	isCurated := false
	for curatedName := range curatedRealGroupNames {
		if normalizeRealGroupName(curatedName) == normalizedName {
			isCurated = true
			break
		}
	}
	if err == nil {
		defer res.Body.Close()
		var data struct {
			Query struct {
				Search []struct {
					Title string `json:"title"`
				} `json:"search"`
			} `json:"query"`
		}
		body, _ := io.ReadAll(res.Body)
		if json.Unmarshal(body, &data) == nil {
			for _, item := range data.Query.Search {
				if strings.EqualFold(strings.TrimSpace(item.Title), name) ||
					normalizeRealGroupName(item.Title) == normalizedName {
					verified = true
					break
				}
			}
		}
	}
	if !verified && !isCurated && !isPlausibleRealGroupName(name) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Wikipediaで確認できる実在グループ名ではありません"})
		return
	}

	tx, err := h.Pool.Begin(c.Request.Context())
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create group"})
		return
	}
	defer tx.Rollback(c.Request.Context())
	var id int64
	iconURL := strings.TrimSpace(req.IconURL)
	if iconURL == "" {
		iconURL = fetchWikipediaThumbnail(c.Request.Context(), name)
	}
	err = tx.QueryRow(c.Request.Context(),
		`INSERT INTO oshi_groups (name, theme_color_hex, summary, icon_url)
		 VALUES ($1,'#EC4899',$2,$3) RETURNING id`, name, req.Summary, iconURL).Scan(&id)
	if err != nil {
		rollbackErr := tx.Rollback(c.Request.Context())
		_ = rollbackErr
		var existingName, existingSummary, existingIconURL string
		lookupErr := h.Pool.QueryRow(c.Request.Context(),
			`SELECT id, name, COALESCE(summary,''), COALESCE(icon_url,'') FROM oshi_groups
			 WHERE LOWER(TRIM(name))=LOWER(TRIM($1)) LIMIT 1`,
			name).Scan(&id, &existingName, &existingSummary, &existingIconURL)
		if lookupErr == nil && id > 0 {
			group := gin.H{"id": id, "name": existingName, "summary": existingSummary, "icon_url": existingIconURL}
			c.JSON(http.StatusConflict, gin.H{"id": id, "name": existingName, "summary": existingSummary, "icon_url": existingIconURL, "group": group, "error": "Group already exists"})
			return
		}
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create group: " + err.Error()})
		return
	}
	_, _ = tx.Exec(c.Request.Context(),
		`INSERT INTO oshi_group_profiles (group_id, lead_summary)
		 VALUES ($1,$2)
		 ON CONFLICT (group_id) DO UPDATE SET lead_summary=EXCLUDED.lead_summary`, id, req.Summary)
	if err := tx.Commit(c.Request.Context()); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create group"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id, "name": name, "summary": req.Summary, "icon_url": iconURL})
}

func (h *OshiPinHandler) GetGroupMembers(c *gin.Context) {
	groupID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid group ID"})
		return
	}
	rows, err := h.Pool.Query(c.Request.Context(), `SELECT id, group_id, name, member_color_hex, display_order FROM oshi_members WHERE group_id = $1 ORDER BY display_order ASC, id ASC`, groupID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch members"})
		return
	}
	defer rows.Close()
	members := make([]gin.H, 0)
	for rows.Next() {
		var id, groupID int64
		var name, color string
		var order int
		if err := rows.Scan(&id, &groupID, &name, &color, &order); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read members"})
			return
		}
		members = append(members, gin.H{"id": id, "group_id": groupID, "name": name, "member_color_hex": color, "display_order": order})
	}
	if rows.Err() != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read members"})
		return
	}
	c.JSON(http.StatusOK, members)
}

func (h *OshiPinHandler) GetUserOshis(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	rows, err := h.Pool.Query(c.Request.Context(), `
		SELECT uo.id, uo.group_id, g.name,
		       uo.member_id, m.name, m.member_color_hex,
		       TO_CHAR(uo.started_at, 'YYYY-MM-DD'), uo.is_primary,
		       uo.locked_until, NOW() < uo.locked_until,
		       uo.created_at, NOW() >= uo.created_at + INTERVAL '30 days'
		FROM user_oshis uo
		JOIN oshi_groups g ON uo.group_id = g.id
		LEFT JOIN oshi_members m ON uo.member_id = m.id
		WHERE uo.user_id = $1
		ORDER BY uo.is_primary DESC, uo.id ASC`, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch oshis"})
		return
	}
	defer rows.Close()
	oshis := make([]gin.H, 0)
	for rows.Next() {
		var id, groupID int64
		var groupName, startedAt string
		var memberID *int64
		var memberName, memberColor *string
		var isPrimary, isLocked, canEditOshipedia bool
		var lockedUntil time.Time
		var createdAt time.Time
		if err := rows.Scan(&id, &groupID, &groupName, &memberID, &memberName, &memberColor, &startedAt, &isPrimary, &lockedUntil, &isLocked, &createdAt, &canEditOshipedia); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read oshis"})
			return
		}
		oshis = append(oshis, gin.H{
			"id": id, "group_id": groupID, "group_name": groupName,
			"member_id":   memberID,
			"member_name": memberName, "member_color_hex": memberColor,
			"started_at": startedAt, "is_primary": isPrimary,
			"locked_until":       lockedUntil.UTC().Format(time.RFC3339),
			"is_locked":          isLocked,
			"created_at":         createdAt.UTC().Format(time.RFC3339),
			"can_edit_oshipedia": canEditOshipedia,
		})
	}
	if rows.Err() != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read oshis"})
		return
	}
	c.JSON(http.StatusOK, oshis)
}

type UpdateOshiRequest struct {
	MemberID  *int64 `json:"member_id"`
	StartedAt string `json:"started_at" binding:"required"`
	IsPrimary bool   `json:"is_primary"`
}

func (h *OshiPinHandler) checkOshiLock(ctx context.Context, userID, oshiID int64) (bool, time.Duration, error) {
	var lockedUntil time.Time
	err := h.Pool.QueryRow(ctx,
		`SELECT locked_until FROM user_oshis WHERE id = $1 AND user_id = $2`,
		oshiID, userID,
	).Scan(&lockedUntil)
	if err != nil {
		return false, 0, err
	}
	remaining := time.Until(lockedUntil)
	if remaining > 0 {
		return true, remaining, nil
	}
	return false, 0, nil
}

func rejectLockedOshi(c *gin.Context, remaining time.Duration) {
	hours := int(remaining.Hours())
	days := hours / 24
	hours %= 24
	message := fmt.Sprintf("変更・削除はあと%d日%d時間で解除されます", days, hours)
	c.JSON(http.StatusForbidden, gin.H{"error": message})
}

func (h *OshiPinHandler) UpdateUserOshi(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	oshiID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid oshi ID"})
		return
	}
	locked, remaining, err := h.checkOshiLock(c.Request.Context(), userID, oshiID)
	if err == pgx.ErrNoRows {
		c.JSON(http.StatusNotFound, gin.H{"error": "Oshi not found"})
		return
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to check oshi lock"})
		return
	}
	if locked {
		rejectLockedOshi(c, remaining)
		return
	}
	var req UpdateOshiRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	if _, err := time.Parse("2006-01-02", req.StartedAt); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid start date"})
		return
	}
	tag, err := h.Pool.Exec(c.Request.Context(), `UPDATE user_oshis SET member_id = $1, is_primary = $2 WHERE id = $3 AND user_id = $4`, req.MemberID, req.IsPrimary, oshiID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update oshi"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Oshi not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"message": "Oshi updated successfully"})
}

func (h *OshiPinHandler) DeleteUserOshi(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	oshiID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid oshi ID"})
		return
	}
	locked, remaining, err := h.checkOshiLock(c.Request.Context(), userID, oshiID)
	if err == pgx.ErrNoRows {
		c.JSON(http.StatusNotFound, gin.H{"error": "Oshi not found"})
		return
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to check oshi lock"})
		return
	}
	if locked {
		rejectLockedOshi(c, remaining)
		return
	}
	tag, err := h.Pool.Exec(c.Request.Context(), `DELETE FROM user_oshis WHERE id = $1 AND user_id = $2`, oshiID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete oshi"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Oshi not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"message": "Oshi deleted successfully"})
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
		parsedStartedAt, err := time.Parse("2006-01-02", req.StartedAt)
		if err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid start date"})
			return
		}
		maxStartedAt := time.Now().UTC().Truncate(24 * time.Hour).Add(48 * time.Hour)
		if parsedStartedAt.After(maxStartedAt) {
			c.JSON(http.StatusBadRequest, gin.H{"error": "未来の日付は指定できません"})
			return
		}
		startedAt = req.StartedAt
	}

	_, err = h.Pool.Exec(ctx,
		`INSERT INTO user_oshis (user_id, group_id, member_id, started_at, is_primary, locked_until) VALUES ($1, $2, $3, $4, $5, NOW() + INTERVAL '30 days')`,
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
	showFanCount := false
	_ = h.Pool.QueryRow(c.Request.Context(),
		`SELECT value_bool FROM app_settings WHERE key = $1`,
		"show_group_ranking_count",
	).Scan(&showFanCount)

	rows, err := h.Pool.Query(context.Background(), `
		SELECT g.id, g.name, COUNT(DISTINCT uo.user_id) AS fan_count
		FROM oshi_groups g
		LEFT JOIN user_oshis uo ON g.id = uo.group_id
		GROUP BY g.id, g.name
		HAVING COUNT(DISTINCT uo.user_id) > 0
		ORDER BY fan_count DESC, g.id ASC
	`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch rankings"})
		return
	}
	defer rows.Close()

	rankings := make([]gin.H, 0)
	type rankingRow struct {
		id       int64
		name     string
		fanCount int64
	}
	rowData := make([]rankingRow, 0)
	maxCount := int64(0)
	for rows.Next() {
		var id, fanCount int64
		var name string
		if err := rows.Scan(&id, &name, &fanCount); err == nil {
			rowData = append(rowData, rankingRow{id: id, name: name, fanCount: fanCount})
			if fanCount > maxCount {
				maxCount = fanCount
			}
		}
	}
	denominator := maxCount
	if denominator == 0 {
		denominator = 1
	}
	lastCount := int64(-1)
	currentRank := 0
	for i, row := range rowData {
		if row.fanCount != lastCount {
			currentRank = i + 1
			lastCount = row.fanCount
		}
		ratio := 0.0
		if maxCount != 0 {
			ratio = float64(row.fanCount) / float64(maxCount)
		}
		item := gin.H{
			"rank":       currentRank,
			"group_id":   row.id,
			"group_name": row.name,
			"ratio":      ratio,
		}
		if showFanCount {
			item["fan_count"] = row.fanCount
		}
		rankings = append(rankings, item)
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
		SELECT p.id, p.user_id, u.username, p.group_id, COALESCE(p.place_name, ''), p.latitude, p.longitude,
		       p.status, p.memo, p.is_public, p.visibility, p.likes_count,
		       COALESCE((SELECT array_agg(image_url ORDER BY display_order) FROM pin_photos WHERE pin_id = p.id), '{}'),
		       COALESCE((SELECT reaction_type FROM pin_likes WHERE pin_id=p.id AND user_id=$2), '')
		FROM map_pins p
		JOIN users u ON p.user_id = u.id
		WHERE p.group_id = $1 AND (
			p.visibility = 'PUBLIC'
			OR (p.visibility = 'PRIVATE' AND p.user_id = $2)
		)
		ORDER BY p.created_at DESC
	`, groupID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch pins"})
		return
	}
	defer rows.Close()

	pins := make([]gin.H, 0)
	for rows.Next() {
		var id, ownerID int64
		var likesCount int
		var username, placeName, status string
		var groupID int64
		var memo *string
		var lat, lng *float64
		var isPublic bool
		var visibility string
		var photos []string
		var myReaction string

		if err := rows.Scan(&id, &ownerID, &username, &groupID, &placeName, &lat, &lng, &status, &memo, &isPublic, &visibility, &likesCount, &photos, &myReaction); err == nil {
			if photos == nil {
				photos = []string{}
			}
			reactionCounts := map[string]int{"like": 0, "clap": 0, "sparkle": 0, "cry": 0, "party": 0}
			countRows, countErr := h.Pool.Query(context.Background(), `SELECT reaction_type, COUNT(*) FROM pin_likes WHERE pin_id=$1 GROUP BY reaction_type`, id)
			if countErr == nil {
				for countRows.Next() {
					var reactionType string
					var count int
					if countRows.Scan(&reactionType, &count) == nil {
						reactionCounts[reactionType] = count
					}
				}
				countRows.Close()
			}
			pins = append(pins, gin.H{
				"id":         id,
				"user_id":    ownerID,
				"username":   username,
				"group_id":   groupID,
				"place_name": placeName,
				"image_url": func() string {
					if len(photos) > 0 {
						return photos[0]
					}
					return ""
				}(),
				"photo_url": func() string {
					if len(photos) > 0 {
						return photos[0]
					}
					return ""
				}(),
				"latitude":        lat,
				"longitude":       lng,
				"status":          status,
				"memo":            memo,
				"is_public":       isPublic,
				"visibility":      visibility,
				"likes_count":     likesCount,
				"photos":          photos,
				"my_reaction":     myReaction,
				"is_liked":        myReaction != "",
				"reaction_counts": reactionCounts,
			})
		}
	}
	c.JSON(http.StatusOK, pins)
}

func (h *OshiPinHandler) DeletePin(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	pinID := c.Param("id")
	tag, err := h.Pool.Exec(c.Request.Context(), `DELETE FROM map_pins WHERE id = $1 AND user_id = $2`, pinID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete pin"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Pin not found or unauthorized"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"deleted": true})
}

type UpdatePinRequest struct {
	Title      string `json:"title" binding:"required"`
	Memo       string `json:"memo"`
	Status     string `json:"status"`
	Visibility string `json:"visibility"`
}

func (h *OshiPinHandler) UpdatePin(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	pinID := c.Param("id")
	var req UpdatePinRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	if req.Status == "" {
		req.Status = "VISITED"
	}
	if req.Status != "VISITED" && req.Status != "WANT_TO_GO" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid status"})
		return
	}
	if req.Visibility == "" {
		req.Visibility = "PUBLIC"
	}
	if req.Visibility != "PUBLIC" && req.Visibility != "PRIVATE" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid visibility"})
		return
	}
	tag, err := h.Pool.Exec(c.Request.Context(),
		`UPDATE map_pins SET place_name = $1, memo = $2, status = $3, visibility = $4, is_public = ($4 = 'PUBLIC') WHERE id = $5 AND user_id = $6`,
		req.Title, req.Memo, req.Status, req.Visibility, pinID, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update pin"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Pin not found or unauthorized"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"updated": true})
}

func (h *OshiPinHandler) GetOfficialSpots(c *gin.Context) {
	ctx := c.Request.Context()
	query := `SELECT s.id, s.group_id, g.name, s.spot_type, s.title, COALESCE(s.description, ''), s.latitude, s.longitude, s.created_by
		FROM official_spots s JOIN oshi_groups g ON s.group_id = g.id`
	var rows pgx.Rows
	var err error
	if groupID := c.Query("group_id"); groupID != "" {
		id, parseErr := strconv.ParseInt(groupID, 10, 64)
		if parseErr != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid group ID"})
			return
		}
		query += ` WHERE s.group_id = $1 ORDER BY s.id DESC`
		rows, err = h.Pool.Query(ctx, query, id)
	} else {
		query += ` ORDER BY s.id DESC`
		rows, err = h.Pool.Query(ctx, query)
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to fetch official spots"})
		return
	}
	defer rows.Close()

	result := make([]gin.H, 0)
	for rows.Next() {
		var id, groupID, createdBy int64
		var groupName, spotType, title, description string
		var latitude, longitude float64
		if err := rows.Scan(&id, &groupID, &groupName, &spotType, &title, &description, &latitude, &longitude, &createdBy); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read official spots"})
			return
		}
		result = append(result, gin.H{
			"id": id, "group_id": groupID, "group_name": groupName,
			"spot_type": spotType, "title": title,
			"description": description, "latitude": latitude, "longitude": longitude,
			"created_by": createdBy,
		})
	}
	c.JSON(http.StatusOK, result)
}

type CreateOfficialSpotRequest struct {
	GroupID     int64    `json:"group_id" binding:"required"`
	SpotType    string   `json:"spot_type"`
	Title       string   `json:"title" binding:"required"`
	Description string   `json:"description"`
	Latitude    *float64 `json:"latitude" binding:"required"`
	Longitude   *float64 `json:"longitude" binding:"required"`
}

func (h *OshiPinHandler) CreateOfficialSpot(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req CreateOfficialSpotRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	if req.SpotType == "" {
		req.SpotType = "EVENT_SPOT"
	}

	var spotID int64
	ctx := c.Request.Context()
	err := h.Pool.QueryRow(ctx,
		`INSERT INTO official_spots (group_id, spot_type, title, description, latitude, longitude, created_by)
		 VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id`,
		req.GroupID, req.SpotType, req.Title, req.Description, *req.Latitude, *req.Longitude, userID,
	).Scan(&spotID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create official spot"})
		return
	}

	var totalPoints int
	if err := h.Pool.QueryRow(ctx,
		`UPDATE users SET points = points + 15 WHERE id = $1 RETURNING points`, userID,
	).Scan(&totalPoints); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to award points"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": spotID, "earned_points": 15, "total_points": totalPoints})
}

// 5. 新規ピン登録（写真URL配列も同時保存）
type CreatePinRequest struct {
	GroupID        int64    `json:"group_id" binding:"required"`
	OfficialSpotID *int64   `json:"official_spot_id"`
	PlaceName      string   `json:"place_name"`
	Latitude       *float64 `json:"latitude"`
	Longitude      *float64 `json:"longitude"`
	Status         string   `json:"status"` // VISITED or WANT_TO_GO
	VisitedDate    *string  `json:"visited_date"`
	Memo           *string  `json:"memo"`
	IsPublic       bool     `json:"is_public"`
	Visibility     string   `json:"visibility"`
	PhotoURLs      []string `json:"photo_urls"`
}

func (h *OshiPinHandler) CreatePin(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req CreatePinRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		log.Printf("CreatePin bind error: %v", err)
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	if len(req.PhotoURLs) > 4 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Maximum 4 photos allowed per pin"})
		return
	}
	if (req.Latitude == nil) != (req.Longitude == nil) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Latitude and longitude must be provided together"})
		return
	}
	memo := ""
	if req.Memo != nil {
		memo = strings.TrimSpace(*req.Memo)
	}
	if req.Latitude == nil && req.Longitude == nil && memo == "" && len(req.PhotoURLs) == 0 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "A locationless post requires a memo or photo"})
		return
	}
	if req.Status == "" {
		req.Status = "VISITED"
	}
	if req.Visibility == "" {
		req.Visibility = "PUBLIC"
	}
	if req.Visibility != "PUBLIC" && req.Visibility != "PRIVATE" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid visibility"})
		return
	}
	req.IsPublic = req.Visibility == "PUBLIC"
	req.PlaceName = strings.TrimSpace(req.PlaceName)

	ctx := context.Background()
	tx, err := h.Pool.Begin(ctx)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Transaction error"})
		return
	}
	defer tx.Rollback(ctx)

	var pinID int64
	err = tx.QueryRow(ctx, `
		INSERT INTO map_pins (user_id, group_id, official_spot_id, place_name, latitude, longitude, status, visited_date, memo, is_public, visibility)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING id
	`, userID, req.GroupID, req.OfficialSpotID, req.PlaceName, req.Latitude, req.Longitude, req.Status, req.VisitedDate, req.Memo, req.IsPublic, req.Visibility).Scan(&pinID)
	if err != nil {
		log.Printf("CreatePin DB error: %v", err)
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create pin: " + err.Error()})
		return
	}

	for i, url := range req.PhotoURLs {
		if url == "" {
			continue
		}
		_, err := tx.Exec(ctx, `INSERT INTO pin_photos (pin_id, image_url, display_order) VALUES ($1, $2, $3)`, pinID, url, i+1)
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to save pin photo"})
			return
		}
	}

	earnedPoints := 10
	if len(req.PhotoURLs) > 0 {
		earnedPoints = 20
	}
	var totalPoints int
	if err := tx.QueryRow(ctx,
		`UPDATE users SET points = points + $1 WHERE id = $2 RETURNING points`,
		earnedPoints, userID,
	).Scan(&totalPoints); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to award points"})
		return
	}

	if err := tx.Commit(ctx); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to commit pin"})
		return
	}

	c.JSON(http.StatusCreated, gin.H{"id": pinID, "earned_points": earnedPoints, "total_points": totalPoints})
}

// 6. いいねトグル（登録/解除とキャッシュ更新）
func (h *OshiPinHandler) ToggleLike(c *gin.Context) {
	h.toggleReaction(c, "like")
}

func (h *OshiPinHandler) ToggleReaction(c *gin.Context) {
	var input struct {
		ReactionType string `json:"reaction_type"`
	}
	if err := c.ShouldBindJSON(&input); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid reaction"})
		return
	}
	h.toggleReaction(c, input.ReactionType)
}

func (h *OshiPinHandler) toggleReaction(c *gin.Context, requested string) {
	allowed := map[string]bool{"like": true, "clap": true, "sparkle": true, "cry": true, "party": true}
	if !allowed[requested] {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid reaction type"})
		return
	}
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

	var existing string
	err = tx.QueryRow(ctx, `SELECT reaction_type FROM pin_likes WHERE pin_id=$1 AND user_id=$2`, pinID, userID).Scan(&existing)
	if err != nil && err != pgx.ErrNoRows {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read reaction"})
		return
	}
	newReaction := requested
	if err == nil && existing == requested {
		_, err = tx.Exec(ctx, `DELETE FROM pin_likes WHERE pin_id=$1 AND user_id=$2`, pinID, userID)
		newReaction = ""
	} else if err == nil {
		_, err = tx.Exec(ctx, `UPDATE pin_likes SET reaction_type=$3 WHERE pin_id=$1 AND user_id=$2`, pinID, userID, requested)
	} else {
		_, err = tx.Exec(ctx, `INSERT INTO pin_likes (pin_id,user_id,reaction_type) VALUES ($1,$2,$3)`, pinID, userID, requested)
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to toggle reaction"})
		return
	}
	var total int
	if err := tx.QueryRow(ctx, `SELECT COUNT(*) FROM pin_likes WHERE pin_id=$1`, pinID).Scan(&total); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to count reactions"})
		return
	}
	if _, err := tx.Exec(ctx, `UPDATE map_pins SET likes_count=$2 WHERE id=$1`, pinID, total); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update pin"})
		return
	}
	counts := map[string]int{"like": 0, "clap": 0, "sparkle": 0, "cry": 0, "party": 0}
	rows, err := tx.Query(ctx, `SELECT reaction_type,COUNT(*) FROM pin_likes WHERE pin_id=$1 GROUP BY reaction_type`, pinID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to count reactions"})
		return
	}
	for rows.Next() {
		var reactionType string
		var count int
		if rows.Scan(&reactionType, &count) == nil {
			counts[reactionType] = count
		}
	}
	rows.Close()

	if err := tx.Commit(ctx); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to commit like"})
		return
	}

	c.JSON(http.StatusOK, gin.H{"pin_id": pinID, "my_reaction": newReaction, "is_liked": newReaction != "", "likes_count": total, "reaction_counts": counts, "liked": newReaction != ""})
}
