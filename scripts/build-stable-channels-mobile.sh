#!/usr/bin/env bash
# Build the Stable Channels mobile release from the committed source and Cargo.lock.
set -euo pipefail
cd "$(dirname "$0")/.."
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-3}"
export CARGO_PROFILE_RELEASE_SMALLER_LTO=false
export CARGO_PROFILE_RELEASE_SMALLER_CODEGEN_UNITS=16
# Rust <1.99's strip=debuginfo can produce invalid proc-macro dylibs on macOS 27.
export CARGO_PROFILE_RELEASE_SMALLER_STRIP=none
export MACOSX_DEPLOYMENT_TARGET=12.0
export IPHONEOS_DEPLOYMENT_TARGET=17.0
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-target}"
TARGET_DIR="$CARGO_TARGET_DIR"
PROFILE=release-smaller
FEATURES=uniffi-default
VERSION=0.8.0-rc.1-sc.1
BUILD_HOST=$(rustc -vV | sed -n "s/^host: //p")
bindgen() {
  if [ -n "${UNIFFI_BINDGEN:-}" ]; then "$UNIFFI_BINDGEN" "$@"
  else cargo run --locked --manifest-path bindings/uniffi-bindgen/Cargo.toml -- "$@"; fi
}
build() {
  if [ "$1" = "$BUILD_HOST" ]; then
    RUSTFLAGS='--cfg tokio_unstable' cargo build --profile "$PROFILE" --no-default-features --features "$FEATURES" --locked
    mkdir -p "$TARGET_DIR/$1/$PROFILE"
    cp "$TARGET_DIR/$PROFILE/libldk_node.a" "$TARGET_DIR/$1/$PROFILE/libldk_node.a"
  else
    RUSTFLAGS='--cfg tokio_unstable' cargo build --profile "$PROFILE" --no-default-features --features "$FEATURES" --locked --target "$1"
  fi
}
case "${1:-}" in
  swift)
    for target in aarch64-apple-ios-sim aarch64-apple-ios x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin; do build "$target"; done
    OUT=$TARGET_DIR/stable-channels-swift
    mkdir -p "$OUT" bindings/swift/Sources/LDKNode
    bindgen generate bindings/ldk_node.udl --lib-file "$TARGET_DIR/aarch64-apple-darwin/$PROFILE/libldk_node.a" --language swift --no-format --out-dir "$OUT"
    { echo 'import SystemConfiguration'; sed 's/[[:blank:]]*$//' "$OUT/LDKNode.swift"; } > bindings/swift/Sources/LDKNode/LDKNode.swift
    FRAMEWORK=bindings/swift/LDKNodeFFI.xcframework
    for slice in ios-arm64 ios-arm64_x86_64-simulator macos-arm64_x86_64; do cp "$OUT/LDKNodeFFI.h" "$FRAMEWORK/$slice/LDKNodeFFI.framework/Headers/"; done
    cp "$TARGET_DIR/aarch64-apple-ios/$PROFILE/libldk_node.a" "$FRAMEWORK/ios-arm64/LDKNodeFFI.framework/LDKNodeFFI"
    lipo -create "$TARGET_DIR/aarch64-apple-ios-sim/$PROFILE/libldk_node.a" "$TARGET_DIR/x86_64-apple-ios/$PROFILE/libldk_node.a" -output "$FRAMEWORK/ios-arm64_x86_64-simulator/LDKNodeFFI.framework/LDKNodeFFI"
    lipo -create "$TARGET_DIR/aarch64-apple-darwin/$PROFILE/libldk_node.a" "$TARGET_DIR/x86_64-apple-darwin/$PROFILE/libldk_node.a" -output "$FRAMEWORK/macos-arm64_x86_64/LDKNodeFFI.framework/LDKNodeFFI"
    ditto -c -k --sequesterRsrc --keepParent "$FRAMEWORK" bindings/swift/LDKNodeFFI.xcframework.zip
    ;;
  android)
    SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
    NDK="${ANDROID_NDK_ROOT:-$(ls -d "$SDK"/ndk/* | sort -V | tail -1)}"
    case "$OSTYPE" in darwin*) HOST=darwin-x86_64 ;; *) HOST=linux-x86_64 ;; esac
    CLANG="$NDK/toolchains/llvm/prebuilt/$HOST/bin"
    for entry in arm64-v8a:aarch64-linux-android:aarch64-linux-android26-clang armeabi-v7a:armv7-linux-androideabi:armv7a-linux-androideabi26-clang x86_64:x86_64-linux-android:x86_64-linux-android26-clang; do
      IFS=: read -r abi target compiler <<< "$entry"
      var=$(echo "$target" | tr 'a-z-' 'A-Z_')
      env "CARGO_TARGET_${var}_LINKER=$CLANG/$compiler" "CC_${target//-/_}=$CLANG/$compiler" "AR_${target//-/_}=$CLANG/llvm-ar" RUSTFLAGS='--cfg tokio_unstable -C link-args=-Wl,-z,max-page-size=16384,-z,common-page-size=16384' cargo build --profile "$PROFILE" --no-default-features --features "$FEATURES" --locked --target "$target"
      mkdir -p "bindings/kotlin/ldk-node-android/lib/src/main/jniLibs/$abi"
      cp "$TARGET_DIR/$target/$PROFILE/libldk_node.so" "bindings/kotlin/ldk-node-android/lib/src/main/jniLibs/$abi/"
    done
    bindgen generate bindings/ldk_node.udl --lib-file "$TARGET_DIR/aarch64-linux-android/$PROFILE/libldk_node.so" --language kotlin --config uniffi-android.toml --no-format --out-dir bindings/kotlin/ldk-node-android/lib/src/main/kotlin
    (cd bindings/kotlin/ldk-node-android && ./gradlew :lib:assembleRelease)
    cp bindings/kotlin/ldk-node-android/lib/build/outputs/aar/lib-release.aar "ldk-node-android-$VERSION.aar"
    ;;
  *) echo 'usage: build-stable-channels-mobile.sh swift|android' >&2; exit 2 ;;
esac
