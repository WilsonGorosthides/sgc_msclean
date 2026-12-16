# Plano de Testes — SGC para MSClean

> Define **o que** testar, **como** e **em que ordem** no MVP do SGC.
> Cobre a estratégia, os níveis de teste e o fluxo de execução; a matriz de
> rastreabilidade requisito ↔ teste vive em documento próprio
> (`docs/matriz-rastreabilidade.md`), referenciado na seção 7. Aprofunda, em plano
> formal, a Estratégia de Testes esboçada em `docs/arquitetura.md` §8 — não a
> substitui nem a contradiz.

## 1. Introdução

### 1.1 Objetivo

Estabelecer um plano de testes verificável para o MVP do SGC, garantindo que cada
funcionalidade entregue seja rastreável a um critério de aceitação de
`docs/requisitos.md`. O plano precede a implementação de cada feature (teste antes
da feature), conforme a decisão registrada na auditoria inicial e em
`arquitetura.md` §8.

### 1.2 Escopo

Este plano cobre os requisitos funcionais do **MVP**:

| RF | Descrição | Situação atual |
|---|---|---|
| RF-001 | Cadastro de Cliente | Implementado |
| RF-002 | Edição de Cliente | Implementado |
| RF-003 | Visualização da Lista | Implementado |
| RF-004 | Busca por palavra-chave | Implementado |
| RF-008 | Exclusão de Cliente | Implementado |
| RF-010 | Agenda por data (dia, semana e mês) | Implementado |
| RF-005 | Registrar atendimento (entrega enxuta: valor digitado) | Implementado |
| RF-014 | Estados de conclusão (serviço feito e cliente pagou) | Implementado |

**Fora de escopo** deste plano: RF-006 (histórico de pagamento) e RF-007
(autenticação), previstos para depois do MVP (ver README, seção Roadmap). Os
demais RFs da agenda (RF-011, RF-013) e o restante do RF-005 (valor
calculado e pré-preenchimento, RNF-006) entram neste plano à medida que são
entregues, cada um com os seus CTs escritos antes do código.

### 1.3 Owner

Wilson Gorosthides.

### 1.4 Fundamentação (ATDD)

A estratégia teste-antes deste plano segue **ATDD (Acceptance Test-Driven
Development)**: os casos de teste são **derivados dos critérios de aceitação** de
`requisitos.md` §2 e escritos **antes** da implementação da feature (o ciclo
red→green do §9). O critério de aceitação é a especificação executável — o teste
que o exercita é o roteiro que guia o código, não uma verificação escrita depois.
Sobre um projeto de usuária única e desenvolvedor solo, ATDD mantém cada entrega
rastreável a um requisito acordado, sem a cerimônia de papéis (cliente/QA/dev)
que a técnica pressupõe em times maiores.

Referências:

- ATDD — Agile Alliance: <https://www.agilealliance.org/glossary/atdd/>
- Test-Driven Development — Martin Fowler:
  <https://martinfowler.com/bliki/TestDrivenDevelopment.html>
- Introducing BDD — Dan North: <https://dannorth.net/introducing-bdd/>
- Kent Beck, *Test-Driven Development: By Example* (Addison-Wesley, 2002).
- Markus Gärtner, *ATDD by Example* (Addison-Wesley, 2012).
- Gojko Adzic, *Specification by Example* (Manning, 2011).

## 2. Estratégia e Tipos de Teste

### 2.1 Ambiente de testes

Os **testes automatizados** (unitário e widget) rodam **localmente**, via
`fvm flutter test`, sem depender de hardware — não exigem device, emulador nem
navegador.

A **verificação manual** prioriza o **dispositivo físico real da cliente** —
proprietária da MSClean e usuária única do sistema —, sempre que ele estiver
disponível. A razão é o RNF-001 (usabilidade: qualquer ação em no máximo 2 toques,
sem treinamento prévio): esse requisito só é verificável de verdade nas condições
reais de uso dela, no aparelho, no tamanho de tela e no contexto em que o app será
usado no dia a dia. Emulador Android e `fvm flutter run -d chrome` são a
**alternativa**, usada quando o device da cliente não está acessível.

| Recurso | Comando | Quando |
|---|---|---|
| Testes automatizados (unit + widget) | `fvm flutter test` | Sempre; independe de hardware |
| Verificação manual no device da cliente | `fvm flutter run -d <device>` | Preferencial, quando disponível |
| Verificação manual em emulador Android | `fvm flutter run -d <emulador>` | Alternativa |
| Verificação manual em web desktop | `fvm flutter run -d chrome` | Alternativa |

**Qual banco.** O teste manual **não grava no banco real**. O aparelho (tabela
acima) e o ambiente são escolhas separadas; o ambiente é o mais simples que
consegue verificar o passo:

| Ambiente | Comando | Usar para |
|---|---|---|
| Demonstração (padrão) | `fvm flutter run -d chrome -t lib/main_demo.dart` | Telas, cálculo e fluxo, com dados fictícios em memória |
| App de teste, com Supabase próprio | A implementar | Banco, realtime, sem internet, avisos, contatos e SQL novo |
| App real | APK de release instalado | Conferir, **sem gravar**, que a versão nova abre com os dados |

Enquanto o app de teste não existe, o passo que precisa dele fica na pilha como
"Adiado", em vez de ser feito no banco real. No celular da proprietária, só entra
o APK de release: a demonstração tem o mesmo identificador e pode desinstalar o
app. Motivos, desvantagens e opções descartadas em `arquitetura.md` §7.1.

Isto **não** é uma matriz de compatibilidade de múltiplos modelos. O RNF-003 pede
apenas que o app compile e funcione em Android e web desktop, sem exigência de
cobertura de mercado (versões de Android, tamanhos de tela, fabricantes). O que se
faz aqui é teste **dirigido à usuária real**: um único aparelho, o dela.

### 2.2 Tipos de teste

- **Unitário** — valida lógica isolada, com o cliente Supabase mockado (ver seção 5):
  - `ClientModel`: `fromMap` com campos presentes, ausentes e nulos; ida e volta
    `toMap`/`fromMap`.
  - `SupabaseService`: lógica de filtro da busca (case-insensitive, por nome ou
    endereço, resultado vazio) e mapeamento da stream para `ClientModel`.
- **Widget** — verifica os estados da `HomeScreen`:
  - **Carregando** (enquanto a stream não emitiu).
  - **Vazio** — exibe "Nenhum cliente encontrado.".
  - **Populado** — renderiza a lista ordenada por nome.
  - **Filtrando** — ao digitar na busca, a lista reduz ao correspondente e volta ao
    completo quando o campo é limpo.

- **Guarda de consistência** — verifica uma regra do projeto, não um critério de
  requisito, lendo o próprio código-fonte:
  - `design_system_test`: nenhuma tela em `lib/screens/` declara `Color(0x...)` nem
    `Colors.*`; cor vem do tema ou de `AppColors` (`design-system.md` §6). Falha
    listando arquivo e linha.
  - Não tem CT correspondente de propósito: não existe critério de aceitação em
    `requisitos.md` que ela verifique. É teste de disciplina interna, e criar um CT
    para ela seria rastrear requisito inexistente.

### 2.3 Modelo de teste (pirâmide de 3 camadas)

O projeto adota uma pirâmide enxuta, dimensionada ao porte do app:

```
        ┌─────────────────────────┐
        │  integration_test (E2E) │   Fase 2 — documentado, não ativo
        ├─────────────────────────┤
        │        widget           │   ativo hoje
        ├─────────────────────────┤
        │        unitário         │   ativo hoje (base da pirâmide)
        └─────────────────────────┘
```

- **Unitário e widget — ativos hoje.** Cobrem model, service e os estados da tela.
  O service é testado em duas camadas sem rede: o pedido que ele monta (cliente
  HTTP falso por baixo do `SupabaseClient`) e o contrato com o schema (retrato
  versionado em `test/fixtures/esquema_do_banco.json`). Mock só de chamada não
  basta: trocar o filtro de um `delete` ou o `ignoreDuplicates` do `upsert` não
  derrubava teste algum (revisão de 2026-12-15, `arquitetura.md` §8).
- **`integration_test` (E2E) — Fase 2, documentado, não ativo.** Cobriria o fluxo
  ponta a ponta cadastrar → listar → editar → excluir em app real contra um
  Supabase.

**Por que o E2E não entra agora:**

1. **Não há fluxo real para testar.** RF-001/002/008 (cadastro, edição, exclusão)
   ainda não estão implementados; sem eles, o fluxo E2E não existe.
2. **Exigiria um Supabase de teste dedicado.** Um E2E real precisa de um projeto/
   schema Supabase isolado (dados descartáveis, sem tocar produção), infraestrutura
   que não se justifica antes de haver o que testar.

**Gatilho de entrada da Fase 2:** quando RF-001, RF-002 e RF-008 estiverem
implementados, planeja-se a suíte `integration_test` do fluxo E2E — em conjunto com
o provisionamento de um Supabase de teste dedicado.

## 3. Critérios de Entrada e Saída

Aplicam-se por feature do MVP (unidade = RF de `requisitos.md`).

### 3.1 Critérios de entrada (começar a testar quando)

- Critérios de aceitação do RF definidos em `requisitos.md` §2.
- Dependências de código disponíveis (`ClientModel`, `SupabaseService`, tela alvo).
- `mocktail` disponível como dependência de teste.

### 3.2 Critérios de saída (feature pronta quando)

- Todos os critérios de aceitação do RF cobertos por ao menos um caso de teste.
- `fvm flutter test` verde (nenhum teste falhando ou pulado sem justificativa).
- `fvm flutter analyze` sem erros.
- Rastreabilidade atualizada (seção 7): o RF aponta para o(s) caso(s) de teste real.

Estes critérios são locais (suíte rodando na máquina do desenvolvedor). O gate
obrigatório é a **suíte verde** — não há etapa de "build instalável em device"
como critério de saída, e nenhum RF fica bloqueado se o aparelho da cliente não
estiver acessível no momento do fechamento.

A verificação manual é **complementar** ao gate e, quando feita, segue a ordem de
preferência da seção 2.1: primeiro o dispositivo físico da cliente; emulador
Android ou `chrome` como alternativa. Cada rodada de verificação manual realizada
é registrada em
**[`docs/execucoes-de-testes-manuais.md`](./execucoes-de-testes-manuais.md)** —
data, objeto, ambiente, resultado por CT e issues abertas a partir dos achados.

## 4. Níveis de Teste

| Nível | Alvo | Ferramenta | Situação | Diretório |
|---|---|---|---|---|
| Unitário | `ClientModel`, `SupabaseService` | `flutter_test` + `mocktail` | Ativo | `test/unit/` |
| Widget | Estados da `HomeScreen` | `flutter_test` | Ativo | `test/widget/` |
| Integração (E2E) | Fluxo cadastrar→listar→editar→excluir | `integration_test` | Fase 2 (documentado) | `integration_test/` |

Mocks e *fakes* compartilhados ficam em `test/mocks/` (ex.: mock do cliente
Supabase e da stream de `clientes`).

Os diretórios são relativos à raiz do repositório, que desde a issue #8 coincide
com a raiz do app Flutter. Substituem o
`test/widget_test.dart` legado — o smoke test do contador, que a auditoria
registrou como quebrado e será removido ao entrarem os primeiros testes reais
(`arquitetura.md` §8).

## 5. Automação de Testes

### 5.1 Ferramentas

- **`flutter_test`** — framework de teste oficial do Flutter (unitário e widget).
- **`mocktail`** — biblioteca de mock para isolar o cliente Supabase nos testes de
  service. Escolhida por **não exigir `build_runner`** (sem geração de código): os
  mocks são escritos à mão, o que mantém a suíte simples e rápida de manter no porte
  deste projeto.

### 5.2 Integração Contínua (CI)

**CI configurada** (`.github/workflows/ci.yml`, issue #45): GitHub Actions roda
`flutter analyze` e `flutter test` em cada PR para a `main` (e em push na
`main`), com a versão do Flutter fixada em sincronia com o `.fvmrc`. O gatilho
previsto na criação deste plano — "quando o RF-001 estiver perto de fechar" —
disparou com a entrega do RF-001 (issue #25).

O gate de qualidade é o **workflow verde no PR**: ele roda o `analyze` e a
suíte completa, e a ruleset da `main` impede o merge sem ele. Durante o
desenvolvimento assistido por agente, este roda apenas os testes **direcionados**
ao arquivo da feature (red→green) e, com o CI verde, faz o merge. A execução
local da suíte completa pelo desenvolvedor deixou de ser exigida em 2026-11-13:
repetia o que o CI já faz e parava cada entrega à espera dela.

**Testes manuais em pilha.** A verificação manual deixou de ser pré-condição de
cada merge. Cada entrega acrescenta os seus passos à "Pilha de verificação
manual" de `execucoes-de-testes-manuais.md`, e o desenvolvedor roda a pilha
inteira antes de instalar o APK no celular da proprietária (issue #23). É uma
dívida assumida de propósito: um defeito de aparência ou de fluxo pode ficar
escondido por algumas entregas e custar mais para corrigir; em troca, as
entregas não esperam. A lógica continua protegida pelos testes unitários e de
widget; o que a rodada em pilha achar vira issue de `fix`.

## 6. Cobertura

A meta de cobertura é **qualitativa**, não um percentual numérico:

> **Toda feature do MVP tem ao menos um teste rastreável a um critério de aceitação
> de `requisitos.md`.**

Nenhuma feature do MVP é considerada pronta sem teste correspondente. Não se
persegue um número de cobertura (ex.: "80% de linhas") — perseguir percentual num
projeto deste porte incentiva testes de baixo valor só para inflar a métrica. O que
importa é que cada critério de aceitação verificável tenha um caso de teste que o
exercite, o que a matriz de rastreabilidade (seção 7) torna auditável.

## 7. Matriz de Rastreabilidade

A matriz que liga cada RF do MVP ao seu critério de aceitação (`requisitos.md` §2) e
ao caso de teste que o exercita vive em documento próprio:
**[`docs/matriz-rastreabilidade.md`](./matriz-rastreabilidade.md)**.

Foi extraída para lá porque é conteúdo que muda a cada RF fechado (o caso de teste
sai de "a definir" para o nome real), enquanto este plano é estável — mantê-la
separada evita que cada feature nova gere diff no plano de testes inteiro. A matriz
é o artefato que torna auditável a meta de cobertura da seção 6: nenhum critério de
aceitação verificável fica descoberto.

## 8. Modelo de Severidade e Prioridade

Classificação simplificada, com **dois níveis** em cada eixo — suficiente para o
porte do projeto (usuária única, um desenvolvedor). Severidade descreve o impacto
técnico do defeito; prioridade, a urgência de corrigi-lo.

**Severidade:**

| Nível | Significado |
|---|---|
| Alta | Bloqueia uma funcionalidade do MVP ou corrompe/perde dados de cliente (ex.: salvar não persiste, exclusão remove o cliente errado, lista não carrega). |
| Baixa | Não bloqueia o uso; afeta acabamento ou casos de borda (ex.: mensagem com texto impreciso, ordenação incorreta com acentuação). |

**Prioridade:**

| Nível | Significado |
|---|---|
| Alta | Corrigir antes de fechar o RF/abrir o PR. |
| Baixa | Pode virar issue e ser tratado depois, sem travar a entrega atual. |

Regra prática: todo defeito de severidade Alta é prioridade Alta. Um defeito de
severidade Baixa pode ser prioridade Baixa (vira dívida/issue) quando não
compromete os critérios de aceitação do RF em entrega.

## 9. Plano de Execução

Fluxo de trabalho solo, aplicado por feature do MVP:

1. **Branch.** Criar branch dedicada da `main` atualizada
   (`<tipo>/<descricao>`, `gerencia-de-configuracao.md` §4).
2. **Testes antes do código.** Escrever os casos de teste do RF a partir dos
   critérios de aceitação de `requisitos.md` §2 (a suíte falha — vermelho — porque
   a feature ainda não existe). Aqui basta rodar os testes **direcionados** ao
   arquivo em trabalho (`fvm flutter test test/<arquivo>`) para confirmar o
   vermelho.
3. **Implementação.** Implementar a feature até os testes **direcionados**
   passarem (verde verificável no arquivo da feature).
4. **PR.** Push e PR seguindo `gerencia-de-configuracao.md` §6 (título
   `pr(<tipo>): ...`, corpo no template, `Closes #N`). O CI roda o `analyze` e
   a suíte completa.
5. **Pilha manual.** Os passos de verificação manual da entrega entram na
   pilha de `execucoes-de-testes-manuais.md` (seção 5.2), no mesmo PR.
6. **Merge.** Com o CI verde, merge por merge commit e branch deletada.

Os testes direcionados dos passos 2–3 são a verificação red→green feita durante o
desenvolvimento; a suíte completa e o `analyze` rodam na CI do PR (seção 5.2); a
verificação manual é feita em pilha, antes da instalação do APK.

## 10. Histórico de Versões

| Data | Versão | Autor | Descrição da mudança |
|---|---|---|---|
| 2026-07-10 | 1.0 | Wilson Gorosthides | Criação do plano de testes do MVP: estratégia (pirâmide de 3 camadas com E2E como Fase 2), níveis de teste, automação com `mocktail`, cobertura qualitativa, matriz de rastreabilidade dos RFs do MVP, modelo de severidade/prioridade e plano de execução solo. |
| 2026-07-13 | 1.1 | Wilson Gorosthides | Ajusta §4 após a movimentação do projeto Flutter de `app/sgc_msclean/` para a raiz do repositório (issue #8): diretórios de teste passam a ser relativos à raiz do repo. |
| 2026-07-15 | 1.2 | Wilson Gorosthides | §5.2: CI configurada com GitHub Actions (analyze + test em cada PR, issue #45) — dívida quitada no gatilho previsto (RF-001 entregue); §9 ajustado para o gate duplo (suíte local + workflow no PR). |
| 2026-07-17 | 1.3 | Wilson Gorosthides | §3.2: verificações manuais passam a ser registradas em `docs/execucoes-de-testes-manuais.md` (registro de execuções de testes manuais, issue #49). |
| 2026-07-20 | 1.4 | Wilson Gorosthides | Gate híbrido (issue #56): §5.2 e §9 atribuem a suíte completa + `analyze` ao desenvolvedor, com o agente rodando testes direcionados nos passos 2–3; nova §1.4 registra a fundamentação ATDD (casos derivados dos critérios de aceitação, escritos antes da implementação) com referências. |
| 2026-07-20 | 1.5 | Wilson Gorosthides | §1.2: tabela de escopo atualizada — RF-001, RF-002 e RF-008 passam a "Implementado" (MVP completo, issue #27). |
| 2026-10-06 | 1.6 | Wilson Gorosthides | §2.2: novo tipo "guarda de consistência", para testes que verificam regra do projeto lendo o código-fonte em vez de critério de requisito; primeiro caso é o `design_system_test` (nenhuma cor literal nas telas, `design-system.md` §6), deliberadamente sem CT por não haver critério de aceitação que ele rastreie. Issue #60. |
| 2026-11-13 | 1.7 | Wilson Gorosthides | §1.2: RF-010 e RF-005 (enxuto) entram na tabela de escopo como "Implementado" (issues #75 e #77); o parágrafo de fora de escopo deixa de citar o RF-005 e passa a listar os RFs da agenda que entram à medida que são entregues. |
| 2026-11-13 | 1.8 | Wilson Gorosthides | Replanejamento do fluxo de entrega: §5.2 passa o gate para o CI (a suíte local do desenvolvedor deixa de ser exigida) e registra os testes manuais em pilha, rodados antes do APK (#23), como dívida assumida; §9 reescreve os passos 4 a 6 (PR, pilha manual, merge com CI verde). |
| 2026-11-13 | 1.9 | Wilson Gorosthides | §1.2: RF-014 entra na tabela de escopo como "Implementado" (issue #79). |
| 2026-12-10 | 1.10 | Wilson Gorosthides | §2.1: o teste manual deixa de gravar no banco real; define o ambiente de cada tipo de passo (demonstração, app de teste a implementar, app real sem gravar), com a decisão em `arquitetura.md` §7.1. |
| 2026-12-15 | 1.11 | Wilson Gorosthides | §2.3: o service passa a ser testado pelo pedido que monta (cliente HTTP falso) e pelo contrato com o schema (retrato versionado), sem rede e sem tocar em banco; teste de mutação como verificação da suíte. |
