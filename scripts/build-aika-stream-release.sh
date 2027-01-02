#!/usr/bin/env bash
# Local Aika Stream release for both store lines.
# One pubspec_tv.yaml swap, then Play (APP_VARIANT=tv) and Fire OS
# (APP_VARIANT=fireTv). Does not call GitHub Actions.
#
# Store uploads need app/android/key.properties pointing at the release
# keystore. A throwaway keystore is only created with
# --allow-validation-keystore, and those binaries must not be uploaded.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
ANDROID_DIR="$APP_DIR/android"

BUILD_PLAY=true
BUILD_FIRE=true
BUILD_APK=true
BUILD_AAB=true
ALLOW_VALIDATION=false
SIGNING_CREATED=false

usage() {
  cat <<'EOF'
Usage: scripts/build-aika-stream-release.sh [options]

Options:
  --play-only                  Build the Google Play line only
  --fire-only                  Build the Fire OS line only
  --apk-only                   Skip Android App Bundles
  --aab-only                   Skip APKs
  --allow-validation-keystore  Mint a throwaway keystore when key.properties is missing
  -h, --help                   Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --play-only) BUILD_FIRE=false; shift ;;
    --fire-only) BUILD_PLAY=false; shift ;;
    --apk-only) BUILD_AAB=false; shift ;;
    --aab-only) BUILD_APK=false; shift ;;
    --allow-validation-keystore) ALLOW_VALIDATION=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ "$BUILD_PLAY" == false && "$BUILD_FIRE" == false ]]; then
  echo "Nothing to build." >&2
  exit 1
fi
if [[ "$BUILD_APK" == false && "$BUILD_AAB" == false ]]; then
  echo "Both APK and AAB were disabled." >&2
  exit 1
fi

_tv_ver="$(sed -nE 's/^version:[[:space:]]*([^[:space:]+]+)\+([^[:space:]]+).*/\1 \2/p' "$APP_DIR/pubspec_tv.yaml" | head -1)"
VERSION_NAME="${_tv_ver%% *}"
BUILD_NUMBER="${_tv_ver##* }"
if [[ -z "$VERSION_NAME" || -z "$BUILD_NUMBER" || "$VERSION_NAME" == "$BUILD_NUMBER" ]]; then
  echo "Could not read version from app/pubspec_tv.yaml" >&2
  exit 1
fi

OUT_DIR="$APP_DIR/build/aika-stream-release/${VERSION_NAME}"
mkdir -p "$OUT_DIR"

resolve_keytool() {
  if command -v keytool >/dev/null 2>&1; then
    command -v keytool
    return 0
  fi
  local flutter_jdk
  flutter_jdk="$(flutter config --list 2>/dev/null | sed -nE 's/^[[:space:]]*jdk-dir: (.+)$/\1/p' | head -1)"
  if [[ -n "$flutter_jdk" && -x "$flutter_jdk/bin/keytool" ]]; then
    printf '%s\n' "$flutter_jdk/bin/keytool"
    return 0
  fi
  return 1
}

if [[ ! -f "$ANDROID_DIR/key.properties" ]]; then
  if [[ "$ALLOW_VALIDATION" != true ]]; then
    echo "app/android/key.properties is missing." >&2
    echo "Point it at the release keystore, or pass --allow-validation-keystore for a local smoke build." >&2
    exit 1
  fi
  echo "Creating a throwaway validation keystore. Do not upload these binaries."
  KEYTOOL_BIN="$(resolve_keytool)" || {
    echo "keytool not found." >&2
    exit 1
  }
  "$KEYTOOL_BIN" -genkeypair \
    -keystore "$ANDROID_DIR/aika-stream-validation.keystore" \
    -storepass aika-stream-validation \
    -keypass aika-stream-validation \
    -alias aika-stream-validation \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Aika Stream Local Validation,O=DevelopersCoffee,C=US" >/dev/null
  {
    echo "storeFile=aika-stream-validation.keystore"
    echo "storePassword=aika-stream-validation"
    echo "keyAlias=aika-stream-validation"
    echo "keyPassword=aika-stream-validation"
  } > "$ANDROID_DIR/key.properties"
  chmod 600 "$ANDROID_DIR/aika-stream-validation.keystore" "$ANDROID_DIR/key.properties"
  SIGNING_CREATED=true
fi

restore_tree() {
  if [[ -f "$APP_DIR/pubspec_backup.yaml" ]]; then
    cp "$APP_DIR/pubspec_backup.yaml" "$APP_DIR/pubspec.yaml"
    rm -f "$APP_DIR/pubspec_backup.yaml"
    if [[ -f "$APP_DIR/pubspec_backup.lock" ]]; then
      cp "$APP_DIR/pubspec_backup.lock" "$APP_DIR/pubspec.lock"
      rm -f "$APP_DIR/pubspec_backup.lock"
    fi
    (cd "$APP_DIR" && flutter pub get >/dev/null 2>&1) || true
  fi
  if [[ "$SIGNING_CREATED" == true ]]; then
    rm -f "$ANDROID_DIR/key.properties" "$ANDROID_DIR/aika-stream-validation.keystore"
  fi
}
trap restore_tree EXIT

cp "$APP_DIR/pubspec.yaml" "$APP_DIR/pubspec_backup.yaml"
if [[ -f "$APP_DIR/pubspec.lock" ]]; then
  cp "$APP_DIR/pubspec.lock" "$APP_DIR/pubspec_backup.lock"
fi
cp "$APP_DIR/pubspec_tv.yaml" "$APP_DIR/pubspec.yaml"

cd "$APP_DIR"
flutter pub get

build_variant() {
  local variant="$1"
  local label="$2"
  local apk_name="$3"
  local aab_name="$4"
  shift 4
  local -a platform_args=("$@")

  local defines=(
    --dart-define="APP_VARIANT=${variant}"
    --dart-define=APP_PLATFORM=androidTv
    --dart-define="AIRO_TV_VERSION=${VERSION_NAME}"
    --dart-define="AIRO_TV_BUILD_NUMBER=${BUILD_NUMBER}"
    --build-name="$VERSION_NAME"
    --build-number="$BUILD_NUMBER"
    --tree-shake-icons
    --split-debug-info="build/debug-info-${label}"
    --obfuscate
  )

  if [[ "$BUILD_APK" == true ]]; then
    echo "Building ${label} APK..."
    flutter build apk --release \
      --target=lib/main_tv.dart \
      "${defines[@]}" \
      "${platform_args[@]}"
    cp build/app/outputs/flutter-apk/app-release.apk "$OUT_DIR/$apk_name"
  fi

  if [[ "$BUILD_AAB" == true ]]; then
    echo "Building ${label} AAB..."
    flutter build appbundle --release \
      --target=lib/main_tv.dart \
      "${defines[@]}"
    cp build/app/outputs/bundle/release/app-release.aab "$OUT_DIR/$aab_name"
  fi
}

if [[ "$BUILD_PLAY" == true ]]; then
  build_variant tv play \
    "Aika-Stream-${VERSION_NAME}-play-arm64.apk" \
    "Aika-Stream-${VERSION_NAME}-play.aab" \
    --target-platform=android-arm64
fi

if [[ "$BUILD_FIRE" == true ]]; then
  build_variant fireTv fire \
    "Aika-Stream-${VERSION_NAME}-fire-universal.apk" \
    "Aika-Stream-${VERSION_NAME}-fire.aab" \
    --target-platform=android-arm,android-arm64
fi

(
  cd "$OUT_DIR"
  shasum -a 256 Aika-Stream-* > SHA256SUMS
)

echo "Release artifacts: $OUT_DIR"
ls -lh "$OUT_DIR"
