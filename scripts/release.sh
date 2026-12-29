#!/bin/bash
# Checks, archives and uploads an app built on the web shell to App Store Connect.
# Run it from the app's own folder:
#
#   <path to this repo>/scripts/release.sh --check
#
#   --check       App Store readiness checks only
#   --unsigned    checks (as warnings), then a compile-only archive
#   --archive     checks (as warnings), then a signed archive (no upload)
#   --testflight  checks (as warnings), then upload a build that only internal
#                 testers can get, never the App Store
#   --upload      checks, then a signed archive, then upload
#
# The app's name is `name` in its project.yml, which its target and scheme share.
# Every signed mode lets Xcode create the App ID, certificates and profiles that
# are missing on the team in the app's Config/Signing.local.xcconfig.
#
set -euo pipefail

usage() { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 64; }
[ $# -eq 1 ] || usage
mode=$1
case "$mode" in --check|--unsigned|--archive|--testflight|--upload) ;; *) usage ;; esac

shell=$(cd "$(dirname "$0")/.." && pwd)
app=$(sed -n 's/^name: *//p' project.yml 2>/dev/null || true)
resources=Resources
if [ -z "$app" ] || [ ! -f "$resources/shell.json" ]; then
  echo "Run this from an app's folder: the one with project.yml and Resources/shell.json." >&2
  exit 64
fi

# --- Readiness checks: things App Review or the upload would reject ---
problems=0
problem() { echo "  x $1"; problems=$((problems + 1)); }
json() { plutil -extract "$1" raw -o - "$resources/shell.json" 2>/dev/null || true; }

echo "Checking $app"
[ -n "$(json branding.privacyPolicyURL)" ] || problem "shell.json: branding.privacyPolicyURL is not set (App Store requires a privacy policy)"
[ -n "$(json branding.supportURL)" ] || problem "shell.json: branding.supportURL is not set (App Store requires a support URL)"
if grep -q 'example\.com' "$resources/shell.json"; then problem "shell.json still points at example.com"; fi
[ -f "$resources/PrivacyInfo.xcprivacy" ] || problem "PrivacyInfo.xcprivacy is missing"
icon="$resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
if [ -f "$icon" ]; then
  case "$(file -b "$icon")" in
    *"1024 x 1024"*RGBA*) problem "AppIcon.png has an alpha channel" ;;
    *"1024 x 1024"*) ;;
    *) problem "AppIcon.png is not 1024 x 1024" ;;
  esac
else
  problem "AppIcon.png is missing"
fi
scratch="$(getconf DARWIN_USER_TEMP_DIR)check-shell-config"
if ! result=$(swift run --quiet --package-path "$shell" --scratch-path "$scratch" check-shell-config "$resources/shell.json" 2>&1); then
  problem "shell.json: $result"
fi

# The scripts come from this checkout, but the library comes from the version the app is
# locked to. Say so when those differ; an app that uses a local path has nothing to compare.
pin=$(sed -nE '/^  MarksjacWebShell:/,/^  [^ ]/s/^    (revision|exactVersion): *//p' project.yml | tr -d "\"'" | head -1)
if [ -n "$pin" ]; then
  wanted=$(git -C "$shell" rev-parse --quiet --verify "$pin^{commit}" 2>/dev/null || true)
  if [ -z "$wanted" ]; then
    echo "  ! The app is locked to framework $pin, which $shell doesn't have. Run git fetch --tags there."
  elif [ "$wanted" != "$(git -C "$shell" rev-parse HEAD)" ]; then
    echo "  ! The app is locked to framework $pin, but these scripts are from $(git -C "$shell" describe --tags --always). To match: git -C $shell switch --detach $pin"
  fi
fi

if [ "$problems" -gt 0 ]; then
  echo "$problems problem(s) to fix before publishing $app."
  case "$mode" in --unsigned|--archive|--testflight) ;; *) exit 1 ;; esac
else
  echo "  ok"
fi
[ "$mode" != --check ] || exit 0

if [ "$mode" != --unsigned ]; then
  for repo in . "$shell"; do
    if [ -n "$(git -C "$repo" status --porcelain)" ]; then
      echo "Commit or stash the changes in $(cd "$repo" && pwd) first, so the build matches a commit." >&2
      exit 1
    fi
  done
fi

# --- Archive. Build products stay off the network share. ---
work=$(mktemp -d "$(getconf DARWIN_USER_TEMP_DIR)release-$app.XXXXXX")
trap 'rm -rf "$work/DerivedData"' EXIT
# App Store Connect needs a higher build number for every upload of a version.
build=$(date -u +%Y%m%d.%H%M)
archive="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/$app $build.xcarchive"
signing=(-allowProvisioningUpdates)
if [ "$mode" = --unsigned ]; then
  archive="$work/$app.xcarchive"
  signing=(CODE_SIGNING_ALLOWED=NO)
fi

xcodegen generate --quiet
"$shell/scripts/with-secrets.sh" xcodebuild -quiet -project "$app.xcodeproj" -scheme "$app" -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
  -archivePath "$archive" CURRENT_PROJECT_VERSION="$build" "${signing[@]}" archive

info="$archive/Products/Applications/$app.app/Info.plist"
value() { plutil -extract "$1" raw -o - "$info"; }
echo "Archived $(value CFBundleIdentifier) $(value CFBundleShortVersionString) ($(value CFBundleVersion)): $archive"
case "$mode" in --upload) internal_only=false ;; --testflight) internal_only=true ;; *) exit 0 ;; esac

# --- Upload. The team ID comes from the archive, so it never lands in git. ---
cat > "$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><$internal_only/>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
  -exportOptionsPlist "$work/ExportOptions.plist" -allowProvisioningUpdates
echo "Uploaded. The build appears in App Store Connect > TestFlight after Apple processes it."
