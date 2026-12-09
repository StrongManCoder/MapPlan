#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

LOCAL_ENV_FILES=(
  "$ROOT_DIR/admin/scripts/build-upload-firim.local.env"
  "$ROOT_DIR/.env.fir.local"
)

for env_file in "${LOCAL_ENV_FILES[@]}"; do
  if [[ -f "$env_file" ]]; then
    # shellcheck source=/dev/null
    source "$env_file"
  fi
done

APP_NAME="${APP_NAME:-MapPlanPro}"
SCHEME="${SCHEME:-MapPlanPro}"
CONFIGURATION="${CONFIGURATION:-Release}"
# "ad-hoc" is deprecated by Xcode; it is still accepted and mapped below.
EXPORT_METHOD="${EXPORT_METHOD:-release-testing}"
# Signing overrides are only passed to xcodebuild when they were set explicitly.
# As command-line settings they would apply to every target in the build, including
# Pods, whose resource bundles must not take the app's bundle ID.
TEAM_ID_OVERRIDE="${TEAM_ID:-}"
BUNDLE_ID_OVERRIDE="${BUNDLE_ID:-}"
TEAM_ID="${TEAM_ID:-XMKPR5ZK3Z}"
BUNDLE_ID="${BUNDLE_ID:-com.mapPlan.MapPlanPlus}"
WORKSPACE="${WORKSPACE:-MapPlanPro.xcworkspace}"
PROJECT="${PROJECT:-MapPlanPro.xcodeproj}"
BUILD_WITH="${BUILD_WITH:-workspace}"
OUTPUT_ROOT="${OUTPUT_ROOT:-$ROOT_DIR/build/fir}"
ALLOW_PROVISIONING_UPDATES="${ALLOW_PROVISIONING_UPDATES:-1}"
RUN_POD_INSTALL="${RUN_POD_INSTALL:-0}"
SKIP_UPLOAD="${SKIP_UPLOAD:-0}"
GENERATE_QR="${GENERATE_QR:-1}"
FIR_NEED_ANSI_QR="${FIR_NEED_ANSI_QR:-1}"
FIR_SPECIFIC_RELEASE="${FIR_SPECIFIC_RELEASE:-1}"
FIR_CLI_BIN="${FIR_CLI_BIN:-}"
OPEN_QR="${OPEN_QR:-0}"
FIR_TOKEN="${FIR_TOKEN:-}"
CHANGELOG="${CHANGELOG:-}"

usage() {
  cat <<'USAGE'
Build an iOS IPA locally and upload it to fir.im.

Required:
  FIR_TOKEN=... admin/scripts/build-upload-firim.sh

Common options:
  --token TOKEN          fir.im API token. Same as FIR_TOKEN.
  --changelog TEXT      Release note for fir.im. Same as CHANGELOG.
  --method METHOD       Export method: release-testing (default), debugging,
                         enterprise, app-store-connect. The deprecated names
                         ad-hoc, development and app-store are accepted as aliases.
  --configuration NAME  Xcode configuration. Default: Release.
  --scheme NAME         Xcode scheme. Default: MapPlanPro.
  --workspace PATH      Xcode workspace. Default: MapPlanPro.xcworkspace.
  --project PATH        Xcode project fallback. Default: MapPlanPro.xcodeproj.
  --build-with MODE     auto, workspace, or project. Default: workspace.
  --fir-cli PATH        go-fir-cli or fir executable path. Same as FIR_CLI_BIN.
  --skip-upload         Only build/export IPA.
  --open-qr             Open generated QR image after upload.
  -h, --help            Show this help.

Useful environment overrides:
  TEAM_ID=XMKPR5ZK3Z    Team for the export plist. Passed to xcodebuild only when set,
                        otherwise the project's own signing team is used.
  BUNDLE_ID=com.mapPlan.MapPlanPlus  Passed to xcodebuild only when set.
  RUN_POD_INSTALL=1
  ALLOW_PROVISIONING_UPDATES=0
  OUTPUT_ROOT=/path/to/output
  FIR_SPECIFIC_RELEASE=0
  FIR_NEED_ANSI_QR=0

Local config:
  Copy admin/scripts/build-upload-firim.env.example to
  admin/scripts/build-upload-firim.local.env, then fill FIR_TOKEN.
  Either that file or .env.fir.local in the repository root works;
  both are ignored by git.
  Xcode must be signed in to the Apple ID that owns the team, otherwise
  automatic signing cannot resolve provisioning profiles.

Recommended fir.im uploader:
  Download go-fir-cli from https://github.com/PGYER/go-fir-cli/releases
  chmod +x go-fir-cli
  mv go-fir-cli /usr/local/bin/go-fir-cli

Ruby fir-cli is still supported as a fallback:
  gem install fir-cli
USAGE
}

# Fail with a clear message when an option is given without its value.
# ("--changelog" as the last argument would otherwise exit silently.)
take_option_value() {
  if [[ $# -lt 2 || -z "${2:-}" ]]; then
    echo "Option $1 requires a value." >&2
    exit 2
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --token)
      take_option_value "$@"
      FIR_TOKEN="$2"
      shift 2
      ;;
    --changelog)
      take_option_value "$@"
      CHANGELOG="$2"
      shift 2
      ;;
    --method)
      take_option_value "$@"
      EXPORT_METHOD="$2"
      shift 2
      ;;
    --configuration)
      take_option_value "$@"
      CONFIGURATION="$2"
      shift 2
      ;;
    --scheme)
      take_option_value "$@"
      SCHEME="$2"
      shift 2
      ;;
    --workspace)
      take_option_value "$@"
      WORKSPACE="$2"
      shift 2
      ;;
    --project)
      take_option_value "$@"
      PROJECT="$2"
      shift 2
      ;;
    --build-with)
      take_option_value "$@"
      BUILD_WITH="$2"
      shift 2
      ;;
    --fir-cli)
      take_option_value "$@"
      FIR_CLI_BIN="$2"
      shift 2
      ;;
    --skip-upload)
      SKIP_UPLOAD=1
      shift
      ;;
    --open-qr)
      OPEN_QR=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    return 1
  fi
}

require_command xcodebuild

if [[ "$RUN_POD_INSTALL" == "1" ]]; then
  require_command pod
fi

if [[ "$SKIP_UPLOAD" != "1" ]]; then
  # The example config ships with a placeholder, which would otherwise pass an empty check.
  case "$FIR_TOKEN" in
    ""|*replace_with*|your_token|your_fir_token)
      echo "FIR_TOKEN is required for upload." >&2
      echo "Set it in admin/scripts/build-upload-firim.local.env or pass --token." >&2
      echo "A placeholder value from the example file is not accepted." >&2
      exit 1
      ;;
  esac
fi

FIR_UPLOAD_TOOL=""
resolve_fir_uploader() {
  if [[ -n "$FIR_CLI_BIN" ]]; then
    if command -v "$FIR_CLI_BIN" >/dev/null 2>&1; then
      FIR_CLI_BIN="$(command -v "$FIR_CLI_BIN")"
    elif [[ "$FIR_CLI_BIN" != /* ]]; then
      FIR_CLI_BIN="$ROOT_DIR/$FIR_CLI_BIN"
    fi

    if [[ ! -x "$FIR_CLI_BIN" ]]; then
      echo "FIR_CLI_BIN is not executable: $FIR_CLI_BIN" >&2
      exit 1
    fi
    case "$(basename "$FIR_CLI_BIN")" in
      go-fir-cli*) FIR_UPLOAD_TOOL="go-fir-cli" ;;
      fir*) FIR_UPLOAD_TOOL="fir" ;;
      *)
        echo "FIR_CLI_BIN must point to go-fir-cli or fir." >&2
        exit 1
        ;;
    esac
    return
  fi

  if command -v go-fir-cli >/dev/null 2>&1; then
    FIR_CLI_BIN="$(command -v go-fir-cli)"
    FIR_UPLOAD_TOOL="go-fir-cli"
    return
  fi

  local_fir_cli="$(
    find "$ROOT_DIR/build/tools" -type f -name go-fir-cli 2>/dev/null | sort | tail -n 1 || true
  )"
  if [[ -n "$local_fir_cli" && -x "$local_fir_cli" ]]; then
    FIR_CLI_BIN="$local_fir_cli"
    FIR_UPLOAD_TOOL="go-fir-cli"
    return
  fi

  if command -v fir >/dev/null 2>&1; then
    FIR_CLI_BIN="$(command -v fir)"
    FIR_UPLOAD_TOOL="fir"
    return
  fi

  echo "Missing fir.im uploader." >&2
  echo "Recommended: download go-fir-cli from https://github.com/PGYER/go-fir-cli/releases" >&2
  echo "Fallback: gem install fir-cli" >&2
  exit 1
}

if [[ "$SKIP_UPLOAD" != "1" ]]; then
  resolve_fir_uploader
fi

case "$BUILD_WITH" in
  auto|workspace|project) ;;
  *)
    echo "BUILD_WITH must be auto, workspace, or project." >&2
    exit 2
    ;;
esac

# Xcode deprecated the old export method names; map them instead of failing inside xcodebuild.
case "$EXPORT_METHOD" in
  ad-hoc) EXPORT_METHOD="release-testing" ;;
  development) EXPORT_METHOD="debugging" ;;
  app-store) EXPORT_METHOD="app-store-connect" ;;
esac

case "$EXPORT_METHOD" in
  release-testing|debugging|enterprise|app-store-connect) ;;
  *)
    echo "Unsupported export method: $EXPORT_METHOD" >&2
    echo "Expected one of: release-testing, debugging, enterprise, app-store-connect." >&2
    exit 2
    ;;
esac

STAMP="$(date +%Y%m%d-%H%M%S)"
OUTPUT_DIR="$OUTPUT_ROOT/$STAMP"
ARCHIVE_PATH="$OUTPUT_DIR/$APP_NAME.xcarchive"
EXPORT_PATH="$OUTPUT_DIR/export"
DERIVED_DATA_PATH="$OUTPUT_DIR/DerivedData"
EXPORT_OPTIONS="$OUTPUT_DIR/ExportOptions.plist"
LOG_DIR="$OUTPUT_DIR/logs"
ARCHIVE_LOG="$LOG_DIR/archive.log"
EXPORT_LOG="$LOG_DIR/export.log"
UPLOAD_LOG="$LOG_DIR/fir-upload.log"
UPLOAD_INFO="$OUTPUT_DIR/fir-upload-info.json"

mkdir -p "$EXPORT_PATH" "$DERIVED_DATA_PATH" "$LOG_DIR"

# With `set -E` this trap is inherited by functions and subshells, so any failed
# step reports where it stopped and where the logs are. The marker keeps it to a
# single message when both a subshell and its parent fail.
on_error() {
  local exit_code=$?
  if [[ ! -f "$OUTPUT_DIR/.build-failed" ]]; then
    touch "$OUTPUT_DIR/.build-failed"
    echo >&2
    echo "Build failed at line $1 (exit code $exit_code)." >&2
    echo "Logs: $LOG_DIR" >&2
  fi
}
trap 'on_error $LINENO' ERR

if [[ -z "$CHANGELOG" ]]; then
  GIT_SHA="$(git rev-parse --short HEAD 2>/dev/null || true)"
  # Mark builds from uncommitted changes so the changelog does not claim a clean commit.
  GIT_DIRTY=""
  if [[ -n "$GIT_SHA" ]] && [[ -n "$(git status --porcelain 2>/dev/null || true)" ]]; then
    GIT_DIRTY="-dirty"
  fi
  if [[ -n "$GIT_SHA" ]]; then
    CHANGELOG="Local build $STAMP ($GIT_SHA$GIT_DIRTY)"
  else
    CHANGELOG="Local build $STAMP"
  fi
fi

cat > "$EXPORT_OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>$EXPORT_METHOD</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>teamID</key>
  <string>$TEAM_ID</string>
  <key>stripSwiftSymbols</key>
  <true/>
  <key>compileBitcode</key>
  <false/>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
</dict>
</plist>
PLIST

plutil -lint "$EXPORT_OPTIONS" >/dev/null

build_container_args=()
build_container_name=""

set_workspace_container() {
  build_container_args=(-workspace "$WORKSPACE")
  build_container_name="workspace $WORKSPACE"
}

set_project_container() {
  build_container_args=(-project "$PROJECT")
  build_container_name="project $PROJECT"
}

if [[ "$BUILD_WITH" == "workspace" ]]; then
  set_workspace_container
elif [[ "$BUILD_WITH" == "project" ]]; then
  set_project_container
elif [[ -d "$WORKSPACE" && -f "$WORKSPACE/contents.xcworkspacedata" ]]; then
  set_workspace_container
else
  set_project_container
fi

provisioning_args=()
if [[ "$ALLOW_PROVISIONING_UPDATES" == "1" ]]; then
  provisioning_args=(-allowProvisioningUpdates)
fi

# The system bash is 3.2, which treats an empty array as unbound under `set -u`.
# `${arr[@]+"${arr[@]}"}` expands to nothing when the array is empty.
archive_app() {
  local target_settings=()
  if [[ -n "$TEAM_ID_OVERRIDE" ]]; then
    target_settings+=("DEVELOPMENT_TEAM=$TEAM_ID")
  fi
  if [[ -n "$BUNDLE_ID_OVERRIDE" ]]; then
    target_settings+=("PRODUCT_BUNDLE_IDENTIFIER=$BUNDLE_ID")
  fi

  echo "Archiving with $build_container_name"
  xcodebuild archive \
    "${build_container_args[@]}" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination "generic/platform=iOS" \
    -archivePath "$ARCHIVE_PATH" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    ${target_settings[@]+"${target_settings[@]}"} \
    ${provisioning_args[@]+"${provisioning_args[@]}"} \
    2>&1 | tee "$ARCHIVE_LOG"
}

if [[ "$RUN_POD_INSTALL" == "1" ]]; then
  echo "Running pod install"
  pod install 2>&1 | tee "$LOG_DIR/pod-install.log"
fi

# xcodebuild only reports this after the build has started; fail early with a hint instead.
if [[ "$build_container_name" == workspace* &&
      -f "$ROOT_DIR/Podfile.lock" && -f "$ROOT_DIR/Pods/Manifest.lock" ]] &&
   ! diff -q "$ROOT_DIR/Podfile.lock" "$ROOT_DIR/Pods/Manifest.lock" >/dev/null 2>&1; then
  echo "Pods are out of sync with Podfile.lock." >&2
  echo "Run 'pod install' or start with RUN_POD_INSTALL=1." >&2
  exit 1
fi

if ! archive_app; then
  if [[ "$BUILD_WITH" == "auto" && "$build_container_name" == workspace* ]] &&
     grep -q "is not a workspace file" "$ARCHIVE_LOG"; then
    echo "Workspace was rejected by xcodebuild; retrying with $PROJECT"
    # Keep the failed attempt; archive_app overwrites $ARCHIVE_LOG.
    mv "$ARCHIVE_LOG" "$LOG_DIR/archive-first-attempt.log"
    set_project_container
    archive_app
  else
    # An explicit exit does not fire the ERR trap, so report the logs here.
    echo "Archive failed. Logs: $LOG_DIR" >&2
    exit 1
  fi
fi

echo "Exporting IPA with method: $EXPORT_METHOD"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_OPTIONS" \
  ${provisioning_args[@]+"${provisioning_args[@]}"} \
  2>&1 | tee "$EXPORT_LOG"

IPA_PATH="$(find "$EXPORT_PATH" -maxdepth 1 -name '*.ipa' -print -quit)"
if [[ -z "$IPA_PATH" ]]; then
  echo "No IPA found in $EXPORT_PATH" >&2
  exit 1
fi

echo "IPA: $IPA_PATH"

if [[ "$SKIP_UPLOAD" == "1" ]]; then
  echo "Upload skipped."
  echo "Output directory: $OUTPUT_DIR"
  exit 0
fi

echo "Uploading to fir.im"
echo "Uploader: $FIR_CLI_BIN"

if [[ "$FIR_UPLOAD_TOOL" == "go-fir-cli" ]]; then
  go_fir_args=(-t "$FIR_TOKEN" upload -f "$IPA_PATH" -c "$CHANGELOG" --save-uploaded-info --save-uploaded-file "$UPLOAD_INFO")
  if [[ "$GENERATE_QR" == "1" ]]; then
    go_fir_args+=(--qrcode)
  fi
  if [[ "$FIR_SPECIFIC_RELEASE" == "1" ]]; then
    go_fir_args+=(--specific_release)
  fi

  (
    cd "$OUTPUT_DIR"
    "$FIR_CLI_BIN" "${go_fir_args[@]}"
  ) 2>&1 | tee "$UPLOAD_LOG"
else
  fir_publish_args=(publish "$IPA_PATH" -T "$FIR_TOKEN" -c "$CHANGELOG" --save_uploaded_info)
  if [[ "$FIR_NEED_ANSI_QR" == "1" ]]; then
    fir_publish_args+=(--need_ansi_qrcode)
  fi

  (
    cd "$OUTPUT_DIR"
    "$FIR_CLI_BIN" "${fir_publish_args[@]}"
  ) 2>&1 | tee "$UPLOAD_LOG"
fi

INSTALL_URL="$(
  {
    grep -E '下载页面:|Download' "$UPLOAD_LOG" | grep -Eo 'https?://[^[:space:]]+' || true
    grep -Eo 'https?://([^[:space:]/]+\.)?(fir\.im|betaqr\.com|fir\.xcxwo\.com)/[^[:space:]]+' "$UPLOAD_LOG" || true
    if [[ -f "$UPLOAD_INFO" ]]; then
      grep -Eo 'https?://[^"[:space:]]+' "$UPLOAD_INFO" || true
    fi
  } | tail -n 1
)"

# The uploader's exit code alone is not enough: do not report success when it
# produced neither an install URL nor its upload info file.
if [[ ! -s "$UPLOAD_INFO" && -z "$INSTALL_URL" ]]; then
  echo "Upload finished without an install URL or upload info file." >&2
  echo "Check $UPLOAD_LOG" >&2
  exit 1
fi

QR_PATH=""

if [[ "$FIR_UPLOAD_TOOL" == "go-fir-cli" && -f "$OUTPUT_DIR/qr.png" ]]; then
  QR_PATH="$OUTPUT_DIR/qr.png"
elif [[ "$FIR_UPLOAD_TOOL" == "go-fir-cli" && -f "$OUTPUT_DIR/qrcode.png" ]]; then
  QR_PATH="$OUTPUT_DIR/qrcode.png"
elif [[ -n "$INSTALL_URL" && "$GENERATE_QR" == "1" && "$(command -v qrencode || true)" != "" ]]; then
  QR_PATH="$OUTPUT_DIR/fir-install-qr.png"
  qrencode -o "$QR_PATH" -s 8 "$INSTALL_URL"
fi

echo
echo "Done."
echo "Install URL: ${INSTALL_URL:-not found in uploader output}"
if [[ -n "$QR_PATH" && -f "$QR_PATH" ]]; then
  echo "QR image: $QR_PATH"
  if [[ "$OPEN_QR" == "1" ]]; then
    open "$QR_PATH"
  fi
elif [[ "$GENERATE_QR" == "1" && -n "$INSTALL_URL" ]]; then
  echo "QR image: not generated because qrencode is not installed."
  echo "Install it with: brew install qrencode"
fi
echo "Output directory: $OUTPUT_DIR"
