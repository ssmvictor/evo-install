# Script install-evo-stack.sh

Arquivo (na raiz deste repositorio):

```text
install-evo-stack.sh
```

Executar (a partir da raiz do repositorio clonado):

```bash
./install-evo-stack.sh
```

Em VM acessada pelo host, por exemplo Windows acessando VirtualBox em `192.168.56.2`, force o host publico:

```bash
PUBLIC_HOST=192.168.56.2 ./install-evo-stack.sh
```

## Variaveis principais

O script aceita variaveis de ambiente para customizacao:

```bash
SUDO_PASSWORD=123456
BASE_DIR=~/git
EVOGO_API_KEY=<chave-da-api>
PUBLIC_HOST=192.168.56.2
PUBLIC_SCHEME=http
```

Exemplo:

```bash
SUDO_PASSWORD=123456 BASE_DIR=~/git PUBLIC_HOST=192.168.56.2 ./install-evo-stack.sh
```

Observacao: a senha `123456` foi colocada no script conforme solicitado. Isso e pratico para reinstalacao, mas inseguro para ambiente compartilhado ou producao.

## Fluxo do script

O script executa estes passos:

1. Detecta Ubuntu/Debian.
2. Instala dependencias basicas.
3. Instala Docker e Docker Compose.
4. Habilita Docker no boot com `systemctl enable --now docker`.
5. Adiciona o usuario atual ao grupo `docker`.
6. Configura Git para converter submodulos SSH do GitHub para HTTPS.
7. Clona ou atualiza o Evo CRM Community.
8. Inicializa submodulos do Evo CRM.
9. Cria `.env` do Evo CRM a partir de `.env.example`, se ainda nao existir.
10. Aplica patches locais no Evo CRM e Evo Auth e, ao final dessa etapa, detecta/configura as URLs publicas no `.env`.
11. Executa `make setup` no Evo CRM.
12. Clona ou atualiza o Evolution Go.
13. Cria `.env` do Evolution Go, se ainda nao existir.
14. Cria `docker-compose.install.yml` para Evolution Go.
15. Sobe o Evolution Go.

## Patches aplicados pelo script

### Submodulos via HTTPS

Alguns submodulos do Evo CRM vinham com URL SSH (`git@github.com:`). O script troca para HTTPS para evitar falha em ambientes sem chave SSH.

### Frontend

O Dockerfile do frontend falhou com `npm ci` porque o lockfile estava fora de sincronia com `package.json`. O script altera:

```dockerfile
RUN npm ci
```

para:

```dockerfile
RUN npm install
```

O script tambem ajusta o `nginx.conf` do frontend para permitir chamadas HTTP/WebSocket para APIs locais publicadas em outras portas:

```text
connect-src 'self' http: https: ws: wss:
```

Isso evita bloqueio por CSP quando o frontend abre em `http://192.168.56.2:5173` e chama `http://192.168.56.2:3000` ou `http://192.168.56.2:3001`.

O `docker-compose.yml` monta o `nginx.conf` do repositorio no container para que a CSP corrigida continue ativa em recriacoes sem rebuild.

### URLs publicas para VM/host

Por padrao, muitos exemplos usam `localhost`. Isso funciona dentro da propria VM, mas falha quando o navegador esta no host Windows/macOS: nesse caso `localhost` aponta para o host, nao para a VM.

O script agora detecta um IP publico/local, priorizando interfaces `192.168.56.x`, ou usa `PUBLIC_HOST` quando informado. Com `PUBLIC_HOST=192.168.56.2`, ele grava no `.env`:

```text
FRONTEND_URL=http://192.168.56.2:5173
AUTH_SERVICE_URL=http://192.168.56.2:3001
BACKEND_URL=http://192.168.56.2:3000
API_URL=http://192.168.56.2:8000
APP_URL=http://192.168.56.2:8000
VITE_API_URL=http://192.168.56.2:3000
VITE_AUTH_API_URL=http://192.168.56.2:3001
VITE_WS_URL=http://192.168.56.2:3000
VITE_EVOAI_API_URL=http://192.168.56.2:5555
VITE_AGENT_PROCESSOR_URL=http://192.168.56.2:8000
```

Tambem adiciona `http://192.168.56.2:5173` em `CORS_ORIGINS`.

### Evo Auth setup survey

O auth service tinha a associacao `User#setup_survey_response`, mas faltavam model/tabela/controller em algumas instalacoes. Isso causava erro 500 no login apos autenticar:

```text
Missing model class SetupSurveyResponse for the User#setup_survey_response association
```

O script garante a presenca de:

```text
evo-auth-service-community/app/models/setup_survey_response.rb
evo-auth-service-community/db/migrate/20260509195200_create_setup_survey_responses.rb
evo-auth-service-community/app/controllers/api/v1/setup_survey_controller.rb
```

### CRM Rails entrypoint

O `rails.sh` executava `rails db:prepare` antes de `db:schema:load`, causando erro de tabela duplicada na instalacao inicial. O script altera o entrypoint para pular `db:prepare` quando o comando contem `db:schema:load`.

### Makefile do CRM

O schema load do Rails pode falhar com `ActiveRecord::EnvironmentMismatchError` se uma tentativa anterior marcou o banco em outro ambiente. O script adiciona:

```bash
DISABLE_DATABASE_ENVIRONMENT_CHECK=1
```

ao comando de schema load.

O script tambem adiciona:

```bash
docker compose run --rm evo-processor alembic stamp head
```

apos os seeds, para evitar que o processor tente recriar tabelas ja carregadas pelo schema do CRM.

### Healthchecks

Foram ajustados healthchecks locais:

- `evo-core`: usa `/health`.
- `evo-frontend`: usa `/`.
- `evo-auth-sidekiq`: healthcheck desabilitado, porque sidekiq nao expoe HTTP.

### Evolution Go

O compose original expunha Postgres na porta `5432`, que ja e usada pelo CRM. O script cria:

```text
~/git/evolution-go/docker-compose.install.yml
```

Esse arquivo nao publica a porta 5432 do Postgres do Evolution Go no host, evitando conflito.

## Idempotencia

O script pode ser rodado novamente. Ele tenta preservar `.env` existentes e atualizar repositorios com `git pull --ff-only`.

Ponto de atencao: os segredos do Evo CRM sao normalizados no `.env` para evitar interpolacao do Docker Compose. Em ambiente definitivo, defina segredos fixos e guarde backup do `.env`.
