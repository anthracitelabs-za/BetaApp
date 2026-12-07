#!/usr/bin/env bash
# Sign a sideload-only APK; never use production signing credentials.
set -euo pipefail
APK=${1:?Usage: sign_test_apk.sh APK [OUTPUT_APK]}
OUTPUT_APK=${2:-$APK}
TEST_KEYSTORE_B64=${TEST_KEYSTORE_B64:-}
TEST_KEY_PASSWORD=${TEST_KEY_PASSWORD:-}
[[ -f "$APK" ]]
sdk_root=$(sed -n 's/^sdk\.dir=//p' android/local.properties | head -n 1)
sdk_root=${sdk_root:-${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}}
tools="$sdk_root/build-tools/36.0.0"
if [[ ! -x "$tools/apksigner" || ! -x "$tools/zipalign" ]]; then
  sdkmanager="$sdk_root/cmdline-tools/latest/bin/sdkmanager"
  if [[ ! -x "$sdkmanager" ]]; then
    sdkmanager=$(find "$sdk_root/cmdline-tools" -type f -name sdkmanager -print | sort -V | tail -n 1)
  fi
  [[ -n "$sdkmanager" && -x "$sdkmanager" ]]
  "$sdkmanager" --sdk_root="$sdk_root" "build-tools;36.0.0"
fi
[[ -x "$tools/apksigner" ]]
[[ -x "$tools/zipalign" ]]

# This public CI artifact is for sideload testing only.
# Never use production signing credentials in this workflow.
signing_dir=$(mktemp -d "$RUNNER_TEMP/arm64-signing.XXXXXX")
trap 'rm -rf "$signing_dir"' EXIT
umask 077
if [[ -n "$TEST_KEYSTORE_B64" && -n "$TEST_KEY_PASSWORD" ]]; then
  printf '%s' "$TEST_KEYSTORE_B64" | base64 --decode > "$signing_dir/testing.p12"
  echo "mode=persistent" >> "$GITHUB_OUTPUT"
elif [[ -z "$TEST_KEYSTORE_B64" && -z "$TEST_KEY_PASSWORD" ]]; then
  echo "::warning::Persistent testing key not configured; this build uses a temporary certificate."
  export TEST_KEY_PASSWORD
  TEST_KEY_PASSWORD=$(openssl rand -hex 24)
  echo "::add-mask::$TEST_KEY_PASSWORD"
  keytool -genkeypair -noprompt -storetype PKCS12 \
    -keystore "$signing_dir/testing.p12" \
    -storepass:env TEST_KEY_PASSWORD -keypass:env TEST_KEY_PASSWORD \
    -alias betaapp-testing -keyalg RSA -keysize 2048 \
    -validity 365 -dname "CN=BetaApp CI Testing"
  echo "mode=ephemeral" >> "$GITHUB_OUTPUT"
else
  echo "::error::Both persistent testing signing secrets must be configured."
  exit 1
fi

"$tools/zipalign" -P 16 -f 4 "$APK" "$signing_dir/aligned.apk"
"$tools/apksigner" sign \
  --ks "$signing_dir/testing.p12" --ks-key-alias betaapp-testing \
  --ks-pass env:TEST_KEY_PASSWORD --key-pass env:TEST_KEY_PASSWORD \
  --out "$signing_dir/signed.apk" "$signing_dir/aligned.apk"
"$tools/apksigner" verify --verbose --print-certs "$signing_dir/signed.apk"
"$tools/zipalign" -c -P 16 4 "$signing_dir/signed.apk"
mv "$signing_dir/signed.apk" "$OUTPUT_APK"
sha256sum "$OUTPUT_APK"
