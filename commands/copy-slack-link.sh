#!/bin/bash
# @raycast.schemaVersion 1
# @raycast.title Copy Slack Message Link
# @raycast.mode silent
# @raycast.icon 🔗
# @raycast.packageName Slack
# @raycast.description Copy the hovered Slack message permalink to the clipboard.
set -eu
cd "$(dirname "$0")/.."
.build/SlackLink copy
echo "Slack link copied"
