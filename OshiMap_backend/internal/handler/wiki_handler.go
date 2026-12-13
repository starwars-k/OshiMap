package handler

import (
	"database/sql"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/gin-gonic/gin"
)

type WikiHandler struct {
	DB *sql.DB
}

func NewWikiHandler(db *sql.DB) *WikiHandler {
	return &WikiHandler{DB: db}
}

func EnsureWikiSchema(db *sql.DB) error {
	statements := []string{
		`CREATE TABLE IF NOT EXISTS wiki_pages (
			id BIGSERIAL PRIMARY KEY,
			slug VARCHAR(180) UNIQUE NOT NULL,
			title VARCHAR(150) NOT NULL,
			category VARCHAR(40) NOT NULL,
			group_id BIGINT NULL REFERENCES oshi_groups(id) ON DELETE SET NULL,
			official_spot_id BIGINT NULL REFERENCES official_spots(id) ON DELETE SET NULL,
			summary VARCHAR(300) NOT NULL DEFAULT '',
			content_md TEXT NOT NULL,
			tags TEXT NOT NULL DEFAULT '',
			created_by BIGINT NULL REFERENCES users(id) ON DELETE SET NULL,
			updated_by BIGINT NULL REFERENCES users(id) ON DELETE SET NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)`,
		`CREATE INDEX IF NOT EXISTS idx_wiki_pages_category ON wiki_pages(category)`,
		`CREATE INDEX IF NOT EXISTS idx_wiki_pages_group_id ON wiki_pages(group_id)`,
		`CREATE TABLE IF NOT EXISTS wiki_revisions (
			id BIGSERIAL PRIMARY KEY,
			page_id BIGINT NOT NULL REFERENCES wiki_pages(id) ON DELETE CASCADE,
			title VARCHAR(150) NOT NULL,
			content_md TEXT NOT NULL,
			edit_summary VARCHAR(200) NOT NULL DEFAULT '',
			edited_by BIGINT NULL REFERENCES users(id) ON DELETE SET NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		)`,
	}
	for _, statement := range statements {
		if _, err := db.Exec(statement); err != nil {
			return err
		}
	}
	return nil
}

func validWikiCategory(category string) bool {
	return category == "SPOT_VENUE" || category == "GROUP_MEMBER" || category == "GLOSSARY_CALL"
}

func wikiSlug(title string) string {
	slug := strings.ToLower(title)
	slug = regexp.MustCompile(`[^a-z0-9]+`).ReplaceAllString(slug, "-")
	slug = strings.Trim(slug, "-")
	if slug == "" {
		slug = "wiki"
	}
	if len(slug) > 120 {
		slug = slug[:120]
	}
	return slug + "-" + strconv.FormatInt(time.Now().UnixNano(), 36)
}

func (h *WikiHandler) ListPages(c *gin.Context) {
	query := `SELECT w.id, w.slug, w.title, w.category, w.group_id, g.name,
		w.official_spot_id, w.summary, w.tags, w.updated_at, u.username
		FROM wiki_pages w
		LEFT JOIN oshi_groups g ON g.id = w.group_id
		LEFT JOIN users u ON u.id = w.updated_by
		WHERE 1=1`
	args := []interface{}{}
	argIndex := 1
	if category := c.Query("category"); category != "" {
		if !validWikiCategory(category) {
			c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid category"})
			return
		}
		query += ` AND w.category = $` + strconv.Itoa(argIndex)
		args = append(args, category)
		argIndex++
	}
	if groupIDText := c.Query("group_id"); groupIDText != "" {
		groupID, err := strconv.ParseInt(groupIDText, 10, 64)
		if err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid group_id"})
			return
		}
		query += ` AND w.group_id = $` + strconv.Itoa(argIndex)
		args = append(args, groupID)
		argIndex++
	}
	if q := c.Query("q"); q != "" {
		query += ` AND (w.title ILIKE $` + strconv.Itoa(argIndex) + ` OR w.summary ILIKE $` + strconv.Itoa(argIndex) +
			` OR w.tags ILIKE $` + strconv.Itoa(argIndex) + ` OR w.content_md ILIKE $` + strconv.Itoa(argIndex) + `)`
		args = append(args, "%"+q+"%")
	}
	query += ` ORDER BY w.updated_at DESC`

	rows, err := h.DB.QueryContext(c.Request.Context(), query, args...)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load wiki pages"})
		return
	}
	defer rows.Close()
	result := make([]gin.H, 0)
	for rows.Next() {
		var id int64
		var slug, title, category, summary, tags string
		var groupID, officialSpotID sql.NullInt64
		var groupName, updatedByName sql.NullString
		var updatedAt time.Time
		if err := rows.Scan(&id, &slug, &title, &category, &groupID, &groupName, &officialSpotID, &summary, &tags, &updatedAt, &updatedByName); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read wiki pages"})
			return
		}
		result = append(result, gin.H{
			"id": id, "slug": slug, "title": title, "category": category,
			"group_id": nullableInt64(groupID), "group_name": nullableString(groupName),
			"official_spot_id": nullableInt64(officialSpotID), "summary": summary, "tags": tags,
			"updated_at": updatedAt, "updated_by_name": nullableString(updatedByName),
		})
	}
	c.JSON(http.StatusOK, result)
}

func nullableInt64(v sql.NullInt64) interface{} {
	if v.Valid {
		return v.Int64
	}
	return nil
}

func nullableString(v sql.NullString) interface{} {
	if v.Valid {
		return v.String
	}
	return nil
}

func (h *WikiHandler) GetPage(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid page ID"})
		return
	}
	row := h.DB.QueryRowContext(c.Request.Context(), `
		SELECT w.id, w.slug, w.title, w.category, w.group_id, g.name,
			w.official_spot_id, s.title, s.latitude, s.longitude,
			w.summary, w.content_md, w.tags, w.created_at, w.updated_at,
			cu.username, uu.username
		FROM wiki_pages w
		LEFT JOIN oshi_groups g ON g.id = w.group_id
		LEFT JOIN official_spots s ON s.id = w.official_spot_id
		LEFT JOIN users cu ON cu.id = w.created_by
		LEFT JOIN users uu ON uu.id = w.updated_by
		WHERE w.id = $1`, id)
	var (
		pageID int64
		slug, title, category, summary, contentMD, tags string
		groupID, spotID sql.NullInt64
		groupName, spotName sql.NullString
		spotLatitude, spotLongitude sql.NullFloat64
		createdAt, updatedAt time.Time
		createdByName, updatedByName sql.NullString
	)
	if err := row.Scan(&pageID, &slug, &title, &category, &groupID, &groupName,
		&spotID, &spotName, &spotLatitude, &spotLongitude, &summary, &contentMD, &tags,
		&createdAt, &updatedAt, &createdByName, &updatedByName); err != nil {
		if err == sql.ErrNoRows {
			c.JSON(http.StatusNotFound, gin.H{"error": "Wiki page not found"})
			return
		}
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load wiki page"})
		return
	}
	officialSpot := interface{}(nil)
	if spotID.Valid {
		officialSpot = gin.H{
			"id": spotID.Int64, "name": nullableString(spotName),
			"latitude": nullableFloat64(spotLatitude), "longitude": nullableFloat64(spotLongitude),
		}
	}
	c.JSON(http.StatusOK, gin.H{
		"id": pageID, "slug": slug, "title": title, "category": category,
		"group_id": nullableInt64(groupID), "group_name": nullableString(groupName),
		"official_spot_id": nullableInt64(spotID), "official_spot": officialSpot,
		"summary": summary, "content_md": contentMD, "tags": tags,
		"created_at": createdAt, "updated_at": updatedAt,
		"created_by_name": nullableString(createdByName), "updated_by_name": nullableString(updatedByName),
	})
}

func nullableFloat64(v sql.NullFloat64) interface{} {
	if v.Valid {
		return v.Float64
	}
	return nil
}

func (h *WikiHandler) ListRevisions(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid page ID"})
		return
	}
	rows, err := h.DB.QueryContext(c.Request.Context(), `
		SELECT r.id, r.title, r.content_md, r.edit_summary, u.username, r.created_at
		FROM wiki_revisions r LEFT JOIN users u ON u.id = r.edited_by
		WHERE r.page_id = $1 ORDER BY r.created_at DESC`, id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load revisions"})
		return
	}
	defer rows.Close()
	result := make([]gin.H, 0)
	for rows.Next() {
		var revisionID int64
		var title, contentMD, editSummary string
		var editedByName sql.NullString
		var createdAt time.Time
		if err := rows.Scan(&revisionID, &title, &contentMD, &editSummary, &editedByName, &createdAt); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read revisions"})
			return
		}
		result = append(result, gin.H{
			"id": revisionID, "title": title, "content_md": contentMD,
			"edit_summary": editSummary, "edited_by_name": nullableString(editedByName), "created_at": createdAt,
		})
	}
	c.JSON(http.StatusOK, result)
}

type WikiPageRequest struct {
	Title           string  `json:"title"`
	Category        string  `json:"category"`
	GroupID         *int64  `json:"group_id"`
	OfficialSpotID  *int64  `json:"official_spot_id"`
	Summary         string  `json:"summary"`
	ContentMD       string  `json:"content_md"`
	Tags            string  `json:"tags"`
	EditSummary     string  `json:"edit_summary"`
}

func (h *WikiHandler) CreatePage(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	var req WikiPageRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	req.Title = strings.TrimSpace(req.Title)
	req.ContentMD = strings.TrimSpace(req.ContentMD)
	if req.Title == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "title is required"})
		return
	}
	if req.ContentMD == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "content_md is required"})
		return
	}
	if !validWikiCategory(req.Category) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid category"})
		return
	}
	slug := wikiSlug(req.Title)
	var id int64
	tx, err := h.DB.BeginTx(c.Request.Context(), nil)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create wiki page"})
		return
	}
	defer tx.Rollback()
	err = tx.QueryRowContext(c.Request.Context(), `
		INSERT INTO wiki_pages (slug, title, category, group_id, official_spot_id, summary, content_md, tags, created_by, updated_by)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$9) RETURNING id`,
		slug, req.Title, req.Category, req.GroupID, req.OfficialSpotID, req.Summary, req.ContentMD, req.Tags, userID,
	).Scan(&id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create wiki page"})
		return
	}
	if _, err := tx.ExecContext(c.Request.Context(), `
		INSERT INTO wiki_revisions (page_id, title, content_md, edit_summary, edited_by)
		VALUES ($1,$2,$3,'新規作成',$4)`, id, req.Title, req.ContentMD, userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create wiki revision"})
		return
	}
	if err := tx.Commit(); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create wiki page"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id, "slug": slug})
}

func (h *WikiHandler) UpdatePage(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid page ID"})
		return
	}
	var req WikiPageRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	req.Title = strings.TrimSpace(req.Title)
	req.ContentMD = strings.TrimSpace(req.ContentMD)
	if req.Title == "" || req.ContentMD == "" || !validWikiCategory(req.Category) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "title, category, and content_md are required"})
		return
	}
	editSummary := strings.TrimSpace(req.EditSummary)
	if editSummary == "" {
		editSummary = "記事を更新"
	}
	tx, err := h.DB.BeginTx(c.Request.Context(), nil)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update wiki page"})
		return
	}
	defer tx.Rollback()
	tag, err := tx.ExecContext(c.Request.Context(), `
		UPDATE wiki_pages SET title=$1, category=$2, group_id=$3, official_spot_id=$4,
			summary=$5, content_md=$6, tags=$7, updated_by=$8, updated_at=NOW()
		WHERE id=$9`,
		req.Title, req.Category, req.GroupID, req.OfficialSpotID, req.Summary, req.ContentMD, req.Tags, userID, id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update wiki page"})
		return
	}
	affected, _ := tag.RowsAffected()
	if affected == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Wiki page not found"})
		return
	}
	if _, err := tx.ExecContext(c.Request.Context(), `
		INSERT INTO wiki_revisions (page_id, title, content_md, edit_summary, edited_by)
		VALUES ($1,$2,$3,$4,$5)`, id, req.Title, req.ContentMD, editSummary, userID); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create wiki revision"})
		return
	}
	if err := tx.Commit(); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update wiki page"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *WikiHandler) DeletePage(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid page ID"})
		return
	}
	tag, err := h.DB.ExecContext(c.Request.Context(), `DELETE FROM wiki_pages WHERE id=$1`, id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete wiki page"})
		return
	}
	affected, _ := tag.RowsAffected()
	if affected == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Wiki page not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
