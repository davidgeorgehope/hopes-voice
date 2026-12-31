#!/usr/bin/env bash
# Static lint gates for the whole repo. CI (.github/workflows/lint.yml) runs exactly this.
#
#   scripts/lint.sh            # swift, kotlin and python
#   scripts/lint.sh swift      # or: kotlin, python (any combination)
#
# Swift and Kotlin tools are downloaded once into .lint-tools/ at pinned versions and checked
# against pinned SHA-256 sums. Python needs ruff and mypy on PATH:
#   pip install -r backend/requirements.txt -r backend/requirements-lint.txt
# Kotlin also needs a JDK (11+) on PATH.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="${LINT_TOOLS_DIR:-$ROOT/.lint-tools}"

SWIFTLINT_VERSION=0.65.1
SWIFTLINT_LINUX_SHA=caeed6f4a679c35539ffaf124f6c4ab4a8416917f7d8796279dc52b74026059d
SWIFTLINT_MACOS_SHA=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
KTLINT_VERSION=2.0.0
KTLINT_SHA=863fb449dff3d682a28eef9d00efec86e7da80228a413a11d235eda7472478e5
DETEKT_VERSION=1.23.8
DETEKT_SHA=ff9f9258879ff2ec4349114740221498afec46a85cf6302c9f80b06eb4429501

fetch() { # url sha256 dest
  local url="$1" sha="$2" dest="$3"
  [ -f "$dest" ] && return 0
  mkdir -p "$(dirname "$dest")"
  curl -fsSL --retry 3 -o "$dest.part" "$url"
  if ! echo "$sha  $dest.part" | shasum -a 256 -c - >/dev/null 2>&1; then
    rm -f "$dest.part"
    echo "checksum mismatch for $url" >&2
    return 1
  fi
  mv "$dest.part" "$dest"
}

lint_swift() {
  local dir="$TOOLS/swiftlint-$SWIFTLINT_VERSION" bin zip="$TOOLS/swiftlint-$SWIFTLINT_VERSION/swiftlint.zip"
  if [ "$(uname -s)" = Darwin ]; then
    bin="$dir/swiftlint"
    fetch "https://github.com/realm/SwiftLint/releases/download/$SWIFTLINT_VERSION/portable_swiftlint.zip" "$SWIFTLINT_MACOS_SHA" "$zip"
  else
    bin="$dir/swiftlint-static"
    fetch "https://github.com/realm/SwiftLint/releases/download/$SWIFTLINT_VERSION/swiftlint_linux_amd64.zip" "$SWIFTLINT_LINUX_SHA" "$zip"
  fi
  [ -x "$bin" ] || { unzip -o -q "$zip" -d "$dir"; chmod +x "$bin"; }
  echo "== swiftlint $SWIFTLINT_VERSION (config: ios/.swiftlint.yml)"
  (cd "$ROOT/ios" && "$bin" lint --strict --quiet)
  echo "== perf-gate hash lock"
  python3 "$ROOT/scripts/check_perfgate_lock.py"
}

lint_kotlin() {
  local ktlint="$TOOLS/ktlint-$KTLINT_VERSION" detekt_dir="$TOOLS/detekt-$DETEKT_VERSION"
  local jar="$detekt_dir/detekt-cli-$DETEKT_VERSION/lib/detekt-cli-$DETEKT_VERSION-all.jar"
  fetch "https://github.com/pinterest/ktlint/releases/download/$KTLINT_VERSION/ktlint" "$KTLINT_SHA" "$ktlint"
  chmod +x "$ktlint"
  fetch "https://github.com/detekt/detekt/releases/download/v$DETEKT_VERSION/detekt-cli-$DETEKT_VERSION.zip" "$DETEKT_SHA" "$detekt_dir/detekt.zip"
  [ -f "$jar" ] || unzip -o -q "$detekt_dir/detekt.zip" -d "$detekt_dir"
  echo "== ktlint $KTLINT_VERSION (config: android/.editorconfig)"
  (cd "$ROOT/android" && "$ktlint" 'app/src/**/*.kt' '*.kts' '!**/build/**')
  echo "== detekt $DETEKT_VERSION (config: android/config/detekt.yml, baseline: android/config/detekt-baseline.xml)"
  (cd "$ROOT/android" && java -jar "$jar" \
    --input app/src --excludes '**/build/**' \
    --config config/detekt.yml --build-upon-default-config \
    --baseline config/detekt-baseline.xml)
}

lint_python() {
  if ! command -v ruff >/dev/null || ! command -v mypy >/dev/null; then
    echo "ruff and mypy are required: pip install -r backend/requirements.txt -r backend/requirements-lint.txt" >&2
    return 1
  fi
  echo "== ruff (config: backend/pyproject.toml)"
  (cd "$ROOT/backend" && ruff check . && ruff check --config "$ROOT/backend/pyproject.toml" "$ROOT/.github/scripts")
  echo "== mypy (config: backend/pyproject.toml)"
  (cd "$ROOT/backend" && mypy && mypy --config-file "$ROOT/backend/pyproject.toml" "$ROOT/.github/scripts")
}

targets=("$@")
[ ${#targets[@]} -gt 0 ] || targets=(swift kotlin python)
for target in "${targets[@]}"; do
  case "$target" in
    swift) lint_swift ;;
    kotlin) lint_kotlin ;;
    python) lint_python ;;
    *) echo "unknown target '$target' (use swift, kotlin or python)" >&2; exit 2 ;;
  esac
done
echo "lint OK: ${targets[*]}"
