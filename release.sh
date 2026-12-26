#!/usr/bin/env bash
# Builds, signs and ships an update. ./release.sh "what changed"
set -euo pipefail
cd "$(dirname "$0")"
NOTES="$(printf "%b" "${1:-}")"
B="$HOME/Library/Caches/graffiti-build"
NOTARIZE=1 ./build.sh
V=$(defaults read "$PWD/dist/Graffiti.app/Contents/Info.plist" CFBundleShortVersionString)
case "$(codesign -dvv dist/Graffiti.app 2>&1)" in
  *"Authority=Developer ID Application: Michael Vogel"*) ;;
  *) echo "refusing: app is not signed with my Developer ID"; exit 1 ;;
esac
spctl -a -vv -t install dist/Graffiti.dmg 2>&1 | grep -q "source=Notarized Developer ID" || { echo "refusing: dmg is not notarized"; exit 1; }
spctl -a -vv dist/Graffiti.app 2>&1 | grep -q "source=Notarized Developer ID" || { echo "refusing: app is not notarized"; exit 1; }
SITE="$B/site"; mkdir -p "$SITE"
ZIP="Graffiti-$V.zip"
ditto -c -k --keepParent dist/Graffiti.app "$SITE/$ZIP"
cp dist/Graffiti.dmg "$SITE/Graffiti-$V.dmg"; cp dist/Graffiti.dmg "$SITE/Graffiti.dmg"
KEY=$(security find-generic-password -s graffiti-update-key -a release -w)
cat > "$B/sign.swift" <<'SW'
import CryptoKit; import Foundation
let k = try! Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: CommandLine.arguments[1])!)
let d = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
print(try! k.signature(for: d).base64EncodedString())
SW
swiftc -O "$B/sign.swift" -o "$B/sign" 2>/dev/null
SIG=$("$B/sign" "$KEY" "$SITE/$ZIP"); unset KEY
SHA=$(shasum -a 256 "$SITE/$ZIP" | cut -d' ' -f1)
# updates.json is the feed from 0.2.8 on. latest.json, which 0.2.7 and older read, is frozen at 0.2.8 in
# site/latest.json (see Updater.swift), so they step through 0.2.8 to get here.
python3 - "$SITE/updates.json" "$V" "$ZIP" "$SHA" "$SIG" "$NOTES" <<'PY'
import json, sys
p, v, z, sha, sig, notes = sys.argv[1:]
json.dump({"version": v, "url": f"https://graffiti-updates.pages.dev/{z}", "sha256": sha,
           "signature": sig, "notes": notes}, open(p, "w"), indent=2)
PY
./publish-site.sh
echo "published Graffiti $V → https://graffiti-updates.pages.dev/updates.json"
