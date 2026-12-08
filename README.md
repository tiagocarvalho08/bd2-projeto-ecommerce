# Projeto Final de Banco de Dados II: E-commerce (PostgreSQL)

Banco de uma loja virtual com clientes, catálogo, pedidos, pagamentos e avaliações, além de auditoria e histórico alimentados por triggers.

## Como rodar

```bash
./executar.sh                          # cria o banco ecommerce_bd2, roda tudo e confere
PGUSER=postgres PGHOST=localhost ./executar.sh
```

Se tudo estiver certo, a última linha mostra **TUDO CERTO: projeto validado sem erros**. Se algo falhar, aparece **ERRO em** seguido do arquivo e o motivo.

Também dá para abrir os arquivos no pgAdmin ou no DBeaver e executar um por vez, nesta ordem:

| Arquivo | Conteúdo |
|---|---|
| `01_ddl.sql` | Schema `ecommerce`, 10 tabelas, PK, FK, UNIQUE, CHECK, comentários |
| `02_funcoes_triggers.sql` | 5 triggers, 1 procedure, 1 função, 2 views |
| `03_carga.sql` | Carga de 9.425 registros gerados em SQL puro (com `setseed`, sai igual em toda execução) |
| `04_consultas.sql` | 14 consultas: JOINs, LEFT JOIN, GROUP BY/HAVING, subconsultas, CTE, LAG/RANK |
| `05_indices_explain.sql` | `EXPLAIN ANALYZE` antes e depois de 10 índices (B-tree, composto, parcial) |
| `06_testes_triggers.sql` | Demonstração de triggers e regras. Termina em ROLLBACK, então pode ser rodado várias vezes |
| `07_verificacao.sql` | Verificação automática: métricas do enunciado, coerência dos dados e 8 testes de trigger |

> `\echo` e `\gset` (nos scripts 05, 06 e 07) são comandos do psql. No pgAdmin, apague essas linhas ou rode pelo terminal.

## Modelo (DER)

```mermaid
erDiagram
    tb_categoria ||--o{ tb_produto : "classifica"
    tb_cliente   ||--o{ tb_endereco : "possui"
    tb_cliente   ||--o{ tb_pedido : "faz"
    tb_endereco  ||--o{ tb_pedido : "recebe"
    tb_pedido    ||--o{ tb_pagamento : "é pago por"
    tb_pedido    ||--o{ ta_item_pedido : "contém"
    tb_produto   ||--o{ ta_item_pedido : "aparece em"
    tb_cliente   ||--o{ ta_avaliacao : "escreve"
    tb_produto   ||--o{ ta_avaliacao : "recebe"
    tb_pedido    ||--o{ tb_historico_status_pedido : "registra"
    tb_produto   ||..o{ tb_auditoria_produto : "auditado (sem FK)"

    tb_categoria { serial id_categoria PK
        varchar nome
        varchar descricao
        varchar slug
        boolean ativo
        timestamp criado_em }
    tb_cliente { serial id_cliente PK
        varchar nome
        varchar email
        char cpf
        varchar telefone
        date data_nascimento
        boolean ativo
        timestamp criado_em }
    tb_endereco { serial id_endereco PK
        int id_cliente FK
        varchar logradouro
        varchar numero
        varchar bairro
        varchar cidade
        char uf
        char cep
        boolean principal }
    tb_produto { serial id_produto PK
        int id_categoria FK
        varchar nome
        varchar sku
        text descricao
        numeric preco
        int estoque
        numeric peso_kg
        boolean ativo
        timestamp criado_em }
    tb_pedido { serial id_pedido PK
        int id_cliente FK
        int id_endereco FK
        timestamp data_pedido
        varchar status
        numeric valor_frete
        numeric valor_total
        varchar cupom
        varchar observacao }
    tb_pagamento { serial id_pagamento PK
        int id_pedido FK
        varchar metodo
        numeric valor
        smallint parcelas
        varchar status
        timestamp pago_em }
    ta_item_pedido { int id_pedido PK
        int id_produto PK
        int quantidade
        numeric preco_unitario
        numeric desconto
        timestamp adicionado_em }
    ta_avaliacao { int id_cliente PK
        int id_produto PK
        smallint nota
        varchar titulo
        varchar comentario
        boolean aprovada
        timestamp avaliado_em }
    tb_auditoria_produto { serial id_auditoria PK
        int id_produto
        char operacao
        numeric preco_antigo
        numeric preco_novo
        int estoque_antigo
        int estoque_novo
        varchar usuario_bd
        timestamp alterado_em }
    tb_historico_status_pedido { serial id_historico PK
        int id_pedido FK
        varchar status_anterior
        varchar status_novo
        varchar usuario_bd
        timestamp alterado_em }
```

## Conferência das métricas mínimas

| Métrica | Exigido | Neste projeto |
|---|---|---|
| Total de tabelas | 6 a 10 | **10** |
| Relacionamentos 1:N | mín. 4 | **8**: categoria→produto, cliente→endereço, cliente→pedido, endereço→pedido, pedido→pagamento, pedido→item, produto→item, pedido→histórico (as avaliações somam mais 2) |
| Relacionamentos N:N com associativa | 1 a 3 | **2**: `ta_item_pedido` (pedido × produto) e `ta_avaliacao` (cliente × produto) |
| Colunas por tabela (sem PK/FK) | 4 a 8, máx. 12 | **4 a 8** em todas (detalhes abaixo) |
| Total de registros | 1.000 a 10.000 | **9.425** |
| Tabelas de histórico/auditoria | 1 a 2 | **2**: `tb_auditoria_produto` e `tb_historico_status_pedido` |

O pedido usa uma FK composta, `(id_endereco, id_cliente)`, ligada a um UNIQUE de `tb_endereco`. Assim o banco só aceita entregar no endereço do próprio cliente.

Colunas de atributo por tabela: categoria 5, cliente 7, endereço 7, produto 8, pedido 6, pagamento 5, item_pedido 4, avaliação 5, auditoria 7, histórico 4.

Registros por tabela:

| Tabela | Registros |
|---|---|
| tb_categoria | 12 |
| tb_cliente | 500 |
| tb_endereco | 646 |
| tb_produto | 200 |
| tb_pedido | 900 |
| ta_item_pedido | 2.258 |
| tb_pagamento | 941 |
| ta_avaliacao | 400 |
| tb_auditoria_produto | 217 |
| tb_historico_status_pedido | 3.351 |
| **Total** | **9.425** |

## Triggers e regras de negócio

| Objeto | Quando dispara | O que faz |
|---|---|---|
| `trg_auditoria_produto` | AFTER INSERT/UPDATE/DELETE em `tb_produto` | Grava preço e estoque, antes e depois, em `tb_auditoria_produto`. Não tem FK de propósito, para o histórico continuar existindo depois que o produto é excluído |
| `trg_historico_status_pedido` | AFTER INSERT / UPDATE OF status em `tb_pedido` | Registra cada mudança de status com data e usuário |
| `trg_validar_transicao_status` | BEFORE UPDATE OF status em `tb_pedido` | Só aceita o fluxo AGUARDANDO → PAGO → ENVIADO → ENTREGUE (cancelamento só antes do envio). Ao cancelar, devolve os itens ao estoque |
| `trg_item_baixar_estoque` | BEFORE INSERT em `ta_item_pedido` | Usa o preço atual do produto, bloqueia produto inativo ou sem estoque e dá baixa no estoque (com `FOR UPDATE`) |
| `trg_recalcular_total_pedido` | AFTER INSERT/UPDATE/DELETE em `ta_item_pedido` | Recalcula `valor_total` como soma dos itens + frete |
| `sp_registrar_pagamento` | `CALL` | Registra o pagamento aprovado e passa o pedido para PAGO |
| `fn_total_gasto_cliente` | função | Soma o que o cliente gastou, sem contar pedidos cancelados |
| `vw_resumo_pedido`, `vw_produto_nota` | views | Resumo do pedido e nota média dos produtos |

Na carga em massa os triggers ficam desligados (`DISABLE TRIGGER USER`), como é comum em ETL, e o histórico é gerado com datas coerentes. No fim da carga eles são religados. Um reajuste de 5% na categoria Informática, feito já com os triggers ligados, gera as primeiras auditorias do tipo `U`.

## Índices (resultado do script 05)

| Consulta | Antes | Depois |
|---|---|---|
| Pedidos de um cliente | Seq Scan (0,147 ms) | Bitmap Index Scan `idx_pedido_cliente` (0,037 ms) |
| Pedidos em que um produto saiu | Seq Scan em item | Bitmap Index Scan `idx_item_produto` |
| Pedidos em andamento | Seq Scan | `idx_pedido_status_data` + índice parcial `idx_pedido_em_aberto` |
| Linha do tempo de um pedido | Seq Scan + Sort | Index Scan `idx_historico_pedido` (sem Sort) |

Os tempos variam de uma máquina para outra. O que vale para a apresentação é a mudança do tipo de scan.

Testado no PostgreSQL 15.
