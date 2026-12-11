#!/bin/bash
# KaChow Reader deploy script.
#
# Platforms:
#   iOS     — flutter build → xcodebuild archive/export → upload to App Store Connect
#             (TestFlight). Signing works WITHOUT a logged-in Xcode account: the
#             ASC API key from .env.local drives -allowProvisioningUpdates.
#   macOS   — flutter build macos --release (build only, .app reported at the end)
#   Android — flutter build apk --release (build only, debug-signed for now)
#   Web     — flutter build web --release (build only, no hosting configured)
#
# Default (no flags, TTY): interactive checkbox picker — ↑/↓ move, space toggles,
# enter confirms. With no TTY (CI): iOS only.
#
# See ./deploy.sh -h for flags.

set -uo pipefail

SCRIPT_START_TIME=$(date +%s)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ----- flags -----
SKIP_VERSION_BUMP=false
# Build-time config (public OAuth client ids etc.). Generated.xcconfig keeps
# these for the Xcode archive step too.
DART_DEFINES=""
[ -f config/social.json ] && DART_DEFINES="--dart-define-from-file=config/social.json"
RUN_IOS=false
RUN_MACOS=false
RUN_ANDROID=false
RUN_WEB=false
RUN_UPLOAD=true
RUN_GIT=true
DRY_RUN=false
TARGET_FLAG_PROVIDED=false

print_help() {
    cat <<EOF
Usage: ./deploy.sh [flags]

Default (no flags, TTY): interactive checkbox picker for platforms.
With no TTY (CI): iOS only (build + TestFlight upload).

Platform flags (any of these skips the picker; combine freely):
  --ios                 Build iOS + upload to App Store Connect.
  --macos               Build macOS .app (release).
  --android             Build Android release APK.
  --web                 Build Flutter web bundle.
  --all                 All of the above.

Other flags:
  --skip-version-bump   Re-ship the same version (e.g. after fixing a build issue).
  --no-upload           Build/export the iOS IPA but do NOT upload to App Store Connect.
  --no-git              Don't commit/push the version bump.
  --dry                 Same as --no-upload --no-git --skip-version-bump.
                        Use this to test the build path end-to-end without side effects.
  -h, --help            Show this help.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --ios)     RUN_IOS=true;     TARGET_FLAG_PROVIDED=true ;;
        --macos)   RUN_MACOS=true;   TARGET_FLAG_PROVIDED=true ;;
        --android) RUN_ANDROID=true; TARGET_FLAG_PROVIDED=true ;;
        --web)     RUN_WEB=true;     TARGET_FLAG_PROVIDED=true ;;
        --all)
            RUN_IOS=true; RUN_MACOS=true; RUN_ANDROID=true; RUN_WEB=true
            TARGET_FLAG_PROVIDED=true
            ;;
        --skip-version-bump) SKIP_VERSION_BUMP=true ;;
        --no-upload)         RUN_UPLOAD=false ;;
        --no-git)            RUN_GIT=false ;;
        --dry)
            DRY_RUN=true
            RUN_UPLOAD=false
            RUN_GIT=false
            SKIP_VERSION_BUMP=true
            ;;
        -h|--help) print_help; exit 0 ;;
        *) echo "❌ Unknown flag: $1"; print_help; exit 1 ;;
    esac
    shift
done

# ----- interactive checkbox picker -----
# Space toggles, enter confirms, ↑/↓ (or j/k) move, a = toggle all, q = abort.
# Reads keys from /dev/tty so it also works when stdout is piped.
checkbox_picker() {
    local labels=(
        "iOS      — build + upload to TestFlight"
        "macOS    — build .app (release)"
        "Android  — build release APK"
        "Web      — build web bundle"
    )
    local checked=(true false false false)
    local count=${#labels[@]}
    local cursor=0
    local key rest i box marker

    printf "Select platforms  (space = toggle, enter = confirm, ↑/↓ = move, a = all, q = quit)\n" >/dev/tty
    tput civis 2>/dev/null || true

    draw() {
        for i in $(seq 0 $((count - 1))); do
            [ "${checked[$i]}" = true ] && box="[x]" || box="[ ]"
            [ "$i" -eq "$cursor" ] && marker="❯" || marker=" "
            printf "  %s %s %s\033[K\n" "$marker" "$box" "${labels[$i]}" >/dev/tty
        done
    }

    erase() {
        printf "\033[%dA" "$count" >/dev/tty
    }

    draw
    while true; do
        IFS= read -rsn1 key </dev/tty
        case "$key" in
            " ")
                [ "${checked[$cursor]}" = true ] && checked[$cursor]=false || checked[$cursor]=true
                ;;
            "")  # enter
                if [ "${checked[0]}" = true ] || [ "${checked[1]}" = true ] || \
                   [ "${checked[2]}" = true ] || [ "${checked[3]}" = true ]; then
                    break
                fi
                printf "\a" >/dev/tty  # nothing selected — bell, keep going
                ;;
            $'\x1b')
                # -t must be an integer on macOS's bash 3.2; a real arrow key
                # delivers its 2 remaining bytes instantly so this never waits.
                IFS= read -rsn2 -t 1 rest </dev/tty || rest=""
                case "$rest" in
                    "[A") cursor=$(( (cursor + count - 1) % count )) ;;
                    "[B") cursor=$(( (cursor + 1) % count )) ;;
                esac
                ;;
            k) cursor=$(( (cursor + count - 1) % count )) ;;
            j) cursor=$(( (cursor + 1) % count )) ;;
            a)
                for i in $(seq 0 $((count - 1))); do checked[$i]=true; done
                ;;
            q)
                tput cnorm 2>/dev/null || true
                echo "Aborted." >/dev/tty
                exit 0
                ;;
        esac
        erase
        draw
    done
    tput cnorm 2>/dev/null || true

    RUN_IOS=${checked[0]}
    RUN_MACOS=${checked[1]}
    RUN_ANDROID=${checked[2]}
    RUN_WEB=${checked[3]}
    echo "" >/dev/tty
}

if [ "$TARGET_FLAG_PROVIDED" = false ]; then
    if ( : </dev/tty ) 2>/dev/null; then
        checkbox_picker
    else
        # CI / no TTY: iOS is the only platform with a real deploy destination.
        RUN_IOS=true
    fi
fi

[ "$RUN_IOS" = false ] && RUN_UPLOAD=false

echo "🚀 KaChow Reader deploy"
echo "  • iOS build:        $([ "$RUN_IOS" = true ] && echo yes || echo no)"
echo "  • Upload to ASC:    $([ "$RUN_UPLOAD" = true ] && echo yes || echo no)"
echo "  • macOS build:      $([ "$RUN_MACOS" = true ] && echo yes || echo no)"
echo "  • Android build:    $([ "$RUN_ANDROID" = true ] && echo yes || echo no)"
echo "  • Web build:        $([ "$RUN_WEB" = true ] && echo yes || echo no)"
echo "  • Version bump:     $([ "$SKIP_VERSION_BUMP" = false ] && echo yes || echo no)"
echo "  • Git commit/push:  $([ "$RUN_GIT" = true ] && echo yes || echo no)"
[ "$DRY_RUN" = true ] && echo "  • Mode: DRY (no side effects)"
echo ""

# ----- spinner helpers -----
function finish { tput cnorm 2>/dev/null || true; }
trap finish EXIT

spinner() {
    local pid=$1
    local message="$2"
    local delay=0.1
    local spinstr='|/-\'
    tput civis 2>/dev/null || true
    while kill -0 "$pid" 2>/dev/null; do
        for i in $(seq 0 $((${#spinstr} - 1))); do
            tput sc 2>/dev/null
            tput cup $(($(tput lines) - 1)) 0 2>/dev/null
            printf "%s %s" "${spinstr:$i:1}" "$message"
            tput rc 2>/dev/null
            sleep "$delay"
        done
    done
    tput sc 2>/dev/null
    tput cup $(($(tput lines) - 1)) 0 2>/dev/null
    printf "   %s\n" "$message"
    tput rc 2>/dev/null
    tput cnorm 2>/dev/null || true
}

run_with_spinner() {
    local description="$1"
    shift
    echo "$description..."
    "$@" &
    local pid=$!
    spinner "$pid" "$description"
    wait "$pid"
    local exit_code=$?
    if [ $exit_code -eq 0 ]; then
        echo "  ✅ $description"
    else
        echo "  ❌ $description failed (exit $exit_code)"
        exit $exit_code
    fi
}

# Load a dotenv file into the environment without running values through bash
# command interpretation. `source .env.local` chokes on values containing
# unquoted '|', '&', ';', '$()' etc. — common in keys/secrets. This loader:
#   - skips blanks and # comments
#   - strips matched surrounding "..." or '...'
#   - expands $VAR / ${VAR} / ${VAR:-default} (so $HOME paths still work)
#   - neutralizes command substitution and backticks
load_env_file() {
    local file="$1"
    [ -f "$file" ] || return 1
    local line key value stripped first last safe
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        stripped="${line#"${line%%[![:space:]]*}"}"
        [ -z "$stripped" ] && continue
        [ "${stripped:0:1}" = "#" ] && continue
        [[ "$line" != *=* ]] && continue
        key="${line%%=*}"
        value="${line#*=}"
        key="${key//[[:space:]]/}"
        key="${key#export}"
        [ -z "$key" ] && continue
        if [ ${#value} -ge 2 ]; then
            first="${value:0:1}"
            last="${value: -1}"
            if { [ "$first" = '"' ] && [ "$last" = '"' ]; } || \
               { [ "$first" = "'" ] && [ "$last" = "'" ]; }; then
                value="${value:1:${#value}-2}"
            fi
        fi
        safe="${value//\\/\\\\}"
        safe="${safe//\"/\\\"}"
        safe="${safe//\`/\\\`}"
        safe="${safe//\$(/\\\$(}"
        eval "value=\"$safe\""
        export "$key=$value"
    done < "$file"
}

# ----- environment validation -----
validate_environment() {
    echo "🔐 Validating environment..."

    if { [ "$RUN_IOS" = true ] || [ "$RUN_MACOS" = true ]; } && [[ "$OSTYPE" != "darwin"* ]]; then
        echo "❌ iOS/macOS builds must run on macOS."
        exit 1
    fi

    [ -f ".env.local" ] && load_env_file .env.local

    check_key() {
        local key_name=$1
        local key_value=${!key_name:-}
        if [ -z "$key_value" ]; then
            echo "❌ Missing $key_name in .env.local"
            exit 1
        fi
        if [[ "$key_value" == *"replace-with-"* ]] || [[ "$key_value" == *"your_"*"_here"* ]]; then
            echo "❌ $key_name still has a placeholder value in .env.local"
            exit 1
        fi
    }

    # Resolve the ASC API key path whenever it's configured — the iOS archive
    # and export steps use it for signing even on --dry / --no-upload runs, so
    # nothing here depends on a logged-in Xcode account.
    # Override APP_STORE_CONNECT_KEY_DIR in .env.local if your key isn't at the
    # default path (e.g. when juggling keys across multiple Apple Developer teams).
    local key_dir="${APP_STORE_CONNECT_KEY_DIR:-$HOME/.appstoreconnect/private_keys}"
    if [ -n "${APP_STORE_CONNECT_KEY_ID:-}" ]; then
        P8_FILE_PATH="$key_dir/AuthKey_$APP_STORE_CONNECT_KEY_ID.p8"
    fi

    if [ "$RUN_UPLOAD" = true ]; then
        if [ ! -f ".env.local" ]; then
            echo "❌ Missing .env.local at project root (needed for App Store Connect upload)."
            echo "   Copy .env.local.example to .env.local and fill in values."
            exit 1
        fi
        check_key APP_STORE_CONNECT_KEY_ID
        check_key APP_STORE_CONNECT_ISSUER_ID
        if [ ! -f "$P8_FILE_PATH" ]; then
            echo "❌ App Store Connect API key not found at:"
            echo "   $P8_FILE_PATH"
            echo "   Download the .p8 from App Store Connect → Users and Access → Keys"
            echo "   and place it there, or set APP_STORE_CONNECT_KEY_DIR in .env.local."
            exit 1
        fi
    fi

    if [ "$RUN_IOS" = true ] && [ ! -f "ios/ExportOptions.plist" ]; then
        echo "❌ Missing ios/ExportOptions.plist (needed for xcodebuild -exportArchive)."
        exit 1
    fi

    echo "  ✅ Environment OK"
}

validate_environment

# ----- Flutter prep -----
run_with_spinner "Flutter clean" flutter clean
run_with_spinner "Flutter pub get" flutter pub get
run_with_spinner "Running build_runner (drift codegen)" \
    dart run build_runner build --delete-conflicting-outputs

# ----- Version bump -----
NEW_VERSION=""
if [ "$SKIP_VERSION_BUMP" = false ]; then
    echo "📝 Bumping version..."
    VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
    echo "  • Current: $VERSION"

    MAJOR=$(echo "$VERSION" | cut -d. -f1)
    MINOR=$(echo "$VERSION" | cut -d. -f2)
    PATCH=$(echo "$VERSION" | cut -d. -f3 | cut -d+ -f1)
    BUILD=$(echo "$VERSION" | cut -d+ -f2)

    NEW_PATCH=$((PATCH + 1))
    NEW_BUILD=$((BUILD + 1))
    NEW_VERSION="$MAJOR.$MINOR.$NEW_PATCH+$NEW_BUILD"

    echo "  • New:     $NEW_VERSION"
    sed -i '' "s/^version: .*/version: $NEW_VERSION/" pubspec.yaml
    echo "  ✅ pubspec.yaml updated"
    sed -i '' "s/^const String kAppVersion = '.*';/const String kAppVersion = '$MAJOR.$MINOR.$NEW_PATCH';/" lib/core/constants.dart
    echo "  ✅ kAppVersion updated"
    sed -i '' "s/^const String kAppBuild = '.*';/const String kAppBuild = '$NEW_BUILD';/" lib/core/constants.dart
else
    NEW_VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
    echo "⏭️  Skipping version bump — using $NEW_VERSION"
fi

# ----- iOS build -----
IOS_BUILD_TIME=0
IPA_PATH=""
if [ "$RUN_IOS" = true ]; then
    IOS_START_TIME=$(date +%s)
    echo "🍎 Starting iOS build..."

    echo "  • CocoaPods install"
    (
        cd ios
        pod install >/tmp/kachow_pod_install.log 2>&1
        POD_STATUS=$?
        if [ $POD_STATUS -ne 0 ]; then
            echo "  ⚠️  pod install failed, retrying after 'pod repo update'..."
            pod repo update >/tmp/kachow_pod_repo_update.log 2>&1
            pod install >/tmp/kachow_pod_install_retry.log 2>&1
            POD_STATUS=$?
        fi
        if [ $POD_STATUS -ne 0 ]; then
            echo "❌ CocoaPods install failed. Logs:"
            echo "   /tmp/kachow_pod_install.log"
            echo "   /tmp/kachow_pod_repo_update.log"
            echo "   /tmp/kachow_pod_install_retry.log"
            exit 1
        fi
    ) || exit 1
    echo "  ✅ Pods installed"

    # Refreshes Generated.xcconfig with the current pubspec version — this is what
    # fixes "Xcode archived the old version after I bumped pubspec".
    run_with_spinner "Building Flutter for iOS (release)" \
        flutter build ios --release --no-codesign $DART_DEFINES

    # Pass the App Store Connect API key to xcodebuild so automatic signing
    # can create/download the Apple Distribution cert + provisioning profiles
    # WITHOUT a logged-in Xcode account. Without these flags archive/export die
    # with "No Accounts / No signing certificate iOS Distribution found" on
    # any machine where Xcode → Settings → Accounts is empty (e.g. CI, or
    # after an Xcode/macOS update drops the account). Falls back to plain
    # automatic signing when the creds aren't available.
    AUTH_FLAGS=()
    if [ -n "${P8_FILE_PATH:-}" ] && [ -f "${P8_FILE_PATH:-}" ] \
        && [ -n "${APP_STORE_CONNECT_KEY_ID:-}" ] \
        && [ -n "${APP_STORE_CONNECT_ISSUER_ID:-}" ]; then
        AUTH_FLAGS=(
            -authenticationKeyPath "$P8_FILE_PATH"
            -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID"
            -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID"
        )
        echo "  • Signing will authenticate to App Store Connect via API key (no Xcode account needed)"
    else
        echo "  ⚠️  No ASC API key resolved — signing relies on a logged-in Xcode account"
    fi

    run_with_spinner "Creating Xcode archive" \
        xcodebuild -workspace ios/Runner.xcworkspace \
            -scheme Runner \
            -configuration Release \
            -archivePath build/Runner.xcarchive \
            archive \
            -destination 'generic/platform=iOS' \
            -allowProvisioningUpdates \
            ${AUTH_FLAGS[@]+"${AUTH_FLAGS[@]}"}

    run_with_spinner "Exporting IPA" \
        env PATH="/usr/bin:$PATH" xcodebuild -exportArchive \
            -archivePath build/Runner.xcarchive \
            -exportPath build/ios \
            -exportOptionsPlist ios/ExportOptions.plist \
            -allowProvisioningUpdates \
            ${AUTH_FLAGS[@]+"${AUTH_FLAGS[@]}"}

    # The IPA is named after CFBundleName, not PRODUCT_NAME, so we glob for it
    # rather than hardcoding "Runner.ipa".
    IPA_PATH="$(find build/ios -maxdepth 1 -type f -name '*.ipa' | head -n 1)"
    if [ -z "$IPA_PATH" ] || [ ! -f "$IPA_PATH" ]; then
        echo "❌ No .ipa found in build/ios/ after export"
        ls -la build/ios/ || true
        exit 1
    fi
    echo "  ✅ IPA at $IPA_PATH"

    # ----- Upload -----
    if [ "$RUN_UPLOAD" = true ]; then
        run_with_spinner "Uploading to App Store Connect" \
            xcrun altool --upload-app \
                --type ios \
                --file "$IPA_PATH" \
                --apiKey "$APP_STORE_CONNECT_KEY_ID" \
                --apiIssuer "$APP_STORE_CONNECT_ISSUER_ID" \
                --apiKeyPath "$P8_FILE_PATH"
    else
        echo "⏭️  Skipping App Store Connect upload (--no-upload)"
    fi

    IOS_END_TIME=$(date +%s)
    IOS_BUILD_TIME=$((IOS_END_TIME - IOS_START_TIME))
fi

# ----- macOS build -----
MACOS_BUILD_TIME=0
MACOS_APP_PATH=""
if [ "$RUN_MACOS" = true ]; then
    MACOS_START_TIME=$(date +%s)
    echo "🖥️  Starting macOS build..."

    run_with_spinner "Building Flutter for macOS (release)" flutter build macos --release

    MACOS_APP_PATH="$(find build/macos/Build/Products/Release -maxdepth 1 -type d -name '*.app' | head -n 1)"
    if [ -z "$MACOS_APP_PATH" ]; then
        echo "❌ No .app found in build/macos/Build/Products/Release/"
        exit 1
    fi
    echo "  ✅ App at $MACOS_APP_PATH"

    MACOS_END_TIME=$(date +%s)
    MACOS_BUILD_TIME=$((MACOS_END_TIME - MACOS_START_TIME))
fi

# ----- Android build -----
ANDROID_BUILD_TIME=0
APK_PATH=""
if [ "$RUN_ANDROID" = true ]; then
    ANDROID_START_TIME=$(date +%s)
    echo "🤖 Starting Android build..."

    run_with_spinner "Building Android APK (release)" flutter build apk --release $DART_DEFINES

    APK_PATH="build/app/outputs/flutter-apk/app-release.apk"
    if [ ! -f "$APK_PATH" ]; then
        echo "❌ No APK found at $APK_PATH"
        exit 1
    fi
    echo "  ✅ APK at $APK_PATH"
    echo "  ⚠️  APK is debug-signed — set up a release keystore before shipping to Play."

    ANDROID_END_TIME=$(date +%s)
    ANDROID_BUILD_TIME=$((ANDROID_END_TIME - ANDROID_START_TIME))
fi

# ----- Web build -----
WEB_BUILD_TIME=0
if [ "$RUN_WEB" = true ]; then
    WEB_START_TIME=$(date +%s)
    echo "🌐 Starting web build..."

    run_with_spinner "Building Flutter for web" flutter build web --release

    echo "  ✅ Web bundle at build/web/ (no hosting configured — deploy it manually)"

    WEB_END_TIME=$(date +%s)
    WEB_BUILD_TIME=$((WEB_END_TIME - WEB_START_TIME))
fi

# ----- Git -----
if [ "$RUN_GIT" = true ] && [ "$SKIP_VERSION_BUMP" = false ]; then
    echo "🔄 Git commit + push..."
    if [ -n "$(git status --porcelain pubspec.yaml lib/core/constants.dart)" ]; then
        git add pubspec.yaml lib/core/constants.dart
        git commit -m "chore: bump version to $NEW_VERSION"
        CURRENT_BRANCH=$(git branch --show-current)
        echo "  • Pushing to origin/$CURRENT_BRANCH..."
        if git push origin "$CURRENT_BRANCH"; then
            echo "  ✅ Pushed"
        else
            echo "  ⚠️  git push failed. Commit is local; push manually with:"
            echo "       git push origin $CURRENT_BRANCH"
        fi
    else
        echo "  • pubspec.yaml has no changes, nothing to commit"
    fi
elif [ "$RUN_GIT" = false ]; then
    echo "⏭️  Skipping git commit/push (--no-git)"
fi

# ----- Summary -----
SCRIPT_END_TIME=$(date +%s)
TOTAL_TIME=$((SCRIPT_END_TIME - SCRIPT_START_TIME))

echo ""
echo "✨ Deploy complete"
echo "  📱 Version:        $NEW_VERSION"
if [ "$RUN_IOS" = true ]; then
    [ "$RUN_UPLOAD" = true ] && echo "  🍎 Uploaded to:    App Store Connect (TestFlight will show the build in a few minutes)"
    [ "$RUN_UPLOAD" = false ] && echo "  📦 IPA available:  $IPA_PATH"
fi
[ "$RUN_MACOS" = true ]   && echo "  🖥️  macOS app:      $MACOS_APP_PATH"
[ "$RUN_ANDROID" = true ] && echo "  🤖 Android APK:    $APK_PATH"
[ "$RUN_WEB" = true ]     && echo "  🌐 Web bundle:     build/web/"
echo ""
echo "⏱️  Timing:"
[ "$RUN_IOS" = true ]     && echo "  🍎 iOS build:      ${IOS_BUILD_TIME}s"
[ "$RUN_MACOS" = true ]   && echo "  🖥️  macOS build:    ${MACOS_BUILD_TIME}s"
[ "$RUN_ANDROID" = true ] && echo "  🤖 Android build:  ${ANDROID_BUILD_TIME}s"
[ "$RUN_WEB" = true ]     && echo "  🌐 Web build:      ${WEB_BUILD_TIME}s"
echo "  📊 Total:          ${TOTAL_TIME}s"
