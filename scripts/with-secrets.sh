#!/bin/bash
# Runs a build command with an app's secrets as Xcode build settings.
#
#   <path to this repo>/scripts/with-secrets.sh <command...>
#
# Run it from the app's folder. Reads ./build-secrets, fetches each value from AWS
# SSM Parameter Store (in SECRETS_REGION, default us-east-1), and passes them in a
# private temporary xcconfig that is deleted afterwards.
# An app without a build-secrets file just runs the command.
set -euo pipefail
[ $# -ge 1 ] || { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 64; }
list=build-secrets
[ -f "$list" ] || exec "$@"

umask 077
config=$(mktemp "$(getconf DARWIN_USER_TEMP_DIR)build-secrets.XXXXXX")
trap 'rm -f "$config"' EXIT
while IFS='=' read -r setting parameter; do
  case "$setting" in ''|\#*) continue ;; esac
  value=$(aws ssm get-parameter --region "${SECRETS_REGION:-us-east-1}" --name "$parameter" --with-decryption \
    --query Parameter.Value --output text </dev/null)
  # Anything else could be read as xcconfig syntax or break the cookie.
  case "$value" in
    ''|*[!A-Za-z0-9_-]*) echo "$parameter is empty or has characters other than A-Z a-z 0-9 _ -" >&2; exit 1 ;;
  esac
  printf '%s = %s\n' "$setting" "$value" >> "$config"
done < "$list"
XCODE_XCCONFIG_FILE="$config" "$@"
