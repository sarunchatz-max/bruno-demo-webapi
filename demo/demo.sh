#!/usr/bin/env bash
# Live demo helper: "every API needs a Bruno request".
#
#   ./demo.sh start    add an endpoint in the API repo, open a PR, wait for CI (expected: FAIL)
#   ./demo.sh fix      add the matching .bru on a same-named branch of the Bruno repo,
#                      open its PR, re-run the API check, wait for CI (expected: PASS)
#   ./demo.sh status   show both PRs and the latest CI results
#   ./demo.sh reset    close the demo PRs and delete the demo branches (run before each demo)
#
# Needs: git, gh. Log in once with `gh auth login` and `gh auth setup-git`.
# Work happens in separate clones under $DEMO_WORKDIR, never in your own working copy.
# Override any setting with an environment variable, e.g. DEMO_BRANCH=demo/another.
set -euo pipefail

OWNER=${DEMO_OWNER:-sarunchatz-max}
API=${DEMO_API_REPO:-bruno-demo-webapi}
BRUNO=${DEMO_BRUNO_REPO:-bruno-demo-collections}
BRANCH=${DEMO_BRANCH:-demo/patch-account}
WORK=${DEMO_WORKDIR:-$HOME/.bruno-demo}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "missing tool: $1" >&2; exit 1; }; }
open_url() {
  if command -v open >/dev/null 2>&1; then open "$1" || true
  elif command -v xdg-open >/dev/null 2>&1; then xdg-open "$1" >/dev/null 2>&1 || true
  fi
}

# Clone (first time) or refresh a repo under $WORK.
prep() {
  local repo=$1 dir="$WORK/$1"
  mkdir -p "$WORK"
  [ -d "$dir/.git" ] || git clone -q "https://github.com/$OWNER/$repo.git" "$dir"
  git -C "$dir" fetch -q origin
  git -C "$dir" config user.name  >/dev/null || git -C "$dir" config user.name  "demo"
  git -C "$dir" config user.email >/dev/null || git -C "$dir" config user.email "demo@example.com"
}

# URL of the open PR for $BRANCH in a repo (empty if none).
pr_url() { gh api "repos/$OWNER/$1/pulls?head=$OWNER:$BRANCH&state=open" --jq '.[0].html_url // empty'; }

ensure_pr() { # repo title body -> prints PR url
  local repo=$1 url
  url=$(pr_url "$repo")
  if [ -z "$url" ]; then
    url=$(gh api "repos/$OWNER/$repo/pulls" -f title="$2" -f head="$BRANCH" -f base=main -f body="$3" --jq .html_url)
  fi
  echo "$url"
}

branch_sha() { gh api "repos/$OWNER/$1/git/ref/heads/$BRANCH" --jq .object.sha; }

# "<run id> <attempt>" of the workflow run for a commit (empty if it has not started yet).
find_run() { # repo sha workflow-name
  gh api "repos/$OWNER/$1/actions/runs?head_sha=$2&per_page=20" \
    --jq ".workflow_runs[] | select(.name==\"$3\") | \"\(.id) \(.run_attempt)\"" | head -1
}

# Wait until the run reaches attempt >= min and has completed. Prints "<conclusion> <url>".
wait_run() { # repo sha workflow-name min-attempt
  local repo=$1 sha=$2 name=$3 min=$4 line id att status concl i
  for i in $(seq 1 90); do
    line=$(find_run "$repo" "$sha" "$name" || true)
    if [ -n "$line" ]; then
      id=${line% *}; att=${line#* }
      read -r status concl < <(gh api "repos/$OWNER/$repo/actions/runs/$id" --jq '"\(.status) \(.conclusion // "-")"')
      if [ "$att" -ge "$min" ] && [ "$status" = completed ]; then
        printf '\n' >&2
        echo "$concl https://github.com/$OWNER/$repo/actions/runs/$id/attempts/$att"
        return
      fi
    fi
    printf '.' >&2
    sleep 5
  done
  printf '\n' >&2
  echo "timeout -"
}

report() { # conclusion url expected
  local concl=${1%% *} url=${1#* } expected=$2
  if [ "$concl" = "$expected" ]; then
    printf '\033[1;32mCI result: %s (as expected)\033[0m\n' "$concl"
  else
    printf '\033[1;33mCI result: %s (expected %s)\033[0m\n' "$concl" "$expected"
  fi
  echo "Details: $url"
}

cmd_start() {
  prep "$API"
  local dir="$WORK/$API" pr res sha
  say "1/3  Add PATCH /accounts/{id} to the API (branch: $BRANCH)"
  git -C "$dir" checkout -q -B "$BRANCH" origin/main
  git -C "$dir" apply "$HERE/patch-account.patch"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "Add PATCH /accounts/{id}"
  git -C "$dir" push -q -f -u origin "$BRANCH"
  sha=$(git -C "$dir" rev-parse HEAD)
  say "2/3  Open the PR"
  pr=$(ensure_pr "$API" "Add PATCH /accounts/{id}" "Demo: new endpoint without a Bruno request. Expect bruno-coverage to fail.")
  echo "$pr"; open_url "$pr"
  say "3/3  Waiting for bruno-coverage (usually under a minute)"
  res=$(wait_run "$API" "$sha" bruno-coverage 1)
  report "$res" failure
}

cmd_fix() {
  prep "$BRUNO"
  local dir="$WORK/$BRUNO" pr res sha line id att
  say "1/4  Add patch_account.bru on the same-named branch of the Bruno repo"
  git -C "$dir" checkout -q -B "$BRANCH" origin/main
  cp "$HERE/patch_account.bru" "$dir/demo-webapi/patch_account.bru"
  if [ -f "$dir/ci/validate-collection.sh" ]; then (cd "$dir" && bash ci/validate-collection.sh); fi
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "Add patch_account request"
  git -C "$dir" push -q -f -u origin "$BRANCH"
  say "2/4  Open the Bruno PR"
  pr=$(ensure_pr "$BRUNO" "Add patch_account request" "Demo: matching request for PATCH /accounts/{id} (same branch name as the API PR).")
  echo "$pr"; open_url "$pr"
  say "3/4  Re-run the API check"
  sha=$(branch_sha "$API")
  line=$(find_run "$API" "$sha" bruno-coverage || true)
  [ -n "$line" ] || { echo "No API run found for this branch. Run './demo.sh start' first." >&2; exit 1; }
  id=${line% *}; att=${line#* }
  wait_run "$API" "$sha" bruno-coverage "$att" >/dev/null   # a run can only be re-run once finished
  gh api -X POST "repos/$OWNER/$API/actions/runs/$id/rerun" --silent
  say "4/4  Waiting for bruno-coverage"
  res=$(wait_run "$API" "$sha" bruno-coverage $((att + 1)))
  report "$res" success
}

cmd_status() {
  local repo url sha line
  for repo in "$API" "$BRUNO"; do
    url=$(pr_url "$repo" || true)
    echo "$repo PR: ${url:-none}"
  done
  sha=$(branch_sha "$API" 2>/dev/null || true)
  if [ -n "$sha" ]; then
    line=$(find_run "$API" "$sha" bruno-coverage || true)
    if [ -n "$line" ]; then
      gh api "repos/$OWNER/$API/actions/runs/${line% *}" --jq '"API check: \(.status) \(.conclusion // "-") (attempt \(.run_attempt))"'
    fi
  fi
}

cmd_reset() {
  local repo n
  say "Closing demo PRs and deleting branch $BRANCH"
  for repo in "$API" "$BRUNO"; do
    n=$(gh api "repos/$OWNER/$repo/pulls?head=$OWNER:$BRANCH&state=open" --jq '.[0].number // empty')
    if [ -n "$n" ]; then gh api -X PATCH "repos/$OWNER/$repo/pulls/$n" -f state=closed --silent; echo "closed $repo #$n"; fi
    if gh api -X DELETE "repos/$OWNER/$repo/git/refs/heads/$BRANCH" --silent 2>/dev/null; then
      echo "deleted $repo:$BRANCH"
    else  # fall back to git (e.g. when the API path is restricted)
      prep "$repo" 2>/dev/null || true
      git -C "$WORK/$repo" push -q origin --delete "$BRANCH" 2>/dev/null && echo "deleted $repo:$BRANCH" || true
    fi
  done
  rm -rf "$WORK"
  echo "Clean. Ready for a fresh demo."
}

need git; need gh
case "${1:-}" in
  start)  cmd_start ;;
  fix)    cmd_fix ;;
  status) cmd_status ;;
  reset)  cmd_reset ;;
  *) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
