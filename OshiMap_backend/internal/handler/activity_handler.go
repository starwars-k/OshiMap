package handler

import (
	"context"
	"net/http"
	"strconv"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
)

type ActivityHandler struct {
	Pool *pgxpool.Pool
}

type TodoRequest struct {
	GroupID int64   `json:"group_id" binding:"required"`
	Title   string  `json:"title" binding:"required"`
	DueDate *string `json:"due_date"`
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
		query = `SELECT t.id, t.group_id, g.name, t.title, TO_CHAR(t.due_date, 'YYYY-MM-DD'), t.is_completed
			FROM oshi_todos t JOIN oshi_groups g ON t.group_id = g.id
			WHERE t.user_id = $1 AND t.group_id = $2
			ORDER BY t.is_completed ASC, t.due_date ASC NULLS LAST, t.id DESC`
		args = []interface{}{userID, groupID}
	} else {
		query = `SELECT t.id, t.group_id, g.name, t.title, TO_CHAR(t.due_date, 'YYYY-MM-DD'), t.is_completed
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
		var groupName, title string
		var dueDate *string
		var completed bool
		if err := dbRows.Scan(&id, &groupID, &groupName, &title, &dueDate, &completed); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to load todos"})
			return
		}
		result = append(result, gin.H{
			"id": id, "group_id": groupID, "group_name": groupName, "title": title,
			"due_date": dueDate, "is_completed": completed,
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
	var id int64
	err := h.Pool.QueryRow(context.Background(),
		`INSERT INTO oshi_todos (user_id, group_id, title, due_date) VALUES ($1, $2, $3, $4) RETURNING id`,
		userID, req.GroupID, req.Title, req.DueDate,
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
