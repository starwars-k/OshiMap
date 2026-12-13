package main

import (
	"context"
	"log"
	"net/http"
	"os"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/joho/godotenv"
	"github.com/starwars-k/OshiMap_backend/internal/handler"
	"github.com/starwars-k/OshiMap_backend/internal/middleware"
)

func main() {
	_ = godotenv.Load()

	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		log.Fatal("DATABASE_URL is not set")
	}

	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		log.Fatalf("Unable to connect to database: %v\n", err)
	}
	defer pool.Close()

	if err := pool.Ping(ctx); err != nil {
		log.Fatalf("Database ping failed: %v\n", err)
	}
	log.Println("Connected to Neon PostgreSQL successfully!")

	r := gin.Default()

	// CORS設定
	r.Use(func(c *gin.Context) {
		c.Writer.Header().Set("Access-Control-Allow-Origin", "*")
		c.Writer.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
		c.Writer.Header().Set("Access-Control-Allow-Headers", "Origin, Content-Type, Authorization")
		if c.Request.Method == "OPTIONS" {
			c.AbortWithStatus(http.StatusNoContent)
			return
		}
		c.Next()
	})

	authHandler := &handler.AuthHandler{Pool: pool}
	oshiPinHandler := &handler.OshiPinHandler{Pool: pool}
	activityHandler := &handler.ActivityHandler{Pool: pool}
	uploadHandler := &handler.UploadHandler{}

	v1 := r.Group("/api/v1")
	{
		// 公開エンドポイント
		v1.POST("/auth/signup", authHandler.Signup)
		v1.POST("/auth/login", authHandler.Login)
		v1.GET("/groups", oshiPinHandler.GetGroups)
		v1.GET("/groups/:id/members", oshiPinHandler.GetGroupMembers)
		v1.GET("/rankings/groups", oshiPinHandler.GetGroupRankings)
		v1.GET("/config", oshiPinHandler.GetAppConfig)

		// 認証必須エンドポイント
		protected := v1.Group("")
		protected.Use(middleware.AuthRequired())
		{
			protected.GET("/users/me", authHandler.GetMe)
			protected.PUT("/users/me/username", authHandler.UpdateUsername)
			protected.PUT("/users/me/password", authHandler.UpdatePassword)
			protected.PUT("/users/me/wallpaper", authHandler.UpdateWallpaper)
			protected.PUT("/users/me/home", authHandler.UpdateHomeLocation)
			protected.POST("/users/me/oshis", oshiPinHandler.AddUserOshi)
			protected.GET("/users/me/oshis", oshiPinHandler.GetUserOshis)
			protected.PUT("/users/me/oshis/:id", oshiPinHandler.UpdateUserOshi)
			protected.DELETE("/users/me/oshis/:id", oshiPinHandler.DeleteUserOshi)
			protected.GET("/pins", oshiPinHandler.GetPins)
			protected.POST("/pins", oshiPinHandler.CreatePin)
			protected.POST("/upload", uploadHandler.UploadImage)
			protected.POST("/pins/:id/like", oshiPinHandler.ToggleLike)
			protected.GET("/todos", activityHandler.GetTodos)
			protected.POST("/todos", activityHandler.CreateTodo)
			protected.PATCH("/todos/:id/toggle", activityHandler.ToggleTodo)
			protected.DELETE("/todos/:id", activityHandler.DeleteTodo)
			protected.GET("/expenses", activityHandler.GetExpenses)
			protected.POST("/expenses", activityHandler.CreateExpense)
			protected.DELETE("/expenses/:id", activityHandler.DeleteExpense)
		}
	}

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	r.Run(":" + port)
}
