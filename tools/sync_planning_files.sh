#!/usr/bin/env bash
# 把当前分支 HEAD 中的规划文件同步到 origin 上的所有其他分支。
# 不切换分支、不改动工作区：用临时 index 在每个分支的 origin 版本上生成一个提交并推送。
#
# 用法：先在当前分支提交规划文件，然后运行
#   bash tools/sync_planning_files.sh "<提交说明>"
set -euo pipefail

MSG="${1:?用法: bash tools/sync_planning_files.sh \"<提交说明>\"}"
FILES=(CLAUDE.md task_plan.md findings.md progress.md tools/sync_planning_files.sh)
REMOTE=origin

cd "$(git rev-parse --show-toplevel)"
CUR="$(git symbolic-ref --short HEAD)"

for f in "${FILES[@]}"; do
  git cat-file -e "HEAD:$f" 2>/dev/null || { echo "错误: HEAD 中没有 $f，请先提交" >&2; exit 1; }
done

# 先把当前分支推上去
git push "$REMOTE" "HEAD:refs/heads/$CUR"
git fetch "$REMOTE" --prune -q

TMP_INDEX="$(mktemp)"
trap 'rm -f "$TMP_INDEX"' EXIT

synced=(); skipped=(); unchanged=()
for ref in $(git for-each-ref --format='%(refname:strip=3)' "refs/remotes/$REMOTE/"); do
  b="$ref"
  [[ "$b" == "HEAD" || "$b" == "$CUR" ]] && continue
  base="$(git rev-parse "refs/remotes/$REMOTE/$b")"

  # 本地分支存在但和 origin 不一致时跳过，避免覆盖未推送的提交
  if git show-ref --verify -q "refs/heads/$b"; then
    lb="$(git rev-parse "refs/heads/$b")"
    if [[ "$lb" != "$base" ]]; then
      skipped+=("$b(本地与 $REMOTE 不一致)"); continue
    fi
  fi

  GIT_INDEX_FILE="$TMP_INDEX" git read-tree "$base"
  for f in "${FILES[@]}"; do
    mode="$(git ls-tree HEAD -- "$f" | awk '{print $1}')"
    blob="$(git rev-parse "HEAD:$f")"
    GIT_INDEX_FILE="$TMP_INDEX" git update-index --add --cacheinfo "$mode,$blob,$f"
  done
  tree="$(GIT_INDEX_FILE="$TMP_INDEX" git write-tree)"
  if [[ "$tree" == "$(git rev-parse "$base^{tree}")" ]]; then
    unchanged+=("$b"); continue
  fi

  commit="$(git commit-tree "$tree" -p "$base" -m "$MSG")"
  if git push -q "$REMOTE" "$commit:refs/heads/$b"; then
    if git show-ref --verify -q "refs/heads/$b"; then
      git update-ref "refs/heads/$b" "$commit" "$base"
    fi
    synced+=("$b")
  else
    skipped+=("$b(push 失败)")
  fi
done

echo "当前分支: $CUR"
echo "已同步: ${synced[*]:-无}"
echo "无变化: ${unchanged[*]:-无}"
echo "已跳过: ${skipped[*]:-无}"
[[ ${#skipped[@]} -eq 0 ]]
