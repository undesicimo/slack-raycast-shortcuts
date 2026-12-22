#!/bin/bash
# @raycast.schemaVersion 1
# @raycast.title Slack Thread to Codex
# @raycast.mode silent
# @raycast.icon 💬
# @raycast.packageName Slack
# @raycast.description Open the hovered Slack message in a new, unsent Codex chat.

set -eu
cd "$(dirname "$0")/.."
exec .build/SlackLink codex
