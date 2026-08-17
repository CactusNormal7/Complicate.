#!/usr/bin/env bash
#
# Generates Complicate.xcodeproj from project.yml.
#
# The Xcode project is not committed on purpose: a four-target pbxproj is the
# single worst file to resolve a merge conflict in, and project.yml describes the
# same structure in a form that can actually be reviewed in a diff.

set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null 2>&1; then
    cat <<'EOF'
XcodeGen is not installed.

    brew install xcodegen

or see https://github.com/yonaskolb/XcodeGen for other install methods.
EOF
    exit 1
fi

echo "Generating Complicate.xcodeproj…"
xcodegen generate --spec project.yml

cat <<'EOF'

Done. Next steps:

  1. open Complicate.xcodeproj
  2. Select each of the four targets and set your Development Team under
     Signing & Capabilities.
  3. Replace the bundle identifiers and the App Group with ones your team owns:

       com.complicate.app                          (iPhone app)
       com.complicate.app.watchkitapp              (watch app)
       com.complicate.app.watchkitapp.widgets      (complications)
       com.complicate.app.screentimereport         (Screen Time report)
       group.com.complicate.shared                 (App Group — all four targets)

     The App Group must be identical across all four or the complications will
     render empty: it is the only channel the snapshot travels through.
  4. Enable these capabilities on the App ID in the developer portal:
       HealthKit (+ background delivery on the watch app)
       Family Controls        — Screen Time metrics
       WeatherKit             — UV index
       App Groups

  Family Controls and WeatherKit both require an approved paid developer
  account; without them the app still builds and every other metric works, but
  those indicators report "Non disponible sur cet appareil".
EOF
