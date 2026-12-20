package middleware

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/gin-gonic/gin"
)

func TestAdminMiddlewareAdminKey(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("ADMIN_API_KEY", "test-admin-key")

	tests := []struct {
		name string
		key  string
		want int
	}{
		{"valid key", "test-admin-key", http.StatusOK},
		{"invalid key", "wrong", http.StatusUnauthorized},
		{"missing key", "", http.StatusUnauthorized},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			recorder := httptest.NewRecorder()
			router := gin.New()
			router.Use(AdminMiddleware())
			router.GET("/", func(c *gin.Context) { c.Status(http.StatusOK) })
			request := httptest.NewRequest(http.MethodGet, "/", nil)
			if tt.key != "" {
				request.Header.Set("X-Admin-Key", tt.key)
			}
			router.ServeHTTP(recorder, request)
			if recorder.Code != tt.want {
				t.Fatalf("status = %d, want %d", recorder.Code, tt.want)
			}
			if tt.want == http.StatusUnauthorized && strings.Contains(recorder.Body.String(), "token") {
				t.Fatalf("unauthorized response leaked auth details: %s", recorder.Body.String())
			}
		})
	}
}
