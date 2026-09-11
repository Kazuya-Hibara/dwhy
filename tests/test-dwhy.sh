#!/bin/bash
# test-dwhy.sh — regression fixtures for `dwhy check` (the validator must actually
# reject the bad fixtures, not merely accept the good ones).
set -u
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export DWHY_DIR="$T"
# Point at the packaged CLI (repo root, one level up from tests/).
DWHY="$(cd "$(dirname "$0")/.." && pwd)/dwhy"
fail=0

mk() { # $1=fname $2=id $3=status $4=extra-fm
  cat > "$T/$1" <<EOF
---
title: "fixture $2"
type: decision
summary: "test record"
status: $3
created: 2026-08-27
updated: 2026-08-27
id: $2
category: tech
scope: global
decided_by: user
source: manual
source_ref: "legacy:$1"
$4
---

# fixture

## 決定
x

## 結果
- (pending)
EOF
}

# --- good corpus: 2 records + supersede chain ---
mk a.md dw-20260827-aaaaaa superseded "superseded_by: [dw-20260827-bbbbbb]"
mk b.md dw-20260827-bbbbbb active "supersedes: [dw-20260827-aaaaaa]"
"$DWHY" reseal dw-20260827-aaaaaa >/dev/null && "$DWHY" reseal dw-20260827-bbbbbb >/dev/null
if "$DWHY" check >/dev/null 2>&1; then echo "PASS good corpus"; else echo "FAIL good corpus should pass"; fail=1; fi
"$DWHY" index >/dev/null && "$DWHY" check >/dev/null 2>&1 || { echo "FAIL index+check"; fail=1; }

# --- bad 1: dangling supersedes target (K4) ---
mk c.md dw-20260827-cccccc active "supersedes: [dw-19990101-zzzzzz]"
"$DWHY" reseal dw-20260827-cccccc >/dev/null
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL K4 dangling ref not caught"; fail=1; else echo "PASS K4 dangling ref"; fi
rm "$T/c.md"

# --- bad 2: 語彙違反 (K3) ---
mk d.md dw-20260827-dddddd decided ""
"$DWHY" reseal dw-20260827-dddddd >/dev/null 2>&1
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL K3 vocab not caught"; fail=1; else echo "PASS K3 vocab"; fi
rm "$T/d.md"

# --- bad 3a: seal 破封 (core 本文改竄 — 結果 より前を書き換え) ---
sed -i '' 's/^x$/tampered/' "$T/b.md" 2>/dev/null || sed -i 's/^x$/tampered/' "$T/b.md"
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL seal tamper not caught"; fail=1; else echo "PASS seal tamper (core rewrite)"; fi
sed -i '' 's/^tampered$/x/' "$T/b.md" 2>/dev/null || sed -i 's/^tampered$/x/' "$T/b.md"

# --- bad 3b: 結果 以降への section 挿入 (seal 対象外領域への攻撃) ---
printf '\n## 決定\ninjected\n' >> "$T/b.md"
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL post-結果 section injection not caught"; fail=1; else echo "PASS post-結果 injection"; fi
python3 - "$T/b.md" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
open(p, "w").write(s.replace("\n\n## 決定\ninjected\n", ""))
PYEOF
"$DWHY" reseal dw-20260827-bbbbbb >/dev/null

# --- 結果 append は seal を破らない (immutable 例外) ---
printf -- '- 2026-09-01: outcome note\n' >> "$T/b.md"
if "$DWHY" check >/dev/null 2>&1; then echo "PASS outcome append allowed"; else echo "FAIL outcome append broke seal"; fail=1; fi

# --- INDEX 手編集 (K7) — index 再生成で corpus_hash 不一致を作る ---
"$DWHY" index >/dev/null
sed -i '' 's/corpus_hash: [a-f0-9]*/corpus_hash: 0000000000000000/' "$T/INDEX.md" 2>/dev/null || sed -i 's/corpus_hash: [a-f0-9]*/corpus_hash: 0000000000000000/' "$T/INDEX.md"
if "$DWHY" check 2>/dev/null | grep -q "K1"; then echo "PASS K1/K7 stale-or-tamper detected"; else echo "FAIL INDEX tamper not detected"; fail=1; fi
"$DWHY" index >/dev/null

# ===== derived layer + numeric-answer resolution + DECIDE sentinel =====

# --- bad: derived edge の宛先不在 (K4b) ---
mk e.md dw-20260827-eeeeee active "derived:
  edges:
    caused_by: [dw-19990101-nothere]"
"$DWHY" reseal dw-20260827-eeeeee >/dev/null
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL derived dangling edge not caught"; fail=1; else echo "PASS derived edge K4b"; fi
rm "$T/e.md"

# --- bad: derived edge 型が許可語彙外 (K3) ---
mk f.md dw-20260827-ffffff active "derived:
  edges:
    causes: [dw-20260827-bbbbbb]"
"$DWHY" reseal dw-20260827-ffffff >/dev/null
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL derived edge vocab not caught"; fail=1; else echo "PASS derived edge vocab"; fi
rm "$T/f.md"

# --- good: namespace 付き target (mem:/bd:) は存在検証を素通し ---
mk g.md dw-20260827-gggggg active "derived:
  edges:
    cites: [\"mem:feedback_x\", \"bd:issue-0000\"]"
"$DWHY" reseal dw-20260827-gggggg >/dev/null
if "$DWHY" check >/dev/null 2>&1; then echo "PASS namespaced edge target"; else echo "FAIL namespaced target rejected"; fail=1; fi
rm "$T/g.md"

# --- bad: derived が dict でない → crash せず K3 ERROR ---
mk h.md dw-20260827-hhhhhh active "derived: not-a-dict"
"$DWHY" reseal dw-20260827-hhhhhh >/dev/null 2>&1
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL derived non-dict not caught"; fail=1; else echo "PASS derived non-dict K3"; fi
"$DWHY" check 2>/dev/null | grep -q "Traceback" && { echo "FAIL derived non-dict crashed"; fail=1; }
rm "$T/h.md"

# --- bad: `## 結果` 欠落 → ERROR ---
cat > "$T/i.md" <<'NORESULT'
---
title: "no result fixture"
type: decision
summary: "test"
status: active
created: 2026-08-27
id: dw-20260827-iiiiii
category: tech
scope: global
source: manual
source_ref: "legacy:i.md"
---

# fixture

## 決定
x
NORESULT
"$DWHY" reseal dw-20260827-iiiiii >/dev/null 2>&1
if "$DWHY" check >/dev/null 2>&1; then echo "FAIL missing 結果 not caught"; fail=1; else echo "PASS missing 結果 ERROR"; fi
rm "$T/i.md"

# --- good: `## 補注 (derived)` は 結果 の後に 1 個だけ許可 ---
printf '\n## 補注 (derived)\nAI 注釈テスト (再生成可能層)\n' >> "$T/b.md"
if "$DWHY" check >/dev/null 2>&1; then echo "PASS 補注 derived allowed"; else echo "FAIL 補注 derived rejected"; fail=1; fi

# --- good: derived.title が INDEX で優先表示 ---
python3 - "$T/a.md" <<'PYEOF'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("source: manual", "source: manual\nderived:\n  title: DERIVED-TITLE-VISIBLE")
open(p, "w").write(s)
PYEOF
"$DWHY" index >/dev/null
grep -q "DERIVED-TITLE-VISIBLE" "$T/INDEX.md" && echo "PASS derived title in INDEX" || { echo "FAIL derived title not in INDEX"; fail=1; }

# --- E2E: 数字回答→option解決 + scope 導出 + DECIDE capture (sweep --transcript) ---
TR="$T/transcript.jsonl"
python3 - "$TR" <<'PYEOF'
import json, sys
q = "テスト用の質問文です。" * 10  # promote floor (>=80字) を満たす
lines = [
 {"type": "user", "message": {"content": [{"type": "text", "text": "これはテスト用の user 発話です。判断の文脈になります。"}]}},
 {"type": "assistant", "timestamp": "2026-09-01T00:00:00Z", "sessionId": "testsessaaaabbbb",
  "cwd": "/home/dev/projects/demo-app",
  "message": {"content": [{"type": "tool_use", "id": "toolu_vtest1", "name": "AskUserQuestion",
    "input": {"questions": [{"question": q, "header": "数字解決", "multiSelect": False,
      "options": [{"label": "A案を採用する", "description": "説明テキストが十二字以上ある"},
                  {"label": "B案を採用する", "description": "説明テキストが十二字以上ある"}]}]}}]}},
 {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "toolu_vtest1"}]},
  "toolUseResult": {"questions": [], "answers": {q: "1 これでいこう"}}},
 {"type": "assistant", "timestamp": "2026-09-01T00:01:00Z", "sessionId": "testsessaaaabbbb",
  "cwd": "/home/dev/projects/demo-app",
  "message": {"content": [{"type": "text", "text": "了解。\nDECIDE: テスト用の会話内裁定サンプル十六字以上 | 理由テスト"}]}},
 {"type": "assistant", "timestamp": "2026-09-01T00:02:00Z", "sessionId": "testsessaaaabbbb",
  "cwd": "/home/dev/projects/demo-app",
  "message": {"content": [{"type": "text",
    "text": "例示:\n```\nDECIDE: これは書式例で実際の裁定ではありません十六字超 | sample\n```\nDECIDE: これはパイプ無しの説明文で十六文字を超えています"}]}},
]
with open(sys.argv[1], "w") as f:
    for l in lines:
        f.write(json.dumps(l, ensure_ascii=False) + "\n")
PYEOF
"$DWHY" sweep --transcript "$TR" >/dev/null 2>&1
AUQ_REC=$(ls "$T" | grep -- "-auq-" | head -1)
DEC_REC=$(ls "$T" | grep -- "-decide-" | head -1)
if [ -n "$AUQ_REC" ] && grep -q "A案を採用する" "$T/$AUQ_REC" && grep -q "逐語回答" "$T/$AUQ_REC" && grep -q "scope: demo-app" "$T/$AUQ_REC"; then
  echo "PASS 数字回答解決+scope"
else echo "FAIL 数字回答解決 E2E"; fail=1; fi
if [ -n "$DEC_REC" ] && grep -q "source: decide" "$T/$DEC_REC" && grep -q "会話内裁定サンプル" "$T/$DEC_REC"; then
  echo "PASS DECIDE capture"
else echo "FAIL DECIDE capture"; fail=1; fi
# fence 内の例示 + pipe なし散文は capture されない → decide record はちょうど 1 件
DEC_N=$(ls "$T" | grep -c -- "-decide-")
if [ "$DEC_N" = "1" ]; then echo "PASS DECIDE fence/pipe guard"; else echo "FAIL DECIDE false-capture ($DEC_N 件)"; fail=1; fi

exit $fail
