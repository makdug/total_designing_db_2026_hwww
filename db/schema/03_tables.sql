-- ============================================================================
-- Файл 03. Таблицы.
-- Все ID — uuid, генерируются на сервере через exts.uuid_generate_v4() (BR-11.1).
-- Ссылки на бизнес-правила — в комментариях, подробное обоснование каждого
-- ограничения — в db/constraints.md.
-- ============================================================================

SET search_path TO ustimenko_food, exts;

-- ----------------------------------------------------------------------------
-- client — клиенты сервиса (BR-2.1–2.3, BR-2.6)
-- ----------------------------------------------------------------------------
CREATE TABLE client (
    client_id    uuid        PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    login        varchar(50) NOT NULL UNIQUE,                     -- BR-2.2
    password     varchar(32) NOT NULL
        CHECK (password ~ '^[0-9a-f]{32}$'),                      -- BR-2.3: MD5-хэш в открытом виде
    phone_number varchar(20) NOT NULL UNIQUE                      -- BR-2.2
);

-- ----------------------------------------------------------------------------
-- address — физические адреса (BR-3.1, BR-3.2)
-- ----------------------------------------------------------------------------
CREATE TABLE address (
    address_id       uuid         PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    street           varchar(100) NOT NULL,
    house_number     varchar(20)  NOT NULL,
    apartment_office varchar(20)                                    -- BR-3.2: может отсутствовать
);

-- ----------------------------------------------------------------------------
-- client_address — адреса клиентов, M:N (BR-2.4, BR-2.5)
-- ----------------------------------------------------------------------------
CREATE TABLE client_address (
    client_id  uuid NOT NULL,
    address_id uuid NOT NULL,
    CONSTRAINT client_address_pkey       PRIMARY KEY (client_id, address_id), -- BR-2.5: пара уникальна
    CONSTRAINT client_address_client_fk  FOREIGN KEY (client_id)  REFERENCES client (client_id),
    CONSTRAINT client_address_address_fk FOREIGN KEY (address_id) REFERENCES address (address_id)
);

-- ----------------------------------------------------------------------------
-- restaurant — рестораны-партнёры (BR-3.3, BR-3.4, BR-4)
-- ----------------------------------------------------------------------------
CREATE TABLE restaurant (
    restaurant_id   uuid              PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    restaurant_name varchar(100)      NOT NULL,
    address_id      uuid              NOT NULL UNIQUE,            -- BR-3.3: ровно один адрес, общий запрещён
    description     text              NOT NULL,
    work_start      time              NOT NULL,
    work_end        time              NOT NULL,
    company_details text              NOT NULL,
    rating          numeric(3,2)      CHECK (rating >= 0 AND rating <= 5), -- BR-4.2; NULL, пока нет отзывов (BR-9.6)
    status          restaurant_status NOT NULL,                   -- BR-4.3
    CONSTRAINT restaurant_address_fk   FOREIGN KEY (address_id) REFERENCES address (address_id),
    CONSTRAINT restaurant_work_time_ck CHECK (work_end > work_start)       -- BR-4.4
);

-- ----------------------------------------------------------------------------
-- courier — курьеры (BR-6)
-- ----------------------------------------------------------------------------
CREATE TABLE courier (
    courier_id     uuid           PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    fio            varchar(150)   NOT NULL,                       -- BR-6.1
    phone_number   varchar(20)    NOT NULL,                       -- BR-6.1
    status         courier_status NOT NULL,                       -- BR-6.2
    hire_date      date           NOT NULL,                       -- BR-6.1
    dismissal_date date,                                          -- BR-6.3: заполнена только у уволенных
    coefficient    numeric(2,1)   NOT NULL DEFAULT 0.1            -- BR-6.5: изначальный коэффициент
        CHECK (coefficient >= 0.1 AND coefficient <= 0.5),        -- BR-6.4
    CONSTRAINT courier_dismissed_ck CHECK (status <> 'уволен' OR dismissal_date IS NOT NULL), -- BR-6.3
    CONSTRAINT courier_hire_dates_ck CHECK (dismissal_date IS NULL OR dismissal_date >= hire_date)
);

-- ----------------------------------------------------------------------------
-- product_category — справочник категорий блюд (BR-5.7)
-- ----------------------------------------------------------------------------
CREATE TABLE product_category (
    product_category_id   uuid         PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_category_name varchar(100) NOT NULL
);

-- ----------------------------------------------------------------------------
-- product — блюда (BR-5)
-- ----------------------------------------------------------------------------
CREATE TABLE product (
    product_id          uuid           PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    product_name        varchar(100)   NOT NULL,                  -- BR-5.2
    product_category_id uuid           NOT NULL,
    price               numeric(10,2)  NOT NULL CHECK (price >= 0), -- BR-5.3
    restaurant_id       uuid           NOT NULL,
    photo_url           text,                                     -- BR-5.6: необязательна
    rating              numeric(3,2)   CHECK (rating >= 0 AND rating <= 5), -- BR-5.4; NULL без отзывов (BR-9.6)
    status              product_status NOT NULL,                  -- BR-5.5
    description         text           NOT NULL,                  -- BR-5.2
    CONSTRAINT product_restaurant_fk FOREIGN KEY (restaurant_id)       REFERENCES restaurant (restaurant_id),
    CONSTRAINT product_category_fk   FOREIGN KEY (product_category_id) REFERENCES product_category (product_category_id)
);

-- ----------------------------------------------------------------------------
-- "order" — заказы (BR-7)
-- Имя в кавычках: order — зарезервированное слово PostgreSQL (BR-13.1).
-- commission и total_amount — вычисляемые (BR-1.4, BR-7.10).
-- ----------------------------------------------------------------------------
CREATE TABLE "order" (
    order_id           uuid           PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    courier_id         uuid           NOT NULL,                   -- BR-7.5
    client_id          uuid           NOT NULL,                   -- BR-7.2
    address_id         uuid           NOT NULL,                   -- BR-7.4
    restaurant_id      uuid           NOT NULL,                   -- BR-7.2
    order_timestamp    timestamp      NOT NULL,                   -- BR-7.1
    delivery_timestamp timestamp,                                 -- BR-7.12
    order_amount       numeric(12,2)  NOT NULL CHECK (order_amount > 0),
    commission         numeric(12,2)
        GENERATED ALWAYS AS (round(order_amount * 0.10, 2)) STORED,          -- BR-1.4: 10 %
    total_amount       numeric(12,2)
        GENERATED ALWAYS AS (order_amount + round(order_amount * 0.10, 2)) STORED, -- BR-7.10
    status             order_status   NOT NULL,                   -- BR-7.7
    pay_status         order_pay_status NOT NULL DEFAULT 'ожидает', -- BR-7.9, BR-8.7
    description        text,
    CONSTRAINT order_courier_fk    FOREIGN KEY (courier_id)    REFERENCES courier (courier_id),
    CONSTRAINT order_client_fk     FOREIGN KEY (client_id)     REFERENCES client (client_id),
    CONSTRAINT order_address_fk    FOREIGN KEY (address_id)    REFERENCES address (address_id),
    -- BR-7.4: адрес доставки обязан быть адресом этого клиента
    CONSTRAINT order_client_address_fk FOREIGN KEY (client_id, address_id)
        REFERENCES client_address (client_id, address_id),
    CONSTRAINT order_restaurant_fk FOREIGN KEY (restaurant_id) REFERENCES restaurant (restaurant_id),
    CONSTRAINT order_delivery_ck   CHECK (delivery_timestamp IS NULL OR delivery_timestamp >= order_timestamp), -- BR-7.13
    CONSTRAINT order_delivered_ck  CHECK (status <> 'доставлен' OR delivery_timestamp IS NOT NULL),            -- BR-7.12
    CONSTRAINT order_min_total_ck  CHECK (total_amount >= 1000)   -- BR-7.11, BR-1.8
);

-- ----------------------------------------------------------------------------
-- order_structure — позиции заказа (BR-7.14–7.16)
-- ----------------------------------------------------------------------------
CREATE TABLE order_structure (
    order_id   uuid         NOT NULL,
    product_id uuid         NOT NULL,
    quantity   numeric(8,3) NOT NULL CHECK (quantity > 0),         -- BR-7.15
    CONSTRAINT order_structure_pkey       PRIMARY KEY (order_id, product_id), -- BR-7.16
    CONSTRAINT order_structure_order_fk   FOREIGN KEY (order_id)   REFERENCES "order" (order_id),
    CONSTRAINT order_structure_product_fk FOREIGN KEY (product_id) REFERENCES product (product_id)
);

-- ----------------------------------------------------------------------------
-- payment — попытки оплаты заказа (BR-8)
-- Тип оплаты хранится у попытки, а не у заказа (BR-8.6).
-- ----------------------------------------------------------------------------
CREATE TABLE payment (
    payment_id        uuid           PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    order_id          uuid           NOT NULL,
    payment_type      payment_type   NOT NULL,                    -- BR-8.6
    amount            numeric(12,2)  NOT NULL CHECK (amount > 0), -- BR-8.4
    transaction_ref   varchar(100)   NOT NULL UNIQUE,             -- BR-8.3, BR-8.5: внешний идентификатор
    payment_timestamp timestamp      NOT NULL,                    -- BR-8.2
    status            payment_status NOT NULL,                    -- BR-8.2
    CONSTRAINT payment_order_fk FOREIGN KEY (order_id) REFERENCES "order" (order_id)
);

-- BR-8.1: у заказа не более одной успешной попытки
CREATE UNIQUE INDEX payment_one_success_uidx ON payment (order_id) WHERE status = 'успех';

-- ----------------------------------------------------------------------------
-- courier_pay — ежемесячные выплаты курьерам (BR-10)
-- ----------------------------------------------------------------------------
CREATE TABLE courier_pay (
    year             integer       NOT NULL,
    month            integer       NOT NULL CHECK (month BETWEEN 1 AND 12), -- BR-10.2
    courier_id       uuid          NOT NULL,
    amount           numeric(12,2) NOT NULL CHECK (amount >= 0),  -- BR-10.4
    coefficient_used numeric(2,1)  NOT NULL
        CHECK (coefficient_used >= 0.1 AND coefficient_used <= 0.5), -- BR-10.2
    CONSTRAINT courier_pay_pkey       PRIMARY KEY (year, month, courier_id), -- BR-10.3
    CONSTRAINT courier_pay_courier_fk FOREIGN KEY (courier_id) REFERENCES courier (courier_id)
);

-- ----------------------------------------------------------------------------
-- review — отзывы (BR-9)
-- Полиморфная ссылка (entity_type + entity_id): один FK на три разные таблицы
-- невозможен, обоснование выбора — в db/constraints.md (ловушка 4).
-- ----------------------------------------------------------------------------
CREATE TABLE review (
    review_id        uuid               PRIMARY KEY DEFAULT exts.uuid_generate_v4(),
    client_id        uuid               NOT NULL,
    review_timestamp timestamp          NOT NULL,                 -- BR-9.3
    entity_id        uuid               NOT NULL,                 -- полиморфная ссылка (BR-9.1)
    entity_type      review_entity_type NOT NULL,                 -- BR-9.1
    order_id         uuid               NOT NULL,                 -- BR-9.2
    description      text               NOT NULL,                 -- BR-9.3
    photo_url        text,                                        -- BR-9.3: необязательна
    rating           numeric(2,1)       NOT NULL CHECK (rating >= 1 AND rating <= 5), -- BR-9.4
    CONSTRAINT review_client_fk FOREIGN KEY (client_id) REFERENCES client (client_id),
    CONSTRAINT review_order_fk  FOREIGN KEY (order_id)  REFERENCES "order" (order_id),
    CONSTRAINT review_entity_uk UNIQUE (order_id, entity_type, entity_id) -- BR-9.5
);
