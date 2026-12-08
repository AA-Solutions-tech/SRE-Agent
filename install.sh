#!/bin/sh
# Install the SRE Agent from the apt or dnf repository. One line (the repo adds the right address when it is published):
#
#   curl -fsSL https://aa-solutions-tech.github.io/SRE-Agent/install.sh | sudo sh
#
# What it does: finds out if this is a Debian or a RHEL family host, adds the repository, installs the package `sre-agent`.
# It does not start the agent. Next step is printed at the end (`sudo sre-agent setup`).
#
#   SRE_AGENT_VERSION=1.2.0       install this version (default: the newest)
#   SRE_AGENT_REQUIRE_SIGNED=1    stop if the repository is not signed
#   SRE_AGENT_REPO_URL=...        use another address for the repository (for tests and mirrors)
set -eu

BASE_URL=${SRE_AGENT_REPO_URL:-https://aa-solutions-tech.github.io/SRE-Agent}
VERSION=${SRE_AGENT_VERSION:-}

say() { echo "sre-agent installer: $*"; }
die() { echo "sre-agent installer: $*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run as root: curl -fsSL $BASE_URL/install.sh | sudo sh"
[ "$(uname -s)" = Linux ] || die "this installer is for Linux"
command -v curl >/dev/null 2>&1 || die "curl is needed"
case "$BASE_URL" in @*) die "this copy of install.sh was not made by the release build (no repository address)" ;; esac

[ -r /etc/os-release ] || die "cannot read /etc/os-release: unknown Linux"
# Read in a subshell: os-release sets VERSION, NAME and more, which must not replace this script's own variables.
OS_IDS=$(. /etc/os-release; echo "${ID:-} ${ID_LIKE:-}")
PRETTY_NAME=$(. /etc/os-release; echo "${PRETTY_NAME:-unknown}")
case " $OS_IDS " in
  *" debian "*|*" ubuntu "*) FAMILY=deb ;;
  *" rhel "*|*" fedora "*|*" centos "*|*" amzn "*|*" rocky "*|*" almalinux "*) FAMILY=rpm ;;
  *) die "unsupported Linux ($PRETTY_NAME). Use the tarball: it works on any Linux." ;;
esac
case "$(uname -m)" in
  x86_64|amd64) ARCH=amd64; RPM_ARCH=x86_64 ;;
  aarch64|arm64) ARCH=arm64; RPM_ARCH=aarch64 ;;
  *) die "unsupported CPU: $(uname -m) (amd64 and arm64 only)" ;;
esac

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
SIGNED=0
if curl -fsSL -o "$TMP/key.gpg" "$BASE_URL/sre-agent.gpg" 2>/dev/null && [ -s "$TMP/key.gpg" ]; then
  SIGNED=1
fi
if [ "$SIGNED" = 0 ]; then
  [ "${SRE_AGENT_REQUIRE_SIGNED:-0}" != 1 ] || die "the repository is not signed and SRE_AGENT_REQUIRE_SIGNED=1"
  say "WARNING: the repository is not signed yet. The download is protected by HTTPS only."
fi

if [ "$FAMILY" = deb ]; then
  export DEBIAN_FRONTEND=noninteractive
  if [ "$SIGNED" = 1 ]; then
    install -d -m 0755 /usr/share/keyrings
    install -m 0644 "$TMP/key.gpg" /usr/share/keyrings/sre-agent.gpg
    OPT="[arch=$ARCH signed-by=/usr/share/keyrings/sre-agent.gpg]"
  else
    OPT="[arch=$ARCH trusted=yes]"
  fi
  echo "deb $OPT $BASE_URL/apt stable main" > /etc/apt/sources.list.d/sre-agent.list
  apt-get update -qq || die "apt update failed (cannot read the repository at $BASE_URL?)"
  PKG=sre-agent
  [ -z "$VERSION" ] || PKG="sre-agent=${VERSION}-1"
  apt-get install -y -qq "$PKG" || die "apt could not install $PKG"
else
  if [ "$SIGNED" = 1 ]; then
    CHECK="gpgcheck=0
repo_gpgcheck=1
gpgkey=$BASE_URL/sre-agent.asc"
  else
    CHECK="gpgcheck=0
repo_gpgcheck=0"
  fi
  cat > /etc/yum.repos.d/sre-agent.repo <<REPO
[sre-agent]
name=SRE Agent
baseurl=$BASE_URL/rpm/$RPM_ARCH
enabled=1
$CHECK
REPO
  PM=dnf
  command -v dnf >/dev/null 2>&1 || PM=yum
  PKG=sre-agent
  [ -z "$VERSION" ] || PKG="sre-agent-${VERSION}"
  $PM install -y -q "$PKG" || die "$PM could not install $PKG"
fi

say "installed $(cat /opt/sre-agent/VERSION 2>/dev/null || echo sre-agent)."
cat <<'MSG'

Next: set it up. This asks questions, saves the settings and checks them:

    sudo sre-agent setup
    sudo systemctl restart sre-agent

Or link it to a console project instead (pulls your settings, runs the checks and starts the service):

    sudo sre-agent connect --console-url https://YOUR-CONSOLE
MSG
