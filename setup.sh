#!/usr/bin/env bash
# =============================================================================
#  setup.sh — Ambiente de desenvolvimento no WSL (Ubuntu)
#  Instala: tree, git (+ SSH), Python + Poetry, nvm + Node LTS, Docker, Claude Code
#
#  Uso:
#    chmod +x setup.sh
#    ./setup.sh
#
#  Opcional (pula as perguntas):
#    GIT_NAME="Seu Nome" GIT_EMAIL="voce@exemplo.com" ./setup.sh
# =============================================================================
set -euo pipefail

# ---------- helpers ----------
GREEN="\033[1;32m"
YELLOW="\033[1;33m"
RED="\033[1;31m"
BLUE="\033[1;34m"
NC="\033[0m"
step() { echo -e "\n${BLUE}==> $*${NC}"; }
ok() { echo -e "${GREEN}✔ $*${NC}"; }
warn() { echo -e "${YELLOW}! $*${NC}"; }
err() { echo -e "${RED}✘ $*${NC}"; }
has() { command -v "$1" >/dev/null 2>&1; }

if [[ $EUID -eq 0 ]]; then
  err "Não rode como root. Rode como seu usuário normal (o script usa sudo quando precisa)."
  exit 1
fi

# Pede a senha do sudo uma vez no início
sudo -v

# ---------- dados do git ----------
GIT_NAME="${GIT_NAME:-$(git config --global user.name 2>/dev/null || true)}"
GIT_EMAIL="${GIT_EMAIL:-$(git config --global user.email 2>/dev/null || true)}"
[[ -z "$GIT_NAME" ]] && read -rp "Seu nome para o git: " GIT_NAME
[[ -z "$GIT_EMAIL" ]] && read -rp "Seu e-mail para o git/GitHub: " GIT_EMAIL

# =============================================================================
step "1/7 Pacotes base (tree, git, curl, build-essential...)"
# =============================================================================
sudo apt update
sudo apt upgrade -y
sudo apt install -y build-essential curl wget ca-certificates gnupg unzip tree git
ok "Pacotes base instalados"

# =============================================================================
step "2/7 Configurando git"
# =============================================================================
git config --global user.name "$GIT_NAME"
git config --global user.email "$GIT_EMAIL"
git config --global init.defaultBranch main
git config --global core.autocrlf input
git config --global pull.rebase false
ok "git configurado para $GIT_NAME <$GIT_EMAIL>"

# =============================================================================
step "3/7 Python + Poetry"
# =============================================================================
sudo apt install -y python3 python3-pip python3-venv python3-dev pipx
pipx ensurepath >/dev/null
export PATH="$HOME/.local/bin:$PATH"
if has poetry; then
  ok "Poetry já instalado ($(poetry --version))"
else
  pipx install poetry
fi
poetry config virtualenvs.in-project true
ok "Python $(python3 --version | cut -d' ' -f2) + $(poetry --version)"

# =============================================================================
step "4/7 nvm + Node LTS"
# =============================================================================
export NVM_DIR="$HOME/.nvm"
if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
  curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
else
  ok "nvm já instalado"
fi
# nvm não funciona bem com 'set -u'
set +u
# shellcheck source=/dev/null
. "$NVM_DIR/nvm.sh"
nvm install --lts
nvm alias default 'lts/*'
set -u
ok "Node $(node -v) / npm $(npm -v)"

# =============================================================================
step "5/7 Docker"
# =============================================================================
if has docker; then
  ok "Docker já instalado ($(docker --version))"
else
  install_docker_ce() {
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg |
      sudo gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
    sudo chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" |
      sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    sudo apt update
    sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  }
  install_docker_ubuntu() {
    sudo rm -f /etc/apt/sources.list.d/docker.list
    sudo apt update
    sudo apt install -y docker.io docker-compose-v2 docker-buildx
  }
  if install_docker_ce; then
    ok "Docker CE (repositório oficial) instalado"
  else
    warn "Repositório oficial do Docker falhou para esta versão do Ubuntu. Usando o pacote do Ubuntu."
    install_docker_ubuntu
    ok "Docker (pacote do Ubuntu) instalado"
  fi
fi
sudo usermod -aG docker "$USER"

# Docker no WSL precisa do systemd ligado
if ! grep -qs "systemd=true" /etc/wsl.conf; then
  printf "[boot]\nsystemd=true\n" | sudo tee -a /etc/wsl.conf >/dev/null
  warn "systemd ativado em /etc/wsl.conf (precisa de 'wsl --shutdown')"
fi

# =============================================================================
step "6/7 Claude Code CLI"
# =============================================================================
if has claude; then
  ok "Claude Code já instalado"
else
  curl -fsSL https://claude.ai/install.sh | bash
  ok "Claude Code instalado"
fi

# =============================================================================
step "7/7 Chave SSH para o GitHub"
# =============================================================================
SSH_KEY="$HOME/.ssh/id_ed25519"
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"

if [[ -f "$SSH_KEY" ]]; then
  ok "Chave SSH já existe em $SSH_KEY"
else
  ssh-keygen -t ed25519 -C "$GIT_EMAIL" -f "$SSH_KEY"
fi

if ! grep -qs "Host github.com" "$HOME/.ssh/config"; then
  cat >>"$HOME/.ssh/config" <<'EOF'
Host github.com
  HostName github.com
  User git
  IdentityFile ~/.ssh/id_ed25519
  AddKeysToAgent yes
EOF
fi
chmod 600 "$HOME/.ssh/config"

if ! grep -qs "# ssh-agent (setup.sh)" "$HOME/.bashrc"; then
  cat >>"$HOME/.bashrc" <<'EOF'

# ssh-agent (setup.sh)
if [ -z "$SSH_AUTH_SOCK" ]; then
  eval "$(ssh-agent -s)" > /dev/null
  ssh-add ~/.ssh/id_ed25519 2>/dev/null
fi
EOF
fi

git config --global url."git@github.com:".insteadOf "https://github.com/"

if has clip.exe; then
  clip.exe <"$SSH_KEY.pub"
  ok "Chave pública copiada para a área de transferência do Windows"
fi

# =============================================================================
echo -e "\n${GREEN}=============================================================${NC}"
echo -e "${GREEN} Setup concluído!${NC}"
echo -e "${GREEN}=============================================================${NC}"
cat <<EOF

Próximos passos:

 1. Adicione a chave SSH no GitHub (já está no seu Ctrl+V, se estiver no WSL):
    https://github.com/settings/ssh/new

    $(cat "$SSH_KEY.pub")

 2. No PowerShell do Windows, reinicie o WSL:
    wsl --shutdown

 3. Abra o WSL de novo e teste:
    ssh -T git@github.com
    docker run hello-world
    claude

 Dica: guarde seus projetos em ~/projects (e não em /mnt/c) — é bem mais rápido.

EOF
