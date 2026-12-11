# PACUS — revisão de desenvolvimento, privacidade e acessibilidade
Data: 11/12/2026. Revisão técnica e bibliográfica, não certificação jurídica nem validação clínica.

## Evidência e decisões de produto
- Autonomia com estrutura, escolha e apoio do responsável: meta-análise, PMID 39052356 (https://pubmed.ncbi.nlm.nih.gov/39052356/). Associação com bem-estar, não demonstra eficácia do PACUS.
- Reconhecer ações e estratégias, sem julgar inteligência ou valor pessoal: Mueller e Dweck, PMID 9686450 (https://pubmed.ncbi.nlm.nih.gov/9686450/).
- Recompensas materiais contingentes podem reduzir motivação intrínseca em alguns contextos: Deci et al., PMID 10589297 (https://pubmed.ncbi.nlm.nih.gov/10589297/). Pontos opcionais, moderados, nunca condicionar necessidades básicas ou afeto; não aumentar pontos automaticamente em atividades já prazerosas.
- AAP, Digital Ecosystems, Children, and Adolescents, 20/01/2026, DOI 10.1542/peds.2025-075320: priorizar bem-estar sobre engajamento, permitir terminar o uso, evitar anúncios, recompensas intermitentes, rankings, streaks punitivos e estímulos compulsivos.
- O crescimento do personagem não deve depender do desempenho; evitar usar a criatura como ameaça. O chat familiar não substitui diálogo presencial.
- Sem alegações de tratamento de ansiedade ou transtornos; não há ensaio clínico do produto.

## Linguagem e design
- Interface: membro, responsável, família; nomes carregados do perfil, nunca exemplos pessoais fixos. Identificadores internos Child e referências legais a crianças/adolescentes são mantidos.
- Tema comum para menus, seletores, caixas de diálogo e controles de aparência; tipografia Nunito, contraste e arredondamento. WCAG 2.2 (https://www.w3.org/TR/WCAG22/): validar contraste, zoom, foco, leitura por tecnologias assistivas e alvos de toque. Teste de tema não equivale a auditoria completa de acessibilidade.
- Validação visual manual em diferentes tamanhos, temas e níveis de zoom continua necessária.

## Segurança e conformidade: lacunas e prioridades
- Proteções de código existentes incluem hash PBKDF2, JWT, autorização por família e papel, limites de tentativas, HTTPS/CORS, auditoria e testes de isolamento. A configuração de produção, segredos e permissões administrativas requer inspeção independente.
- JWT em armazenamento acessível a JavaScript e ausência de revogação imediata: revisar sessões curtas, renovação/revogação, proteção XSS e logout em todos os dispositivos. Não alterar a duração de forma isolada sem fluxo de renovação.
- O código familiar permite buscar identificadores e nomes de membros sem autenticação, embora haja rate limit. Avaliar minimização/exposição de nomes e um fluxo de convite seguro; não testar com contas reais sem autorização.
- Confirmar configuração do Atlas, 2FA, proteção de branch, alertas, resposta a incidentes, backups e restauração. O rate limit/bloqueio em memória não persiste ao reiniciar.
- LGPD art. 14: melhor interesse, informação clara, base legal e consentimento quando aplicável. Enunciado CD/ANPD 1/2023: https://www.gov.br/anpd/pt-br/assuntos/noticias/anpd-divulga-enunciado-sobre-o-tratamento-de-dados-pessoais-de-criancas-e-adolescentes
- ECA Digital, Lei 15.211/2025 e Decreto 12.880/2026: avaliar aferição de idade, supervisão adequada, privacidade por padrão, mitigação de riscos e mecanismos de denúncia. https://www.planalto.gov.br/ccivil_03/_ato2023-2026/2025/lei/l15211.htm
- Guia de aferição de idade da ANPD, divulgado em dezembro de 2026: avaliar aplicabilidade e prazo informado de 17/03/2027. https://www.gov.br/anpd/pt-br/assuntos/noticias/anpd-publica-guia-sobre-mecanismos-de-afericao-de-idade-e-estende-prazo-para-plataformas-se-adaptarem-a-implantacao-dessas-solucoes
- Política pública e termos ainda precisam de identificação e contato institucional efetivo do controlador, revisão jurídica, documentação de operadores/transferências internacionais, análise de retenção e atualização do RIPD (incluindo armazenamento local e rascunhos).
- Dados em mensagens, imagens e textos livres podem incluir informações sensíveis. Evitar coletar dados clínicos e minimizar armazenamento. Não afirmar conformidade integral ou ausência de vulnerabilidades com base apenas no CI.

## Correções em revisão no PR 120
- Pontos opcionais (0–10), com padrão zero nos formulários; teste de tarefa sem prêmio e rejeição de valores negativos.
- Ajustes manuais de saldo não permitem redução; teste HTTP de regressão. Reversões para corrigir registros de conclusão, edição e exclusão ainda existem e não devem ser usadas disciplinarmente.
- Cadastro deixa de criar item de recompensa de tempo de tela; APIs antigas ainda existem para compatibilidade. Rever migração dos itens legados e fluxos de aprovação sem apagar histórico.
- AAP, Effective Discipline to Raise Healthy Children (2018): https://pubmed.ncbi.nlm.nih.gov/30397164/.
