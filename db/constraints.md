# Обоснование ограничений

Схема: `ustimenko_food`. Все ссылки — на бизнес-правила в `docs/company-rules.md`.
Ограничения `CHECK`, `UNIQUE`, `FK` приведены с обоснованием; `NOT NULL` — только бизнес-обязательные; отдельно перечислены осознанные `NULL`.

---

## Enum-типы

| Тип | Значения | BR |
|---|---|---|
| `restaurant_status` | `активен`, `неактивен` | BR-4.3 |
| `product_status` | `доступно`, `нет_в_наличии`, `архив` | BR-5.5 |
| `courier_status` | `свободен`, `занят`, `на_доставке`, `уволен` | BR-6.2 |
| `order_status` | `создан`, `готовится`, `в_доставке`, `доставлен`, `отменён` | BR-7.7 |
| `order_pay_status` | `ожидает`, `оплачен`, `ошибка` | BR-7.9 |
| `payment_status` | `успех`, `ошибка`, `в_обработке` | BR-8.2 |
| `payment_type` | `карта`, `наличные`, `безнал` | BR-8.2 |
| `review_entity_type` | `блюдо`, `ресторан`, `заказ` | BR-9.1 |

---

## Ловушки

### Ловушка 1: `payment` — неполная сущность

**Какие атрибуты добавлены в `payment` (BR-8.2):** `payment_type`, `amount`, `transaction_ref` (внешний идентификатор транзакции), `payment_timestamp`, `status`. Идентификатор назван `transaction_ref`, а не `transaction_id`, чтобы под правило «все `*_id` — uuid» (BR-11.1) не попадал varchar-столбец.

**Где хранится тип оплаты — `payment` или `order` (BR-8.6):** в `payment`. У заказа может быть несколько попыток с разными типами (карта не прошла — оплатили наличными), поэтому тип относится к попытке. В `order.pay_status` хранится только агрегированный статус (BR-8.7).

### Ловушка 2: `order.address_id` — принадлежность клиенту (BR-7.4)

**Как обеспечено, что адрес доставки принадлежит клиенту:** составным внешним ключом на уровне БД (BR-11.4 — это требование к схеме):

```sql
CONSTRAINT order_client_address_fk FOREIGN KEY (client_id, address_id)
    REFERENCES client_address (client_id, address_id)
```

Так заказ можно оформить только на пару (клиент, адрес), которая есть в `client_address`. Обычный FK `order.address_id → address` дополнительно оставлен по ERD. Вариант «только на уровне приложения» отвергнут: правило можно и нужно проверять средствами БД.

### Ловушка 3: `order_structure` — один ресторан в заказе (BR-7.3)

**Как обеспечено:** триггер `order_structure_same_restaurant` (`BEFORE INSERT OR UPDATE` на `order_structure`) сравнивает `product.restaurant_id` со `restaurant_id` заказа и поднимает ошибку при расхождении.

**Почему не составной FK:** вариант `os(order_id, restaurant_id) → "order"` + `os(product_id, restaurant_id) → product` потребовал бы хранить `restaurant_id` в позиции заказа. Этот атрибут зависит от части ключа (`order_id`) — нарушение 2НФ/3НФ. Триггер сохраняет нормальную форму и проверяет правило в БД, а не в приложении.

### Ловушка 4: `review` — полиморфизм (BR-9.1, BR-9.2)

**Как реализована валидность `review.entity_id`:** выбран полиморфизм `entity_type` + `entity_id` **без FK** на цель.

Почему нет FK: один FK не может условно указывать в три разные таблицы. Альтернативы — три nullable-FK или нормализация в отдельные таблицы (`review_product` / `review_restaurant` / `review_order`) — отвергнуты как избыточное усложнение схемы при трёх типах сущностей.

Что гарантируется в БД: связность с заказом и клиентом (`review.order_id → "order"`, `review.client_id → client`, BR-9.2), уникальность отзыва на объект в рамках заказа — `UNIQUE (order_id, entity_type, entity_id)` (BR-9.5). Семантическая проверка «отзыв на то, что действительно заказано» (BR-9.2) — ответственность приложения.

---

## CHECK-ограничения

| Таблица | Столбец | Условие | BR | Обоснование |
|---|---|---|---|---|
| client | password | `~ '^[0-9a-f]{32}$'` | BR-2.3 | Пароль хранится как MD5-хэш — 32 hex-символа |
| restaurant | rating | `BETWEEN 0 AND 5` | BR-4.2 | Диапазон рейтинга ресторана |
| restaurant | work_end | `work_end > work_start` | BR-4.4 | Закрытие позже открытия |
| courier | status, dismissal_date | `status <> 'уволен' OR dismissal_date IS NOT NULL` | BR-6.3 | Уволенный обязан иметь дату увольнения |
| courier | hire_date, dismissal_date | `dismissal_date IS NULL OR dismissal_date >= hire_date` | BR-6.1, BR-6.3 | Нельзя уволить раньше найма |
| courier | coefficient | `BETWEEN 0.1 AND 0.5` | BR-6.4 | Границы коэффициента курьера |
| product | price | `>= 0` | BR-5.3 | Цена неотрицательна |
| product | rating | `BETWEEN 0 AND 5` | BR-5.4 | Диапазон рейтинга блюда |
| order | order_amount | `> 0` | BR-1.8, BR-7.11 | Сумма заказа положительна (итог не менее 1000 ₽) |
| order | delivery_timestamp, order_timestamp | `delivery_timestamp IS NULL OR delivery_timestamp >= order_timestamp` | BR-7.13 | Окончание доставки не раньше создания |
| order | status, delivery_timestamp | `status <> 'доставлен' OR delivery_timestamp IS NOT NULL` | BR-7.12 | При статусе «доставлен» время окончания заполнено |
| order | total_amount | `>= 1000` | BR-7.11, BR-1.8 | Минимальная сумма заказа |
| order_structure | quantity | `> 0` | BR-7.15 | Количество положительное |
| payment | amount | `> 0` | BR-8.4 | Сумма попытки равна положительной сумме заказа |
| courier_pay | month | `BETWEEN 1 AND 12` | BR-10.2 | Выплаты ежемесячные — месяц в календарных границах |
| courier_pay | amount | `>= 0` | BR-10.4 | Сумма зарплаты неотрицательна |
| courier_pay | coefficient_used | `BETWEEN 0.1 AND 0.5` | BR-10.2 | Применённый коэффициент из допустимых значений |
| review | rating | `BETWEEN 1 AND 5` | BR-9.4 | Диапазон рейтинга отзыва |

---

## UNIQUE-ограничения

| Таблица | Столбцы | BR | Обоснование |
|---|---|---|---|
| client | `login` | BR-2.2 | Логин уникален |
| client | `phone_number` | BR-2.2 | Телефон уникален |
| restaurant | `address_id` | BR-3.3 | Два ресторана не могут делить один адрес; у ресторана ровно один адрес |
| payment | `transaction_ref` | BR-8.3 | Внешний идентификатор транзакции уникален |
| payment | `(order_id) WHERE status = 'успех'` — частичный уникальный индекс | BR-8.1 | Не более одной успешной попытки на заказ |
| review | `(order_id, entity_type, entity_id)` | BR-9.5 | Не более одного отзыва на объект в рамках заказа |

Отдельно: составные первичные ключи реализуют запреты на дубликаты из BR-2.5 (`client_address (client_id, address_id)`), BR-7.16 (`order_structure (order_id, product_id)`) и BR-10.3 (`courier_pay (year, month, courier_id)`).

---

## FK-ограничения

| Таблица | Столбцы | → Таблица | BR | Обоснование |
|---|---|---|---|---|
| client_address | client_id | client | BR-2.4 | Адрес принадлежит существующему клиенту |
| client_address | address_id | address | BR-2.4 | У клиента — существующий адрес |
| restaurant | address_id | address | BR-3.3, BR-4.1 | У ресторана ровно один существующий адрес |
| product | restaurant_id | restaurant | BR-5.1 | Блюдо принадлежит существующему ресторану |
| product | product_category_id | product_category | BR-5.1 | Блюдо принадлежит существующей категории |
| order | client_id | client | BR-7.2 | Заказ оформляет существующий клиент |
| order | courier_id | courier | BR-7.5 | Доставку выполняет существующий курьер |
| order | address_id | address | BR-7.4 | Адрес доставки существует |
| order | (client_id, address_id) | client_address | BR-7.4 | Адрес доставки — адрес этого клиента (см. ловушку 2) |
| order | restaurant_id | restaurant | BR-7.2 | Заказ привязан к существующему ресторану |
| order_structure | order_id | order | BR-7.14 | Позиция принадлежит существующему заказу |
| order_structure | product_id | product | BR-7.14 | Позиция ссылается на существующее блюдо |
| payment | order_id | order | BR-8.1 | Попытки оплаты относятся к существующему заказу |
| courier_pay | courier_id | courier | BR-10.1, BR-10.2 | Выплата принадлежит существующему курьеру |
| review | client_id | client | BR-9.1 | Отзыв оставляет существующий клиент |
| review | order_id | order | BR-9.2 | Отзыв связан с существующим заказом |

---

## NOT NULL (только бизнес-обязательные)

| Таблица | Столбец | BR | Обоснование |
|---|---|---|---|
| client | login, password, phone_number | BR-2.1 | Регистрация по логину, паролю и телефону |
| restaurant | restaurant_name, description, company_details | BR-4.1 | Сущность обязана иметь эти атрибуты |
| restaurant | status | BR-4.3 | Статус ресторана определён всегда |
| courier | fio, phone_number, hire_date | BR-6.1 | Обязательные атрибуты курьера |
| courier | status | BR-6.2 | Статус определён всегда |
| product | product_name, description, status | BR-5.2 | Обязательные атрибуты блюда, кроме фото и рейтинга |
| order | order_timestamp | BR-7.1 | У заказа есть дата/время создания |
| order | pay_status | BR-7.8 | Агрегированный статус оплаты определён всегда |
| payment | payment_type, amount, transaction_ref, payment_timestamp, status | BR-8.2 | Полный состав попытки оплаты |
| courier_pay | amount, coefficient_used | BR-10.2 | Выплата и применённый коэффициент |
| review | description, rating | BR-9.3 | У отзыва есть текст и рейтинг |

Остальные `NOT NULL` очевидны из структуры (ключи, связи) и не дублируются.

---

## NULL (осознанно разрешено)

| Таблица | Столбец | BR | Почему NULL |
|---|---|---|---|
| address | apartment_office | BR-3.2, BR-11.3 | Квартира/офис может отсутствовать (частные дома, отдельные входы) |
| restaurant | rating | BR-9.7 | Рейтинг = NULL, пока нет отзывов |
| product | rating | BR-9.7 | Рейтинг = NULL, пока нет отзывов |
| product | photo_url | BR-5.6, BR-11.3 | Фотография необязательна |
| courier | dismissal_date | BR-6.3, BR-11.3 | У работающего курьера даты увольнения нет |
| order | delivery_timestamp | BR-7.12, BR-11.3 | Заполняется при получении статуса «доставлен» |
| order | description | — | Необязательный комментарий к заказу (BR его не регламентирует) |
| review | photo_url | BR-9.3, BR-11.3 | Фотография необязательна |

---

## DEFAULT и GENERATED

| Таблица | Столбец | Что | Обоснование |
|---|---|---|---|
| все таблицы | `*_id` (PK) | `DEFAULT exts.uuid_generate_v4()` | BR-11.1: все ID — uuid, генерируются на сервере |
| courier | coefficient | `DEFAULT 0.1` | BR-6.5: изначальный коэффициент нового курьера |
| order | pay_status | `DEFAULT 'ожидает'` | BR-8.7: у нового заказа успешных попыток ещё нет |
| order | commission | `GENERATED ALWAYS AS (round(order_amount * 0.10, 2)) STORED` | BR-1.4: комиссия — фиксированные 10 %; вычисляется сервером |
| order | total_amount | `GENERATED ALWAYS AS (order_amount + round(order_amount * 0.10, 2)) STORED` | BR-7.10: итог = сумма + комиссия |

`commission` и `total_amount` выбраны вычисляемыми (`GENERATED`), а не обычными столбцами с `CHECK`: так расхождение значений физически невозможно. Вариант «обычные поля + CHECK на равенство» требовал бы дублировать вычисление в каждом INSERT.

---

## Нормализация (3НФ)

Все таблицы — в 3НФ: неключевые атрибуты зависят от полного первичного ключа, транзитивных зависимостей нет.

Особые случаи:

- `order.commission`, `order.total_amount` — вычисляемые (`GENERATED`): детерминированно выводятся из `order_amount`, не являются независимо хранимыми данными.
- `product.rating`, `restaurant.rating` — агрегаты по `review`, поддерживаются триггером `rating_change` (BR-9.6). Это осознанная денормализация для скорости чтения; источник истины — `review`.
- `review.entity_type` + `entity_id` — полиморфизм, обоснование в ловушке 4.
- Все блюда заказа из одного ресторана обеспечиваются триггером (ловушка 3), без денормализации `restaurant_id` в позиции заказа.
- Тип оплаты хранится на попытке, а не на заказе (ловушка 1).

## Дополнительно: триггеры

| Триггер | Таблица | События | Назначение | BR |
|---|---|---|---|---|
| `review_rating_change` | review | INSERT / UPDATE / DELETE | Пересчёт рейтинга блюда/ресторана; при отсутствии отзывов — NULL | BR-9.6, BR-9.7 |
| `order_structure_same_restaurant` | order_structure | INSERT / UPDATE | Блюдо позиции — только из ресторана заказа | BR-7.3 |

## Поведение insert_test_data при повторных вызовах

Повторные вызовы `insert_test_data(value)` **добавляют** новые строки и не выполняют очистку (уникальность логинов, телефонов и внешних идентификаторов платежей обеспечивается повторной генерацией значения при коллизии). Для очистки данных предназначена отдельная процедура `erase_test_data()` (FOOD-103).
