package main

import (
	"context"
	"database/sql"
	"log"
	"net/http"
	"os"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
	_ "github.com/jackc/pgx/v5/stdlib"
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

	sqlDB, err := sql.Open("pgx", dbURL)
	if err != nil {
		log.Fatalf("Unable to open SQL database: %v\n", err)
	}
	defer sqlDB.Close()
	if err := sqlDB.PingContext(ctx); err != nil {
		log.Fatalf("SQL database ping failed: %v\n", err)
	}
	if err := handler.EnsureWikiSchema(sqlDB); err != nil {
		log.Fatalf("Unable to ensure Wiki schema: %v\n", err)
	}
	for _, statement := range []string{
		`CREATE TABLE IF NOT EXISTS user_profiles (
			user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
			display_config JSONB NOT NULL DEFAULT '{}'::jsonb,
			favorite_songs JSONB NOT NULL DEFAULT '[]'::jsonb,
			favorite_lives JSONB NOT NULL DEFAULT '[]'::jsonb,
			bio TEXT NOT NULL DEFAULT '',
			updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		);`,
		`ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS attended_lives JSONB NOT NULL DEFAULT '[]'::jsonb;`,
		`ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS layout_options JSONB NOT NULL DEFAULT '{}'::jsonb;`,
		`ALTER TABLE pin_likes ADD COLUMN IF NOT EXISTS reaction_type VARCHAR(20) NOT NULL DEFAULT 'like';`,
		`DELETE FROM pin_likes a USING pin_likes b WHERE a.ctid < b.ctid AND a.pin_id = b.pin_id AND a.user_id = b.user_id;`,
		`CREATE UNIQUE INDEX IF NOT EXISTS idx_pin_likes_pin_user ON pin_likes(pin_id, user_id);`,
		`ALTER TABLE user_oshis ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT NOW();`,
		`ALTER TABLE user_oshis ADD COLUMN IF NOT EXISTS locked_until TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '30 days');`,
		`ALTER TABLE user_oshis ALTER COLUMN locked_until SET DEFAULT (NOW() + INTERVAL '30 days');`,
		`UPDATE user_oshis SET locked_until = created_at + INTERVAL '30 days' WHERE locked_until < created_at + INTERVAL '30 days';`,
		`ALTER TABLE oshi_todos ADD COLUMN IF NOT EXISTS memo TEXT NOT NULL DEFAULT '';`,
		`ALTER TABLE oshi_todos ADD COLUMN IF NOT EXISTS priority VARCHAR(10) NOT NULL DEFAULT 'MEDIUM';`,
		`ALTER TABLE oshi_todos ADD COLUMN IF NOT EXISTS is_favorite BOOLEAN NOT NULL DEFAULT FALSE;`,
		`ALTER TABLE oshi_todos ADD COLUMN IF NOT EXISTS due_time VARCHAR(5);`,
		`ALTER TABLE oshi_todos ADD COLUMN IF NOT EXISTS description TEXT NOT NULL DEFAULT '';`,
		`CREATE TABLE IF NOT EXISTS oshi_todos (
			id SERIAL PRIMARY KEY,
			user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
			group_id INT NOT NULL REFERENCES oshi_groups(id) ON DELETE CASCADE,
			title TEXT NOT NULL,
			memo TEXT NOT NULL DEFAULT '',
			description TEXT NOT NULL DEFAULT '',
			priority VARCHAR(10) NOT NULL DEFAULT 'MEDIUM',
			is_favorite BOOLEAN NOT NULL DEFAULT FALSE,
			is_completed BOOLEAN NOT NULL DEFAULT FALSE,
			due_date DATE,
			due_time VARCHAR(5),
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		);`,
		`UPDATE oshi_todos SET memo = description WHERE (memo = '' OR memo IS NULL) AND description IS NOT NULL;`,
		`UPDATE oshi_todos SET description = memo WHERE (description = '' OR description IS NULL) AND memo IS NOT NULL;`,
		`ALTER TABLE oshi_groups ADD COLUMN IF NOT EXISTS agency_category TEXT;`,
		`ALTER TABLE oshi_groups ADD COLUMN IF NOT EXISTS summary TEXT;`,
		`ALTER TABLE oshi_groups ADD COLUMN IF NOT EXISTS icon_url TEXT NOT NULL DEFAULT '';`,
		`ALTER TABLE users ADD COLUMN IF NOT EXISTS app_theme_color VARCHAR(20) NOT NULL DEFAULT '#EC4899';`,
		`ALTER TABLE oshi_groups DROP COLUMN IF EXISTS theme_color;`,
		`ALTER TABLE oshi_groups ADD COLUMN IF NOT EXISTS theme_color_hex VARCHAR(20) NOT NULL DEFAULT '#EC4899';`,
		`ALTER TABLE oshi_groups ALTER COLUMN theme_color_hex SET DEFAULT '#EC4899';`,
		`DROP TABLE IF EXISTS wiki_revisions CASCADE;`,
		`DROP TABLE IF EXISTS wiki_articles CASCADE;`,
		`DROP TABLE IF EXISTS oshi_group_articles CASCADE;`,
		`CREATE TABLE IF NOT EXISTS live_counters (
			id SERIAL PRIMARY KEY,
			user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
			group_id INT NULL,
			title VARCHAR(200) NOT NULL,
			event_date DATE NOT NULL,
			event_time VARCHAR(10) NULL,
			memo TEXT NOT NULL DEFAULT '',
			location_name VARCHAR(255) NOT NULL DEFAULT '',
			lat DOUBLE PRECISION NULL,
			lng DOUBLE PRECISION NULL,
			dismissed BOOLEAN NOT NULL DEFAULT FALSE,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		);`,
		`CREATE TABLE IF NOT EXISTS password_reset_codes (
			id SERIAL PRIMARY KEY,
			user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
			email VARCHAR(255) NOT NULL,
			code_hash VARCHAR(255) NOT NULL,
			expires_at TIMESTAMPTZ NOT NULL,
			used BOOLEAN NOT NULL DEFAULT FALSE,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		);`,
	} {
		if _, err := sqlDB.ExecContext(ctx, statement); err != nil {
			log.Fatalf("Unable to ensure account schema: %v\n", err)
		}
	}
	if _, err := sqlDB.ExecContext(ctx, `CREATE UNIQUE INDEX IF NOT EXISTS idx_oshi_groups_name_lower ON oshi_groups (LOWER(name));`); err != nil {
		var duplicateCount int
		if duplicateErr := sqlDB.QueryRowContext(ctx, `
			SELECT COUNT(*) FROM (
				SELECT LOWER(name) FROM oshi_groups
				WHERE name IS NOT NULL
				GROUP BY LOWER(name)
				HAVING COUNT(*) > 1
			) duplicate_group_names;
		`).Scan(&duplicateCount); duplicateErr != nil || duplicateCount == 0 {
			log.Fatalf("Unable to ensure unique oshi group name index: %v\n", err)
		}
		log.Printf("Skipping unique oshi group name index because legacy duplicate names exist")
	}
	seedGroups := []struct {
		name     string
		category string
	}{
		{"FRUITS ZIPPER", "idol"},
		{"CANDY TUNE", "idol"},
		{"SWEET STEADY", "idol"},
		{"CUTIE STREET", "idol"},
		{"SixTONES", "idol"},
		{"なにわ男子", "idol"},
		{"King & Prince", "idol"},
		{"timelesz", "idol"},
		{"Hey! Say! JUMP", "idol"},
		{"WEST.", "idol"},
		{"Travis Japan", "idol"},
		{"Aぇ! group", "idol"},
		{"嵐", "idol"},
		{"M!LK", "idol"},
		{"超特急", "idol"},
		{"DISH//", "band"},
		{"SUPER★DRAGON", "idol"},
		{"さくらしめじ", "idol"},
		{"ONE N' ONLY", "idol"},
		{"原因は自分にある。", "idol"},
		{"BUDDiiS", "idol"},
		{"ICEx", "idol"},
		{"Lienel", "idol"},
		{"Mrs. GREEN APPLE", "band"},
		{"RADWIMPS", "band"},
		{"SEKAI NO OWARI", "band"},
		{"Official髭男dism", "band"},
		{"King Gnu", "band"},
		{"back number", "band"},
		{"YOASOBI", "band"},
		{"BUMP OF CHICKEN", "band"},
		{"ONE OK ROCK", "band"},
		{"米津玄師", "artist"},
		{"Ado", "artist"},
		{"あいみょん", "artist"},
		{"Vaundy", "artist"},
		{"藤井風", "artist"},
		{"優里", "artist"},
		{"乃木坂46", "idol"},
		{"櫻坂46", "idol"},
		{"日向坂46", "idol"},
		{"NiziU", "idol"},
		{"Snow Man", "idol"},
		{"Aimer", "artist"},
		{"Creepy Nuts", "artist"},
		{"ずっと真夜中でいいのに。", "artist"},
		{"ヨルシカ", "band"},
		{"サザンオールスターズ", "band"},
		{"スピッツ", "band"},
		{"Perfume", "idol"},
		{"TWICE", "idol"},
		{"IVE", "idol"},
		{"LE SSERAFIM", "idol"},
	}
	for _, group := range seedGroups {
		_, err := sqlDB.ExecContext(ctx, `
			INSERT INTO oshi_groups (name, agency_category, theme_color_hex, summary, icon_url)
			SELECT $1::text, $2::text, '#EC4899', '', ''
			WHERE NOT EXISTS (
				SELECT 1 FROM oshi_groups WHERE LOWER(name) = LOWER($1::text)
			);
		`, group.name, group.category)
		if err != nil {
			log.Printf("Unable to seed oshi group %q (skipping item): %v", group.name, err)
		}
	}
	for _, group := range seedGroups {
		_, err := sqlDB.ExecContext(ctx, `
			INSERT INTO oshi_group_profiles
				(group_id, lead_summary, formed_year, agency_label, fan_name, official_url, biography)
			SELECT g.id,
			       $2::text,
			       ''::varchar(50),
			       CASE
			         WHEN $3::text = 'idol' THEN 'アイドル・アーティスト（所属事務所・レーベルは公式発表を参照）'
			         WHEN $3::text = 'band' THEN 'バンド（所属事務所・レーベルは公式発表を参照）'
			         ELSE 'アーティスト（所属事務所・レーベルは公式発表を参照）'
			       END,
			       ''::varchar(100),
			       ''::text,
			       $4::text
			FROM oshi_groups g
			WHERE LOWER(g.name) = LOWER($1::text)
			  AND NOT EXISTS (
			    SELECT 1 FROM oshi_group_profiles p WHERE p.group_id = g.id
			  );
		`,
			group.name,
			group.name+"は、幅広い楽曲やパフォーマンスで活動している日本の主要アーティストです。",
			group.category,
			group.name+"の代表的な楽曲・作品は公式ディスコグラフィーや公演情報で確認できます。",
		)
		if err != nil {
			log.Printf("Unable to seed Oshipedia profile %q (skipping item): %v", group.name, err)
		}
	}
	if _, err := sqlDB.ExecContext(ctx, `CREATE UNIQUE INDEX IF NOT EXISTS idx_users_username_lower ON users (LOWER(username));`); err != nil {
		var duplicateCount int
		if duplicateErr := sqlDB.QueryRowContext(ctx, `
			SELECT COUNT(*) FROM (
				SELECT LOWER(username) FROM users
				WHERE username IS NOT NULL
				GROUP BY LOWER(username)
				HAVING COUNT(*) > 1
			) duplicate_usernames;
		`).Scan(&duplicateCount); duplicateErr != nil || duplicateCount == 0 {
			log.Fatalf("Unable to ensure unique username index: %v\n", err)
		}
		log.Printf("Skipping unique username index because legacy duplicate usernames exist")
	}
	if _, err := sqlDB.ExecContext(ctx, `ALTER TABLE map_pins ADD COLUMN IF NOT EXISTS visibility VARCHAR(20) NOT NULL DEFAULT 'PUBLIC';`); err != nil {
		log.Fatalf("Unable to ensure map pin visibility schema: %v\n", err)
	}
	for _, statement := range []string{
		`ALTER TABLE map_pins ALTER COLUMN latitude DROP NOT NULL;`,
		`ALTER TABLE map_pins ALTER COLUMN longitude DROP NOT NULL;`,
		`ALTER TABLE map_pins ALTER COLUMN place_name DROP NOT NULL;`,
		`ALTER TABLE map_pins ALTER COLUMN place_name SET DEFAULT '';`,
	} {
		if _, err := sqlDB.ExecContext(ctx, statement); err != nil {
			log.Printf("Warning: unable to apply map pin nullable column migration (skipping): %v", err)
		}
	}

	r := gin.Default()

	// CORS設定
	r.Use(func(c *gin.Context) {
		origin := c.Request.Header.Get("Origin")
		allowedOrigin := origin == "https://starwars-k.github.io" ||
			len(origin) >= len("http://localhost:") && origin[:len("http://localhost:")] == "http://localhost:" ||
			len(origin) >= len("http://127.0.0.1:") && origin[:len("http://127.0.0.1:")] == "http://127.0.0.1:"
		if allowedOrigin {
			c.Writer.Header().Set("Access-Control-Allow-Origin", origin)
			c.Writer.Header().Set("Vary", "Origin")
			c.Writer.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
			c.Writer.Header().Set("Access-Control-Allow-Headers", "Origin, Content-Type, Accept, Authorization, X-Admin-Key")
			c.Writer.Header().Set("Access-Control-Allow-Credentials", "true")
		}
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
	adminHandler := &handler.AdminHandler{Pool: pool}
	wikiHandler := handler.NewWikiHandler(sqlDB)
	profileHandler := &handler.ProfileHandler{DB: sqlDB}

	v1 := r.Group("/api/v1")
	{
		// 公開エンドポイント
		v1.POST("/auth/signup", authHandler.Signup)
		v1.POST("/auth/login", authHandler.Login)
		v1.POST("/auth/forgot-password", authHandler.ForgotPassword)
		v1.POST("/auth/reset-password", authHandler.ResetPassword)
		v1.GET("/groups", oshiPinHandler.GetGroups)
		v1.GET("/groups/:id/members", oshiPinHandler.GetGroupMembers)
		v1.GET("/rankings/groups", oshiPinHandler.GetGroupRankings)
		v1.GET("/oshi-groups/search-real", oshiPinHandler.SearchRealGroups)
		v1.GET("/config", oshiPinHandler.GetAppConfig)
		v1.GET("/oshipedia/:group_id", wikiHandler.GetOshipedia)
		v1.GET("/music/search", profileHandler.SearchMusic)
		v1.GET("/public/profiles/:user_id", profileHandler.GetPublicProfile)

		// 認証必須エンドポイント
		protected := v1.Group("")
		protected.Use(middleware.AuthRequired())
		{
			protected.GET("/users/me", authHandler.GetMe)
			protected.PUT("/auth/profile", authHandler.UpdateProfile)
			protected.PUT("/auth/theme-color", authHandler.UpdateThemeColor)
			protected.DELETE("/auth/me", authHandler.DeleteMe)
			protected.DELETE("/auth/account", authHandler.DeleteMe)
			protected.GET("/users/me/profile", profileHandler.GetMyProfile)
			protected.PUT("/users/me/profile", profileHandler.UpdateMyProfile)
			protected.PUT("/users/me/username", authHandler.UpdateUsername)
			protected.PUT("/users/me/password", authHandler.UpdatePassword)
			protected.PUT("/users/me/wallpaper", authHandler.UpdateWallpaper)
			protected.PUT("/users/me/home", authHandler.UpdateHomeLocation)
			protected.POST("/users/me/oshis", oshiPinHandler.AddUserOshi)
			protected.GET("/users/me/oshis", oshiPinHandler.GetUserOshis)
			protected.POST("/oshi-groups", oshiPinHandler.CreateRealGroup)
			protected.PUT("/users/me/oshis/:id", oshiPinHandler.UpdateUserOshi)
			protected.PATCH("/users/me/oshis/:id", oshiPinHandler.UpdateUserOshi)
			protected.DELETE("/users/me/oshis/:id", oshiPinHandler.DeleteUserOshi)
			protected.GET("/pins", oshiPinHandler.GetPins)
			protected.POST("/pins", oshiPinHandler.CreatePin)
			protected.PUT("/pins/:id", oshiPinHandler.UpdatePin)
			protected.DELETE("/pins/:id", oshiPinHandler.DeletePin)
			protected.GET("/official-spots", oshiPinHandler.GetOfficialSpots)
			protected.POST("/official-spots", oshiPinHandler.CreateOfficialSpot)
			protected.POST("/users/me/redeem-slot", authHandler.RedeemOshiSlot)
			protected.POST("/upload", uploadHandler.UploadImage)
			protected.POST("/pins/:id/like", oshiPinHandler.ToggleLike)
			protected.POST("/pins/:id/reaction", oshiPinHandler.ToggleReaction)
			protected.GET("/todos", activityHandler.GetTodos)
			protected.POST("/todos", activityHandler.CreateTodo)
			protected.PATCH("/todos/:id/toggle", activityHandler.ToggleTodo)
			protected.PUT("/todos/:id", activityHandler.UpdateTodo)
			protected.DELETE("/todos/:id", activityHandler.DeleteTodo)
			protected.PUT("/oshipedia/:group_id/profile", wikiHandler.UpdateProfile)
			protected.POST("/oshipedia/:group_id/members", wikiHandler.CreateMember)
			protected.PUT("/oshipedia/:group_id/members/:member_id", wikiHandler.UpdateMember)
			protected.DELETE("/oshipedia/:group_id/members/:member_id", wikiHandler.DeleteMember)
			protected.POST("/oshipedia/:group_id/lives", wikiHandler.CreateLive)
			protected.PUT("/oshipedia/:group_id/lives/:live_id", wikiHandler.UpdateLive)
			protected.DELETE("/oshipedia/:group_id/lives/:live_id", wikiHandler.DeleteLive)
			protected.POST("/oshipedia/:group_id/spots", wikiHandler.CreateSpot)
			protected.PUT("/oshipedia/:group_id/spots/:spot_id", wikiHandler.UpdateSpot)
			protected.DELETE("/oshipedia/:group_id/spots/:spot_id", wikiHandler.DeleteSpot)
			protected.GET("/expenses", activityHandler.GetExpenses)
			protected.POST("/expenses", activityHandler.CreateExpense)
			protected.DELETE("/expenses/:id", activityHandler.DeleteExpense)
			protected.GET("/live-counters", activityHandler.GetLiveCounters)
			protected.POST("/live-counters", activityHandler.CreateLiveCounter)
			protected.PUT("/live-counters/:id", activityHandler.UpdateLiveCounter)
			protected.PUT("/live-counters/:id/dismiss", activityHandler.DismissLiveCounter)
			protected.DELETE("/live-counters/:id", activityHandler.DeleteLiveCounter)
		}

		r.GET("/health", func(c *gin.Context) { c.JSON(200, gin.H{"status": "ok"}) })

		admin := v1.Group("/admin", middleware.AdminMiddleware())
		{
			admin.GET("/stats", adminHandler.GetDashboardStats)
			admin.GET("/settings", adminHandler.GetSettings)
			admin.PUT("/settings", adminHandler.UpdateSettings)
			admin.POST("/groups", adminHandler.CreateGroup)
			admin.GET("/groups", adminHandler.GetGroups)
			admin.POST("/members", adminHandler.CreateMember)
			admin.GET("/official-spots", adminHandler.GetOfficialSpots)
			admin.DELETE("/official-spots/:id", adminHandler.DeleteOfficialSpot)
		}
	}

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	r.Run(":" + port)
}
