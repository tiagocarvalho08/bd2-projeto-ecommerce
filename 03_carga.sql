-- =====================================================================
-- Script 03 - Carga de dados (≈ 9.400 registros, gerados em SQL puro)
-- =====================================================================
-- Os dados são fictícios e gerados com generate_series + random().
-- setseed() deixa a carga reproduzível: rodando de novo, sai igual.
--
-- Durante a carga em massa os triggers ficam desligados (prática comum
-- em ETL) e o histórico de status é gerado com datas coerentes.
-- No fim os triggers são religados; o script 06 mostra eles funcionando.
-- =====================================================================
SET search_path TO ecommerce;
SELECT setseed(0.42);

ALTER TABLE tb_produto     DISABLE TRIGGER USER;
ALTER TABLE tb_pedido      DISABLE TRIGGER USER;
ALTER TABLE ta_item_pedido DISABLE TRIGGER USER;

-- ---------------------------------------------------------------------
-- 1) Categorias (12)
-- ---------------------------------------------------------------------
INSERT INTO tb_categoria (nome, descricao, slug, criado_em)
SELECT nome, 'Produtos de ' || lower(nome), slug, TIMESTAMP '2024-12-01'
  FROM (VALUES
    ('Eletrônicos','eletronicos'), ('Informática','informatica'),
    ('Celulares','celulares'),     ('Eletrodomésticos','eletrodomesticos'),
    ('Casa e Cozinha','casa-cozinha'), ('Móveis','moveis'),
    ('Esporte e Lazer','esporte-lazer'), ('Moda','moda'),
    ('Beleza','beleza'),           ('Livros','livros'),
    ('Brinquedos','brinquedos'),   ('Pet Shop','pet-shop')
  ) AS t(nome, slug);

-- ---------------------------------------------------------------------
-- 2) Clientes (500)
-- ---------------------------------------------------------------------
WITH nomes AS (
    SELECT ARRAY['Ana','Bruno','Carla','Diego','Eduarda','Felipe','Gabriela','Henrique',
                 'Isabela','João','Larissa','Lucas','Mariana','Matheus','Natália','Otávio',
                 'Paula','Rafael','Sabrina','Thiago','Vanessa','Vinícius','Yasmin','Gustavo',
                 'Beatriz','Caio','Fernanda','Leonardo','Juliana','Pedro'] AS pn,
           ARRAY['Silva','Santos','Oliveira','Souza','Rodrigues','Ferreira','Alves','Pereira',
                 'Lima','Gomes','Costa','Ribeiro','Martins','Carvalho','Almeida','Lopes',
                 'Soares','Fernandes','Vieira','Barbosa','Rocha','Dias','Nascimento','Moreira'] AS sn
), base AS (
    SELECT g AS i,
           pn[1 + floor(random() * array_length(pn,1))::int] AS p,
           sn[1 + floor(random() * array_length(sn,1))::int] AS s1,
           sn[1 + floor(random() * array_length(sn,1))::int] AS s2
      FROM generate_series(1, 500) g, nomes
)
INSERT INTO tb_cliente (nome, email, cpf, telefone, data_nascimento, ativo, criado_em)
SELECT p || ' ' || s1 || ' ' || s2,
       translate(lower(p || '.' || s2), 'áàãâéêíóôõúç', 'aaaaeeiooouc') || i || '@email.com',
       to_char(10000000000 + i * 104729, 'FM00000000000'),
       '619' || lpad((floor(random() * 100000000))::int::text, 8, '0'),
       DATE '1960-01-01' + floor(random() * 16000)::int,
       random() > 0.03,
       TIMESTAMP '2025-01-01' + random() * INTERVAL '300 days'
  FROM base;

-- ---------------------------------------------------------------------
-- 3) Endereços (1 principal por cliente + 2º endereço para ~30%)
-- ---------------------------------------------------------------------
WITH ref AS (
    SELECT ARRAY['Brasília','Taguatinga','Águas Claras','Ceilândia','Guará','Sobradinho',
                 'Gama','Samambaia','Goiânia','São Paulo','Rio de Janeiro','Belo Horizonte',
                 'Salvador','Curitiba','Recife','Porto Alegre'] AS cid,
           ARRAY['DF','DF','DF','DF','DF','DF','DF','DF','GO','SP','RJ','MG','BA','PR','PE','RS'] AS uf,
           ARRAY['Centro','Setor Sul','Setor Norte','Vila Nova','Jardim América',
                 'Bela Vista','Industrial','Residencial Park'] AS bai,
           ARRAY['Rua','Avenida','Quadra','Alameda','Travessa'] AS tip,
           ARRAY['das Flores','Brasil','Sete de Setembro','dos Ipês','Central',
                 'São João','JK','Paraná','das Palmeiras','Tiradentes'] AS lgr
), alvo AS (
    SELECT id_cliente, TRUE AS principal FROM tb_cliente
    UNION ALL
    SELECT id_cliente, FALSE FROM tb_cliente WHERE random() < 0.30
), sorteio AS (
    SELECT a.id_cliente, a.principal,
           1 + floor(random() * 16)::int AS k
      FROM alvo a
)
INSERT INTO tb_endereco (id_cliente, logradouro, numero, bairro, cidade, uf, cep, principal)
SELECT s.id_cliente,
       r.tip[1 + floor(random() * 5)::int] || ' ' || r.lgr[1 + floor(random() * 10)::int],
       (1 + floor(random() * 2000))::int::text,
       r.bai[1 + floor(random() * 8)::int],
       r.cid[s.k],
       r.uf[s.k],
       lpad((70000000 + floor(random() * 9999999))::int::text, 8, '0'),
       s.principal
  FROM sorteio s, ref r
 ORDER BY s.id_cliente, s.principal DESC;

-- ---------------------------------------------------------------------
-- 4) Produtos (200)
-- ---------------------------------------------------------------------
WITH itens(id_categoria, nomes, precos) AS (VALUES
    (1,  ARRAY['Smart TV','Soundbar','Fone Bluetooth','Caixa de Som','Projetor'],               ARRAY[2800,1100,250,400,1900]),
    (2,  ARRAY['Notebook','Monitor','Teclado Mecânico','Mouse Gamer','SSD'],                    ARRAY[4200,1100,350,180,420]),
    (3,  ARRAY['Smartphone','Capinha','Carregador Turbo','Película','Smartwatch'],              ARRAY[2500,45,120,35,900]),
    (4,  ARRAY['Geladeira','Micro-ondas','Air Fryer','Liquidificador','Aspirador'],             ARRAY[3600,700,450,180,650]),
    (5,  ARRAY['Jogo de Panelas','Cafeteira','Faqueiro','Garrafa Térmica','Toalha'],            ARRAY[480,320,220,120,60]),
    (6,  ARRAY['Cadeira de Escritório','Mesa','Estante','Sofá','Rack'],                         ARRAY[900,650,400,2300,700]),
    (7,  ARRAY['Bicicleta','Kimono','Halteres','Tênis de Corrida','Barraca'],                   ARRAY[1600,380,200,450,520]),
    (8,  ARRAY['Camiseta','Calça Jeans','Jaqueta','Vestido','Boné'],                            ARRAY[70,180,320,190,80]),
    (9,  ARRAY['Perfume','Hidratante','Shampoo','Secador','Kit Maquiagem'],                     ARRAY[350,60,40,220,180]),
    (10, ARRAY['Livro de Romance','Livro Técnico','HQ','Box de Livros','Agenda'],               ARRAY[55,140,45,250,40]),
    (11, ARRAY['Lego','Boneca','Carrinho','Quebra-Cabeça','Jogo de Tabuleiro'],                 ARRAY[450,150,90,80,160]),
    (12, ARRAY['Ração','Arranhador','Coleira','Cama Pet','Brinquedo Pet'],                      ARRAY[210,190,50,140,35])
), marcas AS (
    SELECT ARRAY['Aurora','Vértice','Nexa','Orbe','Prisma','Luma','Atlas','Kora'] AS m
)
INSERT INTO tb_produto (id_categoria, nome, sku, descricao, preco, estoque, peso_kg, ativo, criado_em)
SELECT c,
       nomes[k] || ' ' || marca || ' ' || modelo,
       'SKU-' || lpad(g::text, 5, '0'),
       'Produto ' || lower(nomes[k]) || ' da linha ' || marca || '.',
       round((precos[k] * (0.75 + random() * 0.5))::numeric, 0) - 0.10,   -- ex.: 449,90
       (50 + floor(random() * 450))::int,
       round((0.1 + random() * 15)::numeric, 3),
       random() > 0.04,
       TIMESTAMP '2024-12-15' + random() * INTERVAL '60 days'
  FROM (
    SELECT g,
           1 + (g - 1) % 12 AS c,
           1 + floor(random() * 5)::int AS k,
           m.m[1 + floor(random() * 8)::int] AS marca,
           chr(65 + floor(random() * 26)::int) || (100 + g) AS modelo,
           i.nomes, i.precos
      FROM generate_series(1, 200) g
      JOIN itens i ON i.id_categoria = 1 + (g - 1) % 12
      CROSS JOIN marcas m
  ) x;

-- ---------------------------------------------------------------------
-- 5) Pedidos (900) - status coerente com a data
-- ---------------------------------------------------------------------
WITH base AS (
    SELECT g,
           1 + floor(random() * 500)::int AS id_cliente,
           CASE WHEN g % 10 = 0   -- 10% dos pedidos nas últimas 6 semanas (pedidos em andamento)
                THEN TIMESTAMP '2026-10-15' + random() * INTERVAL '44 days'
                ELSE TIMESTAMP '2025-01-15' + random() * (TIMESTAMP '2026-11-28' - TIMESTAMP '2025-01-15')
           END AS dt,
           random() AS r
      FROM generate_series(1, 900) g
)
INSERT INTO tb_pedido (id_cliente, id_endereco, data_pedido, status, valor_frete, cupom, observacao)
SELECT b.id_cliente,
       e.id_endereco,
       b.dt,
       CASE
           WHEN b.r < 0.08                               THEN 'CANCELADO'
           WHEN b.dt < TIMESTAMP '2026-11-05'            THEN 'ENTREGUE'
           WHEN b.dt < TIMESTAMP '2026-11-18'            THEN 'ENVIADO'
           WHEN b.dt < TIMESTAMP '2026-11-24'            THEN 'PAGO'
           ELSE 'AGUARDANDO_PAGAMENTO'
       END,
       CASE WHEN random() < 0.25 THEN 0 ELSE round((9.90 + random() * 40)::numeric, 2) END,
       CASE WHEN random() < 0.12 THEN (ARRAY['BEMVINDO10','FRETEGRATIS','BLACK15'])[1 + floor(random()*3)::int] END,
       CASE WHEN random() < 0.10 THEN 'Entregar no período da tarde' END
  FROM base b
  CROSS JOIN LATERAL (
       SELECT id_endereco
         FROM tb_endereco
        WHERE id_cliente = b.id_cliente
        ORDER BY principal::int * 0.35 + random() + b.g * 0 DESC   -- ~80% vai pro principal
        LIMIT 1
  ) e
 ORDER BY b.dt;

-- ---------------------------------------------------------------------
-- 6) Itens do pedido (1 a 4 produtos distintos por pedido)
-- ---------------------------------------------------------------------
INSERT INTO ta_item_pedido (id_pedido, id_produto, quantidade, preco_unitario, desconto, adicionado_em)
SELECT p.id_pedido,
       pr.id_produto,
       q.qtd,
       pr.preco,
       CASE WHEN p.cupom IS NOT NULL THEN round(pr.preco * q.qtd * 0.10, 2) ELSE 0 END,
       p.data_pedido
  FROM tb_pedido p
  CROSS JOIN LATERAL (SELECT 1 + floor(random() * 4)::int + p.id_pedido * 0 AS n) n
  CROSS JOIN LATERAL (
       SELECT id_produto, preco
         FROM tb_produto
        WHERE ativo
        ORDER BY random() + p.id_pedido * 0
        LIMIT n.n
  ) pr
  CROSS JOIN LATERAL (
       SELECT CASE WHEN random() < 0.75 THEN 1 ELSE 2 + floor(random() * 2)::int END
              + pr.id_produto * 0 AS qtd
  ) q;

-- Total do pedido = soma dos itens + frete (na operação normal, o trigger T5 faz isso)
UPDATE tb_pedido p
   SET valor_total = p.valor_frete + t.soma
  FROM (SELECT id_pedido, SUM(quantidade * preco_unitario - desconto) AS soma
          FROM ta_item_pedido GROUP BY id_pedido) t
 WHERE t.id_pedido = p.id_pedido;

-- ---------------------------------------------------------------------
-- 7) Pagamentos
-- ---------------------------------------------------------------------
-- 7a) Tentativas recusadas antes da aprovação (~6% dos pedidos)
INSERT INTO tb_pagamento (id_pedido, metodo, valor, parcelas, status, pago_em)
SELECT id_pedido, 'CARTAO', valor_total, 1, 'RECUSADO', NULL
  FROM tb_pedido
 WHERE status <> 'AGUARDANDO_PAGAMENTO' AND random() < 0.06;

-- 7b) Pagamento principal de cada pedido
INSERT INTO tb_pagamento (id_pedido, metodo, valor, parcelas, status, pago_em)
SELECT p.id_pedido,
       m.metodo,
       p.valor_total,
       CASE WHEN m.metodo = 'CARTAO' THEN 1 + floor(random() * 10)::int ELSE 1 END,
       CASE p.status
            WHEN 'AGUARDANDO_PAGAMENTO' THEN 'PENDENTE'
            WHEN 'CANCELADO' THEN CASE WHEN random() < 0.5 THEN 'ESTORNADO' ELSE 'RECUSADO' END
            ELSE 'APROVADO'
       END,
       CASE WHEN p.status IN ('PAGO','ENVIADO','ENTREGUE')
            THEN p.data_pedido + (random() * INTERVAL '20 hours') END
  FROM tb_pedido p
  CROSS JOIN LATERAL (
       SELECT CASE WHEN r < 0.45 THEN 'PIX' WHEN r < 0.90 THEN 'CARTAO' ELSE 'BOLETO' END AS metodo
         FROM (SELECT random() + p.id_pedido * 0 AS r) x
  ) m;

-- ---------------------------------------------------------------------
-- 8) Avaliações (400) - só de quem recebeu o produto
-- ---------------------------------------------------------------------
INSERT INTO ta_avaliacao (id_cliente, id_produto, nota, titulo, comentario, aprovada, avaliado_em)
SELECT id_cliente, id_produto, nota,
       (ARRAY['Péssimo','Ruim','Razoável','Bom produto','Excelente!'])[nota],
       (ARRAY['Veio com defeito e o suporte demorou.',
              'Não atendeu o que eu esperava.',
              'Cumpre o básico, nada demais.',
              'Gostei, chegou no prazo.',
              'Superou as expectativas, recomendo.'])[nota],
       random() > 0.10,
       dt + INTERVAL '10 days'
  FROM (
    SELECT DISTINCT ON (p.id_cliente, i.id_produto)
           p.id_cliente, i.id_produto, p.data_pedido AS dt,
           CASE WHEN random() < 0.55 THEN 5 WHEN random() < 0.6 THEN 4
                ELSE 1 + floor(random() * 3)::int END AS nota
      FROM tb_pedido p
      JOIN ta_item_pedido i ON i.id_pedido = p.id_pedido
     WHERE p.status = 'ENTREGUE'
     ORDER BY p.id_cliente, i.id_produto, p.data_pedido
  ) x
 ORDER BY random()
 LIMIT 400;

-- ---------------------------------------------------------------------
-- 9) Histórico de status (linha do tempo de cada pedido)
-- ---------------------------------------------------------------------
INSERT INTO tb_historico_status_pedido (id_pedido, status_anterior, status_novo, usuario_bd, alterado_em)
SELECT p.id_pedido, t.ant, t.novo, 'sistema_loja', p.data_pedido + t.prazo
  FROM tb_pedido p
  JOIN (VALUES
       (0, NULL,                   'AGUARDANDO_PAGAMENTO', INTERVAL '0'),
       (1, 'AGUARDANDO_PAGAMENTO', 'PAGO',                 INTERVAL '6 hours'),
       (2, 'PAGO',                 'ENVIADO',              INTERVAL '2 days'),
       (3, 'ENVIADO',              'ENTREGUE',             INTERVAL '7 days')
  ) t(etapa, ant, novo, prazo)
    ON t.etapa <= CASE p.status WHEN 'AGUARDANDO_PAGAMENTO' THEN 0 WHEN 'PAGO' THEN 1
                                WHEN 'ENVIADO' THEN 2 WHEN 'ENTREGUE' THEN 3 ELSE 0 END
UNION ALL
SELECT id_pedido, 'AGUARDANDO_PAGAMENTO', 'CANCELADO', 'sistema_loja', data_pedido + INTERVAL '3 days'
  FROM tb_pedido WHERE status = 'CANCELADO'
ORDER BY 5;

-- ---------------------------------------------------------------------
-- 10) Auditoria inicial: registra o cadastro de cada produto
-- ---------------------------------------------------------------------
INSERT INTO tb_auditoria_produto (id_produto, operacao, preco_novo, estoque_novo, usuario_bd, alterado_em)
SELECT id_produto, 'I', preco, estoque, 'carga_inicial', criado_em
  FROM tb_produto;

-- Religa os triggers
ALTER TABLE tb_produto     ENABLE TRIGGER USER;
ALTER TABLE tb_pedido      ENABLE TRIGGER USER;
ALTER TABLE ta_item_pedido ENABLE TRIGGER USER;

-- Reajuste de preço em uma categoria (já com trigger ligado -> gera auditoria 'U')
UPDATE tb_produto SET preco = round(preco * 1.05, 2) WHERE id_categoria = 2;

ANALYZE;

-- ---------------------------------------------------------------------
-- Conferência do volume
-- ---------------------------------------------------------------------
SELECT tabela, registros FROM (
    SELECT 1 o, 'tb_categoria' tabela, COUNT(*) registros FROM tb_categoria UNION ALL
    SELECT 2, 'tb_cliente',                 COUNT(*) FROM tb_cliente UNION ALL
    SELECT 3, 'tb_endereco',                COUNT(*) FROM tb_endereco UNION ALL
    SELECT 4, 'tb_produto',                 COUNT(*) FROM tb_produto UNION ALL
    SELECT 5, 'tb_pedido',                  COUNT(*) FROM tb_pedido UNION ALL
    SELECT 6, 'ta_item_pedido',             COUNT(*) FROM ta_item_pedido UNION ALL
    SELECT 7, 'tb_pagamento',               COUNT(*) FROM tb_pagamento UNION ALL
    SELECT 8, 'ta_avaliacao',               COUNT(*) FROM ta_avaliacao UNION ALL
    SELECT 9, 'tb_auditoria_produto',       COUNT(*) FROM tb_auditoria_produto UNION ALL
    SELECT 10,'tb_historico_status_pedido', COUNT(*) FROM tb_historico_status_pedido UNION ALL
    SELECT 11,'TOTAL', (SELECT COUNT(*) FROM tb_categoria) + (SELECT COUNT(*) FROM tb_cliente)
        + (SELECT COUNT(*) FROM tb_endereco) + (SELECT COUNT(*) FROM tb_produto)
        + (SELECT COUNT(*) FROM tb_pedido) + (SELECT COUNT(*) FROM ta_item_pedido)
        + (SELECT COUNT(*) FROM tb_pagamento) + (SELECT COUNT(*) FROM ta_avaliacao)
        + (SELECT COUNT(*) FROM tb_auditoria_produto) + (SELECT COUNT(*) FROM tb_historico_status_pedido)
) x ORDER BY o;
