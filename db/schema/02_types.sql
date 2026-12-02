-- ============================================================================
-- Файл 02. Enum-типы (BR-11.5: только CREATE TYPE ... AS ENUM).
-- ============================================================================

SET search_path TO ustimenko_food, exts;

CREATE TYPE restaurant_status AS ENUM ('активен', 'неактивен');              -- BR-4.3
CREATE TYPE product_status    AS ENUM ('доступно', 'нет_в_наличии', 'архив'); -- BR-5.5
CREATE TYPE courier_status    AS ENUM ('свободен', 'занят', 'на_доставке', 'уволен'); -- BR-6.2
CREATE TYPE order_status      AS ENUM ('создан', 'готовится', 'в_доставке', 'доставлен', 'отменён'); -- BR-7.7
CREATE TYPE order_pay_status  AS ENUM ('ожидает', 'оплачен', 'ошибка');       -- BR-7.9
CREATE TYPE payment_status    AS ENUM ('успех', 'ошибка', 'в_обработке');     -- BR-8.2
CREATE TYPE payment_type      AS ENUM ('карта', 'наличные', 'безнал');        -- BR-8.2
CREATE TYPE review_entity_type AS ENUM ('блюдо', 'ресторан', 'заказ');        -- BR-9.1
