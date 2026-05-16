# Seguranca

## Senha sudo no script

O script contem:

```bash
SUDO_PASSWORD="${SUDO_PASSWORD:-123456}"
```

Isso foi feito conforme solicitado para automatizar instalacoes futuras.

Risco: qualquer usuario com acesso de leitura ao arquivo pode ver a senha.

Recomendacao apos concluir a instalacao:

```bash
chmod 700 install-evo-stack.sh
```

Opcao mais segura: remover a senha do arquivo e executar assim:

```bash
SUDO_PASSWORD='senha-aqui' ./install-evo-stack.sh
```

## Arquivos .env

Arquivos sensiveis:

```text
~/git/evo-crm-community/.env
~/git/evolution-go/.env
```

Eles contem chaves, senhas e configuracoes de banco.

Recomendacoes:

- Nao publicar esses arquivos em repositorio.
- Fazer backup seguro antes de migrar servidor.
- Trocar segredos antes de usar em producao.
- Evitar caracteres `$` nos segredos se eles forem lidos diretamente pelo Docker Compose.

## Evolution Go

O Evolution Go gera uma chave `GLOBAL_API_KEY` no `.env` se o arquivo ainda nao existe.

Consultar:

```bash
grep '^GLOBAL_API_KEY=' ~/git/evolution-go/.env
```

Os logs indicam exigencia de licenca. Para registrar:

```text
http://localhost:4000/license/register
```

## Exposicao de portas

As portas estao publicadas em `0.0.0.0`, ou seja, podem ficar acessiveis pela rede dependendo do firewall do servidor.

Portas principais:

```text
3000
3001
4000
5173
5555
6379
8000
8025
8080
1025
5432
```

Para producao, recomenda-se colocar proxy reverso com HTTPS e restringir portas internas via firewall.

## Backup

Antes de atualizar ou migrar, faca backup dos volumes Docker.

Listar volumes:

```bash
docker volume ls
```

Ver volumes usados pelo CRM:

```bash
cd ~/git/evo-crm-community
docker compose config --volumes
```

Ver volumes usados pelo Evolution Go:

```bash
cd ~/git/evolution-go
docker compose -f docker-compose.install.yml config --volumes
```

