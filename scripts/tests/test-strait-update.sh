#!/usr/bin/env bash
################################################################################
# Tests for scripts/bin/strait-update
#
# Every case runs against a fake releases API served from disk (curl reads file://
# URLs) and a fake Strait.app built here and signed ad hoc, so GitHub is never
# contacted and the real /Applications/Strait.app is never touched. The cases that
# matter most prove a negative: --check changes nothing, and a download that is not
# an intact Strait bundle never replaces the installed one.
#
# The patched path builds a two-line Swift package standing in for Strait's source,
# and signs with a keychain created inside the case directory, never the user's.
################################################################################

# Alone, without the runner's scratch directory, a case would write to real paths.
: "${SCRATCH:?run it with scripts/tests/run.sh}"

SU="$DOTFILES/scripts/bin/strait-update"
CASE_DIR=""

# A Strait.app whose bundle says <version> and <identifier>, signed ad hoc.
make_app() { # dir version [identifier]
  local app="$1/Strait.app"
  mkdir -p "$app/Contents/MacOS"
  printf '#!/bin/sh\n' >"$app/Contents/MacOS/Strait"
  chmod +x "$app/Contents/MacOS/Strait"
  cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>${3:-io.github.seiry.strait}</string>
  <key>CFBundleExecutable</key><string>Strait</string>
  <key>CFBundleShortVersionString</key><string>$2</string>
</dict></plist>
PLIST
  codesign --force --sign - "$app" 2>/dev/null
}

# A release <tag> whose zip holds the app make_app builds, published as latest.
publish() { # tag [identifier] [tamper]
  local v="${1#v}" build="$CASE_DIR/build-$1"
  mkdir -p "$build" "$CASE_DIR/api/tags"
  make_app "$build" "$v" "${2:-}"
  [[ "${3:-}" == tamper ]] && printf 'changed after signing\n' >>"$build/Strait.app/Contents/MacOS/Strait"
  ditto -c -k --keepParent "$build/Strait.app" "$CASE_DIR/Strait-$v.zip"
  cat >"$CASE_DIR/api/tags/$1" <<JSON
{"tag_name":"$1","html_url":"https://example.invalid/$1",
  "tarball_url":"file://$CASE_DIR/source-$v.tgz",
 "assets":[{"name":"Strait-$v.zip","browser_download_url":"file://$CASE_DIR/Strait-$v.zip"}]}
JSON
  cp "$CASE_DIR/api/tags/$1" "$CASE_DIR/api/latest"
}

setup() {
  CASE_DIR="$(mktemp -d "$SCRATCH/strait.XXXXXX")"
  mkdir -p "$CASE_DIR/Applications"
  export STRAIT_UPDATE_API="file://$CASE_DIR/api"
  export STRAIT_UPDATE_APP="$CASE_DIR/Applications/Strait.app"
  export STRAIT_UPDATE_NO_LAUNCH=1
  export STRAIT_UPDATE_PATCHES="$CASE_DIR/patches"
  export STRAIT_UPDATE_KEYCHAIN="$CASE_DIR/signing.keychain-db"
  mkdir -p "$STRAIT_UPDATE_PATCHES"
}

# The source archive of release <version>: a package whose Strait prints "upstream",
# and a patch that makes it print "patched".
publish_source() { # version
  local src="$CASE_DIR/src/strait-$1"
  mkdir -p "$src/Sources/Strait"
  printf '// swift-tools-version: 5.9\nimport PackageDescription\nlet package = Package(name: "Strait", targets: [.executableTarget(name: "Strait")])\n' >"$src/Package.swift"
  printf 'print("upstream")\n' >"$src/Sources/Strait/main.swift"
  tar -czf "$CASE_DIR/source-$1.tgz" -C "$CASE_DIR/src" "strait-$1"
}
add_patch() { # name [from-text]
  cat >"$STRAIT_UPDATE_PATCHES/$1" <<PATCH
A patch for the test package.

diff --git a/Sources/Strait/main.swift b/Sources/Strait/main.swift
--- a/Sources/Strait/main.swift
+++ b/Sources/Strait/main.swift
@@ -1 +1 @@
-print("${2:-upstream}")
+print("patched")
PATCH
}

version_of() { /usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$STRAIT_UPDATE_APP/Contents/Info.plist" 2>/dev/null; }

# ── --check reports and never touches the app ──────────────────────────────
setup; publish v202612111751; make_app "$CASE_DIR/Applications" 202612111751
it "--check says so when the installed release is the latest"
assert_contains "$("$SU" --check 2>&1)" "202612111751 (official) is the latest release"

setup; publish v202612200000; make_app "$CASE_DIR/Applications" 202612111751
OUT="$("$SU" --check 2>&1)"
it "--check names both releases when a newer one exists"
assert_contains "$OUT" "202612111751 installed, 202612200000 available"
it "--check leaves the installed app alone"
assert_eq 202612111751 "$(version_of)"

setup; publish v202612111751
it "--check says when Strait is not installed, and installs nothing"
assert_contains "$("$SU" --check 2>&1)" "not installed"
assert_no_file "$STRAIT_UPDATE_APP"

# ── Installing ──────────────────────────────────────────────────────────────
setup; publish v202612200000; make_app "$CASE_DIR/Applications" 202612111751
"$SU" >/dev/null 2>&1
it "an update replaces the installed app with the latest release"
assert_eq 202612200000 "$(version_of)"

setup; publish v202612111751; make_app "$CASE_DIR/Applications" 202612111751
it "an app already at the latest release is left as it is"
assert_contains "$("$SU" 2>&1)" "already installed"

setup; publish v202612200000; publish v202612111751
"$SU" --version v202612200000 >/dev/null 2>&1
it "--version installs the release it names, not the latest"
assert_eq 202612200000 "$(version_of)"

# ── A bad download never replaces the installed app ────────────────────────
setup; publish v202612200000 com.example.other; make_app "$CASE_DIR/Applications" 202612111751
OUT="$("$SU" 2>&1)"; RC=$?
it "a bundle with another identifier is refused"
assert_eq 1 "$RC"
assert_contains "$OUT" "unexpected bundle identifier"
it "and the installed app survives it"
assert_eq 202612111751 "$(version_of)"

setup; publish v202612200000 "" tamper; make_app "$CASE_DIR/Applications" 202612111751
OUT="$("$SU" 2>&1)"; RC=$?
it "a bundle changed after it was signed is refused"
assert_eq 1 "$RC"
assert_contains "$OUT" "signature does not verify"
it "and the installed app survives that too"
assert_eq 202612111751 "$(version_of)"

# ── Patched builds ──────────────────────────────────────────────────────────
setup; publish v202612200000; publish_source 202612200000; add_patch 0001-test.patch
make_app "$CASE_DIR/Applications" 202612200000
"$SU" >"$CASE_DIR/out" 2>&1
it "with a patch, the release is built from source with it applied"
assert_eq patched "$("$STRAIT_UPDATE_APP/Contents/MacOS/Strait" 2>/dev/null)"
it "the build is signed with the local certificate, not ad hoc"
assert_contains "$(codesign -dvv "$STRAIT_UPDATE_APP" 2>&1)" "Authority=Strait Local Signing"
it "the bundle records which patches it carries"
assert_contains "$(/usr/bin/plutil -extract StraitLocalPatches raw -o - "$STRAIT_UPDATE_APP/Contents/Info.plist")" "0001-test.patch:"
it "--check then reads it as current"
assert_contains "$("$SU" --check 2>&1)" "(patched) is the latest release"
FIRST_REQ="$(codesign -dr - "$STRAIT_UPDATE_APP" 2>&1 | grep designated)"

rm "$STRAIT_UPDATE_PATCHES/0001-test.patch"; add_patch 0002-test.patch
it "a changed patch set is reported as something to install"
assert_contains "$("$SU" --check 2>&1)" "strait-update"
"$SU" >/dev/null 2>&1
it "a rebuild keeps the same designated requirement, so the Accessibility grant survives"
assert_eq "$FIRST_REQ" "$(codesign -dr - "$STRAIT_UPDATE_APP" 2>&1 | grep designated)"

rm "$STRAIT_UPDATE_PATCHES"/*.patch
it "with no patches left, the official build is what --check asks for"
assert_contains "$("$SU" --check 2>&1)" "is patched, the patches ask for official"

setup; publish v202612200000; publish_source 202612200000; add_patch 0001-stale.patch "something else"
make_app "$CASE_DIR/Applications" 202612111751
OUT="$("$SU" 2>&1)"; RC=$?
it "a patch that no longer applies stops the run"
assert_eq 1 "$RC"
assert_contains "$OUT" "does not apply"
it "and leaves the installed app as it was"
assert_eq 202612111751 "$(version_of)"

unset STRAIT_UPDATE_API STRAIT_UPDATE_APP STRAIT_UPDATE_NO_LAUNCH STRAIT_UPDATE_PATCHES STRAIT_UPDATE_KEYCHAIN
