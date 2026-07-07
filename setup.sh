#!/usr/bin/env bash
#
# Idempotent bootstrap for a self-hosted LiveKit + Caddy deployment on a
# fresh Ubuntu 22.04/24.04 VPS. Safe to re-run: every step checks whether
# its work is already done before doing it.
#
# Usage: ./setup.sh

set -euo pipefail

ENV_FILE=".env"
ENV_EXAMPLE=".env.example"

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$1"; }

require_root() {
	if [[ $EUID -ne 0 ]]; then
		echo "Please run this script with sudo (it configures Docker and ufw)." >&2
		exit 1
	fi
}

install_docker() {
	if command -v docker &>/dev/null && docker compose version &>/dev/null; then
		log "Docker + compose plugin already installed, skipping."
		return
	fi

	log "Installing Docker Engine and the compose plugin..."
	apt-get update -y
	apt-get install -y ca-certificates curl gnupg
	install -m 0755 -d /etc/apt/keyrings
	curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
	chmod a+r /etc/apt/keyrings/docker.asc

	# shellcheck disable=SC1091
	source /etc/os-release
	echo \
		"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
		>/etc/apt/sources.list.d/docker.list

	apt-get update -y
	apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

configure_firewall() {
	if ! command -v ufw &>/dev/null; then
		log "Installing ufw..."
		apt-get install -y ufw
	fi

	log "Configuring firewall rules..."
	ufw default deny incoming
	ufw default allow outgoing
	ufw allow 22/tcp comment "SSH"
	ufw allow 80/tcp comment "HTTP (ACME challenge / redirect)"
	ufw allow 443/tcp comment "HTTPS"
	ufw allow 443/udp comment "HTTP/3"
	ufw allow 7881/tcp comment "LiveKit TCP fallback"
	ufw allow 50000:60000/udp comment "LiveKit media (WebRTC)"

	if ufw status | grep -q "Status: active"; then
		log "ufw already active, rules updated."
	else
		ufw --force enable
	fi
}

generate_env() {
	if [[ -f "$ENV_FILE" ]]; then
		log "$ENV_FILE already exists, leaving it untouched."
		return
	fi

	log "Creating $ENV_FILE from $ENV_EXAMPLE..."
	cp "$ENV_EXAMPLE" "$ENV_FILE"

	read -rp "Domain that points to this server (e.g. media.example.com): " domain
	read -rp "Email for Let's Encrypt renewal notices: " acme_email

	local api_key api_secret
	api_key="LK$(openssl rand -hex 12)"
	api_secret="$(openssl rand -base64 32 | tr -d '=+/')"

	sed -i \
		-e "s#^LIVEKIT_DOMAIN=.*#LIVEKIT_DOMAIN=${domain}#" \
		-e "s#^ACME_EMAIL=.*#ACME_EMAIL=${acme_email}#" \
		-e "s#^LIVEKIT_API_KEY=.*#LIVEKIT_API_KEY=${api_key}#" \
		-e "s#^LIVEKIT_API_SECRET=.*#LIVEKIT_API_SECRET=${api_secret}#" \
		"$ENV_FILE"

	warn "Generated a fresh LiveKit API key/secret pair in $ENV_FILE — keep it private."
}

harden_ssh() {
	read -rp $'\nDisable SSH password authentication and require key-based login? [y/N] ' answer
	if [[ "${answer,,}" != "y" ]]; then
		log "Skipping SSH hardening."
		return
	fi

	if [[ -z "${SSH_AUTH_KEYS_CONFIRMED:-}" ]]; then
		read -rp "Confirm you already have a working SSH key logged in on another session [y/N]: " confirm
		if [[ "${confirm,,}" != "y" ]]; then
			warn "Skipping SSH hardening — verify your key access first, then re-run this script."
			return
		fi
	fi

	local sshd_config="/etc/ssh/sshd_config"
	sed -i \
		-e 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' \
		-e 's/^#\?ChallengeResponseAuthentication.*/ChallengeResponseAuthentication no/' \
		"$sshd_config"

	systemctl restart ssh
	log "Password authentication disabled."
}

main() {
	require_root
	install_docker
	configure_firewall
	generate_env
	harden_ssh

	log "Setup complete."
	echo "Next steps:"
	echo "  1. Review .env and confirm LIVEKIT_DOMAIN already resolves to this server's IP."
	echo "  2. docker compose up -d"
	echo "  3. Watch logs:   docker compose logs -f caddy livekit"
	echo "  4. Test with LiveKit Meet (https://meet.livekit.io) against wss://\$LIVEKIT_DOMAIN"
}

main "$@"
