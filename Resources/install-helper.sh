#!/bin/sh
# Installs the LeafPlan background helper. Run as root by the app (one administrator prompt).
set -e
RES="$1"
LABEL=com.leafplan.enforcer
BIN="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
STATE="/Library/Application Support/LeafPlan"

mkdir -p /Library/PrivilegedHelperTools "$STATE"
chown root:wheel "$STATE"; chmod 755 "$STATE"

# Carry over a running lock from Holdfast, this app's former name.
OLD=com.holdfast.enforcer
OLD_STATE="/Library/Application Support/Holdfast"
if [ -f "$OLD_STATE/state.json" ] && [ ! -f "$STATE/state.json" ]; then
    cp "$OLD_STATE/state.json" "$STATE/state.json"
fi

launchctl bootout "system/$LABEL" 2>/dev/null || true
cp -f "$RES/leafplan-enforcer" "$BIN"
chown root:wheel "$BIN"; chmod 755 "$BIN"
cp -f "$RES/$LABEL.plist" "$PLIST"
chown root:wheel "$PLIST"; chmod 644 "$PLIST"

# bootout finishes asynchronously, so retry until the service slot is free.
i=0
until launchctl bootstrap system "$PLIST" 2>/dev/null; do
    i=$((i + 1))
    [ "$i" -ge 10 ] && { echo "Could not start the LeafPlan helper." >&2; exit 1; }
    sleep 1
done

# The new helper is running, so the old one can go.
launchctl bootout "system/$OLD" 2>/dev/null || true
rm -f "/Library/PrivilegedHelperTools/$OLD" "/Library/LaunchDaemons/$OLD.plist" /var/run/holdfast.sock
rm -rf "$OLD_STATE"
