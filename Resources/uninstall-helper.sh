#!/bin/sh
# Removes the LeafPlan background helper. Refuses while a lock is active.
LABEL=com.leafplan.enforcer
STATE="/Library/Application Support/LeafPlan"
if [ -f "$STATE/state.json" ]; then
    echo "A lock is active. The helper can be removed once it ends." >&2
    exit 1
fi
launchctl bootout "system/$LABEL" 2>/dev/null || true
rm -f "/Library/PrivilegedHelperTools/$LABEL" "/Library/LaunchDaemons/$LABEL.plist" /var/run/leafplan.sock
rm -rf "$STATE"
sed -i '' '/^# >>> LEAFPLAN BEGIN/,/^# <<< LEAFPLAN END/d' /etc/hosts
exit 0
