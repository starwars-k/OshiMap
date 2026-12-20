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
		`CREATE TABLE IF NOT EXISTS oshi_live_dates (
			id BIGSERIAL PRIMARY KEY,
			live_id BIGINT NOT NULL REFERENCES oshi_group_lives(id) ON DELETE CASCADE,
			event_date VARCHAR(100) NOT NULL DEFAULT '',
			venue VARCHAR(255) NOT NULL DEFAULT '',
			city VARCHAR(255) NOT NULL DEFAULT '',
			notes TEXT NOT NULL DEFAULT '',
			sort_order INT NOT NULL DEFAULT 0,
			verified BOOLEAN NOT NULL DEFAULT FALSE
		);`,
		`CREATE TABLE IF NOT EXISTS oshi_live_setlists (
			id BIGSERIAL PRIMARY KEY,
			live_id BIGINT NOT NULL REFERENCES oshi_group_lives(id) ON DELETE CASCADE,
			live_date_id BIGINT REFERENCES oshi_live_dates(id) ON DELETE SET NULL,
			track_no INT NOT NULL DEFAULT 0,
			song_title VARCHAR(255) NOT NULL DEFAULT '',
			section_label VARCHAR(255) NOT NULL DEFAULT '',
			notes TEXT NOT NULL DEFAULT '',
			verified BOOLEAN NOT NULL DEFAULT FALSE
		);`,
		`CREATE TABLE IF NOT EXISTS oshipedia_suggestions (
			id BIGSERIAL PRIMARY KEY,
			group_id INT NOT NULL REFERENCES oshi_groups(id) ON DELETE CASCADE,
			target_type VARCHAR(20) NOT NULL,
			target_id BIGINT,
			field_name VARCHAR(100) NOT NULL,
			current_value TEXT NOT NULL DEFAULT '',
			proposed_value TEXT NOT NULL,
			reason TEXT NOT NULL DEFAULT '',
			source_url TEXT NOT NULL DEFAULT '',
			status VARCHAR(20) NOT NULL DEFAULT 'pending',
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			reviewed_at TIMESTAMPTZ
		);`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS source_note TEXT NOT NULL DEFAULT '';`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS base_value_hash TEXT NOT NULL DEFAULT '';`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS conflict_reason TEXT NOT NULL DEFAULT '';`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS source_type TEXT NOT NULL DEFAULT 'user_request';`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS decision_mode TEXT NOT NULL DEFAULT 'manual';`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS ai_confidence REAL NOT NULL DEFAULT 0;`,
		`ALTER TABLE oshipedia_suggestions ADD COLUMN IF NOT EXISTS applied_at TIMESTAMPTZ;`,
		`ALTER TABLE users ADD COLUMN IF NOT EXISTS role VARCHAR(20) NOT NULL DEFAULT 'user';`,
		`CREATE INDEX IF NOT EXISTS idx_oshipedia_suggestions_group_status
			ON oshipedia_suggestions(group_id, status);`,
		`CREATE UNIQUE INDEX IF NOT EXISTS idx_oshipedia_autopilot_pending_candidate
			ON oshipedia_suggestions(group_id, target_type, COALESCE(target_id, 0), field_name, source_note)
			WHERE status = 'pending' AND source_type = 'ai_autopilot';`,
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
		name        string
		category    string
		formedYear  string
		agency      string
		fanName     string
		officialURL string
	}{
		{"FRUITS ZIPPER", "idol", "2022", "KAWAII LAB.", "ふるっぱー", "https://fruitszipper.asobisystem.com/"},
		{"CANDY TUNE", "idol", "2023", "KAWAII LAB.", "", "https://candytune.asobisystem.com/"},
		{"SWEET STEADY", "idol", "2024", "KAWAII LAB.", "すいすて", "https://sweetsteady.asobisystem.com/"},
		{"CUTIE STREET", "idol", "2024", "KAWAII LAB.", "きゅーてす", "https://cutiestreet.asobisystem.com/"},
		{"SixTONES", "idol", "2015", "STARTO ENTERTAINMENT", "", "https://sixtones.jp/"},
		{"なにわ男子", "idol", "2018", "STARTO ENTERTAINMENT", "", "https://www.naniwadanshi.com/"},
		{"King & Prince", "idol", "2018", "STARTO ENTERTAINMENT", "ティアラ", "https://www.kingandprince5.com/"},
		{"timelesz", "idol", "2015", "STARTO ENTERTAINMENT", "", "https://ovtp.jp/"},
		{"Hey! Say! JUMP", "idol", "2007", "STARTO ENTERTAINMENT", "", "https://www.j-storm.co.jp/hey-say-jump/"},
		{"WEST.", "idol", "2014", "STARTO ENTERTAINMENT", "", "https://www.j-storm.co.jp/west/"},
		{"Travis Japan", "idol", "2012", "STARTO ENTERTAINMENT", "", "https://travisjapan.com/"},
		{"Aぇ! group", "idol", "2019", "STARTO ENTERTAINMENT", "", "https://www.aegroup.jp/"},
		{"嵐", "idol", "1999", "STARTO ENTERTAINMENT", "", "https://www.j-storm.co.jp/arashi/"},
		{"M!LK", "idol", "2014", "EBiDAN / スターダストプロモーション", "", "https://sd-milk.com/"},
		{"超特急", "idol", "2011", "EBiDAN / スターダストプロモーション", "8号車", "https://bullettrain.jp/"},
		{"DISH//", "band", "2011", "EBiDAN / スターダストプロモーション", "皿組", "https://dish-web.com/"},
		{"SUPER★DRAGON", "idol", "2015", "EBiDAN / スターダストプロモーション", "BLUE", "https://super-dragon.jp/"},
		{"さくらしめじ", "idol", "2014", "EBiDAN / スターダストプロモーション", "", "https://sakurashimeji.com/"},
		{"ONE N' ONLY", "idol", "2018", "SDR", "SWAG", "https://one-n-only.jp/"},
		{"原因は自分にある。", "idol", "2018", "SDR", "観測者", "https://genjibu.jp/"},
		{"BUDDiiS", "idol", "2020", "SDR", "バディ", "https://buddiis.com/"},
		{"ICEx", "idol", "2023", "SDR", "COOLer", "https://icex.jp/"},
		{"Lienel", "idol", "2023", "SDR", "リコレ", "https://lienel.jp/"},
		{"Mrs. GREEN APPLE", "band", "2013", "EMI Records / ユニバーサル ミュージック", "", "https://mrsgreenapple.com/"},
		{"RADWIMPS", "band", "2001", "voque ting", "", "https://radwimps.jp/"},
		{"SEKAI NO OWARI", "band", "2007", "TOKYO FANTASY", "", "https://sekainoowari.jp/"},
		{"Official髭男dism", "band", "2012", "PONY CANYON / Lastrum", "", "https://higedan.com/"},
		{"King Gnu", "band", "2013", "PERIMETRON", "", "https://kinggnu.jp/"},
		{"back number", "band", "2004", "ユニバーサルシグマ", "", "https://backnumber.info/"},
		{"YOASOBI", "band", "2019", "Sony Music Entertainment", "", "https://www.yoasobi-music.jp/"},
		{"BUMP OF CHICKEN", "band", "1994", "トイズファクトリー", "", "https://www.bumpofchicken.com/"},
		{"ONE OK ROCK", "band", "2005", "10969 Inc.", "", "https://www.oneokrock.com/"},
		{"米津玄師", "artist", "2012", "Sony Music Labels", "", "https://reissuerecords.net/"},
		{"Ado", "artist", "2020", "Cloud Nine", "", "https://ado-dou.com/"},
		{"あいみょん", "artist", "2015", "WARNER MUSIC JAPAN", "", "https://www.aimyong.net/"},
		{"Vaundy", "artist", "2019", "SDR / Vaundy Artwork Studio", "", "https://vaundy.jp/"},
		{"藤井風", "artist", "2019", "HEHN RECORDS / ユニバーサル ミュージック", "", "https://fujiikaze.com/"},
		{"優里", "artist", "2020", "Sony Music Entertainment", "", "https://yuuriweb.com/"},
		{"乃木坂46", "idol", "2011", "乃木坂46合同会社 / Sony Music Records", "乃木坂ファン", "https://www.nogizaka46.com/"},
		{"櫻坂46", "idol", "2020", "Seed & Flower / Sony Music Records", "Buddies", "https://sakurazaka46.com/"},
		{"日向坂46", "idol", "2019", "Seed & Flower / Sony Music Records", "おひさま", "https://www.hinatazaka46.com/"},
		{"NiziU", "idol", "2020", "JYP Entertainment / Sony Music Entertainment", "WithU", "https://niziu.com/"},
		{"Snow Man", "idol", "2012", "STARTO ENTERTAINMENT", "", "https://mentrecording.jp/snowman/"},
		{"Aimer", "artist", "2011", "SACRA MUSIC", "", "https://www.aimer-web.jp/"},
		{"Creepy Nuts", "artist", "2013", "Sony Music Entertainment", "", "https://creepynuts.com/"},
		{"ずっと真夜中でいいのに。", "artist", "2018", "Sony Music Entertainment", "", "https://zutomayo.net/"},
		{"ヨルシカ", "band", "2017", "ユニバーサルJ", "", "https://yorushika.com/"},
		{"サザンオールスターズ", "band", "1978", "アミューズ", "", "https://southernallstars.jp/"},
		{"スピッツ", "band", "1987", "ユニバーサルJ", "スピッツベルゲン", "https://spitz-web.com/"},
		{"Perfume", "idol", "2000", "Perfume Records / アミューズ", "P.T.A.", "https://www.perfume-web.jp/"},
		{"TWICE", "idol", "2015", "JYP Entertainment", "ONCE", "https://www.twicejapan.com/"},
		{"IVE", "idol", "2021", "STARSHIP Entertainment", "DIVE", "https://ive-official.jp/"},
		{"LE SSERAFIM", "idol", "2022", "SOURCE MUSIC / HYBE", "FEARNOT", "https://www.le-sserafim.jp/"},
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
			SELECT g.id, $2::text, $3::varchar(50), $4::varchar(200), $5::varchar(100), $6::text, $7::text
			FROM oshi_groups g
			WHERE LOWER(g.name) = LOWER($1::text)
			ON CONFLICT (group_id) DO UPDATE SET
			  lead_summary = CASE WHEN BTRIM(oshi_group_profiles.lead_summary) = '' THEN EXCLUDED.lead_summary ELSE oshi_group_profiles.lead_summary END,
			  formed_year = CASE WHEN BTRIM(oshi_group_profiles.formed_year) = '' THEN EXCLUDED.formed_year ELSE oshi_group_profiles.formed_year END,
			  agency_label = CASE WHEN BTRIM(oshi_group_profiles.agency_label) = '' THEN EXCLUDED.agency_label ELSE oshi_group_profiles.agency_label END,
			  fan_name = CASE WHEN BTRIM(oshi_group_profiles.fan_name) = '' THEN EXCLUDED.fan_name ELSE oshi_group_profiles.fan_name END,
			  official_url = CASE WHEN BTRIM(oshi_group_profiles.official_url) = '' THEN EXCLUDED.official_url ELSE oshi_group_profiles.official_url END,
			  biography = CASE WHEN BTRIM(oshi_group_profiles.biography) = '' THEN EXCLUDED.biography ELSE oshi_group_profiles.biography END;
		`,
			group.name,
			group.name+"は、幅広い楽曲やパフォーマンスで活動している日本の主要アーティストです。",
			group.formedYear,
			group.agency,
			group.fanName,
			group.officialURL,
			group.name+"の代表的な楽曲・作品は公式ディスコグラフィーや公演情報で確認できます。",
		)
		if err != nil {
			log.Printf("Unable to seed Oshipedia profile %q (skipping item): %v", group.name, err)
		}
	}
	memberSeeds := []struct {
		group string
		names []string
	}{
		{"FRUITS ZIPPER", []string{"月足天音", "鎮西寿々歌", "櫻井優衣", "仲川瑠夏", "真中まな", "松本かれん", "早瀬ノエル"}},
		{"CANDY TUNE", []string{"村川緋杏", "桐原美月", "福山梨乃", "小川奈々子", "南なつ", "宮野静", "立花琴未"}},
		{"SWEET STEADY", []string{"奥田彩友", "音井結衣", "栗田なつか", "塩川莉世", "庄司なぎさ", "白石まゆみ", "山内咲奈"}},
		{"CUTIE STREET", []string{"桜庭遥花", "川本笑瑠", "梅田みゆ", "真鍋凪咲", "増田彩乃", "古澤里紗", "佐野愛花", "板倉可奈"}},
		{"SixTONES", []string{"ジェシー", "京本大我", "松村北斗", "髙地優吾", "森本慎太郎", "田中樹"}},
		{"なにわ男子", []string{"西畑大吾", "大西流星", "道枝駿佑", "高橋恭平", "長尾謙杜", "藤原丈一郎", "大橋和也"}},
		{"King & Prince", []string{"永瀬廉", "髙橋海人"}},
		{"timelesz", []string{"佐藤勝利", "菊池風磨", "松島聡"}},
		{"Hey! Say! JUMP", []string{"山田涼介", "知念侑李", "中島裕翔", "有岡大貴", "髙木雄也", "伊野尾慧", "八乙女光", "薮宏太"}},
		{"WEST.", []string{"重岡大毅", "桐山照史", "中間淳太", "神山智洋", "藤井流星", "濵田崇裕", "小瀧望"}},
		{"Travis Japan", []string{"宮近海斗", "中村海人", "七五三掛龍也", "川島如恵留", "吉澤閑也", "松田元太", "松倉海斗"}},
		{"Aぇ! group", []string{"末澤誠也", "草間リチャード敬太", "正門良規", "小島健", "佐野晶哉"}},
		{"M!LK", []string{"佐野勇斗", "塩﨑太智", "曽野舜太", "山﨑悠稀", "吉田仁人"}},
		{"超特急", []string{"カイ", "リョウガ", "タクヤ", "ユーキ", "タカシ", "シューヤ", "マサヒロ", "アロハ", "ハル"}},
		{"DISH//", []string{"北村匠海", "矢部昌暉", "橘柊生", "泉大智"}},
		{"さくらしめじ", []string{"髙田彪我", "田中雅功"}},
		{"ONE N' ONLY", []string{"HAYATO", "EIKU", "TETTA", "REI", "NAOYA"}},
		{"原因は自分にある。", []string{"大倉空人", "小泉光咲", "桜木雅哉", "長野凌大", "武藤潤", "吉澤要人"}},
		{"BUDDiiS", []string{"FUMINORI", "KEVIN", "MORRIE", "SEIYA", "YUMA", "SHOW", "TAKUYA", "HARUKI", "SHOOT", "FUMIYA", "TAIKI"}},
		{"ICEx", []string{"志賀李玖", "中村旺太朗", "阿久根温世", "筒井俊旭", "山本龍人", "竹野世梛", "八神遼介", "千田波斗斗"}},
		{"Lienel", []string{"芳賀柊斗", "近藤駿太", "高岡ミロ", "森田璃空", "武田創世", "高桑真之"}},
		{"Mrs. GREEN APPLE", []string{"大森元貴", "若井滉斗", "藤澤涼架"}},
		{"RADWIMPS", []string{"野田洋次郎", "武田祐介"}},
		{"SEKAI NO OWARI", []string{"Fukase", "Nakajin", "Saori", "DJ LOVE"}},
		{"Official髭男dism", []string{"藤原聡", "小笹大輔", "楢崎誠", "松浦匡希"}},
		{"King Gnu", []string{"常田大希", "井口理", "新井和輝", "勢喜遊"}},
		{"back number", []string{"清水依与吏", "小島和也", "栗原寿"}},
		{"YOASOBI", []string{"Ayase", "ikura"}},
		{"BUMP OF CHICKEN", []string{"藤原基央", "増川弘明", "直井由文", "升秀夫"}},
		{"ONE OK ROCK", []string{"Taka", "Toru", "Ryota", "Tomoya"}},
		{"Creepy Nuts", []string{"R-指定", "DJ松永"}},
		{"ヨルシカ", []string{"n-buna", "suis"}},
		{"サザンオールスターズ", []string{"桑田佳祐", "関口和之", "松田弘", "野沢秀行", "原由子"}},
		{"スピッツ", []string{"草野マサムネ", "三輪テツヤ", "田村明浩", "﨑山龍男"}},
		{"Perfume", []string{"a-chan", "KASHIYUKA", "NOCCHi"}},
		{"TWICE", []string{"NAYEON", "JEONGYEON", "MOMO", "SANA", "JIHYO", "MINA", "DAHYUN", "CHAEYOUNG", "TZUYU"}},
		{"IVE", []string{"ANYUJIN", "GAEUL", "REI", "JANGWONYOUNG", "LIZ", "LEESEO"}},
		{"LE SSERAFIM", []string{"SAKURA", "KIM CHAEWON", "HUH YUNJIN", "KAZUHA", "HONG EUNCHAE"}},
		{"米津玄師", []string{"米津玄師"}},
		{"Ado", []string{"Ado"}},
		{"あいみょん", []string{"あいみょん"}},
		{"Vaundy", []string{"Vaundy"}},
		{"藤井風", []string{"藤井風"}},
		{"優里", []string{"優里"}},
		{"Aimer", []string{"Aimer"}},
		{"ずっと真夜中でいいのに。", []string{"ACAね"}},
		{"Snow Man", []string{"深澤辰哉", "佐久間大介", "渡辺翔太", "宮舘涼太", "岩本照", "阿部亮平", "向井康二", "目黒蓮", "ラウール"}},
		{"NiziU", []string{"Mako", "Rio", "Maya", "Riku", "Ayaka", "Mayuka", "Rima", "Miihi", "Nina"}},
	}
	for _, seed := range memberSeeds {
		for i, name := range seed.names {
			_, err := sqlDB.ExecContext(ctx, `
				INSERT INTO oshi_members
					(group_id, name, member_color_hex, display_order, birth_date, position_role, profile_bio)
				SELECT g.id, $2::text, '', $3::int, '', '', ''
				FROM oshi_groups g
				WHERE LOWER(g.name) = LOWER($1::text)
				  AND NOT EXISTS (
					SELECT 1 FROM oshi_members m
					WHERE m.group_id = g.id AND LOWER(m.name) = LOWER($2::text)
				  );`,
				seed.group, name, i+1,
			)
			if err != nil {
				log.Printf("Unable to seed member %q for %q (skipping item): %v", name, seed.group, err)
			}
		}
	}
	liveSeeds := []struct {
		group, title, eventDate, venue, description string
		order                                       int
	}{
		{"FRUITS ZIPPER", "FRUITS ZIPPER JAPAN TOUR 2024 - AUTUMN - THE STORY OF SEVEN COLORS", "2024-09-28", "戸田市文化会館", "過去の全国ツアー", 10},
		{"CANDY TUNE", "1st LIVE TOUR - キャンディーチューン号出発！ -", "2024-12-21", "LINE CUBE SHIBUYA", "過去のライブツアー", 10},
		{"SWEET STEADY", "SWEET STEADY 1st LIVE", "2024-08-04", "EX THEATER ROPPONGI", "1stワンマンライブ", 10},
		{"CUTIE STREET", "CUTIE STREET 1st LIVE", "2025-02-02", "国立代々木競技場 第二体育館", "1st単独ライブ", 10},
		{"SixTONES", "VVS", "2023-02-17", "横浜アリーナ", "過去のドーム・アリーナツアー", 10},
		{"なにわ男子", "POPMALL", "2023-07-27", "横浜アリーナ", "過去のアリーナツアー", 10},
		{"King & Prince", "Re:ERA", "2024-10-26", "有明アリーナ", "過去のライブツアー", 10},
		{"Mrs. GREEN APPLE", "DOME LIVE 2025 “BABEL no TOH”", "2025-10-18", "バンテリンドーム ナゴヤ", "ドームライブ", 10},
		{"Mrs. GREEN APPLE", "Mrs. GREEN APPLE ARENA TOUR 2023 “NOAH no HAKOBUNE”", "2023-06-28", "国立代々木競技場 第一体育館", "Phase 2 代表的なアリーナツアー", 11},
		{"Mrs. GREEN APPLE", "Mrs. GREEN APPLE ARENA SHOW “Utopia”", "2022-07-08", "横浜アリーナ", "Phase 2 代表的なアリーナ公演", 12},
		{"Mrs. GREEN APPLE", "Mrs. GREEN APPLE presents 「EDEN no SONO Live at YOKOHAMA ARENA」", "2020-02-20", "横浜アリーナ", "Phase 1 代表的なワンマンライブ", 13},
		{"Mrs. GREEN APPLE", "Attitude Tour", "2019-09-08", "東京国際フォーラム ホールA", "Phase 1 代表的な全国ツアー", 14},
		{"Mrs. GREEN APPLE", "ENSEMBLE TOUR", "2018-09-22", "東京国際フォーラム ホールA", "Phase 1 代表的な全国ツアー", 15},
		{"Mrs. GREEN APPLE", "Mrs. GREEN APPLE presents「ゼンジン未到とイ/ミュータブル〜間奏編〜」", "2024-11-20", "京セラドーム大阪", "過去のドーム公演", 16},
		{"Mrs. GREEN APPLE", "Ringo Jam Tour “SHADOWS”", "2026-06-01", "", "2026年公演", 17},
		{"Mrs. GREEN APPLE", "CEREMONY 2026", "2026-01-01", "", "2026年公演", 18},
		{"M!LK", "M!LK CONCERT TOUR 2025 “M!X”", "2025-05-10", "", "2025年コンサートツアー", 10},
		{"M!LK", "M!LK ARENA TOUR 2026-2027 “シャカリキレボリューション”", "2026-01-01", "", "2026-2027年アリーナツアー", 11},
		{"M!LK", "M!LK ARENA TOUR 2024 “I CAN DRINK!”", "2024-03-31", "横浜アリーナ", "過去のアリーナツアー", 12},
		{"M!LK", "M!LK CONCERT TOUR 2023 “CHECKMATE”", "2023-02-26", "NHK大阪ホール", "過去のコンサートツアー", 13},
		{"M!LK", "M!LK SPRING TOUR 2022 “CIRCUS”", "2022-04-09", "LINE CUBE SHIBUYA", "過去の全国ツアー", 14},
		{"M!LK", "M!LK ARENA TOUR 2022 “THE M!LK”", "2022-01-01", "", "過去のアリーナ公演", 15},
		{"M!LK", "M!LK LIVE 2021 “GIVE YOU ALL”", "2021-01-01", "", "過去のワンマンライブ", 16},
		{"Ado", "Ado SPECIAL LIVE 2024「心臓」", "2024-04-27", "国立競技場", "過去の単独ライブ", 10},
		{"藤井風", "Fujii Kaze Stadium Live “Feelin' Good”", "2024-08-24", "日産スタジアム", "過去のスタジアムライブ", 10},
		{"NiziU", "NiziU Live with U 2024-2025 “AWAKE”", "2024-11-23", "ベルーナドーム", "過去から現在へ続いたライブツアー", 10},
		{"Snow Man", "Snow Man 1st DOME tour 2023 i DO ME", "2023-05-26", "京セラドーム大阪", "過去のドームツアー", 10},
		{"Perfume", "Perfume 9th Tour 2024 “P³”", "2024-12-07", "北海道立総合体育センター", "過去のライブツアー", 10},
		{"TWICE", "TWICE 5TH WORLD TOUR ‘READY TO BE’ in JAPAN", "2023-12-16", "Vantelin Dome Nagoya", "過去のワールドツアー日本公演", 10},
		{"IVE", "IVE THE 1ST WORLD TOUR ‘SHOW WHAT i HAVE’ IN JAPAN", "2024-01-31", "福岡PayPayドーム", "過去のワールドツアー日本公演", 10},
		{"LE SSERAFIM", "LE SSERAFIM FEARLESS TOUR 2023 JAPAN", "2023-08-30", "大阪城ホール", "過去の日本公演", 10},
		{"NiziU", "今後の公演", "", "", "公式サイトで日程発表後に更新", 90},
		{"Snow Man", "今後の公演", "", "", "公式サイトで日程発表後に更新", 90},
		{"TWICE", "今後の公演", "", "", "公式サイトで日程発表後に更新", 90},
		{"IVE", "今後の公演", "", "", "公式サイトで日程発表後に更新", 90},
		{"LE SSERAFIM", "今後の公演", "", "", "公式サイトで日程発表後に更新", 90},
	}
	for _, seed := range liveSeeds {
		_, err := sqlDB.ExecContext(ctx, `
			INSERT INTO oshi_group_lives
				(group_id, title, event_date, venue, description, sort_order)
			SELECT g.id, $2::text, $3::varchar(100), $4::varchar(255), $5::text, $6::int
			FROM oshi_groups g
			WHERE LOWER(g.name) = LOWER($1::text)
			  AND NOT EXISTS (
				SELECT 1 FROM oshi_group_lives l
				WHERE l.group_id = g.id AND LOWER(l.title) = LOWER($2::text)
			  );`,
			seed.group, seed.title, seed.eventDate, seed.venue, seed.description, seed.order,
		)
		if err != nil {
			log.Printf("Unable to seed live %q for %q (skipping item): %v", seed.title, seed.group, err)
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
			protected.GET("/oshipedia/:group_id/suggestions", wikiHandler.GetSuggestions)
			protected.POST("/oshipedia/:group_id/edit-requests", wikiHandler.CreateSuggestion)
			protected.POST("/oshipedia/:group_id/suggestions", wikiHandler.CreateSuggestion)
			protected.POST("/oshipedia/:group_id/suggestions/:suggestion_id/approve", wikiHandler.ApproveSuggestion)
			protected.POST("/oshipedia/:group_id/suggestions/:suggestion_id/reject", wikiHandler.RejectSuggestion)
			protected.POST("/oshipedia/auto-sync", wikiHandler.AutoSync)
			protected.POST("/oshipedia/import-manifest", handler.AdminKeyMiddleware(), wikiHandler.ImportManifest)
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
