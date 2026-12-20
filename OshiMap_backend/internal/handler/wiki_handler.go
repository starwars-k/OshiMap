package handler

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/gin-gonic/gin"
)

type WikiHandler struct{ DB *sql.DB }

var fanColorNames = []struct {
	Name string
	Hex  string
}{
	{"ミントグリーン", "#77DCC1"},
	{"エメラルドグリーン", "#00CBB3"},
	{"パッションレッド", "#FF355E"},
	{"ロイヤルブルー", "#3155D9"},
	{"スカイブルー", "#55B7F3"},
	{"サンシャインイエロー", "#FFD84D"},
	{"ベビーピンク", "#FFB6C1"},
	{"ラベンダーパープル", "#A78BFA"},
	{"ビタミンオレンジ", "#FF9F43"},
	{"ピュアホワイト", "#FFFFFF"},
	{"ジェットブラック", "#111111"},
}

func memberColorName(hex string) string {
	key := strings.ToUpper(strings.TrimSpace(hex))
	for _, preset := range fanColorNames {
		if key == preset.Hex {
			return preset.Name
		}
	}
	return "ファンカラー"
}

var memberColorHexPattern = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)

func normalizeMemberColorHex(raw interface{}) string {
	color, _ := raw.(string)
	color = strings.TrimSpace(color)
	switch strings.ToLower(color) {
	case "", "なし", "none", "未設定", "-":
		return ""
	}
	if !memberColorHexPattern.MatchString(color) {
		return color
	}
	return strings.ToUpper(color)
}

func auditOshipedia(profile gin.H, members, lives []gin.H) []gin.H {
	issues := make([]gin.H, 0)
	add := func(severity, targetType string, targetID interface{}, fieldName, message string) {
		issues = append(issues, gin.H{
			"severity":    severity,
			"target_type": targetType,
			"target_id":   targetID,
			"field_name":  fieldName,
			"message":     message,
		})
	}
	if strings.TrimSpace(profile["fan_name"].(string)) == "" {
		add("warning", "profile", nil, "fan_name", "ファンネームが未入力です")
	}
	officialURL := strings.TrimSpace(profile["official_url"].(string))
	if officialURL == "" {
		add("info", "profile", nil, "official_url", "公式URLが未入力です")
	} else if parsed, err := url.ParseRequestURI(officialURL); err != nil || (parsed.Scheme != "http" && parsed.Scheme != "https") {
		add("error", "profile", nil, "official_url", "http(s) URL形式ではありません")
	}
	formedYear := strings.TrimSpace(profile["formed_year"].(string))
	if formedYear == "" {
		add("info", "profile", nil, "formed_year", "結成・デビュー年が未入力です")
	} else if year, err := strconv.Atoi(formedYear); err != nil || year < 1900 || year > time.Now().Year()+1 {
		add("error", "profile", nil, "formed_year", "年の形式が不正です")
	}
	for _, field := range []struct{ name, label string }{
		{"lead_summary", "リード概要"},
		{"agency_label", "事務所・レーベル"},
		{"biography", "プロフィール本文"},
	} {
		if strings.TrimSpace(profile[field.name].(string)) == "" {
			add("info", "profile", nil, field.name, field.label+"が未入力です")
		}
	}
	memberNames := map[string]bool{}
	memberSpelling := map[string]string{}
	memberColors := map[string]bool{}
	for _, member := range members {
		rawName := member["name"].(string)
		name := strings.ToLower(strings.TrimSpace(rawName))
		spelling := strings.Map(func(r rune) rune {
			if r == ' ' || r == '\t' || r == '\n' || r == '\r' {
				return -1
			}
			return r
		}, name)
		id := member["id"]
		if name != "" {
			if memberNames[name] {
				add("error", "member", id, "name", "同じメンバー名が重複しています: "+rawName)
			}
			memberNames[name] = true
			if previous, exists := memberSpelling[spelling]; exists && previous != name {
				add("warning", "member", id, "name", "大文字・空白だけが異なるメンバー名があります: "+rawName)
			} else {
				memberSpelling[spelling] = name
			}
		}
		color := normalizeMemberColorHex(member["member_color_hex"])
		if color != "" && !memberColorHexPattern.MatchString(color) {
			add("error", "member", id, "member_color_hex", "#RRGGBB形式ではありません")
		} else if color != "" {
			if _, exists := memberColors[color]; exists {
				add("warning", "member", id, "member_color_hex", "同じメンバーカラーが重複しています")
			} else {
				memberColors[color] = true
			}
		}
		birthDate := strings.TrimSpace(member["birth_date"].(string))
		if birthDate != "" {
			parsed, err := time.Parse("2006-01-02", birthDate)
			if err != nil {
				add("error", "member", id, "birth_date", "YYYY-MM-DD形式ではありません")
			} else if parsed.After(time.Now()) {
				add("error", "member", id, "birth_date", "誕生日が未来の日付です")
			}
		}
	}
	liveKeys := map[string]bool{}
	previousDate := time.Time{}
	for _, live := range lives {
		date := strings.TrimSpace(live["event_date"].(string))
		id := live["id"]
		var parsedDate time.Time
		if date != "" {
			var err error
			parsedDate, err = time.Parse("2006-01-02", date)
			if err != nil {
				add("error", "live", id, "event_date", "YYYY-MM-DD形式ではありません")
			} else if !previousDate.IsZero() && parsedDate.Before(previousDate) {
				add("error", "live", id, "event_date", "開催日の並びが逆順になっています")
			}
			if !parsedDate.IsZero() {
				previousDate = parsedDate
			}
		}
		key := strings.ToLower(strings.TrimSpace(live["title"].(string))) + "|" + date
		if strings.TrimSpace(live["title"].(string)) != "" {
			if liveKeys[key] {
				add("error", "live", id, "title", "タイトルと開催日が同じライブが重複しています")
			}
			liveKeys[key] = true
		}
	}
	return issues
}

func NewWikiHandler(db *sql.DB) *WikiHandler { return &WikiHandler{DB: db} }

func EnsureWikiSchema(db *sql.DB) error {
	statements := []string{
		`CREATE TABLE IF NOT EXISTS oshi_group_profiles (
			group_id INT PRIMARY KEY REFERENCES oshi_groups(id) ON DELETE CASCADE,
			lead_summary TEXT NOT NULL DEFAULT '',
			formed_year VARCHAR(50) NOT NULL DEFAULT '',
			agency_label VARCHAR(200) NOT NULL DEFAULT '',
			fan_name VARCHAR(100) NOT NULL DEFAULT '',
			official_url TEXT NOT NULL DEFAULT '',
			biography TEXT NOT NULL DEFAULT '',
			updated_by INT,
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)`,
		`ALTER TABLE oshi_members ADD COLUMN IF NOT EXISTS birth_date VARCHAR(50) NOT NULL DEFAULT ''`,
		`ALTER TABLE oshi_members ADD COLUMN IF NOT EXISTS position_role VARCHAR(150) NOT NULL DEFAULT ''`,
		`ALTER TABLE oshi_members ADD COLUMN IF NOT EXISTS profile_bio TEXT NOT NULL DEFAULT ''`,
		`CREATE TABLE IF NOT EXISTS oshi_group_lives (
			id SERIAL PRIMARY KEY,
			group_id INT NOT NULL REFERENCES oshi_groups(id) ON DELETE CASCADE,
			title VARCHAR(255) NOT NULL,
			event_date VARCHAR(100) NOT NULL DEFAULT '',
			venue VARCHAR(255) NOT NULL DEFAULT '',
			description TEXT NOT NULL DEFAULT '',
			sort_order INT NOT NULL DEFAULT 0,
			created_by INT,
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)`,
		`CREATE TABLE IF NOT EXISTS oshi_group_spots (
			id SERIAL PRIMARY KEY,
			group_id INT NOT NULL REFERENCES oshi_groups(id) ON DELETE CASCADE,
			official_spot_id INT NULL,
			name VARCHAR(255) NOT NULL,
			related_work VARCHAR(255) NOT NULL DEFAULT '',
			area_label VARCHAR(255) NOT NULL DEFAULT '',
			fan_note TEXT NOT NULL DEFAULT '',
			has_map_pin BOOLEAN NOT NULL DEFAULT FALSE,
			lat DOUBLE PRECISION NULL,
			lng DOUBLE PRECISION NULL,
			created_by INT,
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)`,
	}
	for _, statement := range statements {
		if _, err := db.Exec(statement); err != nil {
			return err
		}
	}
	return nil
}

func parseGroupID(c *gin.Context) (int64, bool) {
	id, err := strconv.ParseInt(c.Param("group_id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid group ID"})
		return 0, false
	}
	return id, true
}

func (h *WikiHandler) requireOshipediaEditAccess(c *gin.Context, groupID int64) bool {
	userIDVal, exists := c.Get("user_id")
	userID, ok := userIDVal.(int64)
	if !exists || !ok || userID <= 0 {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "認証が必要です"})
		return false
	}
	var unlockAt time.Time
	var canEdit bool
	err := h.DB.QueryRowContext(c.Request.Context(),
		`SELECT (created_at + INTERVAL '30 days'), NOW() >= (created_at + INTERVAL '30 days')
		 FROM user_oshis
		 WHERE user_id = $1 AND group_id = $2
		 ORDER BY created_at ASC
		 LIMIT 1`,
		userID, groupID,
	).Scan(&unlockAt, &canEdit)
	if err == sql.ErrNoRows {
		c.JSON(http.StatusForbidden, gin.H{"error": "このグループのOshipediaを編集するには、推し登録から30日以上経過している必要があります"})
		return false
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to verify edit permission"})
		return false
	}
	if !canEdit {
		remaining := time.Until(unlockAt)
		days := 1
		if remaining > 0 {
			days = int(remaining.Seconds()/86400) + 1
		}
		c.JSON(http.StatusForbidden, gin.H{
			"error": fmt.Sprintf("Oshipediaの編集は推し登録から30日経過後に解放されます（あと%d日）", days),
		})
		return false
	}
	return true
}

func (h *WikiHandler) requireEditRequestEligibility(c *gin.Context) bool {
	userID, exists := c.Get("user_id")
	uid, ok := userID.(int64)
	if !exists || !ok || uid <= 0 {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "認証が必要です"})
		return false
	}
	var unlockAt time.Time
	var eligible bool
	err := h.DB.QueryRowContext(c.Request.Context(),
		`SELECT created_at + INTERVAL '30 days', created_at <= NOW() - INTERVAL '30 days'
		 FROM users WHERE id=$1`, uid).Scan(&unlockAt, &eligible)
	if err == sql.ErrNoRows {
		c.JSON(http.StatusForbidden, gin.H{"error": "ユーザーが見つかりません"})
		return false
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to verify edit permission"})
		return false
	}
	if !eligible {
		remaining := time.Until(unlockAt)
		days := int(remaining.Hours()/24) + 1
		if days < 1 {
			days = 1
		}
		c.JSON(http.StatusForbidden, gin.H{"error": fmt.Sprintf("編集提案は登録から30日経過後に解放されます（あと%d日）", days), "remaining_days": days})
		return false
	}
	return true
}

func (h *WikiHandler) requireModerator(c *gin.Context) bool {
	uid, ok := c.Get("user_id")
	userID, valid := uid.(int64)
	if !ok || !valid {
		c.JSON(http.StatusForbidden, gin.H{"error": "Moderator access required"})
		return false
	}
	var role string
	if err := h.DB.QueryRowContext(c.Request.Context(), `SELECT role FROM users WHERE id=$1`, userID).Scan(&role); err != nil {
		c.JSON(http.StatusForbidden, gin.H{"error": "Moderator access required"})
		return false
	}
	if role != "admin" && role != "moderator" {
		c.JSON(http.StatusForbidden, gin.H{"error": "Moderator access required"})
		return false
	}
	return true
}

func (h *WikiHandler) GetOshipedia(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	ctx := c.Request.Context()
	var name string
	if err := h.DB.QueryRowContext(ctx, `SELECT name FROM oshi_groups WHERE id=$1`, groupID).Scan(&name); err != nil {
		if err == sql.ErrNoRows {
			c.JSON(http.StatusNotFound, gin.H{"error": "Group not found"})
			return
		}
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load group"})
		return
	}
	profile := gin.H{"lead_summary": "", "formed_year": "", "agency_label": "", "fan_name": "", "official_url": "", "biography": ""}
	row := h.DB.QueryRowContext(ctx, `SELECT lead_summary,formed_year,agency_label,fan_name,official_url,biography FROM oshi_group_profiles WHERE group_id=$1`, groupID)
	var lead, formed, agency, fan, url, bio string
	if err := row.Scan(&lead, &formed, &agency, &fan, &url, &bio); err == nil {
		profile = gin.H{"lead_summary": lead, "formed_year": formed, "agency_label": agency, "fan_name": fan, "official_url": url, "biography": bio}
	}
	members := make([]gin.H, 0)
	rows, err := h.DB.QueryContext(ctx, `SELECT id,group_id,name,member_color_hex,display_order,birth_date,position_role,profile_bio FROM oshi_members WHERE group_id=$1 ORDER BY display_order ASC,id ASC`, groupID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load members"})
		return
	}
	defer rows.Close()
	for rows.Next() {
		var id, gid, order int64
		var nm, color, birth, role, bio string
		if err := rows.Scan(&id, &gid, &nm, &color, &order, &birth, &role, &bio); err == nil {
			members = append(members, gin.H{"id": id, "group_id": gid, "name": nm, "member_color_hex": color, "member_color_name": memberColorName(color), "display_order": order, "birth_date": birth, "position_role": role, "profile_bio": bio})
		}
	}
	lives := make([]gin.H, 0)
	lrows, err := h.DB.QueryContext(ctx, `SELECT id,group_id,title,event_date,venue,description,sort_order FROM oshi_group_lives WHERE group_id=$1 ORDER BY sort_order ASC,id ASC`, groupID)
	if err == nil {
		defer lrows.Close()
		for lrows.Next() {
			var id, gid, sort int64
			var title, date, venue, desc string
			if lrows.Scan(&id, &gid, &title, &date, &venue, &desc, &sort) == nil {
				dates := make([]gin.H, 0)
				drows, dErr := h.DB.QueryContext(ctx, `SELECT id,live_id,event_date,venue,city,notes,sort_order,verified FROM oshi_live_dates WHERE live_id=$1 ORDER BY sort_order ASC,id ASC`, id)
				if dErr == nil {
					for drows.Next() {
						var dateID, liveID, dateSort int64
						var dateValue, dateVenue, city, notes string
						var verified bool
						if drows.Scan(&dateID, &liveID, &dateValue, &dateVenue, &city, &notes, &dateSort, &verified) == nil {
							dates = append(dates, gin.H{"id": dateID, "live_id": liveID, "event_date": dateValue, "venue": dateVenue, "city": city, "notes": notes, "sort_order": dateSort, "verified": verified})
						}
					}
					drows.Close()
				}
				setlist := make([]gin.H, 0)
				srows, sErr := h.DB.QueryContext(ctx, `SELECT id,live_id,live_date_id,track_no,song_title,section_label,notes,verified FROM oshi_live_setlists WHERE live_id=$1 ORDER BY track_no ASC,id ASC`, id)
				if sErr == nil {
					for srows.Next() {
						var setID, liveID int64
						var liveDateID sql.NullInt64
						var trackNo int
						var song, section, notes string
						var verified bool
						if srows.Scan(&setID, &liveID, &liveDateID, &trackNo, &song, &section, &notes, &verified) == nil {
							setlist = append(setlist, gin.H{"id": setID, "live_id": liveID, "live_date_id": nullableInt(liveDateID), "track_no": trackNo, "song_title": song, "section_label": section, "notes": notes, "verified": verified})
						}
					}
					srows.Close()
				}
				lives = append(lives, gin.H{"id": id, "group_id": gid, "title": title, "event_date": date, "venue": venue, "description": desc, "sort_order": sort, "dates": dates, "setlist": setlist})
			}
		}
	}
	spots := make([]gin.H, 0)
	srows, err := h.DB.QueryContext(ctx, `SELECT id,group_id,official_spot_id,name,related_work,area_label,fan_note,has_map_pin,lat,lng FROM oshi_group_spots WHERE group_id=$1 ORDER BY id ASC`, groupID)
	if err == nil {
		defer srows.Close()
		for srows.Next() {
			var id, gid int64
			var official sql.NullInt64
			var name, work, area, note string
			var pin sql.NullBool
			var lat, lng sql.NullFloat64
			if srows.Scan(&id, &gid, &official, &name, &work, &area, &note, &pin, &lat, &lng) == nil {
				spots = append(spots, gin.H{"id": id, "group_id": gid, "official_spot_id": nullableInt(official), "name": name, "related_work": work, "area_label": area, "fan_note": note, "has_map_pin": pin.Valid && pin.Bool, "lat": nullableFloat(lat), "lng": nullableFloat(lng), "source": "oshi"})
			}
		}
	}
	orows, err := h.DB.QueryContext(ctx, `SELECT s.id,s.title,COALESCE(s.description,''),s.latitude,s.longitude FROM official_spots s WHERE s.group_id=$1 AND NOT EXISTS (SELECT 1 FROM oshi_group_spots g WHERE g.official_spot_id=s.id)`, groupID)
	if err == nil {
		defer orows.Close()
		for orows.Next() {
			var id int64
			var name, desc string
			var lat, lng float64
			if orows.Scan(&id, &name, &desc, &lat, &lng) == nil {
				spots = append(spots, gin.H{"id": nil, "group_id": groupID, "official_spot_id": id, "name": name, "related_work": "", "area_label": "", "fan_note": desc, "has_map_pin": true, "lat": lat, "lng": lng, "source": "official"})
			}
		}
	}
	response := gin.H{"group": gin.H{"id": groupID, "name": name}, "profile": profile, "members": members, "lives": lives, "spots": spots}
	if userID, ok := c.Get("user_id"); ok {
		if uid, valid := userID.(int64); valid && uid > 0 {
			var role string
			if err := h.DB.QueryRowContext(ctx, `SELECT role FROM users WHERE id=$1`, uid).Scan(&role); err == nil &&
				(role == "admin" || role == "moderator") {
				response["audit_issues"] = auditOshipedia(profile, members, lives)
			}
		}
	}
	c.JSON(http.StatusOK, response)
}

func nullableInt(v sql.NullInt64) interface{} {
	if v.Valid {
		return v.Int64
	}
	return nil
}
func nullableFloat(v sql.NullFloat64) interface{} {
	if v.Valid {
		return v.Float64
	}
	return nil
}

type manifestGroup struct {
	GroupID int64 `json:"group_id"`
	Profile struct {
		LeadSummary string `json:"lead_summary"`
		FormedYear  string `json:"formed_year"`
		DebutYear   string `json:"debut_year"`
		AgencyLabel string `json:"agency_label"`
		Agency      string `json:"agency"`
		Label       string `json:"label"`
		FanName     string `json:"fan_name"`
		OfficialURL string `json:"official_url"`
		Biography   string `json:"biography"`
	} `json:"profile"`
	Members []struct {
		ID             int64  `json:"id"`
		Name           string `json:"name"`
		MemberColorHex string `json:"member_color_hex"`
		DisplayOrder   int    `json:"display_order"`
		BirthDate      string `json:"birth_date"`
		PositionRole   string `json:"position_role"`
		ProfileBio     string `json:"profile_bio"`
	} `json:"members"`
	Lives []struct {
		ID          int64  `json:"id"`
		Title       string `json:"title"`
		EventDate   string `json:"event_date"`
		Venue       string `json:"venue"`
		Description string `json:"description"`
		SortOrder   int    `json:"sort_order"`
		Dates       []struct {
			ID        int64  `json:"id"`
			EventDate string `json:"event_date"`
			Venue     string `json:"venue"`
			City      string `json:"city"`
			Notes     string `json:"notes"`
			SortOrder int    `json:"sort_order"`
			Verified  bool   `json:"verified"`
		} `json:"dates"`
		Setlist []struct {
			ID           int64  `json:"id"`
			LiveDateID   int64  `json:"live_date_id"`
			TrackNo      int    `json:"track_no"`
			SongTitle    string `json:"song_title"`
			SectionLabel string `json:"section_label"`
			Notes        string `json:"notes"`
			Verified     bool   `json:"verified"`
		} `json:"setlist"`
	} `json:"lives"`
}

func (h *WikiHandler) ImportManifest(c *gin.Context) {
	var groups []manifestGroup
	if err := c.ShouldBindJSON(&groups); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid manifest"})
		return
	}
	ctx := c.Request.Context()
	tx, err := h.DB.BeginTx(ctx, nil)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to start import"})
		return
	}
	defer tx.Rollback()

	updated := 0
	for _, group := range groups {
		if group.GroupID <= 0 {
			continue
		}
		var exists bool
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM oshi_groups WHERE id=$1)`, group.GroupID).Scan(&exists); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to verify group"})
			return
		}
		if !exists {
			continue
		}
		formed := group.Profile.FormedYear
		if formed == "" {
			formed = group.Profile.DebutYear
		}
		agency := group.Profile.AgencyLabel
		if agency == "" {
			agency = group.Profile.Agency
			if group.Profile.Label != "" {
				if agency != "" {
					agency += " / "
				}
				agency += group.Profile.Label
			}
		}
		_, err = tx.ExecContext(ctx, `INSERT INTO oshi_group_profiles(group_id,lead_summary,formed_year,agency_label,fan_name,official_url,biography)
			VALUES($1,$2,$3,$4,$5,$6,$7)
			ON CONFLICT(group_id) DO UPDATE SET
				lead_summary=CASE WHEN BTRIM(oshi_group_profiles.lead_summary)='' THEN EXCLUDED.lead_summary ELSE oshi_group_profiles.lead_summary END,
				formed_year=CASE WHEN BTRIM(oshi_group_profiles.formed_year)='' THEN EXCLUDED.formed_year ELSE oshi_group_profiles.formed_year END,
				agency_label=CASE WHEN BTRIM(oshi_group_profiles.agency_label)='' THEN EXCLUDED.agency_label ELSE oshi_group_profiles.agency_label END,
				fan_name=CASE WHEN BTRIM(oshi_group_profiles.fan_name)='' THEN EXCLUDED.fan_name ELSE oshi_group_profiles.fan_name END,
				official_url=CASE WHEN BTRIM(oshi_group_profiles.official_url)='' THEN EXCLUDED.official_url ELSE oshi_group_profiles.official_url END,
				biography=CASE WHEN BTRIM(oshi_group_profiles.biography)='' THEN EXCLUDED.biography ELSE oshi_group_profiles.biography END`,
			group.GroupID, group.Profile.LeadSummary, formed, agency, group.Profile.FanName, group.Profile.OfficialURL, group.Profile.Biography)
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to import profile"})
			return
		}
		updated++

		for _, member := range group.Members {
			name := strings.TrimSpace(member.Name)
			if name == "" {
				continue
			}
			color := normalizeMemberColorHex(member.MemberColorHex)
			var memberID int64
			err = tx.QueryRowContext(ctx, `SELECT id FROM oshi_members WHERE group_id=$1 AND (id=$2 OR name=$3) ORDER BY CASE WHEN id=$2 THEN 0 ELSE 1 END,id LIMIT 1`,
				group.GroupID, member.ID, name).Scan(&memberID)
			if err == sql.ErrNoRows {
				err = tx.QueryRowContext(ctx, `INSERT INTO oshi_members(group_id,name,member_color_hex,display_order,birth_date,position_role,profile_bio)
					VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
					group.GroupID, name, color, member.DisplayOrder, member.BirthDate, member.PositionRole, member.ProfileBio).Scan(&memberID)
			} else if err == nil {
				_, err = tx.ExecContext(ctx, `UPDATE oshi_members SET
					member_color_hex=CASE WHEN BTRIM(member_color_hex)='' AND $1<>'' THEN $1 ELSE member_color_hex END,
					birth_date=CASE WHEN BTRIM(birth_date)='' THEN $2 ELSE birth_date END,
					position_role=CASE WHEN BTRIM(position_role)='' THEN $3 ELSE position_role END,
					profile_bio=CASE WHEN BTRIM(profile_bio)='' THEN $4 ELSE profile_bio END
					WHERE id=$5 AND group_id=$6`,
					color, member.BirthDate, member.PositionRole, member.ProfileBio, memberID, group.GroupID)
			}
			if err != nil {
				c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to import member"})
				return
			}
		}

		for _, live := range group.Lives {
			title := strings.TrimSpace(live.Title)
			if title == "" {
				continue
			}
			var liveID int64
			err = tx.QueryRowContext(ctx, `SELECT id FROM oshi_group_lives WHERE group_id=$1 AND (id=$2 OR (title=$3 AND event_date=$4)) ORDER BY CASE WHEN id=$2 THEN 0 ELSE 1 END,id LIMIT 1`,
				group.GroupID, live.ID, title, live.EventDate).Scan(&liveID)
			if err == sql.ErrNoRows {
				err = tx.QueryRowContext(ctx, `INSERT INTO oshi_group_lives(group_id,title,event_date,venue,description,sort_order)
					VALUES($1,$2,$3,$4,$5,$6) RETURNING id`,
					group.GroupID, title, live.EventDate, live.Venue, live.Description, live.SortOrder).Scan(&liveID)
			} else if err == nil {
				_, err = tx.ExecContext(ctx, `UPDATE oshi_group_lives SET
					event_date=CASE WHEN BTRIM(event_date)='' THEN $1 ELSE event_date END,
					venue=CASE WHEN BTRIM(venue)='' THEN $2 ELSE venue END,
					description=CASE WHEN BTRIM(description)='' THEN $3 ELSE description END
					WHERE id=$4 AND group_id=$5`,
					live.EventDate, live.Venue, live.Description, liveID, group.GroupID)
			}
			if err != nil {
				c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to import live"})
				return
			}

			dateIDs := make(map[int64]int64)
			for _, date := range live.Dates {
				var dateID int64
				err = tx.QueryRowContext(ctx, `SELECT id FROM oshi_live_dates WHERE live_id=$1 AND (id=$2 OR (event_date=$3 AND venue=$4 AND city=$5))
					ORDER BY CASE WHEN id=$2 THEN 0 ELSE 1 END,id LIMIT 1`,
					liveID, date.ID, date.EventDate, date.Venue, date.City).Scan(&dateID)
				if err == sql.ErrNoRows {
					err = tx.QueryRowContext(ctx, `INSERT INTO oshi_live_dates(live_id,event_date,venue,city,notes,sort_order,verified)
						VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
						liveID, date.EventDate, date.Venue, date.City, date.Notes, date.SortOrder, date.Verified).Scan(&dateID)
				} else if err == nil {
					_, err = tx.ExecContext(ctx, `UPDATE oshi_live_dates SET
						venue=CASE WHEN BTRIM(venue)='' THEN $1 ELSE venue END,
						city=CASE WHEN BTRIM(city)='' THEN $2 ELSE city END,
						notes=CASE WHEN BTRIM(notes)='' THEN $3 ELSE notes END
						WHERE id=$4 AND live_id=$5`,
						date.Venue, date.City, date.Notes, dateID, liveID)
				}
				if err != nil {
					c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to import live date"})
					return
				}
				if date.ID > 0 {
					dateIDs[date.ID] = dateID
				}
			}

			for _, item := range live.Setlist {
				if strings.TrimSpace(item.SongTitle) == "" {
					continue
				}
				liveDateID := item.LiveDateID
				if mapped, ok := dateIDs[item.LiveDateID]; ok {
					liveDateID = mapped
				}
				var validDate bool
				if liveDateID > 0 {
					_ = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM oshi_live_dates WHERE id=$1 AND live_id=$2)`, liveDateID, liveID).Scan(&validDate)
					if !validDate {
						liveDateID = 0
					}
				}
				var dateRef interface{}
				if liveDateID > 0 {
					dateRef = liveDateID
				}
				var setID int64
				err = tx.QueryRowContext(ctx, `SELECT id FROM oshi_live_setlists WHERE live_id=$1 AND (id=$2 OR (track_no=$3 AND song_title=$4 AND COALESCE(live_date_id,0)=COALESCE($5,0)))
					ORDER BY CASE WHEN id=$2 THEN 0 ELSE 1 END,id LIMIT 1`,
					liveID, item.ID, item.TrackNo, item.SongTitle, dateRef).Scan(&setID)
				if err == sql.ErrNoRows {
					_, err = tx.ExecContext(ctx, `INSERT INTO oshi_live_setlists(live_id,live_date_id,track_no,song_title,section_label,notes,verified)
						VALUES($1,$2,$3,$4,$5,$6,$7)`,
						liveID, dateRef, item.TrackNo, item.SongTitle, item.SectionLabel, item.Notes, item.Verified)
				} else if err == nil {
					_, err = tx.ExecContext(ctx, `UPDATE oshi_live_setlists SET
						section_label=CASE WHEN BTRIM(section_label)='' THEN $1 ELSE section_label END,
						notes=CASE WHEN BTRIM(notes)='' THEN $2 ELSE notes END
						WHERE id=$3 AND live_id=$4`,
						item.SectionLabel, item.Notes, setID, liveID)
				}
				if err != nil {
					c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to import setlist"})
					return
				}
			}
		}
	}
	if err := tx.Commit(); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to commit import"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true, "groups": updated})
}

type ProfileRequest struct {
	LeadSummary, FormedYear, AgencyLabel, FanName, OfficialURL, Biography string `json:"-"`
}

func (h *WikiHandler) UpdateProfile(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	var req map[string]interface{}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	value := func(k string) string {
		if v, ok := req[k].(string); ok {
			return v
		}
		return ""
	}
	userID, _ := c.Get("user_id")
	uid, _ := userID.(int64)
	_, err := h.DB.ExecContext(c.Request.Context(), `INSERT INTO oshi_group_profiles(group_id,lead_summary,formed_year,agency_label,fan_name,official_url,biography,updated_by,updated_at)
	VALUES($1,$2,$3,$4,$5,$6,$7,$8,NOW()) ON CONFLICT(group_id) DO UPDATE SET lead_summary=EXCLUDED.lead_summary,formed_year=EXCLUDED.formed_year,agency_label=EXCLUDED.agency_label,fan_name=EXCLUDED.fan_name,official_url=EXCLUDED.official_url,biography=EXCLUDED.biography,updated_by=EXCLUDED.updated_by,updated_at=NOW()`,
		groupID, value("lead_summary"), value("formed_year"), value("agency_label"), value("fan_name"), value("official_url"), value("biography"), uid)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update profile"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *WikiHandler) CreateMember(c *gin.Context) { h.saveMember(c, 0) }
func (h *WikiHandler) UpdateMember(c *gin.Context) {
	id, _ := strconv.ParseInt(c.Param("member_id"), 10, 64)
	h.saveMember(c, id)
}
func (h *WikiHandler) saveMember(c *gin.Context, id int64) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	var req map[string]interface{}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	str := func(k string) string { v, _ := req[k].(string); return v }
	name := str("name")
	if name == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "name is required"})
		return
	}
	order := 0
	if v, ok := req["display_order"].(float64); ok {
		order = int(v)
	}
	colorHex := str("member_color_hex")
	for _, preset := range fanColorNames {
		if colorHex == preset.Name {
			colorHex = preset.Hex
			break
		}
	}
	if id == 0 {
		_, err := h.DB.ExecContext(c.Request.Context(), `INSERT INTO oshi_members(group_id,name,member_color_hex,display_order,birth_date,position_role,profile_bio) VALUES($1,$2,$3,$4,$5,$6,$7)`, groupID, name, colorHex, order, str("birth_date"), str("position_role"), str("profile_bio"))
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create member"})
			return
		}
	} else {
		tag, err := h.DB.ExecContext(c.Request.Context(), `UPDATE oshi_members SET name=$1,member_color_hex=$2,display_order=$3,birth_date=$4,position_role=$5,profile_bio=$6 WHERE id=$7 AND group_id=$8`, name, colorHex, order, str("birth_date"), str("position_role"), str("profile_bio"), id, groupID)
		affected, affectedErr := tag.RowsAffected()
		if err != nil || affectedErr != nil || affected == 0 {
			c.JSON(http.StatusNotFound, gin.H{"error": "Member not found"})
			return
		}
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
func (h *WikiHandler) DeleteMember(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	id, err := strconv.ParseInt(c.Param("member_id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid member ID"})
		return
	}
	tag, err := h.DB.ExecContext(c.Request.Context(), `DELETE FROM oshi_members WHERE id=$1 AND group_id=$2`, id, groupID)
	affected, affectedErr := tag.RowsAffected()
	if err != nil || affectedErr != nil || affected == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Member not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *WikiHandler) saveLive(c *gin.Context, id int64) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	var req map[string]interface{}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	str := func(k string) string { v, _ := req[k].(string); return v }
	title := str("title")
	if title == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "title is required"})
		return
	}
	sort := 0
	if v, ok := req["sort_order"].(float64); ok {
		sort = int(v)
	}
	userID, _ := c.Get("user_id")
	uid, _ := userID.(int64)
	if id == 0 {
		_, err := h.DB.ExecContext(c.Request.Context(), `INSERT INTO oshi_group_lives(group_id,title,event_date,venue,description,sort_order,created_by)VALUES($1,$2,$3,$4,$5,$6,$7)`, groupID, title, str("event_date"), str("venue"), str("description"), sort, uid)
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create live"})
			return
		}
	} else {
		tag, err := h.DB.ExecContext(c.Request.Context(), `UPDATE oshi_group_lives SET title=$1,event_date=$2,venue=$3,description=$4,sort_order=$5,updated_at=NOW() WHERE id=$6 AND group_id=$7`, title, str("event_date"), str("venue"), str("description"), sort, id, groupID)
		affected, affectedErr := tag.RowsAffected()
		if err != nil || affectedErr != nil || affected == 0 {
			c.JSON(http.StatusNotFound, gin.H{"error": "Live not found"})
			return
		}
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
func (h *WikiHandler) CreateLive(c *gin.Context) { h.saveLive(c, 0) }
func (h *WikiHandler) UpdateLive(c *gin.Context) {
	id, _ := strconv.ParseInt(c.Param("live_id"), 10, 64)
	h.saveLive(c, id)
}
func (h *WikiHandler) DeleteLive(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	id, err := strconv.ParseInt(c.Param("live_id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid live ID"})
		return
	}
	tag, err := h.DB.ExecContext(c.Request.Context(), `DELETE FROM oshi_group_lives WHERE id=$1 AND group_id=$2`, id, groupID)
	affected, affectedErr := tag.RowsAffected()
	if err != nil || affectedErr != nil || affected == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Live not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

type suggestionRequest struct {
	TargetType    string `json:"target_type"`
	TargetID      *int64 `json:"target_id"`
	FieldName     string `json:"field_name"`
	CurrentValue  string `json:"current_value"`
	ProposedValue string `json:"proposed_value"`
	Reason        string `json:"reason"`
	SourceURL     string `json:"source_url"`
	SourceNote    string `json:"source_note"`
}

func (h *WikiHandler) GetSuggestions(c *gin.Context) {
	if !h.requireModerator(c) {
		return
	}
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	rows, err := h.DB.QueryContext(c.Request.Context(), `SELECT id,group_id,target_type,target_id,field_name,current_value,proposed_value,reason,source_url,source_note,base_value_hash,conflict_reason,status,created_at,reviewed_at FROM oshipedia_suggestions WHERE group_id=$1 AND status='pending' ORDER BY created_at DESC`, groupID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load suggestions"})
		return
	}
	defer rows.Close()
	suggestions := make([]gin.H, 0)
	for rows.Next() {
		var id, gid int64
		var targetID sql.NullInt64
		var targetType, field, current, proposed, reason, source, sourceNote, baseHash, conflictReason, status string
		var created time.Time
		var reviewed sql.NullTime
		if err := rows.Scan(&id, &gid, &targetType, &targetID, &field, &current, &proposed, &reason, &source, &sourceNote, &baseHash, &conflictReason, &status, &created, &reviewed); err != nil {
			continue
		}
		suggestions = append(suggestions, gin.H{"id": id, "group_id": gid, "target_type": targetType, "target_id": nullableInt(targetID), "field_name": field, "current_value": current, "proposed_value": proposed, "reason": reason, "source_url": source, "source_note": sourceNote, "base_value_hash": baseHash, "conflict_reason": conflictReason, "status": status, "created_at": created, "reviewed_at": reviewed})
	}
	c.JSON(http.StatusOK, gin.H{"suggestions": suggestions})
}

func (h *WikiHandler) CreateSuggestion(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok || !h.requireEditRequestEligibility(c) {
		return
	}
	var req suggestionRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	req.TargetType = strings.ToLower(strings.TrimSpace(req.TargetType))
	req.FieldName = strings.TrimSpace(req.FieldName)
	req.ProposedValue = strings.TrimSpace(req.ProposedValue)
	req.SourceURL = strings.TrimSpace(req.SourceURL)
	req.SourceNote = strings.TrimSpace(req.SourceNote)
	req.Reason = strings.TrimSpace(req.Reason)
	allowedFields := suggestionFields(req.TargetType)
	if _, ok := allowedFields[req.FieldName]; !ok || req.ProposedValue == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid suggestion target"})
		return
	}
	if req.TargetType != "profile" && (req.TargetID == nil || *req.TargetID <= 0) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "target_id is required"})
		return
	}
	if !validHTTPURL(req.SourceURL) || req.Reason == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "source_url and rationale are required"})
		return
	}
	currentValue, err := h.currentSuggestionValue(c, groupID, req.TargetType, req.TargetID, req.FieldName)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Suggestion target not found"})
		return
	}
	hash := hashSuggestionValue(currentValue)
	confidence := suggestionConfidence(req)
	ctx := c.Request.Context()
	tx, err := h.DB.BeginTx(ctx, nil)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create suggestion"})
		return
	}
	defer tx.Rollback()
	var id int64
	err = tx.QueryRowContext(ctx, `INSERT INTO oshipedia_suggestions(group_id,target_type,target_id,field_name,current_value,proposed_value,reason,source_url,source_note,base_value_hash,source_type,decision_mode,ai_confidence) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'user_request','manual',$11) RETURNING id`, groupID, req.TargetType, req.TargetID, req.FieldName, currentValue, req.ProposedValue, req.Reason, req.SourceURL, req.SourceNote, hash, confidence).Scan(&id)
	status := "pending"
	decisionMode := "manual"
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create suggestion"})
		return
	}
	if err = tx.Commit(); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create suggestion"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id, "status": status, "decision_mode": decisionMode, "ai_confidence": confidence})
}

const autoApprovalThreshold = 0.9

func validHTTPURL(value string) bool {
	parsed, err := url.ParseRequestURI(strings.TrimSpace(value))
	return err == nil && (parsed.Scheme == "http" || parsed.Scheme == "https") && parsed.Host != ""
}

func suggestionConfidence(req suggestionRequest) float64 {
	if !validHTTPURL(req.SourceURL) || strings.TrimSpace(req.Reason) == "" || strings.TrimSpace(req.ProposedValue) == "" {
		return 0
	}
	confidence := 0.91
	switch req.FieldName {
	case "official_url":
		if !validHTTPURL(req.ProposedValue) {
			return 0
		}
	case "birth_date":
		if req.ProposedValue != "" {
			parsed, err := time.Parse("2006-01-02", req.ProposedValue)
			if err != nil || parsed.After(time.Now()) {
				return 0
			}
		}
	case "event_date":
		if req.ProposedValue != "" {
			if _, err := time.Parse("2006-01-02", req.ProposedValue); err != nil {
				return 0
			}
		}
	case "formed_year":
		year, err := strconv.Atoi(req.ProposedValue)
		if err != nil || year < 1900 || year > time.Now().Year()+1 {
			return 0
		}
	case "member_color_hex":
		if !memberColorHexPattern.MatchString(req.ProposedValue) {
			return 0
		}
	}
	return confidence
}

func hashSuggestionValue(value string) string {
	sum := sha256.Sum256([]byte(value))
	return hex.EncodeToString(sum[:])
}

type suggestionQuerier interface {
	QueryRowContext(context.Context, string, ...interface{}) *sql.Row
}

func (h *WikiHandler) currentSuggestionValue(c *gin.Context, groupID int64, targetType string, targetID *int64, field string) (string, error) {
	return suggestionCurrentValue(h.DB, c.Request.Context(), groupID, targetType, targetID, field)
}

func suggestionCurrentValue(q suggestionQuerier, ctx context.Context, groupID int64, targetType string, targetID *int64, field string) (string, error) {
	columns := suggestionColumns()
	column, ok := columns[targetType][field]
	if !ok {
		return "", fmt.Errorf("invalid field")
	}
	var value string
	switch targetType {
	case "profile":
		err := q.QueryRowContext(ctx, `SELECT CAST(`+column+` AS TEXT) FROM oshi_group_profiles WHERE group_id=$1`, groupID).Scan(&value)
		if err == sql.ErrNoRows {
			return "", nil
		}
		return value, err
	case "member", "live":
		if targetID == nil {
			return "", fmt.Errorf("target required")
		}
		table := "oshi_members"
		if targetType == "live" {
			table = "oshi_group_lives"
		}
		err := q.QueryRowContext(ctx, `SELECT CAST(`+column+` AS TEXT) FROM `+table+` WHERE id=$1 AND group_id=$2`, *targetID, groupID).Scan(&value)
		return value, err
	default:
		return "", fmt.Errorf("invalid target")
	}
}

func suggestionColumns() map[string]map[string]string {
	return map[string]map[string]string{
		"profile": {"lead_summary": "lead_summary", "formed_year": "formed_year", "agency_label": "agency_label", "fan_name": "fan_name", "official_url": "official_url", "biography": "biography"},
		"member":  {"name": "name", "member_color_hex": "member_color_hex", "display_order": "display_order", "birth_date": "birth_date", "position_role": "position_role", "profile_bio": "profile_bio"},
		"live":    {"title": "title", "event_date": "event_date", "venue": "venue", "description": "description", "sort_order": "sort_order"},
	}
}

func suggestionFields(target string) map[string]bool {
	fields := map[string][]string{
		"profile": {"lead_summary", "formed_year", "agency_label", "fan_name", "official_url", "biography"},
		"member":  {"name", "member_color_hex", "display_order", "birth_date", "position_role", "profile_bio"},
		"live":    {"title", "event_date", "venue", "description", "sort_order"},
	}
	result := map[string]bool{}
	for _, field := range fields[target] {
		result[field] = true
	}
	return result
}

func applySuggestionTx(ctx context.Context, tx *sql.Tx, id, groupID int64) error {
	var targetType, field, proposed, baseHash string
	var targetID sql.NullInt64
	if err := tx.QueryRowContext(ctx,
		`SELECT target_type,target_id,field_name,proposed_value,base_value_hash
		 FROM oshipedia_suggestions WHERE id=$1 AND group_id=$2 AND status='pending' FOR UPDATE`,
		id, groupID).Scan(&targetType, &targetID, &field, &proposed, &baseHash); err != nil {
		return err
	}
	columns := suggestionColumns()
	if !suggestionFields(targetType)[field] {
		return fmt.Errorf("invalid suggestion")
	}
	var targetIDPtr *int64
	if targetID.Valid {
		targetIDPtr = &targetID.Int64
	}
	currentValue, err := suggestionCurrentValue(tx, ctx, groupID, targetType, targetIDPtr, field)
	if err != nil {
		return err
	}
	if baseHash != "" && hashSuggestionValue(currentValue) != baseHash {
		return fmt.Errorf("hash conflict")
	}
	switch targetType {
	case "profile":
		_, err = tx.ExecContext(ctx, `INSERT INTO oshi_group_profiles(group_id,`+columns[targetType][field]+`) VALUES($1,$2) ON CONFLICT(group_id) DO UPDATE SET `+columns[targetType][field]+`=EXCLUDED.`+columns[targetType][field]+`,updated_at=NOW()`, groupID, proposed)
	case "member":
		if !targetID.Valid {
			return fmt.Errorf("target required")
		}
		tag, execErr := tx.ExecContext(ctx, `UPDATE oshi_members SET `+columns[targetType][field]+`=$1 WHERE id=$2 AND group_id=$3`, proposed, targetID.Int64, groupID)
		err = execErr
		if err == nil {
			affected, affectedErr := tag.RowsAffected()
			if affectedErr != nil || affected == 0 {
				err = sql.ErrNoRows
			}
		}
	case "live":
		if !targetID.Valid {
			return fmt.Errorf("target required")
		}
		tag, execErr := tx.ExecContext(ctx, `UPDATE oshi_group_lives SET `+columns[targetType][field]+`=$1,updated_at=NOW() WHERE id=$2 AND group_id=$3`, proposed, targetID.Int64, groupID)
		err = execErr
		if err == nil {
			affected, affectedErr := tag.RowsAffected()
			if affectedErr != nil || affected == 0 {
				err = sql.ErrNoRows
			}
		}
	}
	return err
}

func judgeAndApplySuggestion(ctx context.Context, tx *sql.Tx, id, groupID int64, confidence float64) (bool, error) {
	if confidence < autoApprovalThreshold {
		_, err := tx.ExecContext(ctx, `UPDATE oshipedia_suggestions SET decision_mode='manual',ai_confidence=$1 WHERE id=$2 AND status='pending'`, confidence, id)
		return false, err
	}
	var targetType, field, proposed, reason, sourceURL, sourceType, decisionMode string
	if err := tx.QueryRowContext(ctx,
		`SELECT target_type,field_name,proposed_value,reason,source_url,source_type,decision_mode
		 FROM oshipedia_suggestions WHERE id=$1 AND group_id=$2 AND status='pending'`,
		id, groupID).Scan(&targetType, &field, &proposed, &reason, &sourceURL, &sourceType, &decisionMode); err != nil {
		return false, err
	}
	if !autopilotGatePassed(confidence, sourceType, decisionMode) {
		return false, nil
	}
	judged := suggestionConfidence(suggestionRequest{
		TargetType: targetType, FieldName: field, ProposedValue: proposed,
		Reason: reason, SourceURL: sourceURL,
	})
	if judged < autoApprovalThreshold {
		_, err := tx.ExecContext(ctx, `UPDATE oshipedia_suggestions SET decision_mode='manual',ai_confidence=$1 WHERE id=$2 AND status='pending'`, judged, id)
		return false, err
	}
	if err := applySuggestionTx(ctx, tx, id, groupID); err != nil {
		_, updateErr := tx.ExecContext(ctx,
			`UPDATE oshipedia_suggestions SET decision_mode='manual',ai_confidence=$1
			 WHERE id=$2 AND status='pending'`, judged, id)
		return false, updateErr
	}
	_, err := tx.ExecContext(ctx,
		`UPDATE oshipedia_suggestions SET status='approved',decision_mode='ai_auto',ai_confidence=$1,reviewed_at=NOW(),applied_at=NOW()
		 WHERE id=$2 AND group_id=$3 AND status='pending'`, judged, id, groupID)
	return err == nil, err
}

func autopilotGatePassed(confidence float64, sourceType, decisionMode string) bool {
	return sourceType == "ai_autopilot" &&
		decisionMode == "ai_auto" &&
		confidence >= autoApprovalThreshold
}

func (h *WikiHandler) ApproveSuggestion(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok || !h.requireModerator(c) {
		return
	}
	id, err := strconv.ParseInt(c.Param("suggestion_id"), 10, 64)
	if err != nil || id <= 0 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid suggestion ID"})
		return
	}
	ctx := c.Request.Context()
	tx, err := h.DB.BeginTx(ctx, nil)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to approve suggestion"})
		return
	}
	defer tx.Rollback()
	var targetType, field, proposed, baseHash string
	var targetID sql.NullInt64
	err = tx.QueryRowContext(ctx, `SELECT target_type,target_id,field_name,proposed_value,base_value_hash FROM oshipedia_suggestions WHERE id=$1 AND group_id=$2 AND status='pending' FOR UPDATE`, id, groupID).Scan(&targetType, &targetID, &field, &proposed, &baseHash)
	if err == sql.ErrNoRows {
		c.JSON(http.StatusNotFound, gin.H{"error": "Pending suggestion not found"})
		return
	}
	if err != nil || !suggestionFields(targetType)[field] {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid suggestion"})
		return
	}
	columns := suggestionColumns()
	var targetIDPtr *int64
	if targetID.Valid {
		targetIDPtr = &targetID.Int64
	}
	currentValue, currentErr := suggestionCurrentValue(tx, ctx, groupID, targetType, targetIDPtr, field)
	if currentErr != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Suggestion target not found"})
		return
	}
	if baseHash != "" && hashSuggestionValue(currentValue) != baseHash {
		conflictReason := "対象データが提案作成後に変更されたため承認できません"
		if _, updateErr := tx.ExecContext(ctx, `UPDATE oshipedia_suggestions SET status='conflict',conflict_reason=$1,reviewed_at=NOW() WHERE id=$2`, conflictReason, id); updateErr != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to record suggestion conflict"})
			return
		}
		if commitErr := tx.Commit(); commitErr != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to record suggestion conflict"})
			return
		}
		c.JSON(http.StatusConflict, gin.H{"ok": false, "status": "conflict", "conflict_reason": conflictReason})
		return
	}
	var tag sql.Result
	switch targetType {
	case "profile":
		_, err = tx.ExecContext(ctx, `INSERT INTO oshi_group_profiles(group_id,`+columns[targetType][field]+`) VALUES($1,$2) ON CONFLICT(group_id) DO UPDATE SET `+columns[targetType][field]+`=EXCLUDED.`+columns[targetType][field]+`,updated_at=NOW()`, groupID, proposed)
	case "member":
		if !targetID.Valid {
			err = fmt.Errorf("target required")
			break
		}
		tag, err = tx.ExecContext(ctx, `UPDATE oshi_members SET `+columns[targetType][field]+`=$1 WHERE id=$2 AND group_id=$3`, proposed, targetID.Int64, groupID)
		if err == nil {
			affected, affectedErr := tag.RowsAffected()
			if affectedErr != nil || affected == 0 {
				err = sql.ErrNoRows
			}
		}
	case "live":
		if !targetID.Valid {
			err = fmt.Errorf("target required")
			break
		}
		tag, err = tx.ExecContext(ctx, `UPDATE oshi_group_lives SET `+columns[targetType][field]+`=$1,updated_at=NOW() WHERE id=$2 AND group_id=$3`, proposed, targetID.Int64, groupID)
		if err == nil {
			affected, affectedErr := tag.RowsAffected()
			if affectedErr != nil || affected == 0 {
				err = sql.ErrNoRows
			}
		}
	}
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Failed to apply suggestion"})
		return
	}
	if _, err = tx.ExecContext(ctx, `UPDATE oshipedia_suggestions SET status='approved',decision_mode='manual',reviewed_at=NOW(),applied_at=NOW() WHERE id=$1`, id); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to approve suggestion"})
		return
	}
	if err = tx.Commit(); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to approve suggestion"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true, "status": "approved"})
}

func (h *WikiHandler) RejectSuggestion(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok || !h.requireModerator(c) {
		return
	}
	id, err := strconv.ParseInt(c.Param("suggestion_id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid suggestion ID"})
		return
	}
	tag, err := h.DB.ExecContext(c.Request.Context(), `UPDATE oshipedia_suggestions SET status='rejected',reviewed_at=NOW() WHERE id=$1 AND group_id=$2 AND status='pending'`, id, groupID)
	affected, affectedErr := tag.RowsAffected()
	if err != nil || affectedErr != nil || affected == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Pending suggestion not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true, "status": "rejected"})
}

func (h *WikiHandler) AutoSync(c *gin.Context) {
	if !h.requireModerator(c) {
		return
	}
	ctx := c.Request.Context()
	rows, err := h.DB.QueryContext(ctx, `SELECT id FROM oshi_groups ORDER BY id`)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load groups"})
		return
	}
	groupIDs := make([]int64, 0)
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err == nil {
			groupIDs = append(groupIDs, id)
		}
	}
	rows.Close()
	groupsAudited, candidatesEvaluated, autoApplied := 0, 0, 0
	for _, groupID := range groupIDs {
		issues, err := h.runLayerOneAudit(ctx, groupID)
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to audit group"})
			return
		}
		if err := h.queueAuditCandidates(ctx, groupID, issues); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to queue audit candidates"})
			return
		}
		tx, err := h.DB.BeginTx(ctx, nil)
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to start auto-sync"})
			return
		}
		pending, queryErr := tx.QueryContext(ctx,
			`SELECT id,ai_confidence FROM oshipedia_suggestions
			 WHERE group_id=$1 AND status='pending' AND source_type='ai_autopilot'
			 AND decision_mode='ai_auto' AND ai_confidence >= $2
			 ORDER BY id`, groupID, autoApprovalThreshold)
		if queryErr != nil {
			tx.Rollback()
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to evaluate candidates"})
			return
		}
		type candidate struct {
			id         int64
			confidence float64
		}
		candidates := make([]candidate, 0)
		for pending.Next() {
			var item candidate
			if pending.Scan(&item.id, &item.confidence) == nil {
				candidates = append(candidates, item)
			}
		}
		pending.Close()
		for _, item := range candidates {
			applied, applyErr := judgeAndApplySuggestion(ctx, tx, item.id, groupID, item.confidence)
			if applyErr != nil && applyErr != sql.ErrNoRows {
				tx.Rollback()
				c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to evaluate candidate"})
				return
			}
			candidatesEvaluated++
			if applied {
				autoApplied++
			}
		}
		if err := tx.Commit(); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to complete auto-sync"})
			return
		}
		groupsAudited++
	}
	c.JSON(http.StatusOK, gin.H{
		"ok": true, "groups_audited": groupsAudited,
		"candidates_evaluated": candidatesEvaluated, "auto_applied": autoApplied,
	})
}

func (h *WikiHandler) queueAuditCandidates(ctx context.Context, groupID int64, issues []gin.H) error {
	var sourceURL string
	_ = h.DB.QueryRowContext(ctx,
		`SELECT official_url FROM oshi_group_profiles WHERE group_id=$1`, groupID,
	).Scan(&sourceURL)

	for _, issue := range issues {
		targetType, _ := issue["target_type"].(string)
		fieldName, _ := issue["field_name"].(string)
		message, _ := issue["message"].(string)
		if !suggestionFields(targetType)[fieldName] {
			continue
		}
		var targetID *int64
		if rawID := issue["target_id"]; rawID != nil {
			switch value := rawID.(type) {
			case int64:
				targetID = &value
			case int:
				id := int64(value)
				targetID = &id
			}
		}
		currentValue, err := suggestionCurrentValue(h.DB, ctx, groupID, targetType, targetID, fieldName)
		if err != nil {
			return err
		}
		_, err = h.DB.ExecContext(ctx,
			`INSERT INTO oshipedia_suggestions(
				group_id,target_type,target_id,field_name,current_value,proposed_value,
				reason,source_url,source_note,base_value_hash,source_type,decision_mode,ai_confidence
			)
			SELECT $1,$2,$3,$4,$5,$5,$6,$7,$6,$8,'ai_autopilot','manual',0
			WHERE NOT EXISTS (
				SELECT 1 FROM oshipedia_suggestions
				WHERE group_id=$1 AND target_type=$2
				  AND COALESCE(target_id,0)=COALESCE($3,0)
				  AND field_name=$4 AND source_note=$6
				  AND status='pending' AND source_type='ai_autopilot'
			)`,
			groupID, targetType, targetID, fieldName, currentValue,
			message, sourceURL, hashSuggestionValue(currentValue))
		if err != nil {
			return err
		}
	}
	return nil
}

func (h *WikiHandler) runLayerOneAudit(ctx context.Context, groupID int64) ([]gin.H, error) {
	profile := gin.H{"lead_summary": "", "formed_year": "", "agency_label": "", "fan_name": "", "official_url": "", "biography": ""}
	var lead, formed, agency, fan, officialURL, biography string
	err := h.DB.QueryRowContext(ctx,
		`SELECT lead_summary,formed_year,agency_label,fan_name,official_url,biography
		 FROM oshi_group_profiles WHERE group_id=$1`, groupID).
		Scan(&lead, &formed, &agency, &fan, &officialURL, &biography)
	if err != nil && err != sql.ErrNoRows {
		return nil, err
	}
	if err == nil {
		profile = gin.H{"lead_summary": lead, "formed_year": formed, "agency_label": agency, "fan_name": fan, "official_url": officialURL, "biography": biography}
	}

	members := make([]gin.H, 0)
	memberRows, err := h.DB.QueryContext(ctx, `SELECT id,name,member_color_hex,birth_date FROM oshi_members WHERE group_id=$1`, groupID)
	if err != nil {
		return nil, err
	}
	for memberRows.Next() {
		var id int64
		var name, color, birth string
		if err := memberRows.Scan(&id, &name, &color, &birth); err == nil {
			members = append(members, gin.H{"id": id, "name": name, "member_color_hex": color, "birth_date": birth})
		}
	}
	memberRows.Close()

	lives := make([]gin.H, 0)
	liveRows, err := h.DB.QueryContext(ctx, `SELECT id,title,event_date FROM oshi_group_lives WHERE group_id=$1 ORDER BY sort_order,id`, groupID)
	if err != nil {
		return nil, err
	}
	for liveRows.Next() {
		var id int64
		var title, date string
		if err := liveRows.Scan(&id, &title, &date); err == nil {
			lives = append(lives, gin.H{"id": id, "title": title, "event_date": date})
		}
	}
	liveRows.Close()
	return auditOshipedia(profile, members, lives), nil
}

func (h *WikiHandler) saveSpot(c *gin.Context, id int64) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	var req map[string]interface{}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	str := func(k string) string { v, _ := req[k].(string); return v }
	name := str("name")
	if name == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "name is required"})
		return
	}
	pin, _ := req["has_map_pin"].(bool)
	lat, lng := 0.0, 0.0
	if v, ok := req["lat"].(float64); ok {
		lat = v
	}
	if v, ok := req["lng"].(float64); ok {
		lng = v
	}
	validPin := pin && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180
	ctx := c.Request.Context()
	tx, err := h.DB.BeginTx(ctx, nil)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to save spot"})
		return
	}
	defer tx.Rollback()
	var official sql.NullInt64
	if id != 0 {
		_ = tx.QueryRowContext(ctx, `SELECT official_spot_id FROM oshi_group_spots WHERE id=$1 AND group_id=$2`, id, groupID).Scan(&official)
	}
	userID, _ := c.Get("user_id")
	uid, _ := userID.(int64)
	description := str("fan_note")
	if description == "" {
		description = str("related_work")
	}
	if validPin {
		var spotID int64
		if official.Valid {
			err = tx.QueryRowContext(ctx, `UPDATE official_spots SET group_id=$1,title=$2,description=$3,latitude=$4,longitude=$5,created_by=$6 WHERE id=$7 RETURNING id`, groupID, name, description, lat, lng, uid, official.Int64).Scan(&spotID)
		} else {
			err = tx.QueryRowContext(ctx, `INSERT INTO official_spots(group_id,spot_type,title,description,latitude,longitude,created_by) VALUES($1,'EVENT_SPOT',$2,$3,$4,$5,$6) RETURNING id`, groupID, name, description, lat, lng, uid).Scan(&spotID)
		}
		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to synchronize map pin"})
			return
		}
		official = sql.NullInt64{Int64: spotID, Valid: true}
	} else if id != 0 && official.Valid {
		if _, err = tx.ExecContext(ctx, `DELETE FROM official_spots WHERE id=$1`, official.Int64); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to remove map pin"})
			return
		}
		official = sql.NullInt64{}
	}
	if id == 0 {
		_, err = tx.ExecContext(ctx, `INSERT INTO oshi_group_spots(group_id,official_spot_id,name,related_work,area_label,fan_note,has_map_pin,lat,lng,created_by) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`, groupID, nullableOrNil(official), name, str("related_work"), str("area_label"), str("fan_note"), validPin, nullableFloatPtr(validPin, lat), nullableFloatPtr(validPin, lng), uid)
	} else {
		tag, e := tx.ExecContext(ctx, `UPDATE oshi_group_spots SET official_spot_id=$1,name=$2,related_work=$3,area_label=$4,fan_note=$5,has_map_pin=$6,lat=$7,lng=$8,updated_at=NOW() WHERE id=$9 AND group_id=$10`, nullableOrNil(official), name, str("related_work"), str("area_label"), str("fan_note"), validPin, nullableFloatPtr(validPin, lat), nullableFloatPtr(validPin, lng), id, groupID)
		affected, affectedErr := tag.RowsAffected()
		if e != nil || affectedErr != nil || affected == 0 {
			c.JSON(http.StatusNotFound, gin.H{"error": "Spot not found"})
			return
		}
		err = e
	}
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to save spot"})
		return
	}
	if err = tx.Commit(); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to save spot"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
func nullableOrNil(v sql.NullInt64) interface{} {
	if v.Valid {
		return v.Int64
	}
	return nil
}
func nullableFloatPtr(ok bool, v float64) interface{} {
	if ok {
		return v
	}
	return nil
}
func (h *WikiHandler) CreateSpot(c *gin.Context) { h.saveSpot(c, 0) }
func (h *WikiHandler) UpdateSpot(c *gin.Context) {
	id, _ := strconv.ParseInt(c.Param("spot_id"), 10, 64)
	h.saveSpot(c, id)
}
func (h *WikiHandler) DeleteSpot(c *gin.Context) {
	groupID, ok := parseGroupID(c)
	if !ok {
		return
	}
	if !h.requireOshipediaEditAccess(c, groupID) {
		return
	}
	id, err := strconv.ParseInt(c.Param("spot_id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid spot ID"})
		return
	}
	var official sql.NullInt64
	h.DB.QueryRowContext(c.Request.Context(), `SELECT official_spot_id FROM oshi_group_spots WHERE id=$1 AND group_id=$2`, id, groupID).Scan(&official)
	tx, e := h.DB.BeginTx(c.Request.Context(), nil)
	if e != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete spot"})
		return
	}
	defer tx.Rollback()
	if official.Valid {
		tx.ExecContext(c.Request.Context(), `DELETE FROM official_spots WHERE id=$1`, official.Int64)
	}
	tag, e := tx.ExecContext(c.Request.Context(), `DELETE FROM oshi_group_spots WHERE id=$1 AND group_id=$2`, id, groupID)
	affected, affectedErr := tag.RowsAffected()
	if e != nil || affectedErr != nil || affected == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Spot not found"})
		return
	}
	tx.Commit()
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
