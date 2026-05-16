# Operacao diaria

## Ver status geral

```bash
docker ps
```

Com restart policy:

```bash
docker inspect $(docker ps -q) --format '{{.Name}} restart={{.HostConfig.RestartPolicy.Name}} status={{.State.Status}} health={{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}'
```

## Evo CRM

Diretorio:

```bash
cd ~/git/evo-crm-community
```

Ver containers:

```bash
docker compose ps
```

Subir:

```bash
docker compose up -d
```

Parar sem apagar dados:

```bash
docker compose stop
```

Iniciar apos stop:

```bash
docker compose start
```

Logs de todos os servicos:

```bash
docker compose logs -f
```

Logs de um servico:

```bash
docker compose logs -f evo-crm
docker compose logs -f evo-auth
docker compose logs -f evo-processor
docker compose logs -f evo-core
docker compose logs -f evo-frontend
```

## Evolution Go

Diretorio:

```bash
cd ~/git/evolution-go
```

Ver containers:

```bash
docker compose -f docker-compose.install.yml ps
```

Subir:

```bash
docker compose -f docker-compose.install.yml up -d
```

Parar sem apagar dados:

```bash
docker compose -f docker-compose.install.yml stop
```

Iniciar apos stop:

```bash
docker compose -f docker-compose.install.yml start
```

Logs:

```bash
docker compose -f docker-compose.install.yml logs -f
```

## Testes rapidos

Evolution Go:

```bash
curl -i http://localhost:4000/server/ok
```

Evo CRM frontend:

```bash
curl -i http://localhost:5173/
```

Evo CRM frontend pelo IP da VM:

```bash
curl -i http://192.168.56.2:5173/
curl -i http://192.168.56.2:5173/login
```

Evo Auth pelo IP da VM:

```bash
curl -i http://192.168.56.2:3001/health
```

Login invalido deve retornar `401 Unauthorized`, nao `500`:

```bash
curl -i \
  -H 'Origin: http://192.168.56.2:5173' \
  -H 'Content-Type: application/json' \
  -X POST http://192.168.56.2:3001/api/v1/auth/login \
  --data '{"email":"nonexistent@example.com","password":"wrong-password"}'
```

Evo Core:

```bash
curl -i http://localhost:5555/health
```

Evo Processor:

```bash
curl -i http://localhost:8000/health
```

## Reiniciar tudo

CRM:

```bash
cd ~/git/evo-crm-community
docker compose restart
```

Evolution Go:

```bash
cd ~/git/evolution-go
docker compose -f docker-compose.install.yml restart
```

## Cuidado com comandos destrutivos

Evite usar sem backup:

```bash
docker compose down -v
```

O `-v` apaga volumes e pode remover dados do banco.
