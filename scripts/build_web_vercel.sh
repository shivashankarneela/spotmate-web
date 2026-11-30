#!/usr/bin/env bash
set -euo pipefail

# Install Flutter only inside this ephemeral Vercel build.
FLUTTER_HOME="${TMPDIR:-/tmp}/spotmate-flutter-sdk"
if [ ! -x "$FLUTTER_HOME/bin/flutter" ]; then
  git clone --depth 1 --branch stable https://github.com/flutter/flutter.git "$FLUTTER_HOME"
fi
export PATH="$FLUTTER_HOME/bin:$PATH"
export CI=true

flutter --version
flutter config --enable-web
flutter pub get
# Unpack the HaloBerry artwork pack when it is present in the Git tree.
python3 scripts/install_space100_art.py
# Install user-uploaded illustrated avatar posture batches as Flutter assets.
python3 scripts/install_avatar_actions.py
backend_flags=()
if [[ "${VERCEL_ENV:-}" == preview && ( "${VERCEL_GIT_COMMIT_REF:-}" == orbyx/descent-pass-key || ( "${VERCEL_GIT_COMMIT_REF:-}" == orbyx/passkey-login-reset-repair || ( "${VERCEL_GIT_COMMIT_REF:-}" == orbyx/passkey-three-attempt-banner || "${VERCEL_GIT_COMMIT_REF:-}" == orbyx/signup-custom-passkey-existing-users ) ) ) ]]; then
  backend_flags+=(--dart-define=SUPABASE_URL=https://psifvzftfnfhsvjlskte.supabase.co)
  backend_flags+=(--dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_ShFAURZ3zxK20uIqf1SxAg_QTG63Du3)
fi
# Existing Orbyx accounts live on the production Supabase project. The
# existing-user login review branch intentionally uses the application's
# production publishable defaults. Never point it at SpotMate-Test.
if [[ "${VERCEL_ENV:-}" == preview && "${VERCEL_GIT_COMMIT_REF:-}" == orbyx/existing-user-login-production-backend-preview ]]; then
  echo "Orbyx existing-user login preview: using production account database"
fi
flutter build web --release "${backend_flags[@]}" \
  --dart-define="GOOGLE_OAUTH_ENABLED=${GOOGLE_OAUTH_ENABLED:-false}" \
  --dart-define="TENOR_API_KEY=${TENOR_API_KEY:-}" \
  --dart-define="GIPHY_API_KEY=${GIPHY_API_KEY:-}"

# Fail the deployment if Flutter did not emit a usable web bundle.
test -s build/web/main.dart.js
test -s build/web/index.html
