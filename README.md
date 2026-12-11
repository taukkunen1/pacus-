# PACUS

PACUS é um sistema de apoio à rotina familiar que ajuda crianças a desenvolver autonomia, responsabilidade e hábitos positivos por meio de pequenas tarefas diárias, acompanhamento dos adultos e reforço positivo — sem transformar a rotina numa experiência de punição. Veja o propósito completo (e o porquê de decisões como "tarefa não concluída nunca desconta saldo") em [`docs/PROPOSITO.md`](docs/PROPOSITO.md).

Na prática, hoje isso é um app de rotina com histórico diário, tarefas dinâmicas, Pacus Points e um bichinho virtual (o PACUS) que cresce independente do desempenho.

## Arquitetura

Flutter Web -> ASP.NET Core 10 / C# -> MongoDB Atlas

O frontend oficial do PACUS é `flutter_app/`; o frontend HTML/CSS/JS legado foi aposentado após a auditoria final de migração.

## Regras centrais
- Cada dia começa às 00:00 no fuso horário da família.
- O histórico dos dias encerrados é preservado.
- As tarefas do dia são independentes da configuração permanente.
- Existem três tipos: `mandatory`, `expected`, `challenge`.
- Cada tarefa pode valer de 0 a 10 Pacus Points. Tarefas não concluídas não descontam pontos.
- Tarefa concluída ganha pontos; não concluída ganha zero e não perde saldo.
- 1 Pacus Point equivale a R$ 0,06 (configurável por família em `Settings.PointToBrlRate`).
- O PACUS cresce uma vez por dia encerrado, independentemente da conclusão das tarefas.
- A criança pode alterar somente as tarefas do dia atual, conforme permissões.
- O adulto administra regras permanentes, configurações e histórico autorizado.

## Hidratação por perfil

O registro de água e a meta diária são separados por perfil. Cada registro aceita
50–1000 mL; metas configuráveis ficam entre 500–4000 mL e a recompensa, quando
habilitada, é de 0–5 PP uma única vez por perfil/dia. Ultrapassar a meta não gera
pontos extras. A meta do aplicativo é uma configuração familiar, não uma recomendação
médica.

## Loja de Pacus Points
O adulto cadastra itens (brinquedo, atividade, outro); a criança solicita o resgate e o adulto aprova ou rejeita. Ao aprovar, o saldo é debitado (nunca na solicitação). Cada item pode opcionalmente ter:
- **Limite diário** (`dailyLimit`) — quantas vezes por dia operacional este item pode ser resgatado (pedidos rejeitados não contam para o limite).

A loja não oferece recompensas de tempo de tela. Itens antigos ficam fora do catálogo; pedidos pendentes podem ser encerrados sem desconto. O histórico é preservado.

## Desenvolvimento local

### API
1. Configure `MONGODB_URI`, `MONGODB_DATABASE` e `JWT_SECRET`.
2. Execute `dotnet restore backend/Pacus.sln`.
3. Execute `dotnet run --project backend/src/Pacus.Api`.
4. Health: `GET /api/v1/health`.

### Frontend Flutter
1. Entre em `flutter_app/`.
2. Execute `flutter pub get`.
3. Desenvolvimento: `flutter run -d chrome --dart-define=PACUS_API_BASE_URL=http://localhost:5000/api/v1` (ajuste a porta da API se necessário).
4. Produção web: `flutter build web --release --dart-define=PACUS_API_BASE_URL=https://pacus-pacus-api.fly.dev/api/v1`.

## CI/CD
`.github/workflows/ci.yml` valida backend e Flutter (`analyze`, `test` e `build web`).
`.github/workflows/pages.yml` compila e publica o Flutter Web no GitHub Pages com o domínio `www.pacus.com.br`.
`.github/workflows/production-health.yml` monitora a produção a cada 15 minutos (frontend, API, MongoDB e CORS).

## Deploy da API
`backend/Dockerfile` gera uma imagem ASP.NET Core 10. `deploy/docker-compose.yml` documenta a execução com MongoDB Atlas externo. Hospedada em produção no Fly.io (`pacus-pacus-api.fly.dev`, região `iad`); migrada do Render em 2026-09-09 — ver `docs/ESTADO_ATUAL.md` para o histórico da migração.

## Segurança
Nunca commitar senha do MongoDB, JWT secret ou connection strings reais. Checklist completo de segurança/LGPD em `docs/SECURITY_LGPD_CHECKLIST.md`.

## Estado atual do projeto
Ver `docs/ESTADO_ATUAL.md` para o retrato atual e `docs/FLUTTER_MIGRATION_AUDIT.md` para a auditoria final da migração.


## Comunicação V2

A V2 já inclui estado de leitura por usuário, badge de mensagens não lidas e pedidos rápidos da criança no Chat. O adulto pode aprovar/recusar pedidos no próprio Chat; pedidos de tempo extra aplicam os minutos ao game timer quando aprovados. A criança pode escolher a duração do pedido de tempo extra e incluir uma observação opcional.

A API da loja não aceita mais o campo `screenTimeMinutes`. O campo BSON legado permanece somente para identificar registros históricos retirados, sem gerar novos minutos ou débitos. O cronômetro familiar não depende da conclusão de tarefas.
