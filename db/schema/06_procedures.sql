-- ============================================================================
-- Файл 06. Процедуры.
-- ============================================================================

SET search_path TO ustimenko_food, exts;

-- ----------------------------------------------------------------------------
-- erase_test_data() — удаление всех тестовых данных (FOOD-103).
-- Порядок удаления — от зависимых таблиц к независимым (по FK).
-- Повторный вызов не падает, объекты схемы (типы, функции, триггеры,
-- представления) не затрагиваются.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE erase_test_data()
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM review;
    DELETE FROM payment;
    DELETE FROM order_structure;
    DELETE FROM "order";
    DELETE FROM courier_pay;
    DELETE FROM product;
    DELETE FROM client_address;
    DELETE FROM restaurant;
    DELETE FROM product_category;
    DELETE FROM address;
    DELETE FROM courier;
    DELETE FROM client;
END;
$$;

-- ----------------------------------------------------------------------------
-- insert_test_data(value) — генератор тестовых данных (FOOD-102).
--
-- Распределение строк (BR-11.7):
--   value × 1 : client, courier, product_category, restaurant
--   value × 5 : address, product, "order", review, payment
--     из них: value адресов — под рестораны (по одному на каждый),
--             4 × value адресов — под клиентов (client_address и order.address_id)
--
-- Процедура может вызываться многократно без очистки данных: каждый вызов
-- добавляет новые строки (уникальность логинов, телефонов и transaction_ref
-- обеспечивается проверкой с повторной генерацией).
-- ----------------------------------------------------------------------------
CREATE PROCEDURE insert_test_data(value int)
LANGUAGE plpgsql
AS $$
DECLARE
    v_n      int := value;
    i        int;
    j        int;
    k        int;
    v_id     uuid;
    v_text   text;
    v_login  text;
    v_phone  text;
    v_street text;
    v_house  text;
    v_apart  text;
    v_tx     text;
    v_photo  text;
    v_choice numeric;
    v_price  numeric(10,2);
    v_qty    numeric(8,3);
    v_amount numeric(12,2);
    v_total  numeric(12,2);
    v_start  time;
    v_end    time;
    v_hire   date;
    v_dism   date;
    v_rating int;
    v_working boolean;
    v_coeff  numeric(2,1);
    v_cnt    int;
    v_prev   int;
    v_comm   numeric(12,2);
    v_month  date;

    v_rstatus  restaurant_status;
    v_cstatus  courier_status;
    v_ostatus  order_status;
    v_pstatus  payment_status;
    v_payst    order_pay_status;
    v_ptype    payment_type;
    v_prstatus product_status;
    v_rtype    review_entity_type;
    v_entity   uuid;

    v_ots      timestamp;
    v_dts      timestamp;
    v_pay_ts   timestamp;

    v_client_ids  uuid[] := ARRAY[]::uuid[];
    v_addr_ids    uuid[] := ARRAY[]::uuid[];
    v_rest_ids    uuid[] := ARRAY[]::uuid[];
    v_courier_ids uuid[] := ARRAY[]::uuid[];
    v_prod_ids    uuid[] := ARRAY[]::uuid[];
    v_prod_prices numeric[] := ARRAY[]::numeric[];

    v_order_ids uuid[]      := ARRAY[]::uuid[];
    v_ots_list  timestamp[] := ARRAY[]::timestamp[];
    v_ocl_list  uuid[]      := ARRAY[]::uuid[];
    v_ors_list  uuid[]      := ARRAY[]::uuid[];

    v_picked int[];
    v_qtys   numeric[];
    v_p_idx  int;
    v_r_idx  int;
    v_c_idx  int;
    v_k_idx  int;
    v_addr   uuid;

    v_rs_arr  restaurant_status[];
    v_cs_arr  courier_status[];
    v_os_arr  order_status[];
    v_pms_arr payment_status[];
    v_pt_arr  payment_type[];
    v_ret_arr review_entity_type[];
    v_prs_arr product_status[];
BEGIN
    IF value IS NULL OR value < 1 THEN
        RETURN;
    END IF;

    v_rs_arr  := enum_range(NULL::restaurant_status);
    v_cs_arr  := enum_range(NULL::courier_status);
    v_os_arr  := enum_range(NULL::order_status);
    v_pms_arr := enum_range(NULL::payment_status);
    v_pt_arr  := enum_range(NULL::payment_type);
    v_ret_arr := enum_range(NULL::review_entity_type);
    v_prs_arr := enum_range(NULL::product_status);

    -- ========================================================================
    -- 1. Клиенты (BR-2.1–2.3)
    -- ========================================================================
    FOR i IN 1..v_n LOOP
        LOOP
            v_login := 'user_' || md5(exts.uuid_generate_v4()::text);
            EXIT WHEN NOT EXISTS (SELECT 1 FROM client c WHERE c.login = v_login);
        END LOOP;
        LOOP
            v_phone := '+7' || lpad((floor(random() * 10000000000))::bigint::text, 10, '0');
            EXIT WHEN NOT EXISTS (SELECT 1 FROM client c WHERE c.phone_number = v_phone);
        END LOOP;

        INSERT INTO client (login, password, phone_number)
        VALUES (v_login, md5(random()::text), v_phone)
        RETURNING client_id INTO v_id;

        v_client_ids := array_append(v_client_ids, v_id);
    END LOOP;

    -- ========================================================================
    -- 2. Адреса: первые v_n — под рестораны, далее 4 × v_n — под клиентов
    -- ========================================================================
    FOR i IN 1..(5 * v_n) LOOP
        v_text  := repeat(substr('абвгдеёжзийклмнопрстуфхцчшщэюя',
                                 1 + (floor(random() * 26))::int,
                                 1 + (floor(random() * 6))::int),
                          1 + (floor(random() * 2))::int);
        v_street := 'ул. ' || v_text;
        v_house  := (1 + (floor(random() * 120))::int)::text;

        IF i <= v_n THEN
            v_apart := NULL;                    -- адрес ресторана
        ELSIF random() < 0.5 THEN
            v_apart := NULL;                    -- BR-3.2: квартира/офис необязательны
        ELSE
            v_apart := (1 + (floor(random() * 300))::int)::text;
        END IF;

        INSERT INTO address (street, house_number, apartment_office)
        VALUES (v_street, v_house, v_apart)
        RETURNING address_id INTO v_id;

        v_addr_ids := array_append(v_addr_ids, v_id);
    END LOOP;

    -- ========================================================================
    -- 3. Связь клиентов и адресов: каждому клиенту по 4 адреса (BR-2.4, BR-2.5)
    -- ========================================================================
    FOR i IN 1..v_n LOOP
        FOR k IN 1..4 LOOP
            INSERT INTO client_address (client_id, address_id)
            VALUES (v_client_ids[i], v_addr_ids[v_n + 4 * (i - 1) + k]);
        END LOOP;
    END LOOP;

    -- ========================================================================
    -- 4. Рестораны: каждому — свой адрес (BR-3.3, BR-4)
    -- ========================================================================
    FOR i IN 1..v_n LOOP
        v_text := repeat(substr('абвгдеёжзийклмнопрстуфхцчшщэюя',
                                1 + (floor(random() * 26))::int,
                                1 + (floor(random() * 6))::int),
                         1 + (floor(random() * 2))::int);
        v_text := initcap(v_text);

        v_start := (make_interval(hours => 8 + (floor(random() * 4))::int))::time;
        v_end   := v_start + make_interval(hours => 8 + (floor(random() * 4))::int);

        v_rstatus := v_rs_arr[1 + (random() >= 0.8)::int];   -- обычно 'активен'

        INSERT INTO restaurant (restaurant_name, address_id, description,
                                work_start, work_end, company_details, status)
        VALUES ('Ресторан ' || v_text,
                v_addr_ids[i],
                'Описание: ' || v_text,
                v_start, v_end,
                'ИНН ' || lpad((floor(random() * 1000000000))::bigint::text, 10, '0')
                || ', ОГРН ' || lpad((floor(random() * 1000000000000))::bigint::text, 13, '0'),
                v_rstatus)
        RETURNING restaurant_id INTO v_id;

        v_rest_ids := array_append(v_rest_ids, v_id);
    END LOOP;

    -- ========================================================================
    -- 5. Курьеры (BR-6). Первый — всегда работающий (BR-6.6)
    -- ========================================================================
    FOR i IN 1..v_n LOOP
        v_text   := repeat(substr('абвгдеёжзийклмнопрстуфхцчшщэюя',
                                  1 + (floor(random() * 26))::int,
                                  1 + (floor(random() * 6))::int),
                           1 + (floor(random() * 2))::int);
        v_choice := random();

        IF i = 1 THEN
            v_cstatus := v_cs_arr[1];                          -- 'свободен'
            v_hire    := current_date - (floor(random() * 170))::int;
            v_dism    := NULL;
        ELSIF v_choice < 0.25 THEN
            v_cstatus := v_cs_arr[4];                          -- 'уволен' (BR-6.3)
            v_hire    := current_date - (floor(random() * 170))::int;
            v_dism    := LEAST(current_date,
                               v_hire + 1 + (floor(random() * GREATEST(current_date - v_hire, 1)))::int);
        ELSE
            v_cstatus := v_cs_arr[1 + (floor(random() * 3))::int];
            v_hire    := current_date - (floor(random() * 170))::int;
            v_dism    := NULL;
        END IF;

        v_phone := '+7' || lpad((floor(random() * 10000000000))::bigint::text, 10, '0');

        INSERT INTO courier (fio, phone_number, status, hire_date, dismissal_date)
        VALUES ('Курьер ' || v_text, v_phone, v_cstatus, v_hire, v_dism)
        RETURNING courier_id INTO v_id;

        v_courier_ids := array_append(v_courier_ids, v_id);
    END LOOP;

    -- ========================================================================
    -- 6. Категории блюд (BR-5.7)
    -- ========================================================================
    FOR i IN 1..v_n LOOP
        v_text := repeat(substr('абвгдеёжзийклмнопрстуфхцчшщэюя',
                                1 + (floor(random() * 26))::int,
                                1 + (floor(random() * 6))::int),
                         1 + (floor(random() * 2))::int);

        INSERT INTO product_category (product_category_name)
        VALUES ('Категория ' || v_text);
    END LOOP;

    -- ========================================================================
    -- 7. Блюда: по 5 на каждый ресторан (BR-5)
    -- ========================================================================
    FOR i IN 1..(5 * v_n) LOOP
        v_text  := repeat(substr('абвгдеёжзийклмнопрстуфхцчшщэюя',
                                 1 + (floor(random() * 26))::int,
                                 1 + (floor(random() * 6))::int),
                          1 + (floor(random() * 2))::int);
        v_price := round((150 + random() * 1350)::numeric, 2);
        v_r_idx := 1 + (i - 1) / 5;

        v_choice  := random();
        v_prstatus := v_prs_arr[CASE WHEN v_choice < 0.85 THEN 1
                                     WHEN v_choice < 0.90 THEN 2
                                     ELSE 3 END];           -- обычно 'доступно'

        IF random() < 0.5 THEN
            v_photo := NULL;                                -- BR-5.6: необязательна
        ELSE
            v_photo := 'https://cdn.foodexpress.ru/img/' || md5(exts.uuid_generate_v4()::text) || '.jpg';
        END IF;

        INSERT INTO product (product_name, product_category_id, price, restaurant_id,
                             photo_url, status, description)
        VALUES ('Блюдо ' || v_text,
                (SELECT product_category_id FROM product_category ORDER BY random() LIMIT 1),
                v_price,
                v_rest_ids[v_r_idx],
                v_photo,
                v_prstatus,
                'Описание: ' || v_text)
        RETURNING product_id INTO v_id;

        v_prod_ids    := array_append(v_prod_ids, v_id);
        v_prod_prices := array_append(v_prod_prices, v_price);
    END LOOP;

    -- ========================================================================
    -- 8. Заказы: позиции — только из ресторана заказа (BR-7.3);
    --    адрес — из адресов клиента (BR-7.4); оплата — по одной попытке на заказ
    -- ========================================================================
    FOR j IN 1..(5 * v_n) LOOP
        v_c_idx := 1 + (j - 1) % v_n;                       -- клиент заказа
        v_r_idx := 1 + (j - 1) % v_n;                       -- ресторан заказа
        v_k_idx := 1 + (floor(random() * v_n))::int;        -- курьер
        v_addr  := v_addr_ids[v_n + 4 * (v_c_idx - 1)
                              + 1 + (floor(random() * 4))::int];

        v_ots := localtimestamp - interval '6 months' * random();

        -- позиции заказа: 1–3 разных блюда выбранного ресторана
        v_picked := ARRAY[]::int[];
        v_qtys   := ARRAY[]::numeric[];
        v_amount := 0;

        FOR k IN 1..(1 + (floor(random() * 3))::int) LOOP
            v_p_idx := 5 * (v_r_idx - 1) + 1 + (floor(random() * 5))::int;
            WHILE v_p_idx = ANY(v_picked) LOOP
                v_p_idx := 5 * (v_r_idx - 1) + 1 + (floor(random() * 5))::int;
            END LOOP;
            v_picked := array_append(v_picked, v_p_idx);
            v_qty    := 1 + (floor(random() * 3))::int;
            v_qtys   := array_append(v_qtys, v_qty);
            v_amount := v_amount + v_prod_prices[v_p_idx] * v_qty;
        END LOOP;

        WHILE v_amount < 1000 LOOP                          -- BR-7.11: итог не менее 1000
            v_qtys[1] := v_qtys[1] + 1;
            v_amount  := v_amount + v_prod_prices[v_picked[1]];
        END LOOP;

        v_choice  := random();
        v_ostatus := v_os_arr[CASE WHEN v_choice < 0.10 THEN 1
                                   WHEN v_choice < 0.20 THEN 2
                                   WHEN v_choice < 0.35 THEN 3
                                   WHEN v_choice < 0.85 THEN 4
                                   ELSE 5 END];             -- чаще всего 'доставлен'

        IF v_ostatus = v_os_arr[4] THEN                     -- 'доставлен'
            v_dts := v_ots + make_interval(hours => 1 + (floor(random() * 6))::int,
                                           mins  => (floor(random() * 60))::int);
        ELSE
            v_dts := NULL;                                  -- BR-7.12
        END IF;

        v_choice  := random();
        v_pstatus := v_pms_arr[CASE WHEN v_choice < 0.75 THEN 1
                                    WHEN v_choice < 0.90 THEN 2
                                    ELSE 3 END];

        IF v_pstatus = v_pms_arr[1] THEN                    -- 'успех'
            v_payst := 'оплачен'::order_pay_status;
        ELSIF v_pstatus = v_pms_arr[2] THEN                 -- 'ошибка'
            v_payst := 'ошибка'::order_pay_status;
        ELSE
            v_payst := 'ожидает'::order_pay_status;         -- BR-8.7
        END IF;

        v_total := v_amount + round(v_amount * 0.10, 2);    -- равно total_amount заказа

        INSERT INTO "order" (courier_id, client_id, address_id, restaurant_id,
                             order_timestamp, delivery_timestamp, order_amount,
                             status, pay_status, description)
        VALUES (v_courier_ids[v_k_idx], v_client_ids[v_c_idx], v_addr, v_rest_ids[v_r_idx],
                v_ots, v_dts, v_amount, v_ostatus, v_payst, 'Заказ №' || j)
        RETURNING order_id INTO v_id;

        v_order_ids := array_append(v_order_ids, v_id);
        v_ots_list  := array_append(v_ots_list, v_ots);
        v_ocl_list  := array_append(v_ocl_list, v_client_ids[v_c_idx]);
        v_ors_list  := array_append(v_ors_list, v_rest_ids[v_r_idx]);

        FOR k IN 1..array_length(v_picked, 1) LOOP
            INSERT INTO order_structure (order_id, product_id, quantity)
            VALUES (v_id, v_prod_ids[v_picked[k]], v_qtys[k]);
        END LOOP;

        LOOP
            v_tx := 'TXN-' || md5(exts.uuid_generate_v4()::text);
            EXIT WHEN NOT EXISTS (SELECT 1 FROM payment p WHERE p.transaction_ref = v_tx);
        END LOOP;

        v_ptype  := v_pt_arr[1 + (floor(random() * 3))::int];
        v_pay_ts := LEAST(v_ots + make_interval(hours => 1 + (floor(random() * 24))::int),
                          localtimestamp);

        INSERT INTO payment (order_id, payment_type, amount, transaction_ref,
                             payment_timestamp, status)
        VALUES (v_id, v_ptype, v_total, v_tx, v_pay_ts, v_pstatus);
    END LOOP;

    -- ========================================================================
    -- 9. Отзывы (BR-9): по одному на заказ, тип — по кругу, объект — валидный
    --    тип отзывов чередуется: ресторан → заказ → блюдо
    -- ========================================================================
    FOR j IN 1..(5 * v_n) LOOP
        v_rtype := v_ret_arr[1 + j % 3];

        IF v_rtype = v_ret_arr[1] THEN                      -- 'блюдо'
            SELECT os.product_id INTO v_entity
              FROM order_structure os
             WHERE os.order_id = v_order_ids[j]
             ORDER BY random()
             LIMIT 1;
        ELSIF v_rtype = v_ret_arr[2] THEN                   -- 'ресторан'
            v_entity := v_ors_list[j];
        ELSE
            v_entity := v_order_ids[j];                     -- 'заказ'
        END IF;

        v_rating := 1 + (floor(random() * 5))::int;

        IF random() < 0.5 THEN
            v_photo := NULL;                                -- BR-9.3: необязательна
        ELSE
            v_photo := 'https://cdn.foodexpress.ru/review/' || md5(exts.uuid_generate_v4()::text) || '.jpg';
        END IF;

        v_text := repeat(substr('абвгдеёжзийклмнопрстуфхцчшщэюя',
                                1 + (floor(random() * 26))::int,
                                1 + (floor(random() * 6))::int),
                         1 + (floor(random() * 2))::int);

        INSERT INTO review (client_id, review_timestamp, entity_id, entity_type,
                            order_id, description, photo_url, rating)
        VALUES (v_ocl_list[j],
                LEAST(v_ots_list[j] + make_interval(hours => 2 + (floor(random() * 70))::int),
                      localtimestamp),
                v_entity, v_rtype, v_order_ids[j], 'Отзыв: ' || v_text, v_photo, v_rating);
    END LOOP;

    -- ========================================================================
    -- 10. Выплаты курьерам за 6 завершённых месяцев (BR-10.2) и коэффициент
    --     на текущий месяц. Коэффициент каждого месяца определён по количеству
    --     доставок предыдущего месяца; для первого месяца — изначальный 0.1.
    --     Уволенным новый коэффициент не назначается (BR-10.6).
    -- ========================================================================
    FOR i IN 1..v_n LOOP
        v_id := v_courier_ids[i];
        SELECT (c.status <> 'уволен') INTO v_working
          FROM courier c WHERE c.courier_id = v_id;

        v_prev  := NULL;
        v_coeff := 0.1;                                     -- BR-6.5

        FOR k IN 1..6 LOOP
            v_month := (date_trunc('month', current_date) - make_interval(months => 7 - k))::date;

            SELECT count(*)::int, coalesce(sum(o.commission), 0)
              INTO v_cnt, v_comm
              FROM "order" o
             WHERE o.courier_id = v_id
               AND o.status = 'доставлен'
               AND o.order_timestamp >= v_month
               AND o.order_timestamp < v_month + interval '1 month';

            IF k > 1 THEN
                v_coeff := CASE WHEN v_prev <= 150 THEN 0.1
                                WHEN v_prev <= 250 THEN 0.2
                                WHEN v_prev <= 500 THEN 0.3
                                ELSE 0.5 END;               -- BR-10.2
            END IF;

            INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
            VALUES (extract(year FROM v_month)::int,
                    extract(month FROM v_month)::int,
                    v_id,
                    round(v_comm * v_coeff, 2),
                    v_coeff);

            v_prev := v_cnt;
        END LOOP;

        IF v_working AND v_prev IS NOT NULL THEN
            UPDATE courier
               SET coefficient = CASE WHEN v_prev <= 150 THEN 0.1
                                      WHEN v_prev <= 250 THEN 0.2
                                      WHEN v_prev <= 500 THEN 0.3
                                      ELSE 0.5 END      -- коэффициент на текущий месяц
             WHERE courier_id = v_id;
        END IF;
    END LOOP;
END;
$$;

-- ----------------------------------------------------------------------------
-- add_product(...) — добавление блюда (FOOD-104).
-- Принимает все атрибуты product, кроме product_id (генерируется внутри).
-- При отсутствии ресторана/категории или нарушении CHECK — понятная ошибка.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE add_product(
    p_restaurant_id       uuid,
    p_product_category_id uuid,
    p_name                varchar(100),
    p_price               numeric(10,2),
    p_rating              numeric(3,2) DEFAULT NULL,
    p_status              product_status DEFAULT 'доступно',
    p_description         text DEFAULT NULL,
    p_photo_url           text DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_name IS NULL OR p_name = '' THEN
        RAISE EXCEPTION 'Название блюда обязательно (BR-5.2)';
    END IF;

    IF p_description IS NULL THEN
        RAISE EXCEPTION 'Описание блюда обязательно (BR-5.2)';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM restaurant r
                    WHERE r.restaurant_id = p_restaurant_id) THEN
        RAISE EXCEPTION 'Ресторан % не существует (BR-5.1)', p_restaurant_id;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM product_category pc
                    WHERE pc.product_category_id = p_product_category_id) THEN
        RAISE EXCEPTION 'Категория % не существует (BR-5.1)', p_product_category_id;
    END IF;

    IF p_price IS NULL OR p_price < 0 THEN
        RAISE EXCEPTION 'Цена не может быть отрицательной (BR-5.3): %', p_price;
    END IF;

    IF p_rating IS NOT NULL AND (p_rating < 0 OR p_rating > 5) THEN
        RAISE EXCEPTION 'Рейтинг блюда должен быть от 0 до 5 (BR-5.4): %', p_rating;
    END IF;

    IF p_status IS NULL THEN
        RAISE EXCEPTION 'Статус блюда обязателен (BR-5.5)';
    END IF;

    INSERT INTO product (product_name, product_category_id, price, restaurant_id,
                         photo_url, rating, status, description)
    VALUES (p_name, p_product_category_id, p_price, p_restaurant_id,
            p_photo_url, p_rating, p_status, p_description);
END;
$$;

-- ----------------------------------------------------------------------------
-- courier_salary() — расчёт зарплаты курьеров за текущий месяц (FOOD-107).
-- Для каждого курьера:
--   1) считается количество доставленных заказов за текущий месяц (BR-10.5);
--   2) зарплата = коэффициент, действующий в текущем месяце, × сумма комиссий
--      по доставленным заказам этого месяца (BR-10.2);
--   3) в courier_pay создаётся (или обновляется при повторном вызове) запись
--      за текущий месяц — ровно одна на курьера (BR-10.3);
--   4) работающим назначается новый коэффициент на следующий месяц
--      (BR-10.2); уволенным коэффициент не назначается (BR-10.6).
-- ----------------------------------------------------------------------------
CREATE PROCEDURE courier_salary()
LANGUAGE plpgsql
AS $$
DECLARE
    v_year      int := extract(year  FROM current_date)::int;
    v_month     int := extract(month FROM current_date)::int;
    v_rec       record;
    v_cnt       int;
    v_comm      numeric(12,2);
    v_applied   numeric(2,1);
    v_new_coeff numeric(2,1);
BEGIN
    FOR v_rec IN
        SELECT c.courier_id, c.status, c.coefficient
          FROM courier c
    LOOP
        SELECT count(*)::int, coalesce(sum(o.commission), 0)
          INTO v_cnt, v_comm
          FROM "order" o
         WHERE o.courier_id = v_rec.courier_id
           AND o.status = 'доставлен'
           AND extract(year  FROM o.order_timestamp) = v_year
           AND extract(month FROM o.order_timestamp) = v_month;

        -- коэффициент, действующий в текущем месяце: если выплата за этот
        -- месяц уже рассчитывалась, берём применённый в ней коэффициент
        -- (это делает повторный вызов идемпотентным)
        SELECT cp.coefficient_used INTO v_applied
          FROM courier_pay cp
         WHERE cp.year  = v_year
           AND cp.month = v_month
           AND cp.courier_id = v_rec.courier_id;

        IF v_applied IS NULL THEN
            v_applied := v_rec.coefficient;
        END IF;

        v_new_coeff := CASE WHEN v_cnt <= 150 THEN 0.1
                            WHEN v_cnt <= 250 THEN 0.2
                            WHEN v_cnt <= 500 THEN 0.3
                            ELSE 0.5 END;

        INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
        VALUES (v_year, v_month, v_rec.courier_id,
                round(v_comm * v_applied, 2),
                v_applied)
        ON CONFLICT (year, month, courier_id)
        DO UPDATE SET amount           = EXCLUDED.amount,
                      coefficient_used = EXCLUDED.coefficient_used;

        IF v_rec.status <> 'уволен' THEN
            UPDATE courier
               SET coefficient = v_new_coeff       -- действует со следующего месяца
             WHERE courier_id = v_rec.courier_id;
        END IF;
    END LOOP;
END;
$$;
