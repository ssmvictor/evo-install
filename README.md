# Documentacao do ambiente Evo

Esta pasta documenta a instalacao feita neste servidor para rodar:

- Evo CRM Community
- Evolution Go
- Docker e Docker Compose

Arquivos principais:

- [instalacao.md](./docs/instalacao.md): resumo do que foi instalado e onde ficou cada arquivo.
- [install-evo-stack.md](./docs/install-evo-stack.md): explicacao do script `install-evo-stack.sh`.
- [operacao.md](./docs/operacao.md): comandos para verificar, iniciar, parar e acompanhar logs.
- [troubleshooting.md](./docs/troubleshooting.md): erros encontrados durante a instalacao e como foram corrigidos.
- [seguranca.md](./docs/seguranca.md): pontos de seguranca, senhas e cuidados antes de usar em producao.

Script de instalacao (na raiz deste repositorio):

```bash
install-evo-stack.sh
```

Para executar (a partir da raiz do repositorio clonado):

```bash
./install-evo-stack.sh
```

Para VM acessada pelo host Windows/macOS, execute informando o IP publico/local da VM:

```bash
PUBLIC_HOST=192.168.56.2 ./install-evo-stack.sh
```

Nesta instalacao, o frontend principal fica em:

```text
http://192.168.56.2:5173
```

Status observado nesta instalacao (2026-05-09), nao garantido pelo instalador a cada execucao:

- Docker esta ativo e habilitado no boot.
- Evolution Go usa `restart: unless-stopped` (definido pelo `docker-compose.install.yml` gerado pelo script). Os containers do Evo CRM herdam a politica do `docker-compose.yml` upstream; o script nao altera essa politica.
- Servicos principais estao rodando.
- Evolution Go responde em `http://localhost:4000/server/ok`.
- Evo CRM frontend responde em `http://192.168.56.2:5173`.
- Evo Auth responde em `http://192.168.56.2:3001/health`.
