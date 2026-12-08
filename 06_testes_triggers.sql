-- =====================================================================
-- Script 06 - Demonstração dos triggers e da procedure
-- =====================================================================
-- Tudo roda dentro de uma transação e termina em ROLLBACK:
-- dá para apresentar quantas vezes quiser sem alterar a carga.
-- =====================================================================
SET search_path TO ecommerce;
\set ON_ERROR_STOP on
BEGIN;

\echo '===== 1) Novo pedido: trigger grava o status inicial no histórico ====='
INSERT INTO tb_pedido (id_cliente, id_endereco, valor_frete)
SELECT id_cliente, id_endereco, 19.90 FROM tb_endereco WHERE id_cliente = 1 AND principal
RETURNING id_pedido, status, valor_total;

-- guarda o id do pedido de teste (psql: :id_pedido / PL/pgSQL: current_setting)
SELECT max(id_pedido) AS id_pedido FROM tb_pedido \gset
SELECT set_config('teste.id_pedido', :'id_pedido', false);

SELECT id_pedido, status_anterior, status_novo
  FROM tb_historico_status_pedido
 WHERE id_pedido = :id_pedido;

\echo '===== 2) Itens: preço vem do produto, estoque baixa e o total é recalculado ====='
SELECT id_produto, nome, preco, estoque AS estoque_antes FROM tb_produto WHERE id_produto IN (1, 3);

INSERT INTO ta_item_pedido (id_pedido, id_produto, quantidade, preco_unitario)
VALUES (:id_pedido, 1, 1, NULL),
       (:id_pedido, 3, 2, NULL);

SELECT id_produto, estoque AS estoque_depois FROM tb_produto WHERE id_produto IN (1, 3);
SELECT id_pedido, valor_frete, valor_total FROM tb_pedido WHERE id_pedido = :id_pedido;

\echo '===== 3) Auditoria: a baixa de estoque ficou registrada ====='
SELECT id_produto, operacao, estoque_antigo, estoque_novo, usuario_bd
  FROM tb_auditoria_produto
 WHERE id_produto IN (1, 3)
 ORDER BY id_auditoria DESC
 LIMIT 2;

\echo '===== 4) Procedure: registra pagamento e o pedido vai para PAGO ====='
CALL sp_registrar_pagamento(:id_pedido, 'PIX');

SELECT id_pedido, metodo, valor, status FROM tb_pagamento WHERE id_pedido = :id_pedido;
SELECT status_anterior, status_novo FROM tb_historico_status_pedido
 WHERE id_pedido = :id_pedido ORDER BY id_historico;

\echo '===== 5) Regras que devem FALHAR (erro capturado e exibido) ====='
DO $$
BEGIN
    -- 5a. Estoque insuficiente
    BEGIN
        INSERT INTO ta_item_pedido (id_pedido, id_produto, quantidade)
        VALUES (current_setting('teste.id_pedido')::int, 5, 99999);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'OK, bloqueado -> %', SQLERRM;
    END;

    -- 5b. Pular etapa: PAGO -> ENTREGUE (precisa passar por ENVIADO)
    BEGIN
        UPDATE tb_pedido SET status = 'ENTREGUE' WHERE id_pedido = current_setting('teste.id_pedido')::int;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'OK, bloqueado -> %', SQLERRM;
    END;

    -- 5c. Pagar duas vezes
    BEGIN
        CALL sp_registrar_pagamento(current_setting('teste.id_pedido')::int, 'PIX');
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'OK, bloqueado -> %', SQLERRM;
    END;

    -- 5d. CHECK: nota fora de 1..5
    BEGIN
        INSERT INTO ta_avaliacao (id_cliente, id_produto, nota) VALUES (1, 1, 7);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'OK, bloqueado -> %', SQLERRM;
    END;

    -- 5e. FOREIGN KEY: pedido para cliente inexistente
    BEGIN
        INSERT INTO tb_pedido (id_cliente, id_endereco) VALUES (999999, 1);
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'OK, bloqueado -> %', SQLERRM;
    END;

    -- 5f. FK composta: pedido do cliente 1 com endereço de outro cliente
    BEGIN
        INSERT INTO tb_pedido (id_cliente, id_endereco)
        SELECT 1, id_endereco FROM tb_endereco WHERE id_cliente = 2 LIMIT 1;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'OK, bloqueado -> %', SQLERRM;
    END;
END $$;

\echo '===== 6) Cancelamento devolve o estoque ====='
UPDATE tb_pedido SET status = 'CANCELADO' WHERE id_pedido = :id_pedido;
SELECT id_produto, estoque AS estoque_apos_cancelar FROM tb_produto WHERE id_produto IN (1, 3);

\echo '===== 7) Reajuste de preço gera auditoria U ====='
UPDATE tb_produto SET preco = preco * 0.90 WHERE id_produto = 7;
SELECT id_produto, operacao, preco_antigo, preco_novo, alterado_em
  FROM tb_auditoria_produto WHERE id_produto = 7 ORDER BY id_auditoria DESC LIMIT 1;

\echo '===== 8) Exclusão de produto: auditoria D sobrevive ao DELETE ====='
INSERT INTO tb_produto (id_categoria, nome, sku, preco, estoque)
VALUES (1, 'Produto Teste', 'SKU-TESTE', 10.00, 5) RETURNING id_produto;
DELETE FROM tb_produto WHERE sku = 'SKU-TESTE';
SELECT id_produto, operacao, preco_novo, preco_antigo
  FROM tb_auditoria_produto WHERE id_produto = currval('tb_produto_id_produto_seq')
 ORDER BY id_auditoria;

ROLLBACK;
\echo '===== Fim: ROLLBACK aplicado, a base voltou ao estado da carga ====='
