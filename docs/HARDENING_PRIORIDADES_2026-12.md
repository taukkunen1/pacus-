# PACUS — segurança, concorrência e experiência (dezembro de 2026)

## Publicação e autenticação

O frontend atual está em https://www.pacus.com.br e a API em https://pacus-pacus-api.fly.dev. Não ativar cookies entre esses sites diferentes: navegadores podem bloquear cookies de terceiros. O novo modo mantém a configuração anterior como padrão (off).

Procedimento de ativação, somente após validar o PR e a configuração real:

1. No Fly.io, adicionar certificado para api.pacus.com.br ao aplicativo já existente (sem criar outra máquina). Conferir os registros solicitados pelo Fly.io e configurá-los no provedor DNS do domínio; confirmar propriedade e HTTPS. Referência: https://fly.io/docs/networking/custom-domain/.
2. Publicar o backend existente com PACUS_BROWSER_SESSIONS=staged. A imagem aceita o argumento PACUS_RELEASE com o SHA do código. A partir do diretório backend: `fly deploy --build-arg PACUS_RELEASE="$(git rev-parse HEAD)"`. Configurar o modo no Fly.io antes do deploy. Não alterar a máquina, região ou política de autosleep.
3. Confirmar https://api.pacus.com.br/api/v1/health com status ok, release correto e authMode staged. Testar o fluxo completo em navegador real e com conta de teste, incluindo login, saída, perfil trocado em outra aba, CORS, Safari/Chrome, expiração e revogação de sessões.
4. Somente após essa validação, definir a variável do repositório PACUS_COOKIE_SESSIONS=true e executar o workflow Deploy PACUS Flutter Web. A compilação exige DNS/HTTPS e resposta de saúde compatível antes da publicação.
5. Depois de confirmar o frontend, mudar PACUS_BROWSER_SESSIONS=required no backend, eliminando o fallback de autenticação Bearer. Se for necessário reverter antes disso, manter staged e publicar o frontend com a variável false. Uma reversão depois de required exige coordenar também o modo do backend.
6. Registrar PACUS_EXPECTED_BACKEND_RELEASE no GitHub quando a revisão publicada for confirmada. O monitoramento existente compara esse valor sem aumentar a frequência dos probes.

No modo cookie, o segredo opaco tem 256 bits aleatórios; somente seu hash é persistido no MongoDB. O navegador recebe cookie __Host- com Secure, HttpOnly, SameSite=Strict, sem Domain. O marcador de sessão armazenado pelo frontend não autentica sozinho. Origem e cabeçalhos próprios são obrigatórios. Expiração por inatividade de 7 dias, renovação limitada a uma vez por dia e prazo absoluto máximo de 30 dias; novo login rotaciona o segredo. Sessões expiradas são removidas por índice TTL. Troca de senha/PIN e revogação de todas as sessões continuam verificadas pelo versionamento do perfil. A sessão pode estar revogada no servidor enquanto dados locais anteriores permanecem visíveis offline; nenhuma escrita é autorizada sem revalidação. HttpOnly reduz a exposição do segredo, mas não elimina riscos de XSS nem torna desnecessário revisar os fluxos autenticados.

O bloqueio por perfil usa reserva atômica de cinco tentativas por janela de 15 minutos no banco, persistindo após reiniciar e entre instâncias. Registros TTL contêm identificador interno e operação; não são criados para alvos inexistentes. O rate limit por IP continua ativo. Não é um mecanismo completo contra ataques distribuídos; a enumeração de perfis via código familiar ainda merece revisão separada. No modo legado, JWT continua no navegador até a migração.

## Integridade da carteira

Aprovação/rejeição de resgates, débito, estoque e auditoria passaram a usar uma transação MongoDB. Compras e ajustes absolutos se serializam no documento da carteira do PACUS. Pedidos antigos que já têm lançamento e continuam pendentes exigem conferência humana (não cobrar ou reembolsar automaticamente). Ajuste de saldo nunca diminui o total. A carteira continua baseada na soma do ledger. Ações de tarefa têm controle de versão e a gravação da recompensa de hidratação é conciliada transacionalmente. Uma correção legítima de um registro errado ainda pode produzir um estorno contábil; não usá-lo como punição. Testes concorrentes devem passar antes de publicar. Esta etapa não garante idempotência de toda solicitação de criação de resgate com IDs diferentes, nem corrige automaticamente anomalias históricas. Não há migração destrutiva.

## Revisão de índices e latência

O script database/mongodb/audit/index-inventory.js lista índices e avalia planos de consulta com identificadores sintéticos, sem imprimir documentos ou alterar índices. O workflow é executado uma vez ao integrar esse script à main e pode ser chamado manualmente se o segredo MONGODB_URI já estiver configurado. Não confundir sucesso de um workflow pulado com inventário realizado. Priorizar revisão de chat por família/_id, histórico por família/status/data, ledger por família/tarefa, estoque, resgates e registros de hidratação. Não criar ou apagar índices de produção sem conferir inventário, tamanho, padrão de uso e quota do Atlas. O script não mede execução com dados reais. Sugestões de autonomia agora consultam no máximo 30 rotinas no MongoDB, e recompensas de hidratação consultam apenas o identificador relevante, sem transferir o extrato inteiro.

## Autonomia, reforço e navegação

Manter tarefas com zero pontos como alternativa; resgates opcionais, nenhuma retirada manual punitiva, tempo de tela não vendido por pontos; crescimento do personagem independente do desempenho. O badge de tarefas incompletas foi retirado da navegação (progresso continua visível na rotina), reduzindo pressão permanente e consultas à rotina fora da aba Hoje. Sugestões de rotina apresentam ajustes como possibilidades, não como avaliação da pessoa. Pedidos de ajuda e combinados de tempo de tela continuam independentes dos pontos. A taxa monetária configurável não significa dinheiro real ou transferência bancária. Não condicionar alimentação, água, sono, afeto ou cuidados a recompensas.

Referências de fundamentação e limites: docs/PROPOSITO.md e docs/CHILD_DEVELOPMENT_EVIDENCE.md. A literatura embasa princípios de design, não valida clinicamente o aplicativo. A revisão desta etapa é de código, não um ensaio clínico ou certificação de conformidade.

A navegação compartilha os mesmos destinos e tema. Em telas pequenas, quatro destinos (Hoje, Chat, Loja, Mais) evitam comprimir sete botões; o menu Mais reúne as demais telas e o painel lateral permanece no desktop. Testes de widget verificam todos os destinos em quatro dimensões nos dois temas. Isso não é inspeção visual de todo conteúdo de cada tela em produção: validar em celular, tablet e desktop com conta de teste, incluindo zoom e leitor de tela.

## Restrições

Nenhum serviço novo, plano adicional ou recurso de CPU/RAM foi contratado. Sessões persistentes, transações e verificações adicionam operações no MongoDB; medir latência e consumo real antes de afirmar custo variável zero. O deploy da API e o inventário real dos índices exigem acesso autorizado ao Fly.io e ao Atlas ou credencial já configurada no GitHub. O fluxo jurídico de LGPD/ECA não faz parte desta etapa.
