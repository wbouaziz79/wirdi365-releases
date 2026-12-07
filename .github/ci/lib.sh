# Helpers of the CI workflow (sourced by every step through BASH_ENV).
#
# This repository is PUBLIC and its Actions logs are readable by anyone, while the code it builds
# (wbouaziz79/wirdi365) is private. So:
#   - the private code is fetched with WIRDI_CODE_TOKEN, given only to the steps that need it,
#     never written to .git/config;
#   - every build command runs through `quiet`: the public log shows one line (passed / failed),
#     the full output goes to $REPORT, which `push_report` stores in the PRIVATE repository
#     (branch ci-reports). Nothing of the code is ever uploaded as an artifact or a cache.

CODE_REPO=wbouaziz79/wirdi365
REPORT=${RUNNER_TEMP:-/tmp}/report

# git with the private token sent as a header, for this one command only.
cgit() {
  [ -n "${WIRDI_CODE_TOKEN:-}" ] || { echo "::error::WIRDI_CODE_TOKEN is missing (see README)"; return 1; }
  local auth
  auth=$(printf 'x-access-token:%s' "$WIRDI_CODE_TOKEN" | base64 -w0)
  git -c "http.https://github.com/.extraheader=AUTHORIZATION: basic $auth" "$@"
}

# Fetches one commit of the private code into the current (empty) directory, without printing it.
checkout_code() {
  git init -q .
  git remote add origin "https://github.com/$CODE_REPO.git"
  cgit fetch -q --depth=1 --no-tags origin "$1"
  git -c advice.detachedHead=false checkout -q --detach FETCH_HEAD
}

# quiet "Label" command args... : one public line, the output in the private report.
quiet() {
  local label=$1 log start
  shift
  mkdir -p "$REPORT"
  log="$REPORT/$(printf '%s' "$label" | tr -c 'A-Za-z0-9._-' '_').log"
  start=$SECONDS
  if "$@" >"$log" 2>&1; then
    echo "passed: $label ($((SECONDS - start)) s)"
    echo "| $label | passed |" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  else
    echo "::error::$label failed (details in the private report)"
    echo "| $label | **failed** |" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
    return 1
  fi
}

# Copies the Gradle test and lint reports into the report (as one archive).
keep_build_reports() {
  local dirs
  dirs=$(find . -path ./.git -prune -o -type d \( -path '*/build/reports' -o -path '*/build/test-results' \) -print 2>/dev/null)
  [ -n "$dirs" ] || return 0
  mkdir -p "$REPORT"
  # shellcheck disable=SC2086
  tar -czf "$REPORT/build-reports.tgz" $dirs 2>/dev/null || true
}

# push_report JOB: stores $REPORT in the private repo, branch ci-reports, at <ref>/<sha7>/<job>/.
push_report() {
  [ -d "$REPORT" ] || return 0
  local dest repo i
  dest="${REF//\//_}/${SHA:0:7}/$1"
  repo="${RUNNER_TEMP:-/tmp}/ci-reports"
  for i in 1 2 3 4 5; do
    rm -rf "$repo" && mkdir -p "$repo"
    if (
      cd "$repo" && git init -q . && git remote add origin "https://github.com/$CODE_REPO.git"
      if cgit fetch -q --depth=1 origin ci-reports 2>/dev/null; then git checkout -q -b r FETCH_HEAD; else git checkout -q --orphan r; fi
      rm -rf "$dest" && mkdir -p "$dest" && cp -r "$REPORT"/. "$dest"/
      git add -A
      git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
        commit -q -m "CI report: $1 of ${SHA:0:7} (run $GITHUB_RUN_ID)"
      cgit push -q origin HEAD:refs/heads/ci-reports
    ); then
      echo "Report stored in the private repository (ci-reports/$dest)"
      return 0
    fi
    sleep $((i * 5))
  done
  echo "::warning::The report could not be stored"
}
