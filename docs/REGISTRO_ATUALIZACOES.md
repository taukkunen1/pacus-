# Registro de atualizações

## 2026-12-29 — Lanches após a rotina da manhã

- O botão de lanche depende da conclusão de todas as tarefas ativas da manhã no dia da família. Sem tarefas pela manhã, o lanche fica disponível. O servidor verifica novamente antes de cobrar cada porção.
- O teste HTTP cobre uma manhã vazia, conclusão parcial, saldo preservado, tarde pendente e nova tarefa antes da segunda porção. O teste de lançamentos antigos inicializa a aplicação antes do mapeamento BSON para usar os mesmos campos do banco. O PR #134 passou em 328 testes do servidor e no CI do Flutter. Durante a transição entre versões, a tela consulta a rotina atual se a API de pets ainda não enviar a situação da manhã. Sem execução local de Flutter ou .NET neste ambiente.

## 2026-12-22 — Meus lembretes e nomes dos pets

- Avisos opcionais do perfil infantil no navegador ativo, sem notificações externas. Mensagem, horário e redução são locais. A rotina privada e o diário continuam em memória.
- Relato voluntário antes do horário reduz a frequência após 3, 6 e 9 dias distintos. Pausa e retomada sem perda de pontos.
- Nomes por família para pets já existentes. Alteração isolada sem custo nem mudança de idade. Testes de frequência, edição e adoção.

## 2026-12-22 — Dois lanches por dia

- Duas porções compartilhadas de 0,1 PP por dia operacional. O novo contador começa em zero sem apagar nem estornar lançamentos antigos. Saciedade de 12 horas desde o último lanche, sem intervalo obrigatório.
- Cada porção tem chave própria por família e dia. Testes HTTP cobrem reenvio concorrente, troca de dia, ordem das porções e bloqueio da terceira. A tela mantém o limite antigo até a atualização da API.

## 2026-12-22 — Ovo à escolha e saciedade

- Um ovo gratuito por família, com confirmação e início na data operacional da escolha. O registro de custo zero usa o bloqueio da carteira e não substitui as adoções existentes.
- Cada lanche compartilhado mantém os pets nascidos saciados por 24 horas. A barra é informativa, sem morte ou redução de crescimento. Aviso na tela Hoje com atalho para PACUS.
- Teste HTTP de escolha concorrente, repetição, saldo e saciedade. Prévia visual com dados simulados.

## 2026-12-22 — Bichinhos e lanche compartilhado

- A tela usa a fase salva do axolote e os dias da tartaruga desde a adoção. Não altera os registros de crescimento. Animação pausável com opção de movimento reduzido.
- Lanche opcional de 0,1 PP para a família por dia operacional. Débito transacional com identificador estável. Pontos e saldo usam Decimal128 compatível com os inteiros já gravados. Publicar a API antes do cliente. Versões antigas da API com leitura inteira não devem processar lançamentos fracionários.
- Testes de leitura de BSON legado, saldo, idade e pedidos simultâneos. A validação em CI usa contas de teste, sem acessar dados de produção.

## 2026-12-22 — Modo individual

- Entrada na rotina infantil. Ordem, marcas, planos e motivos existem só na sessão. O diário mostra as respostas escolhidas presencialmente. Não há sincronização nem pontos privados. A lista familiar permanece independente.
- Testes de widget para ordem, isolamento e apresentação seletiva. Sintaxe Dart verificada com tree-sitter e diferenças verificadas com git diff --check. Flutter indisponível neste ambiente. Executar flutter analyze e flutter test antes de publicar.

## 2026-11-28 — Rotina sem divisão em etapas

- Removidos da interface a divisão em etapas, os controles do painel de apoio e a configuração de etapas em tarefas permanentes. As tarefas continuam disponíveis na lista para conclusão direta. O histórico e os dados existentes são preservados.

## 2026-11-27 — Rotina sem cronômetro de jogo

- Removidos da tela inicial o cronômetro de jogo, seus controles, o alarme e o ajuste de tempo. A tela de configurações deixa de expor o limite diário.
- A loja deixa de oferecer novos resgates e cadastros de recompensas de tempo. Resgates pendentes continuam disponíveis para revisão e os registros existentes são preservados.
- O chat da criança deixa de exibir o bloco “Precisa de apoio?” e as respostas sugeridas. O campo de mensagem continua disponível.

## 2026-11-27 — Minha rotina como única visualização das tarefas

- A tela inicial mostra diretamente a lista agrupada por manhã, tarde e noite para crianças e adultos. Foram removidos o cartão “Próxima tarefa” e o botão que alternava para essa visualização.
- Validação estática: conferidas a remoção das referências ao modo anterior e a presença das ações de conclusão e ajuda na lista. O ambiente local não tem o SDK Flutter disponível.

## 2026-11-20 — Volume e alarme do cronômetro

- Implementado controle de volume de 0% a 100%, com padrão de 80%, persistido neste navegador/aparelho. O controle aparece antes e durante a sessão e no aviso de término. Volume zero mantém o aviso visual.
- Substituídos os três sons curtos por um WAV sintetizado com 30 segundos contínuos, sem dependência de downloads de áudio. Incluídos teste de som de dois segundos, parada manual, parada automática e liberação do player ao sair da tela.
- O alarme começa no término da contagem independentemente da resposta da API. O modal não espera o alarme terminar. Fechar o modal também interrompe o áudio.
- Arquivos principais: `flutter_app/lib/screens/home_screen.dart`, `flutter_app/lib/ui/timer_alarm.dart`, `flutter_app/lib/ui/timer_alarm_controls.dart` e `flutter_app/test/timer_alarm_test.dart`. Regras duráveis documentadas em `AGENTS.md`.
- Validação local: Flutter 3.50.1 / Dart 3.14.0; `flutter test` passou com 31 testes, incluindo sete novos testes de áudio/cronômetro; `flutter build web --release --dart-define=PACUS_API_BASE_URL=https://pacus-pacus-api.fly.dev/api/v1` passou; `git diff --check` passou.
- `flutter analyze` encontrou avisos informativos sobre imports Material obsoletos no Flutter atual. Removido um import desnecessário introduzido nesta alteração. `flutter analyze --no-fatal-infos` passou com 19 avisos informativos e sem erros ou warnings. Os três workflows Flutter usam essa opção, mantendo erros e warnings bloqueantes e os avisos informativos visíveis.
- Limitações: reprodução física e autoplay em navegadores reais não foram testados; restrições do navegador, aba fechada ou volume do sistema podem impedir som. Os testes usam player simulado e também conferem duração e ausência de lacunas no WAV gerado.
- GitHub: PR #111 integrado em main, commit f446e0ec0ef51128f2b40a826922ccb82d362081. PACUS CI (frontend e backend), Flutter Web CI, Secret scan e CodeQL passaram no commit de origem 7e8494d83bdda8f74d01ae32167e346ad07bbcbc.
- Publicação confirmada: workflow Deploy PACUS Flutter Web, execução 44818215489, concluiu com sucesso. https://www.pacus.com.br/ retornou HTTP 200; o main.dart.js servido retornou HTTP 200 e contém os novos textos de volume, duração e parada, além da chave de preferência local. Isso confirma os arquivos publicados; não substitui teste auditivo em navegador real.
- O arquivo de auditoria preexistente não integra esta alteração. O SDK Flutter foi preparado em C:/Users/pedro/.cache/pacus-flutter-sdk; arquivos gerados de build e dependências ficaram apenas no checkout local.
