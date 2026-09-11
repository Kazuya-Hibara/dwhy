# dwhy

プロジェクトの「なぜその判断をしたか」を、後から検索できる形で残すための小さな CLI ツールです。
1 つの判断を 1 つの Markdown ファイル（YAML frontmatter 付き）として書き、`dwhy` がその集まりを
検索・検証・改竄検知できる記録集として扱います。

[English README is here](README.md)

## なぜ判断を記録するのか

コードは「何をしているか」は語りますが、「なぜそうしたか」「なぜ有力そうな別案を捨てたか」
「その判断が今も有効か」まではほとんど残しません。その文脈は各人の頭の中やチャットのログ、
誰も検索しないコミットメッセージに散っていきます。半年も経てば理由は失われ、同じ議論をまた
繰り返すことになります。

判断ログがこの問題を解くのは、それが「書きやすく・探しやすく・こっそり壊れない」ときだけです。
`dwhy` はこの 3 点を狙っています。

- **書きやすい**: 1 判断 = 1 Markdown ファイル。データベースもサーバも Web アプリも要りません。
- **探しやすい**: `dwhy why "<語>"` で、その語を含む記録をすべて拾い、後にどの判断で置き換えられたかまで表示します。
- **壊れにくい**: 各記録はハッシュで封印されるため、過去の判断の「封印された論拠」を編集すると、次の `dwhy check` で検知されます。

## インストール

`dwhy` は Python 3 の単一ファイルです。依存は `pyyaml` だけです。

```bash
pip install pyyaml

# PATH に置く（または ./dwhy として直接実行）
chmod +x dwhy
cp dwhy /usr/local/bin/dwhy   # PATH の通った場所へ
```

記録の既定の保存先は `~/.dwhy/decisions` です。`DWHY_DIR` 環境変数で任意のディレクトリを
指定できます。

```bash
export DWHY_DIR="$HOME/my-project/decisions"
```

## クイックスタート

このリポジトリには `examples/decisions` に完成済みのサンプルが同梱されています。自分で書き始める
前に、ツールの動きを確認できます。

```bash
export DWHY_DIR="$PWD/examples/decisions"

./dwhy check              # corpus を検証
./dwhy why sqlite         # 判断を検索
./dwhy status dw-20260115-a1b2c3
```

自分のログを始めるには、`DWHY_DIR` を空のディレクトリに向けて判断ファイルを 1 つ書きます。
記録は、YAML frontmatter と本文からなる Markdown ファイルです。

```markdown
---
title: トランクベース開発に切り替える
type: decision
summary: 長命ブランチをやめ、フラグ越しに小さな変更を main へ統合する。
status: active
created: 2026-02-01
id: dw-20260201-branch1
category: process
scope: my-project
source: manual
source_ref: "manual:trunk-based"
---

# トランクベース開発に切り替える

## 決定
全員がフィーチャーフラグの裏で毎日 `main` へ統合する。

## 文脈
長命ブランチが痛いマージと古びたレビューを生み続けていた。

## 結果
- (pending)
```

書いたら、封印し、索引を作り直し、検索します。

```bash
./dwhy reseal dw-20260201-branch1   # 改竄検知ハッシュを記録
./dwhy index                        # INDEX.md を再生成
./dwhy check                        # OK と表示されれば成功
./dwhy why branch
```

`## 結果` 見出しは必須です。ここが「封印される範囲の終わり」を示すため、封印を壊さずに後から
結果を追記できます。詳しくは下の [封印: 改竄が見える記録](#封印-改竄が見える記録) を参照してください。

## コマンド一覧

| コマンド | 役割 |
|---|---|
| `dwhy check` | corpus 全体を検証する。必須 frontmatter、許可語彙、参照整合、supersede の対称性と非循環、封印、索引の鮮度。エラーがあれば非ゼロで終了。 |
| `dwhy index` | 記録から `INDEX.md` を再計算する。検証エラーがある間は実行しない。 |
| `dwhy why <語...>` | 全記録を全文検索する（記録は指定した語をすべて含む必要がある）。一致した記録と、その後継チェーンを表示する。ヒット無しはログに残す。 |
| `dwhy status <id>` | 1 つの記録の supersede チェーンを末端までたどり、現在の status を表示する。 |
| `dwhy reseal <id>` | 記録の封印ハッシュを計算して保存する。記録を書いた後や、封印範囲を意図的に編集した後に実行する。 |
| `dwhy supersede <old> <new>` | `<old>` を `<new>` で置き換え済みにし、逆リンクを張り、両者を再封印・再索引する。 |
| `dwhy sweep [--dry-run] [--all] [--transcript PATH]` | 任意の Claude Code 連携。transcript から判断を取り込む。[下記](#任意の-claude-code-連携)を参照。 |
| `dwhy audit [--days N]` | 任意の Claude Code 連携。直近 N 日で、取り込めたはずの判断のうち実際に取り込めた割合を報告する。 |
| `dwhy demote <id>` | 誤って昇格させた記録を削除し、次の sweep で復活しないよう出所を tombstone する。 |
| `dwhy doctor` | 保存先ディレクトリの存在を確認し、任意の Claude Code フックの状態を報告する。 |

## 設計

### 正本は Markdown

すべての判断は素の Markdown ファイルで、`dwhy` が無くても読み・編集・diff・grep できます。
データベースも隠れた状態も無いので、ディスク上の見た目と実体がずれることがありません。
frontmatter が構造化フィールドを、本文が論拠を担います。

必須の frontmatter は `id`, `title`, `type`, `summary`, `status`, `created`, `category`,
`scope`, `source`, `source_ref` です。次の 3 つは `dwhy check` が固定語彙で検証します。

| フィールド | 許可値 |
|---|---|
| `status` | `active`, `superseded`, `reverted`, `draft` |
| `category` | `direction`, `tech`, `process`, `scope`, `policy`, `people` |
| `source` | `auq`, `manual`, `retro`, `trailer`, `bd`, `decide` |

### 索引は派生物であって正本ではない

`INDEX.md` は全判断の一覧表で、`dwhy index` のたびにゼロから作り直されます。記録から再計算
できない値を一切持たないため、「正本として保持され、しかも間違っている」状態になり得ません。
唯一の失敗様態は staleness（記録を変えたのに再生成していない）で、これは索引ヘッダに埋め込んだ
corpus ハッシュで検知します。記録を変えて索引を作り直していないと `dwhy check` が指摘し、
`dwhy index` が直します。`INDEX.md` は手編集しないでください。

### 封印: 改竄が見える記録

`dwhy reseal <id>` を実行すると、記録の中核（主要な frontmatter と、`## 結果` 見出しまでの本文）
に対するハッシュを計算し、`_meta/seal.json` に保存します。`dwhy check` のたびにハッシュを再計算
して照合します。過去の判断の封印された論拠が封印後に書き換えられていれば、検証は失敗します。

`## 結果` 以降は意図的に封印の外に置いています。判断が実際に転がった後の顛末を、「何をなぜ
決めたか」の記録を乱さずに追記するための場所です。`## 結果` の後に置けるもう 1 つの見出しは、
再生成可能な注釈のための `## 補注 (derived)` ブロック 1 つだけです。`dwhy check` は結果より後に
置かれた他の見出しを拒否し、`## 結果` 見出しがそもそも無い記録も拒否します。

狙いは控えめですが有用です。封印は本気の編集者を止めはしませんが、記録済みの判断への事後変更を
「こっそり」ではなく「見える」ものにします。

### supersede チェーン

判断は置き換わります。古い記録を削除・書き換えするのではなく、新しい記録を紐づけます。

```bash
dwhy supersede dw-20260101-oldrec dw-20260601-newrec
```

これで古い記録は `superseded` になり、両側に `supersedes`/`superseded_by` のリンクが張られ、
再封印・再索引されます。`dwhy check` はリンクが対称であること、チェーンが循環しないことを
検証します。`dwhy why` と `dwhy status` はチェーンをたどるので、古い話題を検索しても常に「今
有効な判断」へ行き着きます。

## 任意の Claude Code 連携

[Claude Code](https://claude.com/claude-code) を使っているなら、`dwhy sweep` がセッションの
transcript から判断を直接取り込み、ログが自動で埋まります。2 種類のイベントを読みます。

- **AskUserQuestion の回答**: 実のある選択肢を伴う十分な質問に回答があったとき、その質問と
  選ばれた選択肢が判断記録になります。
- **`DECIDE:` 行**: アシスタントの `DECIDE: <結論> | <理由>` 形式の行を、会話内で下した判断として
  取り込みます。

十分な文脈を持たないものは昇格せずログに書かれ、`dwhy audit` が「発火した数」と「取り込めた数」の
差を報告します。

sweep は既定で `~/.claude/projects` を探します。基準ディレクトリは `DWHY_TRANSCRIPTS_DIR` で
上書きできます。

```bash
export DWHY_TRANSCRIPTS_DIR="$HOME/.claude/projects"
dwhy sweep --dry-run     # 取り込まれる内容をプレビュー
dwhy sweep               # 前回以降の新しい判断を取り込む
dwhy sweep --all         # watermark を無視して全 transcript を再走査
```

この連携は完全に任意です。`dwhy` の中核（記録の作成・索引・検索・封印・supersede）は、Claude Code
の設定が一切無くても動きます。

## テスト

```bash
bash tests/test-dwhy.sh
```

このスイートは一時ディレクトリに良い/悪い fixture を書き出し、`dwhy check` が正しい corpus を
受け入れ、各種の破損（宙ぶらりんの参照、語彙違反、封印破り、封印境界より後への見出し挿入、
古い索引、壊れた derived エッジ）を拒否することを確認します。合成 transcript に対して sweep の
端から端までも走らせます。

## ライセンス

MIT。[LICENSE](LICENSE) を参照してください。
