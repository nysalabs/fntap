#!/bin/bash
# Релиз FnTap: универсальная сборка, плоский архив в build/dist/ с двумя
# исполняемыми файлами, контрольная сумма в формате shasum и черновик
# формулы Homebrew рядом. Печатает в stdout только hex sha256 архива.
#   ./scripts/release.sh
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="0.1.0"
ARCHIVE="fntap-${VERSION}-macos-universal.tar.gz"
DIST="build/dist"
FORMULA_DIR="${DIST}/homebrew-tap/Formula"

mkdir -p "${DIST}"
BUILD_LOG="build/.release-build.$$"
trap 'rm -f "${BUILD_LOG}"' EXIT
if ! ./build.sh >"${BUILD_LOG}" 2>&1; then
  cat "${BUILD_LOG}" >&2
  echo "release.sh: ./build.sh failed" >&2
  exit 1
fi
rm -f "${BUILD_LOG}"
trap - EXIT

STAGE="${DIST}/.stage.$$"
mkdir -p "${STAGE}"
trap 'rm -rf "${STAGE}"' EXIT
cp build/fntap "${STAGE}/fntap"
cp build/fntap-fnusage "${STAGE}/fntap-fnusage"
chmod 755 "${STAGE}/fntap" "${STAGE}/fntap-fnusage"
touch -t 202001010000 "${STAGE}/fntap" "${STAGE}/fntap-fnusage"

tar --uid 0 --gid 0 --uname root --gname wheel -cf - -C "${STAGE}" fntap fntap-fnusage \
  | gzip -n > "${DIST}/${ARCHIVE}"
rm -rf "${STAGE}"
trap - EXIT

HEX="$(shasum -a 256 "${DIST}/${ARCHIVE}" | awk '{print $1}')"
printf '%s  %s\n' "${HEX}" "${ARCHIVE}" > "${DIST}/${ARCHIVE}.sha256"

mkdir -p "${FORMULA_DIR}"
cat > "${FORMULA_DIR}/fntap.rb" <<FORMULA
class Fntap < Formula
  desc "Switch keyboard layouts with a single tap of the Globe key"
  homepage "https://github.com/nysalabs/fntap"
  version "${VERSION}"
  url "https://github.com/nysalabs/fntap/releases/download/v${VERSION}/${ARCHIVE}"
  sha256 "${HEX}"
  license "MIT"

  def install
    bin.install "fntap"
    libexec.install "fntap-fnusage"
  end

  test do
    assert_match "fntap ${VERSION}", shell_output("#{bin}/fntap --version")
  end
end
FORMULA

printf '%s\n' "${HEX}"
