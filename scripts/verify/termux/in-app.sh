#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

report="$HOME/rea-ci"
exec > "$report/run.log" 2>&1
# Publish the result only after all commands have settled. The host reads it as
# root; no shared-storage permission or helper Android application is needed.
trap 'result=$?; printf "%s\n" "$result" > "$report/status"' EXIT
set -x
[[ "$(id -u)" != 0 ]]
export DEBIAN_FRONTEND=noninteractive
export HUSKY=0
# Apply noninteractive conffile policy to every package transaction, including
# dependency upgrades triggered by installing Chromium.
apt_ci() {
  apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" "$@" </dev/null
}
apt_ci update
apt_ci upgrade
apt_ci install nodejs-lts npm git x11-repo termux-exec
apt_ci update
apt_ci install chromium
mkdir -p "$report/source"
tar -xf "$report/source.tar" -C "$report/source"
cd "$report/source"
node -e 'if (process.platform !== "android") throw new Error("Expected Android Node.js")'
# Experimental fork: Termux rolling packages may be newer than .nvmrc.
# Accept only the Node 24 LTS line at or above the pinned minimum; npm stays pinned.
node -e 'const expected = require("node:fs").readFileSync(".nvmrc", "utf8").trim().replace(/^v/, ""); const actual = process.versions.node; const [major, minor, patch] = actual.split(".").map(Number); const [em, en, ep] = expected.split(".").map(Number); if (major !== 24 || em !== 24 || minor < en || (minor === en && patch < ep)) throw new Error(`Unsupported Termux Node ${actual}; expected Node 24 >= ${expected}`); console.log(`Experimental Node compatibility: ${actual}; pinned baseline: ${expected}`)'
# Android uses Termux's Bionic-linked Node distribution; the desktop .nvmrc
# binary cannot run here. Keep npm at the repository's exact pinned version.
npm install --prefix "$report/toolchain" --no-package-lock --ignore-scripts \
  "$(node -p 'JSON.parse(require("node:fs").readFileSync("package.json", "utf8")).packageManager')"
# npm's upstream env shebang may not resolve on Android. Use the native
# Termux interpreter explicitly, including when npm is called by child scripts.
mkdir -p "$report/toolchain/bin"
cat > "$report/toolchain/bin/npm" <<EOF
#!$PREFIX/bin/bash
exec "$PREFIX/bin/node" "$report/toolchain/node_modules/npm/bin/npm-cli.js" "\$@"
EOF
chmod 755 "$report/toolchain/bin/npm"
export PATH="$report/toolchain/bin:$PATH"
node --version
npm --version
dpkg-query -W nodejs-lts chromium termux-exec
npm ci
npm run build:termux
unset PLAYWRIGHT_BROWSERS_PATH npm_config_playwright_browsers_path npm_package_config_playwright_browsers_path
node scripts/verify/termux/browser.mjs
