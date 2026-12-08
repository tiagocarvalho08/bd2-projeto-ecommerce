-- =====================================================================
-- Script 07 - Verificação automática
-- =====================================================================
-- Confere as métricas do enunciado, a integridade dos dados e o
-- funcionamento dos triggers. Se algo estiver errado, para com ERRO
-- dizendo o quê. Se estiver tudo certo, mostra "TUDO CERTO" no final.
-- Os testes de trigger rodam numa transação desfeita com ROLLBACK.
-- =====================================================================
SET search_path TO ecommerce;
\set ON_ERROR_STOP on
SET client_min_messages TO notice;

-- ---------------------------------------------------------------------
-- 1) Métricas do enunciado
-- ---------------------------------------------------------------------
DO $$
DECLARE
    v_tabelas   INT;
    v_fks       INT;
    v_assoc     INT;
    v_hist      INT;
    v_total     BIGINT := 0;
    v_qtd       BIGINT;
    r           RECORD;
BEGIN
    -- Tabelas
    SELECT COUNT(*) INTO v_tabelas
      FROM information_schema.tables
     WHERE table_schema = 'ecommerce' AND table_type = 'BASE TABLE';
    IF v_tabelas NOT BETWEEN 6 AND 10 THEN
        RAISE EXCEPTION 'Métrica: % tabelas (precisa de 6 a 10)', v_tabelas;
    END IF;
    RAISE NOTICE 'OK  tabelas: %', v_tabelas;

    -- Relacionamentos 1:N (cada FK é um relacionamento)
    SELECT COUNT(*) INTO v_fks
      FROM information_schema.table_constraints
     WHERE table_schema = 'ecommerce' AND constraint_type = 'FOREIGN KEY';
    IF v_fks < 4 THEN
        RAISE EXCEPTION 'Métrica: % FKs (precisa de pelo menos 4)', v_fks;
    END IF;
    RAISE NOTICE 'OK  foreign keys (1:N): %', v_fks;

    -- N:N: tabelas ta_ com PK composta por 2 FKs
    SELECT COUNT(*) INTO v_assoc
      FROM information_schema.tables t
     WHERE t.table_schema = 'ecommerce' AND t.table_name LIKE 'ta\_%'
       AND (SELECT COUNT(*) FROM information_schema.key_column_usage k
              JOIN information_schema.table_constraints c
                ON c.constraint_name = k.constraint_name AND c.table_schema = k.table_schema
             WHERE c.table_schema = 'ecommerce' AND c.table_name = t.table_name
               AND c.constraint_type = 'PRIMARY KEY') = 2;
    IF v_assoc NOT BETWEEN 1 AND 3 THEN
        RAISE EXCEPTION 'Métrica: % tabelas associativas N:N (precisa de 1 a 3)', v_assoc;
    END IF;
    RAISE NOTICE 'OK  relacionamentos N:N: %', v_assoc;

    -- Colunas por tabela, sem contar PK e FK
    FOR r IN
        SELECT c.table_name, COUNT(*) AS attrs
          FROM information_schema.columns c
          JOIN information_schema.tables t
            ON t.table_schema = c.table_schema AND t.table_name = c.table_name
           AND t.table_type = 'BASE TABLE'
         WHERE c.table_schema = 'ecommerce'
           AND c.column_name NOT LIKE 'id\_%'
         GROUP BY c.table_name
    LOOP
        IF r.attrs NOT BETWEEN 4 AND 12 THEN
            RAISE EXCEPTION 'Métrica: tabela % tem % colunas de atributo (precisa de 4 a 12)',
                r.table_name, r.attrs;
        END IF;
    END LOOP;
    RAISE NOTICE 'OK  colunas de atributo por tabela entre 4 e 12';

    -- Volume de registros
    FOR r IN
        SELECT table_name FROM information_schema.tables
         WHERE table_schema = 'ecommerce' AND table_type = 'BASE TABLE'
    LOOP
        EXECUTE format('SELECT COUNT(*) FROM ecommerce.%I', r.table_name) INTO v_qtd;
        IF v_qtd = 0 THEN
            RAISE EXCEPTION 'Carga: tabela % está vazia', r.table_name;
        END IF;
        v_total := v_total + v_qtd;
    END LOOP;
    IF v_total NOT BETWEEN 1000 AND 10000 THEN
        RAISE EXCEPTION 'Métrica: % registros (precisa de 1.000 a 10.000)', v_total;
    END IF;
    RAISE NOTICE 'OK  registros: %', v_total;

    -- Histórico / auditoria
    SELECT COUNT(*) INTO v_hist
      FROM information_schema.tables
     WHERE table_schema = 'ecommerce'
       AND (table_name LIKE '%auditoria%' OR table_name LIKE '%historico%');
    IF v_hist NOT BETWEEN 1 AND 2 THEN
        RAISE EXCEPTION 'Métrica: % tabelas de histórico (precisa de 1 a 2)', v_hist;
    END IF;
    RAISE NOTICE 'OK  tabelas de histórico/auditoria: %', v_hist;
END $$;

-- ---------------------------------------------------------------------
-- 2) Integridade e coerência dos dados
-- ---------------------------------------------------------------------
DO $$
DECLARE v INT;
BEGIN
    SELECT COUNT(*) INTO v FROM tb_pedido p
      JOIN tb_endereco e ON e.id_endereco = p.id_endereco
     WHERE e.id_cliente <> p.id_cliente;
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % pedidos com endereço de outro cliente', v; END IF;

    SELECT COUNT(*) INTO v FROM tb_pedido p
     WHERE p.valor_total <> p.valor_frete + COALESCE((
           SELECT SUM(quantidade * preco_unitario - desconto)
             FROM ta_item_pedido i WHERE i.id_pedido = p.id_pedido), 0);
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % pedidos com valor_total errado', v; END IF;

    SELECT COUNT(*) INTO v FROM tb_pedido p
     WHERE NOT EXISTS (SELECT 1 FROM ta_item_pedido i WHERE i.id_pedido = p.id_pedido);
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % pedidos sem itens', v; END IF;

    SELECT COUNT(*) INTO v FROM tb_pedido p
     WHERE NOT EXISTS (SELECT 1 FROM tb_historico_status_pedido h
                        WHERE h.id_pedido = p.id_pedido AND h.status_novo = p.status);
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % pedidos sem o status atual no histórico', v; END IF;

    SELECT COUNT(*) INTO v FROM tb_pedido p
     WHERE p.status IN ('PAGO','ENVIADO','ENTREGUE')
       AND NOT EXISTS (SELECT 1 FROM tb_pagamento g
                        WHERE g.id_pedido = p.id_pedido AND g.status = 'APROVADO');
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % pedidos pagos sem pagamento aprovado', v; END IF;

    SELECT COUNT(*) INTO v FROM ta_avaliacao a
     WHERE NOT EXISTS (SELECT 1 FROM tb_pedido p
                         JOIN ta_item_pedido i ON i.id_pedido = p.id_pedido
                        WHERE p.id_cliente = a.id_cliente AND i.id_produto = a.id_produto);
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % avaliações de produto que o cliente não comprou', v; END IF;

    SELECT COUNT(*) INTO v FROM tb_endereco e
     WHERE e.principal
     GROUP BY e.id_cliente HAVING COUNT(*) > 1 LIMIT 1;
    IF FOUND THEN RAISE EXCEPTION 'Dados: cliente com mais de um endereço principal'; END IF;

    SELECT COUNT(*) INTO v FROM tb_cliente c
     WHERE NOT EXISTS (SELECT 1 FROM tb_endereco e WHERE e.id_cliente = c.id_cliente AND e.principal);
    IF v > 0 THEN RAISE EXCEPTION 'Dados: % clientes sem endereço principal', v; END IF;

    RAISE NOTICE 'OK  dados coerentes (endereços, totais, itens, histórico, pagamentos, avaliações)';
END $$;

-- ---------------------------------------------------------------------
-- 3) Objetos criados (triggers, procedure, função, views, índices)
-- ---------------------------------------------------------------------
DO $$
DECLARE v INT;
BEGIN
    SELECT COUNT(DISTINCT trigger_name) INTO v FROM information_schema.triggers
     WHERE trigger_schema = 'ecommerce';
    IF v < 5 THEN RAISE EXCEPTION 'Objetos: só % triggers (esperado 5)', v; END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'ecommerce' AND p.proname = 'sp_registrar_pagamento' AND p.prokind = 'p') THEN
        RAISE EXCEPTION 'Objetos: procedure sp_registrar_pagamento não existe';
    END IF;

    SELECT COUNT(*) INTO v FROM information_schema.views WHERE table_schema = 'ecommerce';
    IF v < 2 THEN RAISE EXCEPTION 'Objetos: só % views (esperado 2)', v; END IF;

    SELECT COUNT(*) INTO v FROM pg_indexes WHERE schemaname = 'ecommerce' AND indexname LIKE 'idx\_%';
    IF v < 10 THEN RAISE EXCEPTION 'Objetos: só % índices idx_ (esperado 10). Rode o script 05.', v; END IF;

    RAISE NOTICE 'OK  5 triggers, procedure, função, 2 views e % índices', v;
END $$;

-- ---------------------------------------------------------------------
-- 4) Triggers funcionando (tudo desfeito no ROLLBACK)
-- ---------------------------------------------------------------------
BEGIN;
DO $$
DECLARE
    v_ped     INT;
    v_end     INT;
    v_est_ant INT;
    v_est     INT;
    v_preco   NUMERIC;
    v_total   NUMERIC;
    v_aud     INT;
    v_hist    INT;
    v_status  TEXT;
    v_bloq    BOOLEAN;
BEGIN
    SELECT id_endereco INTO v_end FROM tb_endereco WHERE id_cliente = 1 AND principal;
    SELECT estoque, preco INTO v_est_ant, v_preco FROM tb_produto WHERE id_produto = 1;
    SELECT COUNT(*) INTO v_aud FROM tb_auditoria_produto;

    INSERT INTO tb_pedido (id_cliente, id_endereco, valor_frete)
    VALUES (1, v_end, 10) RETURNING id_pedido INTO v_ped;

    SELECT COUNT(*) INTO v_hist FROM tb_historico_status_pedido WHERE id_pedido = v_ped;
    IF v_hist <> 1 THEN RAISE EXCEPTION 'Trigger histórico: não gravou o status inicial'; END IF;

    INSERT INTO ta_item_pedido (id_pedido, id_produto, quantidade) VALUES (v_ped, 1, 2);

    SELECT estoque INTO v_est FROM tb_produto WHERE id_produto = 1;
    IF v_est <> v_est_ant - 2 THEN RAISE EXCEPTION 'Trigger estoque: não deu baixa'; END IF;

    SELECT valor_total INTO v_total FROM tb_pedido WHERE id_pedido = v_ped;
    IF v_total <> 10 + 2 * v_preco THEN RAISE EXCEPTION 'Trigger total: valor % errado', v_total; END IF;

    IF (SELECT COUNT(*) FROM tb_auditoria_produto) <> v_aud + 1 THEN
        RAISE EXCEPTION 'Trigger auditoria: não registrou a baixa de estoque';
    END IF;

    CALL sp_registrar_pagamento(v_ped, 'PIX');
    SELECT status INTO v_status FROM tb_pedido WHERE id_pedido = v_ped;
    IF v_status <> 'PAGO' THEN RAISE EXCEPTION 'Procedure: pedido não foi para PAGO'; END IF;

    -- transição inválida tem que ser bloqueada
    v_bloq := FALSE;
    BEGIN
        UPDATE tb_pedido SET status = 'ENTREGUE' WHERE id_pedido = v_ped;
    EXCEPTION WHEN OTHERS THEN v_bloq := TRUE;
    END;
    IF NOT v_bloq THEN RAISE EXCEPTION 'Trigger transição: deixou pular de PAGO para ENTREGUE'; END IF;

    -- estoque insuficiente tem que ser bloqueado
    v_bloq := FALSE;
    BEGIN
        INSERT INTO ta_item_pedido (id_pedido, id_produto, quantidade) VALUES (v_ped, 2, 999999);
    EXCEPTION WHEN OTHERS THEN v_bloq := TRUE;
    END;
    IF NOT v_bloq THEN RAISE EXCEPTION 'Trigger estoque: aceitou quantidade acima do estoque'; END IF;

    -- endereço de outro cliente tem que ser bloqueado (FK composta)
    v_bloq := FALSE;
    BEGIN
        INSERT INTO tb_pedido (id_cliente, id_endereco)
        SELECT 1, id_endereco FROM tb_endereco WHERE id_cliente = 2 LIMIT 1;
    EXCEPTION WHEN foreign_key_violation THEN v_bloq := TRUE;
    END;
    IF NOT v_bloq THEN RAISE EXCEPTION 'FK composta: aceitou endereço de outro cliente'; END IF;

    -- cancelamento devolve o estoque
    UPDATE tb_pedido SET status = 'CANCELADO' WHERE id_pedido = v_ped;
    SELECT estoque INTO v_est FROM tb_produto WHERE id_produto = 1;
    IF v_est <> v_est_ant THEN RAISE EXCEPTION 'Trigger cancelamento: estoque não voltou'; END IF;

    SELECT COUNT(*) INTO v_hist FROM tb_historico_status_pedido WHERE id_pedido = v_ped;
    IF v_hist <> 3 THEN RAISE EXCEPTION 'Trigger histórico: esperava 3 mudanças, achou %', v_hist; END IF;

    RAISE NOTICE 'OK  triggers e procedure funcionando (8 testes)';
END $$;
ROLLBACK;

\echo ''
\echo '=============================================='
\echo '  TUDO CERTO: projeto validado sem erros'
\echo '=============================================='
