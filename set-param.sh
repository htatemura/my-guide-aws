#!/usr/bin/env bash
# samconfig.toml のパラメーターを1つだけ書き換える(ほかの値はそのまま)
#   ./set-param.sh TurnstileSecret        値は画面に表示せずに入力
#   ./set-param.sh BudgetLimitUsd 10      値を引数で渡す
# 変更後は ./deploy.sh で反映する
set -euo pipefail
cd "$(dirname "$0")"

KEY="${1:-}"
[[ -n "$KEY" ]] || { echo "使い方: ./set-param.sh <パラメーター名> [値]"; exit 1; }
[[ -f samconfig.toml ]] || { echo "samconfig.toml がありません。先に sam deploy --guided を実行してください。"; exit 1; }

if [[ $# -ge 2 ]]; then
  VALUE="$2"
else
  read -rs -p "$KEY の値: " VALUE; echo
fi
[[ -n "$VALUE" ]] || { echo "値が空です。中止しました。"; exit 1; }

KEY="$KEY" VALUE="$VALUE" python3 - <<'PY'
import os, re, shlex, tomllib

key, value = os.environ["KEY"], os.environ["VALUE"]
path = "samconfig.toml"
text = open(path, encoding="utf-8").read()
data = tomllib.loads(text)

# parameter_overrides が書かれている場所を探す(環境名やコマンド名はSAMのバージョンで異なる)
found = None
for env, cmds in data.items():
    if not isinstance(cmds, dict):
        continue
    for cmd, sections in cmds.items():
        params = sections.get("parameters", {}) if isinstance(sections, dict) else {}
        if "parameter_overrides" in params:
            found = params["parameter_overrides"]
            break
    if found is not None:
        break
if found is None:
    raise SystemExit("samconfig.toml に parameter_overrides が見つかりません。")

# 文字列形式 "A=\"x\" B=\"y\"" と配列形式 ["A=x", "B=y"] の両方に対応
items = shlex.split(found) if isinstance(found, str) else list(found)
pairs = []
for it in items:
    k, _, v = it.partition("=")
    pairs.append([k, v])
if any(k == key for k, _ in pairs):
    for p in pairs:
        if p[0] == key:
            p[1] = value
else:
    pairs.append([key, value])

def toml_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

joined = " ".join(f'{k}="{v}"' for k, v in pairs)
new_line = "parameter_overrides = " + toml_str(joined)

# 元の parameter_overrides の行(配列で複数行の場合も)を置き換える
pat = re.compile(r'^parameter_overrides\s*=\s*(\[.*?\]|"(?:[^"\\]|\\.)*"|\'[^\']*\')\s*$', re.M | re.S)
new_text, n = pat.subn(lambda m: new_line, text, count=1)
if n != 1:
    raise SystemExit("parameter_overrides の行を書き換えられませんでした。")

# 書き換えた結果が正しく読めるか確認してから保存
check = tomllib.loads(new_text)
open(path, "w", encoding="utf-8").write(new_text)
masked = " ".join(f"{k}=***" if k in ("AdminToken", "OriginSecret", "TurnstileSecret") else f"{k}={v}" for k, v in pairs)
print(f"{key} を設定しました。")
print("現在の設定:", masked)
PY
