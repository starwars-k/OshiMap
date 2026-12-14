package handler

import (
	"context"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
)

type ActivityHandler struct {
	Pool *pgxpool.Pool
}

type TodoRequest struct {
	GroupID     int64   `json:"group_id" binding:"required"`
	Title       string  `json:"title" binding:"required"`
	DueDate     *string `json:"due_date"`
	DueTime     *string `json:"due_time"`
	Memo        *string `json:"memo"`
	Priority    string  `json:"priority"`
	IsFavorite  bool    `json:"is_favorite"`
	IsCompleted bool    `json:"is_completed"`
}

type ExpenseRequest struct {
	GroupID   int64   `json:"group_id" binding:"required"`
	Category  string  `json:"category" binding:"required"`
	Title     string  `json:"title" binding:"required"`
	Amount    int     `json:"amount"`
	SpentDate string  `json:"spent_date"`
	Memo      *string `json:"memo"`
}

func (h *ActivityHandler) GetTodos(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	groupIDParam := c.Query("group_id")
	var (
		query string
		args  []interface{}
	)
	if groupIDParam != "" {
		groupID, parseErr := strconv.ParseInt(groupIDParam, 10, 64)
		if parseErr != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid group_id"})
			return
		}
		query = `SELECT t.id, t.group_id, g.name, g.theme_color_hex, t.title,
			COALESCE(t.memo,t.description,''), COALESCE(t.priority,'MEDIUM'),
			t.is_favorite, t.is_completed, TO_CHAR(t.due_date,'YYYY-MM-DD'), t.due_time
			FROM oshi_todos t JOIN oshi_groups g ON t.group_id = g.id
			WHERE t.user_id = $1 AND t.group_id = $2
			ORDER BY t.is_completed ASC, t.due_date ASC NULLS LAST, t.id DESC`
		args = []interface{}{userID, groupID}
	} else {
		query = `SELECT t.id, t.group_id, g.name, g.theme_color_hex, t.title,
			COALESCE(t.memo,t.description,''), COALESCE(t.priority,'MEDIUM'),
			t.is_favorite, t.is_completed, TO_CHAR(t.due_date,'YYYY-MM-DD'), t.due_time
			FROM oshi_todos t JOIN oshi_groups g ON t.group_id = g.id
			WHERE t.user_id = $1
			ORDER BY t.is_completed ASC, t.due_date ASC NULLS LAST, t.id DESC`
		args = []interface{}{userID}
	}

	dbRows, err := h.Pool.Query(context.Background(), query, args...)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load todos"})
		return
	}
	defer dbRows.Close()

	result := make([]gin.H, 0)
	for dbRows.Next() {
		var id, groupID int64
		var groupName, theme, title, memo, priority string
		var dueDate *string
		var dueTime *string
		var favorite, completed bool
		if err := dbRows.Scan(&id, &groupID, &groupName, &theme, &title, &memo, &priority, &favorite, &completed, &dueDate, &dueTime); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load todos"})
			return
		}
		result = append(result, gin.H{
			"id": id, "group_id": groupID, "group_name": groupName,
			"group_theme_color_hex": theme, "title": title, "memo": memo,
			"description": memo, "priority": priority, "is_favorite": favorite,
			"is_completed": completed, "due_date": dueDate, "due_time": dueTime,
		})
	}
	c.JSON(http.StatusOK, result)
}

func (h *ActivityHandler) CreateTodo(c *gin.Context) {
	var req TodoRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	userID := c.MustGet("user_id").(int64)
	priority := strings.ToUpper(strings.TrimSpace(req.Priority))
	if priority != "HIGH" && priority != "MEDIUM" && priority != "LOW" {
		priority = "MEDIUM"
	}
	memo := ""
	if req.Memo != nil {
		memo = *req.Memo
	}
	var id int64
	err := h.Pool.QueryRow(context.Background(),
		`INSERT INTO oshi_todos (user_id, group_id, title, memo, description, priority, is_favorite, is_completed, due_date, due_time)
		 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING id`,
		userID, req.GroupID, req.Title, memo, memo, priority, req.IsFavorite, req.IsCompleted, req.DueDate, req.DueTime,
	).Scan(&id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create todo"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id})
}

func (h *ActivityHandler) ToggleTodo(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid todo id"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(),
		`UPDATE oshi_todos SET is_completed = NOT is_completed WHERE id = $1 AND user_id = $2`, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update todo"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Todo not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *ActivityHandler) UpdateTodo(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid todo id"})
		return
	}
	var req TodoRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	priority := strings.ToUpper(strings.TrimSpace(req.Priority))
	if priority != "HIGH" && priority != "MEDIUM" && priority != "LOW" {
		priority = "MEDIUM"
	}
	memo := ""
	if req.Memo != nil {
		memo = *req.Memo
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(),
		`UPDATE oshi_todos SET group_id=$1,title=$2,memo=$3,description=$4,priority=$5,
		 is_favorite=$6,is_completed=$7,due_date=$8,due_time=$9
		 WHERE id=$10 AND user_id=$11`,
		req.GroupID, req.Title, memo, memo, priority, req.IsFavorite, req.IsCompleted,
		req.DueDate, req.DueTime, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update todo"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Todo not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

type LiveCounterRequest struct {
	GroupID      *int64   `json:"group_id"`
	Title        string   `json:"title" binding:"required"`
	EventDate    string   `json:"event_date" binding:"required"`
	EventTime    *string  `json:"event_time"`
	Memo         *string  `json:"memo"`
	LocationName *string  `json:"location_name"`
	Lat          *float64 `json:"lat"`
	Lng          *float64 `json:"lng"`
}

func normalizeLiveDate(value string) (string, error) {
	value = strings.TrimSpace(value)
	if t, err := time.Parse("2006-01-02", value); err == nil {
		return t.Format("2006-01-02"), nil
	}
	if t, err := time.Parse(time.RFC3339, value); err == nil {
		return t.Format("2006-01-02"), nil
	}
	return "", fmt.Errorf("invalid event_date")
}

func normalizeLiveTime(value *string) *string {
	if value == nil {
		return nil
	}
	text := strings.TrimSpace(*value)
	if text == "" {
		return nil
	}
	if t, err := time.Parse("15:04", text); err == nil {
		v := t.Format("15:04")
		return &v
	}
	if t, err := time.Parse(time.RFC3339, text); err == nil {
		v := t.Format("15:04")
		return &v
	}
	return nil
}

func (h *ActivityHandler) GetLiveCounters(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	rows, err := h.Pool.Query(context.Background(),
		`SELECT id, group_id, title, TO_CHAR(event_date,'YYYY-MM-DD'), event_time,
		        COALESCE(memo,''), COALESCE(location_name,''), lat, lng, dismissed
		 FROM live_counters WHERE user_id=$1 ORDER BY event_date ASC, id DESC`, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load live counters"})
		return
	}
	defer rows.Close()
	result := make([]gin.H, 0)
	for rows.Next() {
		var id int64
		var groupID *int64
		var title, eventDate string
		var eventTime *string
		var memo, locationName string
		var lat, lng *float64
		var dismissed bool
		if err := rows.Scan(&id, &groupID, &title, &eventDate, &eventTime, &memo, &locationName, &lat, &lng, &dismissed); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to read live counter"})
			return
		}
		result = append(result, gin.H{"id": id, "group_id": groupID, "title": title, "event_date": eventDate, "event_time": eventTime, "memo": memo, "location_name": locationName, "lat": lat, "lng": lng, "dismissed": dismissed})
	}
	c.JSON(http.StatusOK, result)
}

func (h *ActivityHandler) CreateLiveCounter(c *gin.Context) {
	var req LiveCounterRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid live counter"})
		return
	}
	eventDate, dateErr := normalizeLiveDate(req.EventDate)
	if dateErr != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "event_date must be YYYY-MM-DD or ISO-8601"})
		return
	}
	eventTime := normalizeLiveTime(req.EventTime)
	if req.EventTime != nil && eventTime == nil && strings.TrimSpace(*req.EventTime) != "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "event_time must be HH:MM"})
		return
	}
	if strings.TrimSpace(req.Title) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Title is required"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	memo, location := "", ""
	if req.Memo != nil {
		memo = *req.Memo
	}
	if req.LocationName != nil {
		location = *req.LocationName
	}
	var id int64
	err := h.Pool.QueryRow(context.Background(),
		`INSERT INTO live_counters(user_id,group_id,title,event_date,event_time,memo,location_name,lat,lng)
		 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,
		userID, req.GroupID, strings.TrimSpace(req.Title), eventDate, eventTime, memo, location, req.Lat, req.Lng).Scan(&id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create live counter"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id})
}

func (h *ActivityHandler) UpdateLiveCounter(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid id"})
		return
	}
	var req LiveCounterRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid live counter"})
		return
	}
	eventDate, dateErr := normalizeLiveDate(req.EventDate)
	if dateErr != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "event_date must be YYYY-MM-DD or ISO-8601"})
		return
	}
	eventTime := normalizeLiveTime(req.EventTime)
	if req.EventTime != nil && eventTime == nil && strings.TrimSpace(*req.EventTime) != "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "event_time must be HH:MM"})
		return
	}
	if strings.TrimSpace(req.Title) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Title is required"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	memo, location := "", ""
	if req.Memo != nil {
		memo = *req.Memo
	}
	if req.LocationName != nil {
		location = *req.LocationName
	}
	tag, err := h.Pool.Exec(context.Background(),
		`UPDATE live_counters SET group_id=$1,title=$2,event_date=$3,event_time=$4,memo=$5,location_name=$6,lat=$7,lng=$8
		 WHERE id=$9 AND user_id=$10`,
		req.GroupID, strings.TrimSpace(req.Title), eventDate, eventTime, memo, location, req.Lat, req.Lng, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update live counter"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Live counter not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *ActivityHandler) DismissLiveCounter(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid id"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(), `UPDATE live_counters SET dismissed=TRUE WHERE id=$1 AND user_id=$2`, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to dismiss"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Live counter not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *ActivityHandler) DeleteLiveCounter(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid id"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(), `DELETE FROM live_counters WHERE id=$1 AND user_id=$2`, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Live counter not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *ActivityHandler) UpdateCountdownSetting(c *gin.Context) {
	var req struct {
		LeadWindow string `json:"countdown_lead_window"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid setting"})
		return
	}
	allowed := map[string]bool{"months": true, "weeks": true, "days": true, "hours": true}
	if !allowed[req.LeadWindow] {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid lead window"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(), `UPDATE users SET countdown_lead_window=$1 WHERE id=$2`, req.LeadWindow, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update setting"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "User not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"countdown_lead_window": req.LeadWindow})
}

func (h *ActivityHandler) DeleteTodo(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid todo id"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(),
		`DELETE FROM oshi_todos WHERE id = $1 AND user_id = $2`, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete todo"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Todo not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *ActivityHandler) GetExpenses(c *gin.Context) {
	userID := c.MustGet("user_id").(int64)
	rows, err := h.Pool.Query(context.Background(),
		`SELECT e.id, e.group_id, g.name, g.theme_color_hex, e.category, e.title, e.amount, TO_CHAR(e.spent_date, 'YYYY-MM-DD'), e.memo
		 FROM oshi_expenses e JOIN oshi_groups g ON e.group_id = g.id
		 WHERE e.user_id = $1 ORDER BY e.spent_date DESC, e.id DESC`, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load expenses"})
		return
	}
	defer rows.Close()

	result := make([]gin.H, 0)
	for rows.Next() {
		var id, groupID int64
		var groupName, theme, category, title, spentDate string
		var amount int
		var memo *string
		if err := rows.Scan(&id, &groupID, &groupName, &theme, &category, &title, &amount, &spentDate, &memo); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load expenses"})
			return
		}
		result = append(result, gin.H{
			"id": id, "group_id": groupID, "group_name": groupName,
			"group_theme_color_hex": theme, "category": category, "title": title,
			"amount": amount, "spent_date": spentDate, "memo": memo,
		})
	}
	c.JSON(http.StatusOK, result)
}

func (h *ActivityHandler) CreateExpense(c *gin.Context) {
	var req ExpenseRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
		return
	}
	if req.SpentDate == "" {
		req.SpentDate = time.Now().Format("2006-01-02")
	}
	userID := c.MustGet("user_id").(int64)
	var id int64
	err := h.Pool.QueryRow(context.Background(),
		`INSERT INTO oshi_expenses (user_id, group_id, category, title, amount, spent_date, memo)
		 VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id`,
		userID, req.GroupID, req.Category, req.Title, req.Amount, req.SpentDate, req.Memo,
	).Scan(&id)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to create expense"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": id})
}

func (h *ActivityHandler) DeleteExpense(c *gin.Context) {
	id, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid expense id"})
		return
	}
	userID := c.MustGet("user_id").(int64)
	tag, err := h.Pool.Exec(context.Background(),
		`DELETE FROM oshi_expenses WHERE id = $1 AND user_id = $2`, id, userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to delete expense"})
		return
	}
	if tag.RowsAffected() == 0 {
		c.JSON(http.StatusNotFound, gin.H{"error": "Expense not found"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
