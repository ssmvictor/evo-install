# Troubleshooting

## Docker CE indisponivel no Debian trixie

Sintoma:

```text
Package docker-ce has no installation candidate
```

Causa: o repositorio oficial Docker nao tinha pacote para o codename detectado.

Correcao aplicada no script: fallback para:

```bash
docker.io
docker-compose
```

## Submodulos pedindo SSH/GitHub

Sintoma:

```text
git@github.com: Permission denied
```

Causa: submodulos usando URL SSH.

Correcao aplicada:

```bash
git config --global --add url."https://github.com/".insteadOf git@github.com:
git config --global --add url."https://github.com/".insteadOf ssh://git@github.com/
```

O script tambem reescreve `.gitmodules` do Evo CRM para HTTPS.

## Docker Compose reclamando de variaveis com `$`

Sintoma: warnings de interpolacao no `.env`.

Causa: segredos contendo `$`.

Correcao aplicada: o script troca os valores de:

```text
SECRET_KEY_BASE
JWT_SECRET_KEY
DOORKEEPER_JWT_SECRET_KEY
```

por um valor hexadecimal gerado com `openssl rand -hex 64`.

## Frontend falhando no build com npm ci

Sintoma: `npm ci` falha porque `package-lock.json` esta fora de sincronia.

Correcao aplicada:

```dockerfile
RUN npm install
```

no lugar de:

```dockerfile
RUN npm ci
```

## Rails criando tabela duplicada

Sintoma:

```text
PG::DuplicateTable
relation already exists
```

Causa: `rails db:prepare` rodava antes de `db:schema:load`.

Correcao aplicada: o entrypoint do CRM pula `db:prepare` quando o comando contem `db:schema:load`.

## ActiveRecord::EnvironmentMismatchError

Sintoma:

```text
You are attempting to modify a database that was last run in `test` environment.
```

Correcao aplicada: o schema load roda com:

```bash
DISABLE_DATABASE_ENVIRONMENT_CHECK=1
```

## Evo Processor com DuplicateTableError

Sintoma:

```text
asyncpg.exceptions.DuplicateTableError
relation "evo_agent_processor_execution_metrics" already exists
```

Causa: as tabelas ja foram carregadas pelo schema do CRM, mas o Alembic do processor ainda queria aplicar a migration.

Correcao aplicada:

```bash
docker compose run --rm evo-processor alembic stamp head
```

## Healthchecks marcando unhealthy mesmo com servico respondendo

Casos corrigidos:

- `evo-core`: healthcheck apontava para `/api/v1/health`, mas o endpoint que responde e `/health`.
- `evo-frontend`: healthcheck apontava para `/health`, mas o nginx responde em `/`.
- `evo-auth-sidekiq`: nao expoe HTTP; healthcheck foi desabilitado.

## Network Error ao acessar o frontend pelo IP da VM

Sintoma:

```text
Network Error
```

ou o frontend carrega em:

```text
http://192.168.56.2:5173/setup
```

mas chamadas para login/setup falham no navegador.

Causa: o frontend foi aberto pelo IP da VM, mas o bundle estava configurado com APIs em `localhost`. No navegador do Windows/host, `localhost` aponta para o proprio host, nao para a VM.

Correcao aplicada no `.env` do Evo CRM:

```text
FRONTEND_URL=http://192.168.56.2:5173
VITE_API_URL=http://192.168.56.2:3000
VITE_AUTH_API_URL=http://192.168.56.2:3001
VITE_WS_URL=http://192.168.56.2:3000
VITE_EVOAI_API_URL=http://192.168.56.2:5555
VITE_AGENT_PROCESSOR_URL=http://192.168.56.2:8000
CORS_ORIGINS=http://localhost:3000,http://localhost:5173,http://127.0.0.1:5173,http://192.168.56.2:5173
```

O instalador agora aceita:

```bash
PUBLIC_HOST=192.168.56.2 ./install-evo-stack.sh
```

Tambem foi ajustada a CSP do `evo-ai-frontend-community/nginx.conf`:

```text
connect-src 'self' http: https: ws: wss:
```

Depois de mudar `.env` ou nginx, recrie o frontend:

```bash
cd ~/git/evo-crm-community
docker compose up -d --no-build --force-recreate evo-frontend
```

Se a imagem do frontend precisar incorporar alteracoes de build:

```bash
cd ~/git/evo-crm-community
docker compose up -d --build --force-recreate evo-frontend
```

## Login retorna 500 Internal Server Error

Sintoma no console do navegador:

```text
AxiosError: Request failed with status code 500
POST /api/v1/auth/login
```

Stack trace no `evo-auth`:

```text
Missing model class SetupSurveyResponse for the User#setup_survey_response association
```

Causa: o auth service tinha a associacao `User#setup_survey_response`, mas faltavam model, tabela e controller do survey de onboarding.

Correcao aplicada:

```text
evo-auth-service-community/app/models/setup_survey_response.rb
evo-auth-service-community/db/migrate/20260509195200_create_setup_survey_responses.rb
evo-auth-service-community/app/controllers/api/v1/setup_survey_controller.rb
```

Aplicar/reaplicar:

```bash
cd ~/git/evo-crm-community
docker compose up -d --build --force-recreate evo-auth evo-auth-sidekiq
```

Validar que o model e a tabela carregam:

```bash
cd ~/git/evo-crm-community
docker compose exec -T evo-auth bundle exec rails runner 'puts SetupSurveyResponse.table_name; puts ActiveRecord::Base.connection.data_source_exists?(:setup_survey_responses); puts User.reflect_on_association(:setup_survey_response).klass.name'
```

Saida esperada:

```text
setup_survey_responses
true
SetupSurveyResponse
```

Validar que login invalido nao retorna 500:

```bash
curl -i \
  -H 'Origin: http://192.168.56.2:5173' \
  -H 'Content-Type: application/json' \
  -X POST http://192.168.56.2:3001/api/v1/auth/login \
  --data '{"email":"nonexistent@example.com","password":"wrong-password"}'
```

Saida esperada: `401 Unauthorized`, nao `500`.

## WhatsApp mostra `Not connected` ao enviar mensagem

Sintoma:

```text
Not connected
```

Causa comum: o inbox/canal do CRM ainda aponta para uma instancia antiga do
Evolution Go ou o campo `provider_connection` ficou salvo como `close`, mesmo
depois de reconectar outra instancia.

Verificar a conversa e o canal:

```bash
cd ~/git/evo-crm-community
docker compose exec -T evo-crm bundle exec rails runner 'c=Conversation.find("CONVERSATION_UUID"); ch=c.inbox.channel; puts JSON.pretty_generate({conversation_id: c.id, inbox_id: c.inbox_id, channel_id: ch.id, provider: ch.provider, phone_number: ch.phone_number, provider_config: ch.provider_config, provider_connection: ch.provider_connection})'
```

Listar instancias conectadas no Evolution Go:

```bash
curl -sS \
  -H "apikey: $(grep '^GLOBAL_API_KEY=' ~/git/evolution-go/.env | cut -d= -f2-)" \
  http://192.168.56.2:4000/instance/all
```

Corrigir o canal para a instancia conectada:

```bash
cd ~/git/evo-crm-community
docker compose exec -T evo-crm bundle exec rails runner 'ch=Channel::Whatsapp.find("CHANNEL_UUID"); cfg=ch.provider_config.deep_dup; cfg["instance_name"]="INSTANCE_NAME"; cfg["instance_uuid"]="INSTANCE_UUID"; cfg["instance_token"]="INSTANCE_TOKEN"; ch.update!(provider_config: cfg); ch.update_provider_connection!({"connection"=>"open", "error"=>nil}); puts JSON.pretty_generate({provider_config: ch.reload.provider_config, provider_connection: ch.provider_connection})'
```

Validar a partir do container do CRM:

```bash
cd ~/git/evo-crm-community
KEY=$(grep '^GLOBAL_API_KEY=' ~/git/evolution-go/.env | cut -d= -f2-)
docker compose exec -T evo-crm curl -sS \
  -H "apikey: ${KEY}" \
  http://192.168.56.2:4000/instance/info/INSTANCE_UUID
```

Saida esperada: `connected: true`.

## Evolution Go reiniciando

Ver logs:

```bash
cd ~/git/evolution-go
docker compose -f docker-compose.install.yml logs -f evolution-go
```

Teste rapido:

```bash
curl -i http://localhost:4000/server/ok
```

Observacao: os logs indicam que o Evolution Go requer registro de licenca. Use:

```text
http://localhost:4000/license/register
```

## Portas usadas

```text
3000 CRM API
3001 Auth API
4000 Evolution Go
5173 CRM Frontend
5555 Core API
6379 Redis
8000 Processor
8025 Mailhog UI
8080 Bot Runtime
1025 Mailhog SMTP
5432 Postgres do CRM
```

O Postgres do Evolution Go nao e publicado no host para evitar conflito com a porta 5432 do CRM.
