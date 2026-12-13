# OshiMap（推しマップ）

推し活管理・聖地巡礼マップ・Wikipedia風百科事典「Oshipedia」をひとつに統合したフルスタックWebアプリケーション。

- Production URL: https://starwars-k.github.io/OshiMap/

## Tech Stack & Architecture

- **Frontend**: Flutter Web (Dart)、GitHub Actions の `Deploy OshiMap Frontend to GitHub Pages` ワークフロー経由で GitHub Pages にデプロイ
- **Map & Open Data**:
  - OpenStreetMap Standard Tiles（`tile.openstreetmap.org`）
  - OpenStreetMap Overpass API（鉄道駅・主要建物・ランドマーク）
  - OpenStreetMap Nominatim（場所検索・逆ジオコーディング）
- **Backend**: Render で稼働する Go REST API
- **Database**: Neon PostgreSQL
  - `users`
  - `oshi_groups`
  - `oshi_members`
  - `user_oshis`
  - `official_spots`
  - `map_pins`
  - `pin_photos`
  - `pin_likes`
  - `oshi_todos`
  - `oshi_expenses`
  - `wiki_pages`
  - `wiki_revisions`
  - `app_settings`

```text
Flutter Web
    |
    | REST API
    v
Go REST API（Render）
    |
    v
Neon PostgreSQL

Flutter Web
    |
    +--> OpenStreetMap Standard Tiles
    +--> Overpass API
    +--> Nominatim
```

## Repository Structure

```text
OshiMap/
├── OshiMap_frontend/
│   └── lib/
│       ├── main.dart
│       ├── globe_map_widget.dart
│       ├── oshipedia_screen.dart
│       └── api_client.dart
├── OshiMap_backend/
│   ├── main.go
│   └── internal/
│       └── handler/
└── .github/
    └── workflows/
```

- `OshiMap_frontend/`: Flutter Web アプリケーション（`lib/main.dart`、`lib/globe_map_widget.dart`、`lib/oshipedia_screen.dart`、`lib/api_client.dart`）
- `OshiMap_backend/`: Go API サーバー、認証、スキーママイグレーション、各ドメインハンドラ（`main.go`、`internal/handler/`）
- `.github/workflows/`: GitHub Pages 自動ビルド＆デプロイ定義

## Key Features

### 推し活（Activity）

- タイムライン（推し活タブを開いた時のデフォルトメイン画面）
- 推しごとリスト（タスク管理）
- 出費管理（登録済み推しグループ別フィルタリング対応）
- 対抗チャート（グループ別ランキング）

### 推しマップ（OshiMap）

- 公式聖地スポット＆ユーザー投稿ピンの表示・詳細閲覧
- スポット写真投稿の公開範囲選択
  - `全体へ共有`（`PUBLIC`）
  - `自身のみ`（`PRIVATE`）
- 1本指パン移動、ズーム上下限設定、高速ズームイン／アウト
- OpenStreetMap 詳細タイルによる建物輪郭表示
- Overpass API による鉄道駅・主要施設ラベル表示
- 現在地マーカー（人型アイコン）＆「現在地」ボタン
- 自宅エリアマーカー（自宅アイコン）
- タップ時の即時場所情報シート表示
- フィルタ選択（`i` 説明アイコン＋横スクロールチップ）
- タブ移動時の検索の自動リセット

### Oshipedia（旧 推しWiki → 推しpedia）

- 左上ヘッダーのアクティブ推しグループと連動
- 未登録時は「推しを選ぼう」から設定画面へ誘導
- Wikipedia風統合百科事典レイアウト
  - タイトル
  - リード文
  - Infobox 基本情報テーブル
  - 番号付き目次
  - メンバー一覧テーブル
  - 聖地スポットテーブル
  - `[編集]` リンク付きセクション
- Markdown テーブル描画
- モバイル表示最適化

### 設定 & UX 最適化

- プロフィールカード統合
  - Username
  - Email
  - 登録住所付き自宅エリア設定
  - 保有ポイント
  - 「ポイント交換」による推し枠拡張
- フルスクリーン自宅エリア選択マップ
  - 住所・駅名・地名検索
  - 現在地ボタン
  - 緯度経度数値の非表示化
- マイ推し一覧
  - 追加・編集・削除
  - 左上グループ名からの表示切替
- 壁紙変更
- ユーザーネーム変更
- パスワード変更
- ログアウト
- アカウント削除（`DELETE /api/v1/auth/me`）
- 処理時間計測およびコールドスタート予測に基づくスマートロード画面表示

## Development Process & Iteration History

### Phase 1: コア基盤・認証・DBスキーマ構築

- Go + Neon PostgreSQL バックエンドの構築
- Flutter Web フロントエンドの構築
- JWT 認証の実装
- 基本タブ構成の整備
- GitHub Pages / Render デプロイ基盤の構築

### Phase 2: 推し活管理・設定画面・推しグループ連動の整備

- 左上グループ切替の実装
- 0件時の「推しを選ぼう」導線の追加
- 設定画面のレイアウト再構成
- ネスト解消
- プロフィールカード統合
- マイ推しの追加・編集機能整備
- アカウント削除導線の整備
- 推し活タブ順序の最適化
- タイムラインをメイン画面へ変更

### Phase 3: 推しマップの操作性・プライバシー・情報密度の強化

- 1本指パン移動の修復
- ズーム上下限の設定
- 高速ズームイン／アウトの実装
- マップタップ時の即時場所情報シート表示
- スポット投稿の公開範囲実装
- `全体へ共有`（`PUBLIC`）と `自身のみ`（`PRIVATE`）の切替
- OpenStreetMap 詳細タイルの導入
- Overpass API による鉄道駅・主要施設表示
- 建物輪郭の表示強化
- 人型現在地アイコンの導入
- 「現在地」ボタンの実装
- 自宅アイコンの導入
- フルスクリーン自宅マップ検索の実装

### Phase 4: Oshipedia の Wikipedia 化と全体 UX 洗練

- 推しWikiから Oshipedia への刷新
- Wikipedia風レイアウトの導入
- Infobox 基本情報テーブルの実装
- 番号付き目次の実装
- メンバー一覧テーブル・聖地スポットテーブルの整備
- `[編集]` リンク付きセクションの整備
- Markdown テーブル描画の実装
- スマートフォン画面での文字被り解消
- 緯度経度数値の非表示化
- 処理時間計測に基づくロード画面の改善
- コールドスタート予測型ロード画面の実装
