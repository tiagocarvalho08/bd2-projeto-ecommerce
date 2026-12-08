-- =====================================================================
-- Script 04 - Consultas (JOINs, agregações, subconsultas, CTE, janelas)
-- =====================================================================
SET search_path TO ecommerce;

-- Q1. INNER JOIN de 4 tabelas: últimos 10 pedidos com cliente, cidade e pagamento
SELECT p.id_pedido, p.data_pedido::date AS data, c.nome AS cliente,
       e.cidade || '/' || e.uf AS destino, pg.metodo, p.valor_total, p.status
  FROM tb_pedido p
  JOIN tb_cliente   c  ON c.id_cliente  = p.id_cliente
  JOIN tb_endereco  e  ON e.id_endereco = p.id_endereco
  JOIN tb_pagamento pg ON pg.id_pedido  = p.id_pedido AND pg.status <> 'RECUSADO'
 ORDER BY p.data_pedido DESC
 LIMIT 10;

-- Q2. N:N - itens de um pedido (pedido -> item -> produto -> categoria)
SELECT i.id_pedido, pr.nome AS produto, ca.nome AS categoria,
       i.quantidade, i.preco_unitario, i.desconto,
       i.quantidade * i.preco_unitario - i.desconto AS subtotal
  FROM ta_item_pedido i
  JOIN tb_produto   pr ON pr.id_produto   = i.id_produto
  JOIN tb_categoria ca ON ca.id_categoria = pr.id_categoria
 WHERE i.id_pedido = 100;

-- Q3. Faturamento por categoria (GROUP BY + HAVING), só pedidos não cancelados
SELECT ca.nome AS categoria,
       COUNT(DISTINCT i.id_pedido)                         AS pedidos,
       SUM(i.quantidade)                                   AS unidades,
       SUM(i.quantidade * i.preco_unitario - i.desconto)   AS faturamento
  FROM ta_item_pedido i
  JOIN tb_pedido    p  ON p.id_pedido     = i.id_pedido
  JOIN tb_produto   pr ON pr.id_produto   = i.id_produto
  JOIN tb_categoria ca ON ca.id_categoria = pr.id_categoria
 WHERE p.status <> 'CANCELADO'
 GROUP BY ca.nome
HAVING SUM(i.quantidade * i.preco_unitario - i.desconto) > 50000
 ORDER BY faturamento DESC;

-- Q4. LEFT JOIN: clientes que nunca compraram
SELECT c.id_cliente, c.nome, c.email, c.criado_em::date
  FROM tb_cliente c
  LEFT JOIN tb_pedido p ON p.id_cliente = c.id_cliente
 WHERE p.id_pedido IS NULL
 ORDER BY c.nome;

-- Q5. Produtos que nunca foram vendidos (NOT EXISTS)
SELECT pr.id_produto, pr.nome, pr.preco, pr.estoque
  FROM tb_produto pr
 WHERE NOT EXISTS (SELECT 1 FROM ta_item_pedido i WHERE i.id_produto = pr.id_produto);

-- Q6. Top 10 clientes por valor gasto (usa a função fn_total_gasto_cliente)
SELECT c.id_cliente, c.nome,
       COUNT(p.id_pedido)                    AS pedidos,
       fn_total_gasto_cliente(c.id_cliente)  AS total_gasto
  FROM tb_cliente c
  JOIN tb_pedido p ON p.id_cliente = c.id_cliente
 GROUP BY c.id_cliente, c.nome
 ORDER BY total_gasto DESC
 LIMIT 10;

-- Q7. Subconsulta escalar: produtos acima do preço médio da própria categoria
SELECT pr.nome, ca.nome AS categoria, pr.preco,
       ROUND((SELECT AVG(p2.preco) FROM tb_produto p2
               WHERE p2.id_categoria = pr.id_categoria), 2) AS media_categoria
  FROM tb_produto pr
  JOIN tb_categoria ca ON ca.id_categoria = pr.id_categoria
 WHERE pr.preco > (SELECT AVG(p2.preco) FROM tb_produto p2
                    WHERE p2.id_categoria = pr.id_categoria)
 ORDER BY ca.nome, pr.preco DESC;

-- Q8. CTE + função de janela: faturamento mensal e crescimento mês a mês
WITH mensal AS (
    SELECT date_trunc('month', data_pedido)::date AS mes,
           SUM(valor_total)                      AS faturamento
      FROM tb_pedido
     WHERE status <> 'CANCELADO'
     GROUP BY 1
)
SELECT mes, faturamento,
       LAG(faturamento) OVER (ORDER BY mes) AS mes_anterior,
       ROUND(100.0 * (faturamento - LAG(faturamento) OVER (ORDER BY mes))
             / NULLIF(LAG(faturamento) OVER (ORDER BY mes), 0), 1) AS crescimento_pct
  FROM mensal
 ORDER BY mes;

-- Q9. RANK por categoria: os 3 produtos mais vendidos de cada categoria
SELECT categoria, produto, unidades, posicao
  FROM (
    SELECT ca.nome AS categoria, pr.nome AS produto, SUM(i.quantidade) AS unidades,
           RANK() OVER (PARTITION BY ca.id_categoria ORDER BY SUM(i.quantidade) DESC) AS posicao
      FROM ta_item_pedido i
      JOIN tb_produto   pr ON pr.id_produto   = i.id_produto
      JOIN tb_categoria ca ON ca.id_categoria = pr.id_categoria
     GROUP BY ca.id_categoria, ca.nome, pr.id_produto, pr.nome
  ) r
 WHERE posicao <= 3
 ORDER BY categoria, posicao;

-- Q10. Ticket médio e participação de cada forma de pagamento
SELECT metodo,
       COUNT(*)                                         AS pagamentos,
       ROUND(AVG(valor), 2)                             AS ticket_medio,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS participacao_pct
  FROM tb_pagamento
 WHERE status = 'APROVADO'
 GROUP BY metodo
 ORDER BY pagamentos DESC;

-- Q11. Produtos mais bem avaliados (view vw_produto_nota) com mínimo de 3 avaliações
SELECT * FROM vw_produto_nota
 WHERE qtd_avaliacoes >= 3
 ORDER BY nota_media DESC, qtd_avaliacoes DESC
 LIMIT 10;

-- Q12. Tempo médio entre pagamento e entrega (usa o histórico de status)
SELECT ROUND(AVG(EXTRACT(EPOCH FROM (ent.alterado_em - pag.alterado_em)) / 86400), 1) AS dias_pago_ate_entrega
  FROM tb_historico_status_pedido pag
  JOIN tb_historico_status_pedido ent
    ON ent.id_pedido = pag.id_pedido AND ent.status_novo = 'ENTREGUE'
 WHERE pag.status_novo = 'PAGO';

-- Q13. Vendas por UF de entrega
SELECT e.uf, COUNT(*) AS pedidos, SUM(p.valor_total) AS faturamento
  FROM tb_pedido p
  JOIN tb_endereco e ON e.id_endereco = p.id_endereco
 WHERE p.status <> 'CANCELADO'
 GROUP BY e.uf
 ORDER BY faturamento DESC;

-- Q14. Resumo de pedidos em andamento (view vw_resumo_pedido)
SELECT * FROM vw_resumo_pedido
 WHERE status IN ('AGUARDANDO_PAGAMENTO','PAGO','ENVIADO')
 ORDER BY data_pedido;
