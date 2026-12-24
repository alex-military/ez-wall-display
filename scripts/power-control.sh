#!/bin/bash
set -euo pipefail

case "${1:-}" in
  reboot)
    /sbin/reboot
    ;;
  shutdown)
    /sbin/shutdown -h now
    ;;
  *)
    echo "Usage: $0 {reboot|shutdown}" >&2
    exit 1
    ;;
esac
