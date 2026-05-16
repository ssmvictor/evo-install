#!/usr/bin/env bash
set -Eeuo pipefail

# Instalador Evo CRM Community + Evolution Go.
# ATENCAO: senha sudo em texto claro, conforme solicitado. Remova depois do uso.
SUDO_PASSWORD="${SUDO_PASSWORD:-123456}"

BASE_DIR="${BASE_DIR:-$HOME/git}"
CRM_DIR="$BASE_DIR/evo-crm-community"
GO_DIR="$BASE_DIR/evolution-go"

CRM_REPO="https://github.com/evolution-foundation/evo-crm-community.git"
GO_REPO="https://github.com/evolution-foundation/evolution-go.git"

EVOGO_API_KEY="${EVOGO_API_KEY:-$(openssl rand -hex 32 2>/dev/null || date +%s%N)}"
PUBLIC_SCHEME="${PUBLIC_SCHEME:-http}"
PUBLIC_HOST="${PUBLIC_HOST:-}"

log() {
  printf '\n[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

run_sudo() {
  printf '%s\n' "$SUDO_PASSWORD" | sudo -S "$@"
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1
}

detect_public_host() {
  if [ -n "$PUBLIC_HOST" ]; then
    return
  fi

  if need_cmd ip; then
    # Prefer VirtualBox host-only networks when present. This is the address
    # browsers on the Windows/macOS host usually use to reach the VM.
    PUBLIC_HOST="$(
      ip -4 -o addr show scope global 2>/dev/null |
        awk '$2 !~ /^(docker|br-|veth)/ { split($4, a, "/"); print a[1] }' |
        grep '^192\.168\.56\.' |
        head -n1 || true
    )"

    if [ -z "$PUBLIC_HOST" ]; then
      PUBLIC_HOST="$(
        ip -4 -o addr show scope global 2>/dev/null |
          awk '$2 !~ /^(docker|br-|veth)/ { split($4, a, "/"); print a[1] }' |
          grep -v '^127\.' |
          head -n1 || true
      )"
    fi
  fi

  if [ -z "$PUBLIC_HOST" ] && need_cmd hostname; then
    PUBLIC_HOST="$(hostname -I 2>/dev/null | awk '{ print $1 }' || true)"
  fi

  PUBLIC_HOST="${PUBLIC_HOST:-localhost}"
}

public_url() {
  local port="$1"
  printf '%s://%s:%s' "$PUBLIC_SCHEME" "$PUBLIC_HOST" "$port"
}

set_env_var() {
  local file="$1"
  local key="$2"
  local value="$3"

  if grep -q "^${key}=" "$file"; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$file"
  fi
}

detect_os() {
  if [ ! -f /etc/os-release ]; then
    echo "Nao foi possivel detectar o sistema operacional (/etc/os-release ausente)." >&2
    exit 1
  fi

  . /etc/os-release
  OS_ID="${ID:-}"
  OS_CODENAME="${VERSION_CODENAME:-}"
}

install_base_packages() {
  log "Instalando dependencias basicas"
  run_sudo apt-get update
  run_sudo apt-get install -y ca-certificates curl gnupg git make openssl lsb-release acl
}

install_docker_ubuntu_debian() {
  detect_os

  if need_cmd docker && docker compose version >/dev/null 2>&1; then
    log "Docker e Docker Compose ja estao instalados"
    return
  fi

  install_base_packages

  log "Instalando Docker pelo repositorio oficial"
  run_sudo install -m 0755 -d /etc/apt/keyrings

  case "$OS_ID" in
    ubuntu|debian)
      tmp_gpg="$(mktemp)"
      curl -fsSL "https://download.docker.com/linux/$OS_ID/gpg" -o "$tmp_gpg"
      run_sudo rm -f /etc/apt/keyrings/docker.gpg
      run_sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg "$tmp_gpg"
      rm -f "$tmp_gpg"
      run_sudo chmod a+r /etc/apt/keyrings/docker.gpg

      if [ -z "$OS_CODENAME" ]; then
        OS_CODENAME="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-}")"
      fi

      if [ -z "$OS_CODENAME" ]; then
        echo "Nao foi possivel detectar o codename do sistema para o repositorio Docker." >&2
        exit 1
      fi

      echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$OS_ID $OS_CODENAME stable" |
        run_sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
      ;;
    *)
      echo "Este script instala Docker automaticamente apenas em Ubuntu/Debian. Sistema detectado: $OS_ID" >&2
      exit 1
      ;;
  esac

  run_sudo apt-get update

  if apt-cache policy docker-ce | grep -q 'Candidate: (none)'; then
    log "Pacotes docker-ce indisponiveis para $OS_ID/$OS_CODENAME; usando pacotes nativos do Debian/Ubuntu"
    run_sudo apt-get install -y docker.io docker-compose
  else
    run_sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi

  log "Habilitando Docker e adicionando usuario atual ao grupo docker"
  run_sudo systemctl enable --now docker
  run_sudo usermod -aG docker "$USER"

  if ! docker compose version >/dev/null 2>&1 && need_cmd docker-compose; then
    log "Registrando docker-compose como plugin do Docker CLI para habilitar 'docker compose'"
    mkdir -p "$HOME/.docker/cli-plugins"
    ln -sf "$(command -v docker-compose)" "$HOME/.docker/cli-plugins/docker-compose"
  fi

  if ! docker ps >/dev/null 2>&1; then
    log "Liberando acesso ao socket Docker para a sessao atual"
    run_sudo setfacl -m "u:$USER:rw" /var/run/docker.sock
  fi

  if ! docker ps >/dev/null 2>&1; then
    log "Docker ainda exige nova sessao. Usando sudo para validar Docker agora."
    run_sudo docker ps >/dev/null
    echo "Docker foi instalado, mas esta sessao ainda nao acessa o socket sem sudo." >&2
    echo "Feche e abra o terminal, depois rode este script novamente: $0" >&2
    exit 1
  fi
}

clone_or_update() {
  local repo_url="$1"
  local target_dir="$2"
  local clone_args="${3:-}"

  if [ -d "$target_dir/.git" ]; then
    log "Atualizando $(basename "$target_dir")"
    git -C "$target_dir" pull --ff-only
  else
    log "Clonando $(basename "$target_dir")"
    mkdir -p "$(dirname "$target_dir")"
    # shellcheck disable=SC2086
    git clone $clone_args "$repo_url" "$target_dir"
  fi
}

configure_github_https() {
  log "Configurando Git para usar HTTPS em submodulos do GitHub"
  git config --global --unset-all url."https://github.com/".insteadOf >/dev/null 2>&1 || true
  git config --global --add url."https://github.com/".insteadOf git@github.com:
  git config --global --add url."https://github.com/".insteadOf ssh://git@github.com/
}

rewrite_crm_submodules_to_https() {
  if [ -f "$CRM_DIR/.gitmodules" ]; then
    sed -i \
      -e 's|git@github.com:|https://github.com/|g' \
      -e 's|ssh://git@github.com/|https://github.com/|g' \
      "$CRM_DIR/.gitmodules"
    git -C "$CRM_DIR" submodule sync --recursive
  fi
}

patch_crm_local_issues() {
  local frontend_dockerfile="$CRM_DIR/evo-ai-frontend-community/Dockerfile"
  local frontend_nginx="$CRM_DIR/evo-ai-frontend-community/nginx.conf"
  local auth_model="$CRM_DIR/evo-auth-service-community/app/models/setup_survey_response.rb"
  local auth_controller="$CRM_DIR/evo-auth-service-community/app/controllers/api/v1/setup_survey_controller.rb"
  local auth_migration="$CRM_DIR/evo-auth-service-community/db/migrate/20260509195200_create_setup_survey_responses.rb"
  local crm_entrypoint="$CRM_DIR/evo-ai-crm-community/docker/entrypoints/rails.sh"
  local crm_makefile="$CRM_DIR/Makefile"
  local crm_compose="$CRM_DIR/docker-compose.yml"
  local crm_env="$CRM_DIR/.env"

  if [ -f "$frontend_dockerfile" ]; then
    log "Aplicando patch local no frontend: npm ci -> npm install"
    sed -i 's/RUN npm ci/RUN npm install/' "$frontend_dockerfile"
  fi

  if [ -f "$crm_entrypoint" ] && ! grep -q 'Skipping db:prepare because command will load schema' "$crm_entrypoint"; then
    log "Aplicando patch local no entrypoint do CRM para seed inicial"
    sed -i '/bundle exec rails db:prepare/c\
# Prepare the database unless the caller is explicitly loading the schema.\
case "$*" in\
  *db:schema:load*)\
    echo "Skipping db:prepare because command will load schema."\
    ;;\
  *)\
    bundle exec rails db:prepare\
    ;;\
esac' "$crm_entrypoint"
  fi

  if [ -f "$crm_makefile" ] && ! grep -q 'DISABLE_DATABASE_ENVIRONMENT_CHECK=1 evo-crm bundle exec rails db:create db:schema:load' "$crm_makefile"; then
    log "Aplicando patch local no Makefile do CRM para schema load idempotente"
    sed -i 's|docker compose run --rm evo-crm bundle exec rails db:create db:schema:load|docker compose run --rm -e DISABLE_DATABASE_ENVIRONMENT_CHECK=1 evo-crm bundle exec rails db:create db:schema:load|' "$crm_makefile"
  fi

  if [ -f "$crm_makefile" ] && ! grep -q 'docker compose run --rm evo-processor alembic stamp head' "$crm_makefile"; then
    log "Aplicando patch local no Makefile do CRM para marcar migrations do processor"
    sed -i '/@$(MAKE) seed/a\
\tdocker compose run --rm evo-processor alembic stamp head' "$crm_makefile"
  fi

  if [ -f "$crm_compose" ]; then
    log "Ajustando healthchecks locais do Evo CRM"
    sed -i \
      -e 's|http://localhost:5555/api/v1/health|http://localhost:5555/health|g' \
      -e 's|http://localhost:80/health|http://127.0.0.1:80/|g' \
      "$crm_compose"

    if ! grep -q 'disable: true' "$crm_compose"; then
      sed -i '/command: bash -c "bundle install && bundle exec sidekiq"/a\
    healthcheck:\
      disable: true' "$crm_compose"
    fi

    if ! grep -q './evo-ai-frontend-community/nginx.conf:/etc/nginx/conf.d/default.conf:ro' "$crm_compose"; then
      log "Montando nginx.conf do frontend para manter CSP local ajustada"
      sed -i '/      - "5173:80"/a\
    volumes:\
      - ./evo-ai-frontend-community/nginx.conf:/etc/nginx/conf.d/default.conf:ro' "$crm_compose"
    fi
  fi

  if [ -f "$frontend_nginx" ]; then
    log "Ajustando CSP do frontend para APIs locais em outras portas"
    sed -i \
      "s|connect-src 'self' https: wss: ws:|connect-src 'self' http: https: ws: wss:|g" \
      "$frontend_nginx"
  fi

  if [ ! -f "$auth_model" ]; then
    log "Criando model SetupSurveyResponse ausente no auth"
    cat > "$auth_model" <<'RUBY'
# frozen_string_literal: true

class SetupSurveyResponse < ApplicationRecord
  belongs_to :user

  validates :user_id, presence: true, uniqueness: true
end
RUBY
  fi

  if [ ! -f "$auth_migration" ]; then
    log "Criando migration setup_survey_responses ausente no auth"
    cat > "$auth_migration" <<'RUBY'
# frozen_string_literal: true

class CreateSetupSurveyResponses < ActiveRecord::Migration[7.1]
  def change
    create_table :setup_survey_responses, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.string :team_size
      t.string :daily_volume
      t.string :main_channel
      t.string :main_channel_other
      t.boolean :uses_ai
      t.string :biggest_pain
      t.string :crm_experience
      t.string :main_goal

      t.timestamps
    end
  end
end
RUBY
  fi

  if [ ! -f "$auth_controller" ]; then
    log "Criando controller setup_survey ausente no auth"
    mkdir -p "$(dirname "$auth_controller")"
    cat > "$auth_controller" <<'RUBY'
# frozen_string_literal: true

class Api::V1::SetupSurveyController < Api::V1::BaseController
  def show
    survey = current_user.setup_survey_response

    render json: {
      data: survey ? serialize(survey) : nil,
      setup_survey_completed: survey.present?
    }, status: :ok
  end

  def create
    survey = current_user.setup_survey_response || current_user.build_setup_survey_response
    survey.assign_attributes(survey_params)

    if survey.save
      render json: { status: 'ok', data: serialize(survey) }, status: :ok
    else
      render json: { error: survey.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end
  end

  private

  def survey_params
    params.permit(:team_size, :daily_volume, :main_channel, :main_channel_other,
                  :uses_ai, :biggest_pain, :crm_experience, :main_goal)
  end

  def serialize(survey)
    survey.as_json(only: %i[
      id user_id team_size daily_volume main_channel main_channel_other uses_ai
      biggest_pain crm_experience main_goal created_at updated_at
    ])
  end
end
RUBY
  fi

  if [ -f "$crm_env" ]; then
    detect_public_host

    log "Configurando URLs publicas do Evo CRM para $PUBLIC_HOST"
    set_env_var "$crm_env" "FRONTEND_URL" "$(public_url 5173)"
    set_env_var "$crm_env" "AUTH_SERVICE_URL" "$(public_url 3001)"
    set_env_var "$crm_env" "BACKEND_URL" "$(public_url 3000)"
    set_env_var "$crm_env" "API_URL" "$(public_url 8000)"
    set_env_var "$crm_env" "APP_URL" "$(public_url 8000)"
    set_env_var "$crm_env" "VITE_API_URL" "$(public_url 3000)"
    set_env_var "$crm_env" "VITE_AUTH_API_URL" "$(public_url 3001)"
    set_env_var "$crm_env" "VITE_WS_URL" "$(public_url 3000)"
    set_env_var "$crm_env" "VITE_EVOAI_API_URL" "$(public_url 5555)"
    set_env_var "$crm_env" "VITE_AGENT_PROCESSOR_URL" "$(public_url 8000)"

    local cors_origins
    cors_origins="http://localhost:3000,http://localhost:5173,http://127.0.0.1:5173,$(public_url 5173)"
    set_env_var "$crm_env" "CORS_ORIGINS" "$cors_origins"

    log "Normalizando segredos do Evo CRM para evitar interpolacao de $ no Docker Compose"
    local secret
    secret="$(openssl rand -hex 64)"
    sed -i "s|^SECRET_KEY_BASE=.*|SECRET_KEY_BASE=$secret|" "$crm_env"
    sed -i "s|^JWT_SECRET_KEY=.*|JWT_SECRET_KEY=$secret|" "$crm_env"
    sed -i "s|^DOORKEEPER_JWT_SECRET_KEY=.*|DOORKEEPER_JWT_SECRET_KEY=$secret|" "$crm_env"
  fi
}

setup_evo_crm() {
  clone_or_update "$CRM_REPO" "$CRM_DIR" "--recurse-submodules"

  log "Inicializando submodulos do Evo CRM"
  configure_github_https
  rewrite_crm_submodules_to_https
  git -C "$CRM_DIR" submodule update --init --recursive

  if [ ! -f "$CRM_DIR/.env" ]; then
    log "Criando .env do Evo CRM a partir do exemplo"
    cp "$CRM_DIR/.env.example" "$CRM_DIR/.env"
  else
    log "Preservando .env existente do Evo CRM"
  fi

  patch_crm_local_issues

  log "Rodando setup do Evo CRM (build, banco, seeds e servicos)"
  (cd "$CRM_DIR" && make setup)
}

write_evogo_compose() {
  log "Criando compose de instalacao do Evolution Go sem expor Postgres na porta 5432"

  cat > "$GO_DIR/docker-compose.install.yml" <<'YAML'
services:
  evolution-go:
    image: evoapicloud/evolution-go:latest
    container_name: evolution-go
    restart: unless-stopped
    env_file:
      - .env
    ports:
      - "${SERVER_PORT:-4000}:${SERVER_PORT:-4000}"
    volumes:
      - evolution_go_data:/app/dbdata
      - evolution_go_logs:/app/logs
    depends_on:
      postgres:
        condition: service_started
    networks:
      - evolution_go_network

  postgres:
    image: postgres:15-alpine
    container_name: evolution-go-postgres
    restart: unless-stopped
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: postgres
    volumes:
      - evolution_go_postgres_data:/var/lib/postgresql/data
      - ./docker/examples/init-db.sql:/docker-entrypoint-initdb.d/init-db.sql:ro
    networks:
      - evolution_go_network

volumes:
  evolution_go_data:
  evolution_go_logs:
  evolution_go_postgres_data:

networks:
  evolution_go_network:
    driver: bridge
YAML
}

setup_evolution_go() {
  clone_or_update "$GO_REPO" "$GO_DIR"

  if [ ! -f "$GO_DIR/.env" ]; then
    log "Criando .env do Evolution Go"
    cp "$GO_DIR/docker/examples/.env.example" "$GO_DIR/.env"
    sed -i "s|^GLOBAL_API_KEY=.*|GLOBAL_API_KEY=$EVOGO_API_KEY|" "$GO_DIR/.env"
    sed -i "s|^POSTGRES_AUTH_DB=.*|POSTGRES_AUTH_DB=postgresql://postgres:postgres@postgres:5432/evogo_auth?sslmode=disable|" "$GO_DIR/.env"
    sed -i "s|^POSTGRES_USERS_DB=.*|POSTGRES_USERS_DB=postgresql://postgres:postgres@postgres:5432/evogo_users?sslmode=disable|" "$GO_DIR/.env"
  else
    log "Preservando .env existente do Evolution Go"
  fi

  write_evogo_compose

  log "Subindo Evolution Go"
  (cd "$GO_DIR" && docker compose -f docker-compose.install.yml up -d)
}

show_summary() {
  detect_public_host

  log "Instalacao finalizada"
  cat <<EOF

URLs principais:
  Evo CRM Frontend:        $(public_url 5173)
  Evo CRM API:             $(public_url 3000)
  Evo Auth API:            $(public_url 3001)
  Evo Core API:            $(public_url 5555)
  Evo Processor:           $(public_url 8000)
  Evo Bot Runtime:         $(public_url 8080)
  Mailhog:                 http://localhost:8025
  Evolution Go API:        http://localhost:4000
  Evolution Go Manager:    http://localhost:4000/manager/login
  Evolution Go Swagger:    http://localhost:4000/swagger/index.html

Arquivos:
  Evo CRM:                 $CRM_DIR
  Evolution Go:            $GO_DIR
  Evolution Go compose:    $GO_DIR/docker-compose.install.yml

Comandos uteis:
  cd "$CRM_DIR" && docker compose ps
  cd "$CRM_DIR" && docker compose logs -f
  cd "$GO_DIR" && docker compose -f docker-compose.install.yml ps
  cd "$GO_DIR" && docker compose -f docker-compose.install.yml logs -f

Observacao:
  Host publico detectado: $PUBLIC_HOST
  Para forcar outro IP/dominio, execute:
    PUBLIC_HOST=192.168.56.2 $0

  O usuario '$USER' foi adicionado ao grupo docker. Se Docker so funcionar com sudo,
  encerre a sessao SSH/terminal e entre novamente.
EOF
}

main() {
  install_docker_ubuntu_debian
  configure_github_https
  setup_evo_crm
  setup_evolution_go
  show_summary
}

main "$@"
