#!/bin/sh
# Run each Claude Code paste payload in an isolated config dir with a dummy key.
export CLAUDE_CONFIG_DIR=/tmp/slots-research/ccconfig
export ANTHROPIC_API_KEY=sk-ant-api03-dummy-slots-research-00000000000
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
for payload in "$@"; do
  case "$payload" in
    empty-paste-png|ctrl-v-png) /tmp/slots-research/pbtool png >/dev/null ;;
    empty-paste-two|ctrl-v-two) /tmp/slots-research/pbtool two-png >/dev/null ;;
    empty-paste-files|ctrl-v-files) /tmp/slots-research/pbtool files >/dev/null ;;
    empty-paste-tiff) /tmp/slots-research/pbtool tiff >/dev/null ;;
    *) /tmp/slots-research/pbtool png >/dev/null ;;
  esac
  name=$(echo "$payload" | sed -e 's/-png$//' -e 's/-two$//' -e 's/-files$//' -e 's/-tiff$//')
  echo "### $payload"
  python3 -I /tmp/slots-research/scripts/cc_pty.py /tmp/slots-research/ccwork "$name" 2>&1 | grep -v "bracketed"
done
