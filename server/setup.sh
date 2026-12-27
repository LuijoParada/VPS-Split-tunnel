#!/usr/bin/env bash
set -euo pipefail

# Default configuration
CAMOUFLAGE_DOMAIN="www.microsoft.com"
SERVER_IP=""
LISTEN_PORT="443"
OUT_DIR="./out"
WITH_HARDENING="false"
SSH_USER="deployer"
SSH_PORT="2222"
SSH_PUBKEY=""
SERVER_CFG="/etc/sing-box/config.json"

usage() {
  cat <<'EOF'
Usage: sudo bash setup.sh [OPTIONS]

Installs sing-box, verifies the Reality camouflage domain, generates VLESS +
Reality credentials, configures systemd, and outputs Windows and Android client
JSON files into --output-dir (default: ./out).

Options:
  --domain DOMAIN       Reality SNI / handshake domain (default: www.microsoft.com)
  --server-ip IP        Public IPv4 of this VPS (auto-detected if omitted)
  --port PORT           VLESS listen port (default: 443)
  --output-dir DIR      Directory for generated client configs (default: ./out)
  --with-hardening      Also configure non-root user, SSH hardening, UFW, Fail2ban, and BBR
  --ssh-user USER       Non-root sudo user when using --with-hardening (default: deployer)
  --ssh-port PORT       Custom SSH port when using --with-hardening (default: 2222)
  --ssh-pubkey KEY      SSH public key string required when using --with-hardening
  -h, --help            Show this help message
EOF
}

log() {
  printf '[INFO] %s\n' "$1"
}

err() {
  printf '[ERROR] %s\n' "$1" >&2
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    err "Run this script as root or with sudo."
    exit 1
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --domain)
        [[ $# -ge 2 ]] || { err "Missing value for --domain"; exit 1; }
        CAMOUFLAGE_DOMAIN="$2"
        shift 2
        ;;
      --server-ip)
        [[ $# -ge 2 ]] || { err "Missing value for --server-ip"; exit 1; }
        SERVER_IP="$2"
        shift 2
        ;;
      --port)
        [[ $# -ge 2 ]] || { err "Missing value for --port"; exit 1; }
        LISTEN_PORT="$2"
        shift 2
        ;;
      --output-dir)
        [[ $# -ge 2 ]] || { err "Missing value for --output-dir"; exit 1; }
        OUT_DIR="$2"
        shift 2
        ;;
      --with-hardening)
        WITH_HARDENING="true"
        shift
        ;;
      --ssh-user)
        [[ $# -ge 2 ]] || { err "Missing value for --ssh-user"; exit 1; }
        SSH_USER="$2"
        shift 2
        ;;
      --ssh-port)
        [[ $# -ge 2 ]] || { err "Missing value for --ssh-port"; exit 1; }
        SSH_PORT="$2"
        shift 2
        ;;
      --ssh-pubkey)
        [[ $# -ge 2 ]] || { err "Missing value for --ssh-pubkey"; exit 1; }
        SSH_PUBKEY="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        err "Unknown option: $1"
        usage
        exit 1
        ;;
    esac
  done
}

install_dependencies() {
  log "Installing base dependencies..."
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
    curl jq openssl ca-certificates
}

setup_hardening() {
  if [[ -z "${SSH_PUBKEY}" ]]; then
    err "--ssh-pubkey is required when using --with-hardening to prevent SSH lockout."
    exit 1
  fi

  log "Applying host hardening (user: ${SSH_USER}, SSH port:${SSH_PORT})..."
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ufw fail2ban unattended-upgrades

  if ! id "${SSH_USER}" >/dev/null 2>&1; then
    adduser --disabled-password --gecos "" "${SSH_USER}"
  fi
  usermod -aG sudo "${SSH_USER}"

  local ssh_dir
  ssh_dir="/home/${SSH_USER}/.ssh"
  mkdir -p "${ssh_dir}"
  if ! grep -Fqx "${SSH_PUBKEY}" "${ssh_dir}/authorized_keys" 2>/dev/null; then
    printf '%s\n' "${SSH_PUBKEY}" >> "${ssh_dir}/authorized_keys"
  fi
  chown -R "${SSH_USER}:${SSH_USER}" "${ssh_dir}"
  chmod 0700 "${ssh_dir}"
  chmod 0600 "${ssh_dir}/authorized_keys"

  cat > /etc/ssh/sshd_config.d/99-hardening.conf <<EOF
Port ${SSH_PORT}
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
PubkeyAuthentication yes
AllowUsers ${SSH_USER}
X11Forwarding no
MaxAuthTries 3
EOF

  if ! sshd -t; then
    err "sshd configuration validation failed. Removing 99-hardening.conf to stay safe."
    rm -f /etc/ssh/sshd_config.d/99-hardening.conf
    exit 1
  fi

  if systemctl is-enabled ssh.socket >/dev/null 2>&1; then
    systemctl disable --now ssh.socket
    systemctl enable --now ssh.service
  else
    systemctl reload ssh || systemctl reload sshd
  fi

  cat > /etc/fail2ban/jail.d/sshd.local <<EOF
[sshd]
enabled = true
port = ${SSH_PORT}
backend = systemd
maxretry = 3
findtime = 10m
bantime = 1h
EOF
  systemctl enable --now fail2ban

  cat > /etc/sysctl.d/99-bbr.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
EOF
  sysctl --system >/dev/null

  ufw default deny incoming
  ufw default allow outgoing
  ufw allow "${SSH_PORT}/tcp" comment "SSH custom port"
  ufw allow "${LISTEN_PORT}/tcp" comment "sing-box VLESS Reality"
  ufw --force enable
  log "Hardening complete. Test login in a second terminal before closing this session: ssh -p ${SSH_PORT}${SSH_USER}@<server-ip>"
}

verify_sni() {
  log "Checking TLS 1.3 and ALPN h2 support for ${CAMOUFLAGE_DOMAIN}:443..."
  local probe
  probe="$(openssl s_client -connect "${CAMOUFLAGE_DOMAIN}:443" \
    -servername "${CAMOUFLAGE_DOMAIN}" \
    -alpn h2 -tls1_3 </dev/null 2>/dev/null || true)"

  if ! printf '%s\n' "${probe}" | grep -qi "ALPN protocol: h2"; then
    err "${CAMOUFLAGE_DOMAIN} did not negotiate TLS 1.3 with ALPN h2. Choose another camouflage domain."
    exit 1
  fi
  log "SNI check passed (${CAMOUFLAGE_DOMAIN} supports TLS 1.3 + ALPN h2)."
}

install_singbox() {
  log "Installing latest sing-box release from GitHub..."
  local arch tag version deb_url tmp_deb
  arch="$(dpkg --print-architecture)"
  tag="$(curl -fsSL https://api.github.com/repos/SagerNet/sing-box/releases/latest | jq -r '.tag_name')"
  if [[ -z "${tag}" \vert{}\vert{} "${tag}" == "null" ]]; then
    err "Failed to fetch latest sing-box release tag."
    exit 1
  fi
  version="${tag#v}"
  deb_url="https://github.com/SagerNet/sing-box/releases/download/${tag}/sing-box_${version}_linux_${arch}.deb"
  tmp_deb="$(mktemp /tmp/sing-box.XXXXXX.deb)"

  curl -fsSL "${deb_url}" -o "${tmp_deb}"
  dpkg -i "${tmp_deb}"
  rm -f "${tmp_deb}"
  log "Installed $(sing-box version | head -n 1)."
}

detect_server_ip() {
  if [[ -z "${SERVER_IP}" ]]; then
    log "Auto-detecting public IPv4 address..."
    SERVER_IP="$(curl -4 -fsSL https://ifconfig.me || true)"
  fi
  if [[ -z "${SERVER_IP}" ]]; then
    err "Could not detect public IPv4. Pass it explicitly with --server-ip."
    exit 1
  fi
  log "Using server IPv4: ${SERVER_IP}"
}

generate_configs() {
  log "Generating VLESS + Reality credentials and configs..."
  local uuid keypair private_key public_key short_id domains_json

  uuid="$(sing-box generate uuid)"
  keypair="$(sing-box generate reality-keypair)"
  private_key="$(printf '\%s\n' "${keypair}" | awk '/PrivateKey/ {print $2}')"
  public_key="$(printf '\%s\n' "${keypair}" | awk '/PublicKey/ {print $2}')"
  short_id="$(sing-box generate rand --hex 8)"

  if [[ -z "${private_key}" \vert{}\vert{} -z "${public_key}" || -z "${uuid}" \vert{}\vert{} -z "${short_id}" ]]; then
    err "Failed to generate one or more Reality credentials."
    exit 1
  fi

  mkdir -p /etc/sing-box
  jq -n \
    --argjson port "${LISTEN_PORT}" \
    --arg uuid "${uuid}" \
    --arg sni "${CAMOUFLAGE_DOMAIN}" \
    --arg pkey "${private_key}" \
    --arg sid "${short_id}" \
    '{
      log: { level: "warn", timestamp: true },
      inbounds: [
        {
          type: "vless",
          tag: "vless-in",
          listen: "::",
          listen_port: $port,
          users: [{ uuid: $uuid, flow: "xtls-rprx-vision" }],
          tls: {
            enabled: true,
            server_name: $sni,
            reality: {
              enabled: true,
              handshake: { server: $sni, server_port: 443 },
              private_key: $pkey,
              short_id: [$sid]
            }
          }
        }
      ],
      outbounds: [{ type: "direct", tag: "direct" }]
    }' > "${SERVER_CFG}"

  if id sing-box >/dev/null 2>&1; then
    chown root:sing-box "${SERVER_CFG}"
    chmod 0640 "${SERVER_CFG}"
  else
    chmod 0600 "${SERVER_CFG}"
  fi

  sing-box check -c "${SERVER_CFG}"

  mkdir -p "${OUT_DIR}"
  chmod 0700 "${OUT_DIR}"

  domains_json='[
    "anthropic.com",
    "claude.ai",
    "claude.com",
    "x.com",
    "twitter.com",
    "twimg.com",
    "t.co",
    "amazon.com",
    "amazon.es",
    "amazonaws.com",
    "media-amazon.com",
    "ssl-images-amazon.com",
    "cloudfront.net"
  ]'

  jq -n \
    --arg ip "${SERVER_IP}" \
    --argjson port "${LISTEN_PORT}" \
    --arg uuid "${uuid}" \
    --arg sni "${CAMOUFLAGE_DOMAIN}" \
    --arg pubkey "${public_key}" \
    --arg sid "${short_id}" \
    --argjson domains "${domains_json}" \
    '{
      log: { level: "warn", timestamp: true },
      dns: {
        servers: [
          { tag: "remote-dns", type: "https", server: "1.1.1.1", detour: "proxy" },
          { tag: "local-dns", type: "udp", server: "1.1.1.1" }
        ],
        rules: [
          { domain_suffix: $domains, server: "remote-dns" }
        ],
        final: "local-dns",
        strategy: "ipv4_only"
      },
      inbounds: [
        {
          type: "tun",
          tag: "tun-in",
          address: ["172.19.0.1/30"],
          auto_route: true,
          strict_route: true,
          stack: "system"
        }
      ],
      outbounds: [
        {
          type: "vless",
          tag: "proxy",
          server: $ip,
          server_port: $port,
          uuid: $uuid,
          flow: "xtls-rprx-vision",
          tls: {
            enabled: true,
            server_name: $sni,
            utls: { enabled: true, fingerprint: "chrome" },
            reality: { enabled: true, public_key: $pubkey, short_id:$sid }
          }
        },
        { type: "direct", tag: "direct" }
      ],
      route: {
        auto_detect_interface: true,
        final: "direct",
        rules: [
          { action: "sniff" },
          { protocol: "dns", action: "hijack-dns" },
          { ip_is_private: true, outbound: "direct" },
          { domain_suffix: $domains, outbound: "proxy" }
        ]
      }
    }' > "${OUT_DIR}/config.json"

  cp "${OUT_DIR}/config.json" "${OUT_DIR}/android.json"
  chmod 0600 "${OUT_DIR}/config.json" "${OUT_DIR}/android.json"
  sing-box check -c "${OUT_DIR}/config.json"

  log "Generated client files (keep these private and out of Git):"
  printf '  - %s/config.json (Windows client)\n' "${OUT_DIR}"
  printf '  - %s/android.json (Android sing-box app)\n' "${OUT_DIR}"
  printf '  - Public Key: %s\n' "${public_key}"
  printf '  - Short ID:   %s\n' "${short_id}"
}

enable_service() {
  log "Enabling and starting sing-box systemd service..."
  systemctl enable sing-box
  systemctl restart sing-box
  systemctl --no-pager --lines=5 status sing-box || true
}

main() {
  parse_args "$@"
  require_root
  install_dependencies
  if [[ "${WITH_HARDENING}" == "true" ]]; then
    setup_hardening
  fi
  verify_sni
  install_singbox
  detect_server_ip
  generate_configs
  enable_service
  log "Deployment complete."
}

main "$@"
