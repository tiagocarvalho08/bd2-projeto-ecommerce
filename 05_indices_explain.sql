-- =====================================================================
-- Script 05 - Índices e EXPLAIN ANALYZE (antes x depois)
-- =====================================================================
-- O PostgreSQL cria índice sozinho só para PRIMARY KEY e UNIQUE.
-- Colunas de FOREIGN KEY ficam SEM índice -> todo JOIN/filtro por elas
-- vira Seq Scan. Este script mede o plano antes e depois de criar.
-- Rode com:  psql -d ecommerce_bd2 -f 05_indices_explain.sql
-- =====================================================================
SET search_path TO ecommerce;

-- Garante o cenário "antes" mesmo se o script for rodado de novo
DROP INDEX IF EXISTS idx_pedido_cliente, idx_pedido_endereco, idx_item_produto,
                     idx_pagamento_pedido, idx_endereco_cliente, idx_produto_categoria,
                     idx_historico_pedido, idx_pedido_status_data, idx_pedido_em_aberto,
                     idx_avaliacao_produto;
ANALYZE;

-- =====================================================================
-- ANTES
-- =====================================================================
\echo '===== ANTES 1: pedidos de um cliente ====='
EXPLAIN ANALYZE
SELECT * FROM tb_pedido WHERE id_cliente = 42;

\echo '===== ANTES 2: em quais pedidos um produto saiu ====='
EXPLAIN ANALYZE
SELECT i.id_pedido, i.quantidade, p.data_pedido
  FROM ta_item_pedido i
  JOIN tb_pedido p ON p.id_pedido = i.id_pedido
 WHERE i.id_produto = 10;

\echo '===== ANTES 3: pedidos em andamento (fila da expedição) ====='
EXPLAIN ANALYZE
SELECT id_pedido, data_pedido, valor_total
  FROM tb_pedido
 WHERE status IN ('PAGO','ENVIADO')
 ORDER BY data_pedido;

\echo '===== ANTES 4: linha do tempo de um pedido ====='
EXPLAIN ANALYZE
SELECT * FROM tb_historico_status_pedido WHERE id_pedido = 500 ORDER BY alterado_em;

-- =====================================================================
-- CRIAÇÃO DOS ÍNDICES
-- =====================================================================
-- B-tree nas FKs (JOINs e ON DELETE ficam rápidos)
CREATE INDEX idx_pedido_cliente     ON tb_pedido (id_cliente);
CREATE INDEX idx_pedido_endereco    ON tb_pedido (id_endereco);
CREATE INDEX idx_item_produto       ON ta_item_pedido (id_produto);   -- (id_pedido já é 1ª coluna da PK)
CREATE INDEX idx_pagamento_pedido   ON tb_pagamento (id_pedido);
CREATE INDEX idx_endereco_cliente   ON tb_endereco (id_cliente);
CREATE INDEX idx_produto_categoria  ON tb_produto (id_categoria);
CREATE INDEX idx_avaliacao_produto  ON ta_avaliacao (id_produto);     -- (id_cliente já é 1ª coluna da PK)

-- Composto: filtro + ordenação na mesma estrutura
CREATE INDEX idx_historico_pedido   ON tb_historico_status_pedido (id_pedido, alterado_em);
CREATE INDEX idx_pedido_status_data ON tb_pedido (status, data_pedido);

-- Parcial: só os pedidos em aberto (índice pequeno, a maioria já foi entregue)
CREATE INDEX idx_pedido_em_aberto   ON tb_pedido (data_pedido)
    WHERE status IN ('AGUARDANDO_PAGAMENTO','PAGO','ENVIADO');

ANALYZE;

-- =====================================================================
-- DEPOIS
-- =====================================================================
\echo '===== DEPOIS 1: pedidos de um cliente ====='
EXPLAIN ANALYZE
SELECT * FROM tb_pedido WHERE id_cliente = 42;

\echo '===== DEPOIS 2: em quais pedidos um produto saiu ====='
EXPLAIN ANALYZE
SELECT i.id_pedido, i.quantidade, p.data_pedido
  FROM ta_item_pedido i
  JOIN tb_pedido p ON p.id_pedido = i.id_pedido
 WHERE i.id_produto = 10;

\echo '===== DEPOIS 3: pedidos em andamento (fila da expedição) ====='
EXPLAIN ANALYZE
SELECT id_pedido, data_pedido, valor_total
  FROM tb_pedido
 WHERE status IN ('PAGO','ENVIADO')
 ORDER BY data_pedido;

\echo '===== DEPOIS 4: linha do tempo de um pedido ====='
EXPLAIN ANALYZE
SELECT * FROM tb_historico_status_pedido WHERE id_pedido = 500 ORDER BY alterado_em;

-- Lista final dos índices do schema
SELECT tablename, indexname, indexdef
  FROM pg_indexes
 WHERE schemaname = 'ecommerce'
 ORDER BY tablename, indexname;
