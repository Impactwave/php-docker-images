#!/usr/bin/env bash
#
# Composes the notification email of the build workflow: writes subject.txt, body.txt (plain text) and body.html
# to the output directory.
#
# Usage: compose-notification.sh <output directory>
#
# Environment variables:
#   IMAGE         Docker Hub repository, e.g. impactwave/php-fpm-apache-with-extensions
#   CHECK_RESULT  Result of the check-releases job (success, failure, ...)
#   BUILDS        JSON array of the releases that had to be built: [{"minor": "8.4", "version": "8.4.29"}, ...]
#   PENDING       JSON array of the releases waiting for the official image, in the same format
#   PUBLISHED     JSON array of the published images: [{"minor", "version", "digest", "missing"}, ...], where
#                 "missing" lists the extensions not available yet (comma-separated, empty if none)
#   RUN_URL       URL of the workflow run

set -euo pipefail

OUT_DIR="${1:?Usage: $(basename "$0") <output directory>}"
: "${IMAGE:?}" "${CHECK_RESULT:?}" "${RUN_URL:?}"
BUILDS="${BUILDS:-[]}"
PENDING="${PENDING:-[]}"
PUBLISHED="${PUBLISHED:-[]}"
HUB_URL="https://hub.docker.com/r/$IMAGE/tags"
mkdir -p "$OUT_DIR"

published=$(jq -c 'sort_by(.minor | split(".") | map(tonumber))' <<<"$PUBLISHED")
failed=$(jq -c --argjson published "$published" '[.[] | select(.minor as $m | $published | map(.minor) | index($m) | not)]' \
  <<<"$BUILDS")
n_published=$(jq length <<<"$published")
n_failed=$(jq length <<<"$failed")
n_pending=$(jq length <<<"$PENDING")
versions() { jq -r 'map(.version) | join(", ")' <<<"$1"; }

if [ "$CHECK_RESULT" != success ]; then
  subject="FAILED: PHP image release check"
elif [ "$n_failed" -eq 0 ]; then
  subject="New PHP images: $(versions "$published")"
elif [ "$n_published" -eq 0 ]; then
  subject="FAILED: PHP image builds for $(versions "$failed")"
else
  subject="New PHP images: $(versions "$published") (some builds FAILED)"
fi
echo "$subject" >"$OUT_DIR/subject.txt"

# Plain text
{
  if [ "$CHECK_RESULT" != success ]; then
    echo "The check for new PHP releases failed, so no images were built."
    echo
  fi
  if [ "$n_published" -gt 0 ]; then
    echo "These images were published to Docker Hub:"
    echo
    jq -r --arg image "$IMAGE" '.[] |
      "PHP \(.version)\n  \($image):\(.version)\n  \($image):\(.minor)\n  Digest: \(.digest)"
      + if .missing != "" then
          "\n  Without \(.missing | split(",") | join(", ")): not available for PHP \(.minor) yet."
          + " The image will be rebuilt automatically when they are."
        else "" end + "\n"' <<<"$published"
    echo "Rebuild and redeploy the applications based on these images to pick up the fixes."
    echo
  fi
  if [ "$n_failed" -gt 0 ]; then
    echo "These builds FAILED and were not published: $(versions "$failed")."
    echo "Their previous images are still available. The next scheduled run retries them."
    echo
  fi
  if [ "$n_pending" -gt 0 ]; then
    echo "Released by php.net, but waiting for the official Docker image: $(versions "$PENDING")."
    echo "They will be built automatically once it is available."
    echo
  fi
  echo "Workflow run: $RUN_URL"
  echo "Docker Hub: $HUB_URL"
} >"$OUT_DIR/body.txt"

# HTML (every value is escaped with @html)
h() { jq -rn --arg value "$1" '$value | @html'; }
{
  cat <<'EOF'
<!DOCTYPE html>
<html>
<body style="font-family: -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif; font-size: 14px; color: #1f2328; line-height: 1.5;">
EOF
  if [ "$CHECK_RESULT" != success ]; then
    echo '<p style="color: #b42318;"><strong>The check for new PHP releases failed</strong>, so no images were built.</p>'
  fi
  if [ "$n_published" -gt 0 ]; then
    cat <<'EOF'
<p>These images were published to Docker Hub:</p>
<table cellpadding="6" cellspacing="0" style="border-collapse: collapse; border: 1px solid #d0d7de;">
<tr style="background: #f6f8fa; text-align: left;">
<th style="border: 1px solid #d0d7de;">PHP</th>
<th style="border: 1px solid #d0d7de;">Tags</th>
<th style="border: 1px solid #d0d7de;">Notes</th>
</tr>
EOF
    jq -r --arg image "$IMAGE" '.[] |
      "<tr>"
      + "<td style=\"border: 1px solid #d0d7de; vertical-align: top;\"><strong>\(.version | @html)</strong></td>"
      + "<td style=\"border: 1px solid #d0d7de; vertical-align: top; white-space: nowrap; font-family: Menlo, Consolas, monospace; font-size: 13px;\">"
      + "\($image | @html):\(.version | @html)<br>\($image | @html):\(.minor | @html)<br>"
      + "<span style=\"color: #656d76; font-size: 11px; white-space: normal; word-break: break-all;\">\(.digest | @html)</span></td>"
      + "<td style=\"border: 1px solid #d0d7de; vertical-align: top;\">"
      + if .missing != "" then
          "Without \(.missing | split(",") | join(", ") | @html): not available for PHP \(.minor | @html) yet."
          + " The image will be rebuilt automatically when they are."
        else "" end
      + "</td></tr>"' <<<"$published"
    echo '</table>'
    echo '<p>Rebuild and redeploy the applications based on these images to pick up the fixes.</p>'
  fi
  if [ "$n_failed" -gt 0 ]; then
    echo "<p style=\"color: #b42318;\"><strong>These builds failed</strong> and were not published: $(h "$(versions "$failed")").<br>"
    echo 'Their previous images are still available. The next scheduled run retries them.</p>'
  fi
  if [ "$n_pending" -gt 0 ]; then
    echo "<p>Released by php.net, but waiting for the official Docker image: $(h "$(versions "$PENDING")").<br>"
    echo 'They will be built automatically once it is available.</p>'
  fi
  echo "<p><a href=\"$(h "$RUN_URL")\">Workflow run</a> &middot; <a href=\"$(h "$HUB_URL")\">Docker Hub</a></p>"
  echo '</body>'
  echo '</html>'
} >"$OUT_DIR/body.html"
