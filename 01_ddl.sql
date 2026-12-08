-- =====================================================================
-- Projeto Final - Banco de Dados II (PostgreSQL)
-- Tema: E-commerce
-- Script 01 - Criação da estrutura (DDL)
-- =====================================================================
-- 10 tabelas:
--   8 de negócio  : tb_categoria, tb_cliente, tb_endereco, tb_produto,
--                   tb_pedido, tb_pagamento, ta_item_pedido, ta_avaliacao
--   2 de histórico: tb_auditoria_produto, tb_historico_status_pedido
-- =====================================================================

DROP SCHEMA IF EXISTS ecommerce CASCADE;
CREATE SCHEMA ecommerce;
SET search_path TO ecommerce;

-- ---------------------------------------------------------------------
-- tb_categoria
-- ---------------------------------------------------------------------
CREATE TABLE tb_categoria (
    id_categoria   SERIAL        PRIMARY KEY,
    nome           VARCHAR(60)   NOT NULL UNIQUE,
    descricao      VARCHAR(255),
    slug           VARCHAR(80)   NOT NULL UNIQUE,
    ativo          BOOLEAN       NOT NULL DEFAULT TRUE,
    criado_em      TIMESTAMP     NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------
-- tb_cliente
-- ---------------------------------------------------------------------
CREATE TABLE tb_cliente (
    id_cliente       SERIAL        PRIMARY KEY,
    nome             VARCHAR(120)  NOT NULL,
    email            VARCHAR(120)  NOT NULL UNIQUE,
    cpf              CHAR(11)      NOT NULL UNIQUE,
    telefone         VARCHAR(15),
    data_nascimento  DATE,
    ativo            BOOLEAN       NOT NULL DEFAULT TRUE,
    criado_em        TIMESTAMP     NOT NULL DEFAULT now(),
    CONSTRAINT ck_cliente_cpf   CHECK (cpf ~ '^[0-9]{11}$'),
    CONSTRAINT ck_cliente_email CHECK (email LIKE '%_@_%._%'),
    CONSTRAINT ck_cliente_nasc  CHECK (data_nascimento > DATE '1900-01-01')
);

-- ---------------------------------------------------------------------
-- tb_endereco  (1:N com tb_cliente)
-- ---------------------------------------------------------------------
CREATE TABLE tb_endereco (
    id_endereco   SERIAL        PRIMARY KEY,
    id_cliente    INT           NOT NULL,
    logradouro    VARCHAR(120)  NOT NULL,
    numero        VARCHAR(10)   NOT NULL,
    bairro        VARCHAR(60)   NOT NULL,
    cidade        VARCHAR(60)   NOT NULL,
    uf            CHAR(2)       NOT NULL,
    cep           CHAR(8)       NOT NULL,
    principal     BOOLEAN       NOT NULL DEFAULT FALSE,
    -- permite a FK composta em tb_pedido (endereço tem que ser do próprio cliente)
    CONSTRAINT uq_endereco_cliente UNIQUE (id_endereco, id_cliente),
    CONSTRAINT fk_endereco_cliente FOREIGN KEY (id_cliente)
        REFERENCES tb_cliente (id_cliente) ON DELETE CASCADE,
    CONSTRAINT ck_endereco_cep CHECK (cep ~ '^[0-9]{8}$'),
    CONSTRAINT ck_endereco_uf  CHECK (uf ~ '^[A-Z]{2}$')
);

-- ---------------------------------------------------------------------
-- tb_produto  (1:N com tb_categoria)
-- ---------------------------------------------------------------------
CREATE TABLE tb_produto (
    id_produto     SERIAL         PRIMARY KEY,
    id_categoria   INT            NOT NULL,
    nome           VARCHAR(120)   NOT NULL,
    sku            VARCHAR(20)    NOT NULL UNIQUE,
    descricao      TEXT,
    preco          NUMERIC(10,2)  NOT NULL,
    estoque        INT            NOT NULL DEFAULT 0,
    peso_kg        NUMERIC(6,3),
    ativo          BOOLEAN        NOT NULL DEFAULT TRUE,
    criado_em      TIMESTAMP      NOT NULL DEFAULT now(),
    CONSTRAINT fk_produto_categoria FOREIGN KEY (id_categoria)
        REFERENCES tb_categoria (id_categoria) ON DELETE RESTRICT,
    CONSTRAINT ck_produto_preco   CHECK (preco > 0),
    CONSTRAINT ck_produto_estoque CHECK (estoque >= 0)
);

-- ---------------------------------------------------------------------
-- tb_pedido  (1:N com tb_cliente e 1:N com tb_endereco)
-- ---------------------------------------------------------------------
CREATE TABLE tb_pedido (
    id_pedido      SERIAL         PRIMARY KEY,
    id_cliente     INT            NOT NULL,
    id_endereco    INT            NOT NULL,
    data_pedido    TIMESTAMP      NOT NULL DEFAULT now(),
    status         VARCHAR(20)    NOT NULL DEFAULT 'AGUARDANDO_PAGAMENTO',
    valor_frete    NUMERIC(10,2)  NOT NULL DEFAULT 0,
    valor_total    NUMERIC(12,2)  NOT NULL DEFAULT 0,
    cupom          VARCHAR(20),
    observacao     VARCHAR(255),
    CONSTRAINT fk_pedido_cliente  FOREIGN KEY (id_cliente)
        REFERENCES tb_cliente (id_cliente) ON DELETE RESTRICT,
    -- FK composta: o endereço de entrega precisa pertencer ao cliente do pedido
    CONSTRAINT fk_pedido_endereco FOREIGN KEY (id_endereco, id_cliente)
        REFERENCES tb_endereco (id_endereco, id_cliente) ON DELETE RESTRICT,
    CONSTRAINT ck_pedido_status CHECK (status IN
        ('AGUARDANDO_PAGAMENTO','PAGO','ENVIADO','ENTREGUE','CANCELADO')),
    CONSTRAINT ck_pedido_frete CHECK (valor_frete >= 0),
    CONSTRAINT ck_pedido_total CHECK (valor_total >= 0)
);

-- ---------------------------------------------------------------------
-- tb_pagamento  (1:N com tb_pedido - um pedido pode ter tentativas)
-- ---------------------------------------------------------------------
CREATE TABLE tb_pagamento (
    id_pagamento   SERIAL         PRIMARY KEY,
    id_pedido      INT            NOT NULL,
    metodo         VARCHAR(15)    NOT NULL,
    valor          NUMERIC(12,2)  NOT NULL,
    parcelas       SMALLINT       NOT NULL DEFAULT 1,
    status         VARCHAR(15)    NOT NULL DEFAULT 'PENDENTE',
    pago_em        TIMESTAMP,
    CONSTRAINT fk_pagamento_pedido FOREIGN KEY (id_pedido)
        REFERENCES tb_pedido (id_pedido) ON DELETE CASCADE,
    CONSTRAINT ck_pagamento_metodo   CHECK (metodo IN ('PIX','CARTAO','BOLETO')),
    CONSTRAINT ck_pagamento_status   CHECK (status IN ('PENDENTE','APROVADO','RECUSADO','ESTORNADO')),
    CONSTRAINT ck_pagamento_parcelas CHECK (parcelas BETWEEN 1 AND 12),
    CONSTRAINT ck_pagamento_valor    CHECK (valor > 0)
);

-- ---------------------------------------------------------------------
-- ta_item_pedido  (N:N entre tb_pedido e tb_produto)
-- ---------------------------------------------------------------------
CREATE TABLE ta_item_pedido (
    id_pedido       INT            NOT NULL,
    id_produto      INT            NOT NULL,
    quantidade      INT            NOT NULL,
    preco_unitario  NUMERIC(10,2)  NOT NULL,
    desconto        NUMERIC(10,2)  NOT NULL DEFAULT 0,
    adicionado_em   TIMESTAMP      NOT NULL DEFAULT now(),
    CONSTRAINT pk_item_pedido PRIMARY KEY (id_pedido, id_produto),
    CONSTRAINT fk_item_pedido  FOREIGN KEY (id_pedido)
        REFERENCES tb_pedido (id_pedido) ON DELETE CASCADE,
    CONSTRAINT fk_item_produto FOREIGN KEY (id_produto)
        REFERENCES tb_produto (id_produto) ON DELETE RESTRICT,
    CONSTRAINT ck_item_qtd      CHECK (quantidade > 0),
    CONSTRAINT ck_item_preco    CHECK (preco_unitario > 0),
    CONSTRAINT ck_item_desconto CHECK (desconto >= 0 AND desconto <= preco_unitario * quantidade)
);

-- ---------------------------------------------------------------------
-- ta_avaliacao  (N:N entre tb_cliente e tb_produto)
-- ---------------------------------------------------------------------
CREATE TABLE ta_avaliacao (
    id_cliente    INT           NOT NULL,
    id_produto    INT           NOT NULL,
    nota          SMALLINT      NOT NULL,
    titulo        VARCHAR(80),
    comentario    VARCHAR(500),
    aprovada      BOOLEAN       NOT NULL DEFAULT FALSE,
    avaliado_em   TIMESTAMP     NOT NULL DEFAULT now(),
    CONSTRAINT pk_avaliacao PRIMARY KEY (id_cliente, id_produto),
    CONSTRAINT fk_avaliacao_cliente FOREIGN KEY (id_cliente)
        REFERENCES tb_cliente (id_cliente) ON DELETE CASCADE,
    CONSTRAINT fk_avaliacao_produto FOREIGN KEY (id_produto)
        REFERENCES tb_produto (id_produto) ON DELETE CASCADE,
    CONSTRAINT ck_avaliacao_nota CHECK (nota BETWEEN 1 AND 5)
);

-- ---------------------------------------------------------------------
-- tb_auditoria_produto  (histórico - alimentada por trigger)
-- ---------------------------------------------------------------------
CREATE TABLE tb_auditoria_produto (
    id_auditoria    SERIAL         PRIMARY KEY,
    id_produto      INT            NOT NULL,
    operacao        CHAR(1)        NOT NULL,
    preco_antigo    NUMERIC(10,2),
    preco_novo      NUMERIC(10,2),
    estoque_antigo  INT,
    estoque_novo    INT,
    usuario_bd      VARCHAR(60)    NOT NULL DEFAULT current_user,
    alterado_em     TIMESTAMP      NOT NULL DEFAULT now(),
    CONSTRAINT ck_auditoria_operacao CHECK (operacao IN ('I','U','D'))
    -- Sem FK de propósito: o histórico precisa sobreviver à exclusão do produto.
);

-- ---------------------------------------------------------------------
-- tb_historico_status_pedido  (histórico - alimentada por trigger)
-- ---------------------------------------------------------------------
CREATE TABLE tb_historico_status_pedido (
    id_historico     SERIAL       PRIMARY KEY,
    id_pedido        INT          NOT NULL,
    status_anterior  VARCHAR(20),
    status_novo      VARCHAR(20)  NOT NULL,
    usuario_bd       VARCHAR(60)  NOT NULL DEFAULT current_user,
    alterado_em      TIMESTAMP    NOT NULL DEFAULT now(),
    CONSTRAINT fk_historico_pedido FOREIGN KEY (id_pedido)
        REFERENCES tb_pedido (id_pedido) ON DELETE CASCADE
);

-- Comentários (dicionário de dados no próprio banco)
COMMENT ON TABLE tb_categoria               IS 'Categorias do catálogo';
COMMENT ON TABLE tb_cliente                 IS 'Clientes cadastrados na loja';
COMMENT ON TABLE tb_endereco                IS 'Endereços de entrega (cliente 1:N endereço)';
COMMENT ON TABLE tb_produto                 IS 'Produtos à venda (categoria 1:N produto)';
COMMENT ON TABLE tb_pedido                  IS 'Pedidos (cliente 1:N pedido; endereço 1:N pedido)';
COMMENT ON TABLE tb_pagamento               IS 'Pagamentos (pedido 1:N pagamento)';
COMMENT ON TABLE ta_item_pedido             IS 'Associativa N:N pedido x produto';
COMMENT ON TABLE ta_avaliacao               IS 'Associativa N:N cliente x produto';
COMMENT ON TABLE tb_auditoria_produto       IS 'Auditoria de preço/estoque (trigger)';
COMMENT ON TABLE tb_historico_status_pedido IS 'Histórico de status do pedido (trigger)';
