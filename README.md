# OshiMap（推し活マップ＆サポートWebアプリ）

OshiMap は、M!LK と EBiDAN のサポーター向けに開発されたフルスタック推し活（Oshi-katsu）マップ＆サポート Web アプリです。聖地やライブ会場を位置情報付き写真ピンとして記録・共有でき、公式スポットや Wiki スポットの確認、応援日数カウンター、推し活 To-Do、グッズ・遠征費の集計、グループ別サポーターランキングなどを一元管理します。

## Production Links

- Frontend（GitHub Pages）: https://starwars-k.github.io/OshiMap/
- Backend API（Render）
  - Base URL: https://oshimap-backend.onrender.com
  - Health check: `GET /health`
  - API Base: `/api/v1`
- Owner Dashboard（Multi-App Admin）: https://starwars-k.github.io/Owner/
  - `ScheduleCalendar` | `OshiMap` スイッチャーから利用可能

## 主な機能

- **推し活マップ＆写真付きピン投稿**: 聖地・ライブ会場・コラボカフェ等の位置情報と写真を投稿・閲覧し、いいねできます。画像のアップロード・配信には Cloudinary を利用します。
- **公式・Wiki スポット表示**: ライブ会場（`LIVE_VENUE`）やコラボカフェ（`COLLAB_CAFE`）をはじめ、公式スポットをマップ上で確認できます。
- **推し設定＆応援日数カウンター**: 推しグループ・推しメンバーを登録し、テーマカラーやメンバーカラーを設定できます。応援開始日からの継続日数を自動集計します。
- **推し活 To-Do リスト**: チケット申込期限、イベント予定、遠征準備などをタスクとして管理できます。
- **グッズ・遠征費トラッカー**: グッズ購入費や遠征費をカテゴリ別に記録し、費用を集計できます。
- **グループ対抗ランキング**: グループ別のサポーター数や活動状況をチャートで確認できます。Owner 画面からチャート表示と人数表示の ON/OFF を切り替え可能です。
- **Oshipedia（コミュニティ共同編集 推しWiki）**: 聖地・ライブ会場、グループ・メンバー、推し活用語の情報をコミュニティで検索・共同編集できます。
- **Owner ダッシュボード統合管理**: `Owner` アプリのログインセッション（`Authorization: Bearer` トークン）を自動検証し、統計確認、グループ／メンバー追加、公式スポット管理、表示設定の変更を実行できます。

## システム構成・技術スタック

```mermaid
flowchart LR
    UserBrowser["User Browser / PWA"]
    OshiMapFrontend["GitHub Pages<br/>OshiMap_frontend: Flutter Web"]
    OshiMapBackend["Render<br/>OshiMap_backend: Go / Gin / Docker"]
    Neon[("Neon PostgreSQL<br/>neondb")]
    Cloudinary["Cloudinary"]
    OwnerBrowser["Owner Browser"]
    OwnerDashboard["GitHub Pages<br/>Owner Dashboard"]
    OwnerVerify["ScheduleCalendar backend<br/>Upstream Owner Token Verification"]

    UserBrowser --> OshiMapFrontend
    OshiMapFrontend --> OshiMapBackend
    OshiMapBackend --> Neon
    OshiMapBackend --> Cloudinary

    OwnerBrowser --> OwnerDashboard
    OwnerDashboard --> OshiMapBackend
    OshiMapBackend -->|"GET /api/v1/admin/*"| OwnerVerify
```

| レイヤー | 技術 |
|---|---|
| Frontend | Dart / Flutter Web |
| Backend | Go / Gin |
| Container | Docker |
| Database | Neon PostgreSQL |
| Media Storage | Cloudinary |
| Hosting & CI/CD | GitHub Pages + GitHub Actions / Render Free Tier |

### インフラ・コスト最適化設計（Zero-Cost Architecture）

- Render のワークスペース無料枠（月 750 時間）内で常時稼働サービス（`Calendar_backend`）と同居するため、`OshiMap_backend` は死活監視（ping）を外し、15 分間無通信で自動スリープするオンデマンド稼働を採用します。
- `Build Filters` に `OshiMap_backend/**` を設定し、フロントエンド更新時の不要な Docker ビルドを防止します。
- 管理 API 認証（`AdminMiddleware`）は `X-Admin-Key` に加え、`Owner` ログイン時の `Bearer` トークンを検証します。検証結果は 15 分間メモリキャッシュし、フロントエンドへの秘密キー埋め込みを排除します。

### データベース設計（Neon PostgreSQL 主要テーブル）

- `users`
- `user_oshis`
- `oshi_groups`
- `oshi_members`
- `official_spots`
- `map_pins`
- `pin_photos`
- `pin_likes`
- `oshi_todos`
- `oshi_expenses`
- `app_settings`
- `wiki_pages`
- `wiki_revisions`

## ディレクトリ構成

```text
OshiMap/
├── OshiMap_frontend/
├── OshiMap_backend/
│   ├── main.go
│   ├── Dockerfile
│   └── internal/
│       └── middleware/
│           └── auth.go
├── .github/
│   └── workflows/
│       └── deploy-frontend.yml
└── README.md
```

## 環境変数・セットアップ・デプロイ

### Backend Environment Variables

| 変数名 | 用途 |
|---|---|
| `DATABASE_URL` | Neon PostgreSQL への接続文字列 |
| `JWT_SECRET` | ユーザー認証 JWT の署名用シークレット |
| `CLOUDINARY_CLOUD_NAME` | Cloudinary Cloud Name |
| `CLOUDINARY_API_KEY` | Cloudinary API Key |
| `CLOUDINARY_API_SECRET` | Cloudinary API Secret |
| `ADMIN_API_KEY` | 管理 API 用の `X-Admin-Key` |
| `OWNER_VERIFY_URL` | Owner トークン検証 API。省略時は `https://calendar-backend-qhny.onrender.com/api/owner/user-growth` |

### GitHub Actions Variable

| 変数名 | 値 |
|---|---|
| `API_BASE_URL` | `https://oshimap-backend.onrender.com/api/v1` |

### Local Development

Backend:

```bash
cd OshiMap_backend
go run main.go
```

Frontend:

```bash
cd OshiMap_frontend
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8080/api/v1
```
