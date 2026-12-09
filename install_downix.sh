#!/bin/bash
# Build and update the installed /Applications/Downix.app in place.
set -e
cd "$(dirname "$0")"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

pkill -x DownloadManager || true
sleep 1
./bundle_app.sh

if [ -d /Applications/Downix.app ]; then
  BK="$HOME/Downix_backup_app_$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$BK"
  mv /Applications/Downix.app "$BK/Downix.app"
  echo "Previous version saved in $BK"
fi

ditto DownloadManager.app /Applications/Downix.app
"$LSREGISTER" -u "$PWD/DownloadManager.app" 2>/dev/null || true
"$LSREGISTER" -f /Applications/Downix.app
echo "Installed version: $(defaults read /Applications/Downix.app/Contents/Info CFBundleShortVersionString)"
open /Applications/Downix.app
