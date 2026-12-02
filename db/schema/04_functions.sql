-- ============================================================================
-- Файл 04. Функции.
-- ============================================================================

SET search_path TO ustimenko_food, exts;

-- ----------------------------------------------------------------------------
-- rating_change() — пересчёт агрегированного рейтинга при любом изменении
-- отзывов (INSERT / UPDATE / DELETE в review): BR-9.6, BR-9.7, FOOD-105.
-- Для entity_type = 'заказ' агрегата нет — рейтинг заказа не пересчитывается.
-- ----------------------------------------------------------------------------
CREATE FUNCTION rating_change() RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    -- Новая цель отзыва (INSERT/UPDATE)
    IF TG_OP <> 'DELETE' THEN
        IF NEW.entity_type = 'блюдо' THEN
            UPDATE product
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'блюдо'
                               AND r.entity_id = NEW.entity_id)
             WHERE product_id = NEW.entity_id;
        ELSIF NEW.entity_type = 'ресторан' THEN
            UPDATE restaurant
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'ресторан'
                               AND r.entity_id = NEW.entity_id)
             WHERE restaurant_id = NEW.entity_id;
        END IF;
    END IF;

    -- Старая цель отзыва (UPDATE/DELETE): на случай смены entity_id / entity_type
    IF TG_OP <> 'INSERT' THEN
        IF OLD.entity_type = 'блюдо' THEN
            UPDATE product
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'блюдо'
                               AND r.entity_id = OLD.entity_id)
             WHERE product_id = OLD.entity_id;
        ELSIF OLD.entity_type = 'ресторан' THEN
            UPDATE restaurant
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'ресторан'
                               AND r.entity_id = OLD.entity_id)
             WHERE restaurant_id = OLD.entity_id;
        END IF;
    END IF;

    -- Отзывов на сущность нет -> подзапрос вернёт NULL -> rating = NULL (BR-9.7)
    RETURN NULL;  -- AFTER-триггер: результат не используется
END;
$$;

-- ----------------------------------------------------------------------------
-- order_structure_restaurant_check() — все блюда заказа должны быть из
-- ресторана этого заказа (BR-7.3).
-- Реализовано триггером: составной FK потребовал бы хранить restaurant_id
-- в order_structure, что нарушает нормальную форму (см. db/constraints.md).
-- ----------------------------------------------------------------------------
CREATE FUNCTION order_structure_restaurant_check() RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_restaurant   uuid;
    v_product_restaurant uuid;
BEGIN
    SELECT o.restaurant_id INTO v_order_restaurant
      FROM "order" o
     WHERE o.order_id = NEW.order_id;

    SELECT p.restaurant_id INTO v_product_restaurant
      FROM product p
     WHERE p.product_id = NEW.product_id;

    -- Если одной из сущностей нет, ошибку выдаст FK — не перекрываем её
    IF v_order_restaurant IS NOT NULL
       AND v_product_restaurant IS NOT NULL
       AND v_order_restaurant <> v_product_restaurant THEN
        RAISE EXCEPTION
            'Блюдо % не принадлежит ресторану заказа % (BR-7.3)',
            NEW.product_id, NEW.order_id
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;
