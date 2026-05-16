# Instalacao realizada

Data da instalacao: 2026-05-09

Diretorio base (`BASE_DIR`, padrao `$HOME/git`):

```text
~/git
```

Arquivos e repositorios:

```text
<repositorio>/install-evo-stack.sh
<repositorio>/docs
~/git/evo-crm-community
~/git/evolution-go
~/git/evolution-go/docker-compose.install.yml
```

O script e os docs ficam neste repositorio. Os diretorios `evo-crm-community` e `evolution-go` sao criados pelo script em `BASE_DIR` (padrao `$HOME/git`, ou seja `~/git`); eles nao ficam dentro do repositorio.

## O que foi instalado

O script instalou ou validou:

- Docker
- Docker Compose
- Git
- Make
- OpenSSL
- Dependencias basicas de sistema

No Debian trixie, o repositorio oficial da Docker nao tinha pacote `docker-ce` disponivel no momento da instalacao. Por isso o script usa fallback para os pacotes nativos:

```bash
docker.io
docker-compose
```

Quando necessario, o script cria um link para permitir uso de:

```bash
docker compose
```

## Repositorios clonados

Evo CRM Community:

```bash
git clone --recurse-submodules https://github.com/evolution-foundation/evo-crm-community.git ~/git/evo-crm-community
```

Evolution Go:

```bash
git clone https://github.com/evolution-foundation/evolution-go.git ~/git/evolution-go
```

## URLs principais

Evo CRM:

```text
Frontend:      http://192.168.56.2:5173
Setup inicial: http://192.168.56.2:5173/setup
Login:         http://192.168.56.2:5173/login
CRM API:       http://192.168.56.2:3000
Auth API:      http://192.168.56.2:3001
Core API:      http://192.168.56.2:5555
Processor:     http://192.168.56.2:8000
Bot Runtime:   http://192.168.56.2:8080
Mailhog:       http://localhost:8025
```

Se estiver acessando de dentro da propria VM, `localhost` tambem funciona. Se estiver acessando a VM pelo Windows/host, use o IP da VM. Nesta instalacao o IP publico/local usado foi `192.168.56.2`.

O instalador aceita:

```bash
PUBLIC_HOST=192.168.56.2 ./install-evo-stack.sh
```

Isso evita que o frontend carregado pelo host tente chamar APIs em `localhost`, o que apontaria para o proprio host em vez da VM.

Evolution Go:

```text
API:     http://localhost:4000
Manager: http://localhost:4000/manager/login
Swagger: http://localhost:4000/swagger/index.html
Health:  http://localhost:4000/server/ok
```

## Inicio automatico

Docker esta habilitado no boot:

```bash
systemctl is-enabled docker
systemctl is-active docker
```

O `docker-compose.install.yml` do Evolution Go, gerado pelo script, define explicitamente:

```yaml
restart: unless-stopped
```

Os containers do Evo CRM herdam a politica definida no `docker-compose.yml` upstream; o script nao altera essa politica. Onde a politica for `unless-stopped` (ou `always`), os containers sobem automaticamente apos reboot, desde que nao tenham sido parados manualmente com `docker stop` ou `docker compose down`.

## Correcoes locais aplicadas

Esta instalacao inclui ajustes locais para o ambiente VM/host:

- `.env` do Evo CRM configurado com URLs publicas em `192.168.56.2`.
- `CORS_ORIGINS` inclui `http://192.168.56.2:5173`.
- CSP do nginx frontend permite `http:` e `ws:` em `connect-src`.
- `evo-frontend` monta `evo-ai-frontend-community/nginx.conf` no container.
- `evo-auth` inclui `SetupSurveyResponse`, migration `setup_survey_responses` e controller `/api/v1/setup_survey`.
