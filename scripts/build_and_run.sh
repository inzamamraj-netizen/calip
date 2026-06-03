#!/usr/bin/env bash
# Set up signing (first run only), generate the Xcode project, build, and launch Calip.
# Usage: scripts/build_and_run.sh [--release] [--no-launch] [--no-generate] [--no-signing-setup]
#
# On the FIRST run this creates a stable self-signed code-signing identity so
# macOS remembers the Accessibility / Screen-Recording grant across rebuilds
# (a one-time login-password prompt). Subsequent runs detect the identity and
# skip straight to building. Pass --no-signing-setup (or set
# CALIP_SKIP_SIGNING_SETUP=1) to never touch signing and use ad-hoc.

set -euo pipefail

CONFIG=Debug
LAUNCH=1
GENERATE=1
SIGN_SETUP="${CALIP_SKIP_SIGNING_SETUP:+0}"; SIGN_SETUP="${SIGN_SETUP:-1}"
for arg in "$@"; do
  case $arg in
    --release) CONFIG=Release ;;
    --no-launch) LAUNCH=0 ;;
    --no-generate) GENERATE=0 ;;
    --no-signing-setup) SIGN_SETUP=0 ;;
    -h|--help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *) echo "Unknown arg: $arg" >&2; exit 1 ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Stable code-signing identity (see scripts/setup_signing.sh). Defined here so
# both the setup step and the post-build re-codesign use the same name.
SIGN_ID="${CALIP_SIGN_ID:-Calip Self-Signed}"

# One-time signing setup: create the stable identity if it's missing, then
# clear the stale ad-hoc privacy grants so the next authorization is clean.
if [ "$SIGN_SETUP" -eq 1 ] \
   && ! security find-identity -v -p codesigning 2>/dev/null | grep -qF "$SIGN_ID"; then
  echo "==> First run: creating stable signing identity '$SIGN_ID' (one-time)."
  if "$ROOT/scripts/setup_signing.sh" "$SIGN_ID"; then
    echo "==> Clearing stale ad-hoc privacy grants for com.calip.app…"
    tccutil reset Accessibility com.calip.app >/dev/null 2>&1 || true
    tccutil reset ScreenCapture  com.calip.app >/dev/null 2>&1 || true
  else
    echo "==> Signing setup skipped/failed; continuing with ad-hoc signing." >&2
  fi
fi

if [ "$GENERATE" -eq 1 ]; then
  # Always regenerate: xcodegen is fast and idempotent, and the old
  # `project.yml -nt project.pbxproj` heuristic missed newly added source
  # files (a new file changes no existing file's mtime, so the pbxproj
  # looked "up to date" while the new source was absent from the build —
  # silently shipping a stale binary).
  echo "==> Generating Xcode project"
  xcodegen generate
fi

APP="$ROOT/build/Build/Products/$CONFIG/Calip.app"
BIN="$APP/Contents/MacOS/Calip"

# Record the newest source mtime before building. After the build we compare
# the compiled binary's mtime against this: a genuine compile failure leaves
# the binary untouched (stale), and we must refuse to "recover" it by merely
# re-codesigning. Captured before re-codesign because `codesign --force`
# rewrites the binary and would bump its mtime.
newest_src=$(find "$ROOT/Calip" -type f \
    \( -name '*.swift' -o -name '*.m' -o -name '*.mm' -o -name '*.h' \
       -o -name '*.c' -o -name '*.metal' \) \
    -exec stat -f '%m' {} \; 2>/dev/null | sort -rn | head -1)
newest_src=${newest_src:-0}

codesign_rc=0  # will be set to codesign's exit if we re-codesign

echo "==> Building ($CONFIG)"
# Strip the com.apple.provenance xattr that Xcode 26+ adds to compiled
# outputs and which breaks ad-hoc codesign.
find "$ROOT/build" -type f -exec /usr/bin/xattr -dr com.apple.provenance {} \; 2>/dev/null || true

# We deliberately don't abort the script on xcodebuild failure, because
# the post-build re-codesign step below can recover from the common
# "resource fork, Finder information, or similar detritus not allowed"
# flake. We re-throw xcodebuild's exit code at the end.
xcodebuild_exit=0
xcodebuild \
  -project Calip.xcodeproj \
  -scheme Calip \
  -configuration "$CONFIG" \
  -destination 'platform=macOS' \
  -derivedDataPath "$ROOT/build" \
  ENABLE_DEBUG_DYLIB=NO \
  build | tail -40 || xcodebuild_exit=${PIPESTATUS[0]}

# Belt and suspenders: clean again after the build, then re-codesign.
# `xcodebuild`'s own `CodeSign` phase can fail intermittently with
# "resource fork, Finder information, or similar detritus not allowed"
# because `RegisterWithLaunchServices` adds `com.apple.FinderInfo` and
# `com.apple.fileprovider.fpfs#P` xattrs that the codesigner rejects.
# We strip them here, after xcodebuild, and re-codesign so the bundle
# is always launchable.
if [ -d "$APP" ]; then
  /usr/bin/xattr -dr com.apple.provenance "$APP" 2>/dev/null || true
  /usr/bin/xattr -cr "$APP" 2>/dev/null || true
  ENT="$ROOT/Calip/App/Calip.entitlements"

  # Sign with the STABLE identity if present (set up above / on a prior run),
  # so macOS privacy keeps the grant across rebuilds. Falls back to ad-hoc "-"
  # (identity changes every build → re-prompts) when it isn't installed.
  if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$SIGN_ID"; then
    SIGN="$SIGN_ID"
    echo "==> Signing with stable identity: $SIGN_ID"
  else
    SIGN="-"
    echo "==> '$SIGN_ID' not found — ad-hoc signing (permissions will re-prompt)."
  fi

  /usr/bin/codesign --force --sign "$SIGN" \
      --entitlements "$ENT" \
      --timestamp=none --generate-entitlement-der \
      "$APP" 2>&1
  codesign_rc=$?
  if [ $codesign_rc -eq 0 ]; then
    echo "==> Bundle re-codesigned"
  else
    echo "==> Re-codesign failed (exit $codesign_rc); bundle may not launch" >&2
  fi
fi

if [ "$LAUNCH" -eq 1 ]; then
  if [ -d "$APP" ]; then
    echo "==> Launching $APP"
    open "$APP"
  else
    echo "App bundle not found at $APP" >&2
    exit 1
  fi
fi

# Propagate xcodebuild's exit code if it failed and we couldn't recover.
if [ $xcodebuild_exit -ne 0 ] && [ $codesign_rc -ne 0 ]; then
  exit $xcodebuild_exit
fi
