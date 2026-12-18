#!/usr/bin/env bash
# Initial Omada Software Controller installation for Ubuntu Server 24.04 / 26.04 LTS amd64.
set -Eeuo pipefail
IFS=$'\n\t'

PAGE_URL="https://support.omadanetworks.com/en/download/software/omada-controller/"
# URL base raw della repository GitHub, usato solo quando lo script viene eseguito
# via pipe (curl ... | sudo bash) e deve scaricare omada-update.
# Può essere passato come primo argomento: sudo bash -s -- <URL_BASE_RAW>.
REPO_RAW="${1:-${OMADA_REPO_RAW:-https://raw.githubusercontent.com/IgonetIT/OmadaController/main}}"
REPO_RAW="${REPO_RAW%/}"
WORK_DIR="$(mktemp -d)"
cleanup() { rm -rf "$WORK_DIR"; }
trap cleanup EXIT
log() { echo "[$(date '+%F %T')] $*"; }
die() { echo "ERRORE: $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Eseguire con: sudo bash install-omada.sh (oppure: curl -fsSL ... | sudo bash)"
[[ "$(dpkg --print-architecture)" == "amd64" ]] || die "È supportata soltanto l'architettura amd64."

. /etc/os-release
OS_ID="${ID:-}"
OS_VERSION="${VERSION_ID:-}"
case "$OS_ID:$OS_VERSION" in
  ubuntu:24.04)
    # TP-Link indica il repository MongoDB "jammy" anche su 24.04.
    MONGO_SUITE="jammy"
    ;;
  ubuntu:26.04)
    # MongoDB 8.0 non pubblica pacchetti server per "resolute" (26.04).
    # Omada 6.4 supporta al massimo MongoDB 8.x: usare il repository 8.0 "noble" (24.04).
    MONGO_SUITE="noble"
    ;;
  *)
    die "Sistema non supportato: ${OS_ID:-sconosciuto} ${OS_VERSION:-sconosciuto}. Supportati Ubuntu Server 24.04 e 26.04 LTS."
    ;;
esac

if ! grep -qi avx /proc/cpuinfo; then
  die "La CPU esposta alla VM non presenta AVX. Verificare il tipo CPU in Proxmox."
fi

if [[ -x /usr/bin/tpeap ]]; then
  die "Omada sembra già installato. Usare sudo omada-update per aggiornare."
fi

log "Installazione prerequisiti (Ubuntu $OS_VERSION, MongoDB 8.0 suite $MONGO_SUITE)..."
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl gnupg python3 jsvc openjdk-21-jre-headless

log "Configurazione repository MongoDB 8.0..."
install -d -m 0755 /usr/share/keyrings
curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
  https://www.mongodb.org/static/pgp/server-8.0.asc \
  | gpg --dearmor --yes -o /usr/share/keyrings/mongodb-server-8.0.gpg
chmod 0644 /usr/share/keyrings/mongodb-server-8.0.gpg
echo "deb [ arch=amd64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg ] https://repo.mongodb.org/apt/ubuntu ${MONGO_SUITE}/mongodb-org/8.0 multiverse" \
  > /etc/apt/sources.list.d/mongodb-org-8.0.list

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y mongodb-org mongodb-database-tools
systemctl enable --now mongod

MONGO_VERSION="$(mongod --version | sed -n 's/^db version v\?\([0-9][0-9.]*\).*/\1/p' | head -n1)"
MONGO_MAJOR="${MONGO_VERSION%%.*}"
[[ "${MONGO_MAJOR:-}" =~ ^[0-9]+$ ]] || die "MongoDB non risulta installato correttamente."
(( MONGO_MAJOR >= 4 && MONGO_MAJOR <= 8 )) || die "MongoDB $MONGO_VERSION non supportato da Omada 6.4 (richiesto 4.4-8.x)."

JAVA_MAJOR="$(java -version 2>&1 | awk -F '"' '/version/ {split($2,a,"."); if (a[1]=="1") print a[2]; else print a[1]; exit}')"
[[ "${JAVA_MAJOR:-0}" =~ ^[0-9]+$ ]] && (( JAVA_MAJOR >= 21 )) || die "OpenJDK 21 non risulta installato correttamente."

log "Recupero ultima versione Omada dalla pagina ufficiale TP-Link..."
curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
  "$PAGE_URL" -o "$WORK_DIR/download-page.html"

python3 - "$WORK_DIR/download-page.html" "$WORK_DIR/latest-url" "$WORK_DIR/latest-version" <<'PY'
import sys, re
from html.parser import HTMLParser
from urllib.parse import urljoin, urlparse, unquote

html_path, url_out, ver_out = sys.argv[1:]
html = open(html_path, encoding="utf-8", errors="replace").read()

class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hrefs = []
    def handle_starttag(self, tag, attrs):
        if tag.lower() == "a":
            href = dict(attrs).get("href")
            if href:
                self.hrefs.append(href)

p = Links()
p.feed(html)
items = []
for href in p.hrefs:
    url = urljoin("https://support.omadanetworks.com/", href)
    parsed = urlparse(url)
    path = unquote(parsed.path)
    if parsed.scheme != "https" or parsed.hostname != "static.tp-link.com":
        continue
    if not path.lower().endswith(".deb") or "linux_x64" not in path.lower() or "omada" not in path.lower():
        continue
    m = re.search(r'v?(\d+\.\d+\.\d+\.\d+)', path, re.I)
    if m:
        version = m.group(1)
        items.append((tuple(map(int, version.split("."))), version, url))
if not items:
    raise SystemExit("Nessun pacchetto Omada Linux x64 .deb riconosciuto.")
items.sort(key=lambda x: x[0], reverse=True)
_, version, url = items[0]
open(url_out, "w").write(url)
open(ver_out, "w").write(version)
PY

DOWNLOAD_URL="$(cat "$WORK_DIR/latest-url")"
PAGE_VERSION="$(cat "$WORK_DIR/latest-version")"
[[ "$DOWNLOAD_URL" == https://static.tp-link.com/* && "$DOWNLOAD_URL" == *.deb ]] || die "URL del pacchetto non valido."
DEB="$WORK_DIR/$(basename "${DOWNLOAD_URL%%\?*}")"

log "Download Omada $PAGE_VERSION..."
curl --fail --show-error --location --proto '=https' --tlsv1.2 --retry 3 "$DOWNLOAD_URL" -o "$DEB"
(( $(stat -c '%s' "$DEB") > 50000000 )) || die "Pacchetto scaricato troppo piccolo."

PKG_NAME="$(dpkg-deb -f "$DEB" Package)"
PKG_VERSION="$(dpkg-deb -f "$DEB" Version)"
PKG_ARCH="$(dpkg-deb -f "$DEB" Architecture)"
[[ "$PKG_NAME" == "omadac" ]] || die "Pacchetto inatteso: $PKG_NAME"
[[ "$PKG_ARCH" == "amd64" || "$PKG_ARCH" == "all" ]] || die "Architettura pacchetto inattesa: $PKG_ARCH"
[[ "$PKG_VERSION" == *"$PAGE_VERSION"* || "$PAGE_VERSION" == *"$PKG_VERSION"* ]] || die "Versione pacchetto non corrispondente alla pagina TP-Link."

log "Installazione Omada $PKG_VERSION..."
# Evita il prompt debconf "continuare l'installazione?" durante l'upgrade;
# il backup viene già gestito da questo script.
echo "omadac tpeap/backup_check boolean true" | debconf-set-selections
echo "omadac tpeap/import_db boolean false" | debconf-set-selections
DEBIAN_FRONTEND=noninteractive apt-get install -y "$DEB" || die "Installazione Omada non riuscita. Controllare il log di apt/dpkg."

[[ -x /usr/bin/tpeap ]] || die "Installazione terminata ma comando tpeap non trovato."
/usr/bin/tpeap status || /usr/bin/tpeap start
sleep 8
/usr/bin/tpeap status || die "Omada non risulta attivo."

if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
  SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  if [[ -f "$SCRIPT_DIR/omada-update" ]]; then
    UPDATE_SRC="$SCRIPT_DIR/omada-update"
  fi
fi
if [[ -z "${UPDATE_SRC:-}" ]]; then
  log "Download omada-update dalla repository GitHub..."
  UPDATE_SRC="$WORK_DIR/omada-update"
  [[ "$REPO_RAW" == https://* ]] || die "URL base repository non valido: $REPO_RAW"
  curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
    "$REPO_RAW/omada-update" -o "$UPDATE_SRC" \
    || die "Impossibile scaricare omada-update da $REPO_RAW. Impostare REPO_RAW con il proprio repository GitHub."
fi
install -o root -g root -m 0750 "$UPDATE_SRC" /usr/local/sbin/omada-update

log "Installazione completata."
log "Console Omada: https://IP-DELLA-VM:8043"
log "Per controllare aggiornamenti: sudo omada-update --check"
log "Per aggiornare: sudo omada-update"
