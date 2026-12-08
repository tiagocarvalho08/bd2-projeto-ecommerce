-- =====================================================================
-- Script 02 - Funções, triggers, procedure e views
-- =====================================================================
SET search_path TO ecommerce;

-- ---------------------------------------------------------------------
-- T1. Auditoria de produto (INSERT / UPDATE de preço ou estoque / DELETE)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_auditar_produto()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO tb_auditoria_produto (id_produto, operacao, preco_novo, estoque_novo)
        VALUES (NEW.id_produto, 'I', NEW.preco, NEW.estoque);
        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN
        IF NEW.preco IS DISTINCT FROM OLD.preco
           OR NEW.estoque IS DISTINCT FROM OLD.estoque THEN
            INSERT INTO tb_auditoria_produto
                (id_produto, operacao, preco_antigo, preco_novo, estoque_antigo, estoque_novo)
            VALUES (NEW.id_produto, 'U', OLD.preco, NEW.preco, OLD.estoque, NEW.estoque);
        END IF;
        RETURN NEW;

    ELSE -- DELETE
        INSERT INTO tb_auditoria_produto (id_produto, operacao, preco_antigo, estoque_antigo)
        VALUES (OLD.id_produto, 'D', OLD.preco, OLD.estoque);
        RETURN OLD;
    END IF;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_auditoria_produto
AFTER INSERT OR UPDATE OR DELETE ON tb_produto
FOR EACH ROW EXECUTE FUNCTION fn_auditar_produto();

-- ---------------------------------------------------------------------
-- T2. Histórico de status do pedido
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_historico_status_pedido()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO tb_historico_status_pedido (id_pedido, status_anterior, status_novo)
        VALUES (NEW.id_pedido, NULL, NEW.status);
    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
        INSERT INTO tb_historico_status_pedido (id_pedido, status_anterior, status_novo)
        VALUES (NEW.id_pedido, OLD.status, NEW.status);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_historico_status_pedido
AFTER INSERT OR UPDATE OF status ON tb_pedido
FOR EACH ROW EXECUTE FUNCTION fn_historico_status_pedido();

-- ---------------------------------------------------------------------
-- T3. Regra de transição de status (BEFORE UPDATE): impede, por exemplo,
--     reabrir pedido ENTREGUE ou CANCELADO.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_validar_transicao_status()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.status = 'AGUARDANDO_PAGAMENTO' AND NEW.status IN ('PAGO','CANCELADO')) OR
        (OLD.status = 'PAGO'                 AND NEW.status IN ('ENVIADO','CANCELADO')) OR
        (OLD.status = 'ENVIADO'              AND NEW.status =  'ENTREGUE')
    ) THEN
        RAISE EXCEPTION 'Transição de status inválida no pedido %: % -> %',
            OLD.id_pedido, OLD.status, NEW.status;
    END IF;

    -- Cancelamento devolve os itens ao estoque
    IF NEW.status = 'CANCELADO' THEN
        UPDATE tb_produto p
           SET estoque = p.estoque + i.quantidade
          FROM ta_item_pedido i
         WHERE i.id_pedido = NEW.id_pedido
           AND i.id_produto = p.id_produto;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_validar_transicao_status
BEFORE UPDATE OF status ON tb_pedido
FOR EACH ROW EXECUTE FUNCTION fn_validar_transicao_status();

-- ---------------------------------------------------------------------
-- T4. Item do pedido (BEFORE INSERT): pega o preço atual do produto,
--     valida e baixa o estoque.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_item_baixar_estoque()
RETURNS TRIGGER AS $$
DECLARE
    v_estoque INT;
    v_preco   NUMERIC(10,2);
    v_ativo   BOOLEAN;
BEGIN
    SELECT estoque, preco, ativo
      INTO v_estoque, v_preco, v_ativo
      FROM tb_produto
     WHERE id_produto = NEW.id_produto
       FOR UPDATE;                       -- trava a linha (concorrência)

    IF NOT v_ativo THEN
        RAISE EXCEPTION 'Produto % está inativo', NEW.id_produto;
    END IF;

    IF v_estoque < NEW.quantidade THEN
        RAISE EXCEPTION 'Estoque insuficiente para o produto % (disponível: %, pedido: %)',
            NEW.id_produto, v_estoque, NEW.quantidade;
    END IF;

    IF NEW.preco_unitario IS NULL THEN
        NEW.preco_unitario := v_preco;
    END IF;

    UPDATE tb_produto
       SET estoque = estoque - NEW.quantidade
     WHERE id_produto = NEW.id_produto;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_item_baixar_estoque
BEFORE INSERT ON ta_item_pedido
FOR EACH ROW EXECUTE FUNCTION fn_item_baixar_estoque();

-- ---------------------------------------------------------------------
-- T5. Recalcula o valor_total do pedido sempre que os itens mudam
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_recalcular_total_pedido()
RETURNS TRIGGER AS $$
DECLARE
    v_id_pedido INT := COALESCE(NEW.id_pedido, OLD.id_pedido);
BEGIN
    UPDATE tb_pedido p
       SET valor_total = p.valor_frete + COALESCE((
               SELECT SUM(i.quantidade * i.preco_unitario - i.desconto)
                 FROM ta_item_pedido i
                WHERE i.id_pedido = v_id_pedido), 0)
     WHERE p.id_pedido = v_id_pedido;
    RETURN NULL;   -- AFTER trigger
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_recalcular_total_pedido
AFTER INSERT OR UPDATE OR DELETE ON ta_item_pedido
FOR EACH ROW EXECUTE FUNCTION fn_recalcular_total_pedido();

-- ---------------------------------------------------------------------
-- Procedure: registrar pagamento aprovado e avançar o pedido para PAGO
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_registrar_pagamento(
    p_id_pedido INT,
    p_metodo    VARCHAR,
    p_parcelas  SMALLINT DEFAULT 1
)
LANGUAGE plpgsql AS $$
DECLARE
    v_total  NUMERIC(12,2);
    v_status VARCHAR(20);
BEGIN
    SELECT valor_total, status INTO v_total, v_status
      FROM tb_pedido WHERE id_pedido = p_id_pedido;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pedido % não existe', p_id_pedido;
    END IF;
    IF v_status <> 'AGUARDANDO_PAGAMENTO' THEN
        RAISE EXCEPTION 'Pedido % não está aguardando pagamento (status: %)', p_id_pedido, v_status;
    END IF;

    INSERT INTO tb_pagamento (id_pedido, metodo, valor, parcelas, status, pago_em)
    VALUES (p_id_pedido, p_metodo, v_total, p_parcelas, 'APROVADO', now());

    UPDATE tb_pedido SET status = 'PAGO' WHERE id_pedido = p_id_pedido;
END;
$$;

-- ---------------------------------------------------------------------
-- Função: total gasto por um cliente (pedidos não cancelados)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_total_gasto_cliente(p_id_cliente INT)
RETURNS NUMERIC AS $$
    SELECT COALESCE(SUM(valor_total), 0)
      FROM tb_pedido
     WHERE id_cliente = p_id_cliente
       AND status <> 'CANCELADO';
$$ LANGUAGE sql STABLE;

-- ---------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_resumo_pedido AS
SELECT p.id_pedido,
       p.data_pedido,
       p.status,
       c.nome                AS cliente,
       e.cidade || '/' || e.uf AS destino,
       COUNT(i.id_produto)   AS qtd_itens,
       SUM(i.quantidade)     AS qtd_unidades,
       p.valor_frete,
       p.valor_total
  FROM tb_pedido p
  JOIN tb_cliente  c ON c.id_cliente  = p.id_cliente
  JOIN tb_endereco e ON e.id_endereco = p.id_endereco
  LEFT JOIN ta_item_pedido i ON i.id_pedido = p.id_pedido
 GROUP BY p.id_pedido, c.nome, e.cidade, e.uf;

CREATE OR REPLACE VIEW vw_produto_nota AS
SELECT pr.id_produto,
       pr.nome,
       ca.nome                         AS categoria,
       ROUND(AVG(a.nota)::numeric, 2)  AS nota_media,
       COUNT(a.nota)                   AS qtd_avaliacoes
  FROM tb_produto pr
  JOIN tb_categoria ca ON ca.id_categoria = pr.id_categoria
  LEFT JOIN ta_avaliacao a ON a.id_produto = pr.id_produto AND a.aprovada
 GROUP BY pr.id_produto, pr.nome, ca.nome;
