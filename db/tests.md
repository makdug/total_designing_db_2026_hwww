# Протокол для самопроверки

## Окружение

| Параметр | Значение |
|---|---|
| PostgreSQL version | `PostgreSQL 17.12` (требование: 15+) |
| Дата проверки | 03.12.2026 |
| Схема | `ustimenko_food` |
| Роль-аудитор | `inspector` (пароль `NetoSQL2025`) |
| База | восстановлена из `db/foodexpress_ustimenko.backup` на подготовленную БД с `exts`/`uuid-ossp` |

Все проверки выполнялись под `inspector` (подключение `psql -U inspector`; роль имеет рабочий `search_path`: `ustimenko_food, exts`).

**Дополнительно:** процедура `add_product` вызывается со значениями, предварительно полученными через переменные psql — это рабочая альтернатива подзапросам в аргументах `CALL`.

---

## A. Подготовка

### A.1. Восстановление бэкапа

Ожидается: без ошибок.
Факт: `pg_restore --exit-on-error db/foodexpress_ustimenko.backup` — восстановление прошло без ошибок (архив schema-only, без ACL).
Вердикт: OK

### A.2. Роль-аудитор

```sql
SELECT current_user;
```

Ожидается: `inspector`.
Факт: `inspector`.
Вердикт: OK

---

## B. FOOD-101: Структура схемы

### B.1. Схема существует
Факт: `ustimenko_food`.
Вердикт: OK

### B.2. Схема `exts` с `uuid-ossp`
Факт: `uuid-ossp`, схема `exts`.
Вердикт: OK

### B.3. Все таблицы
Факт: 12 базовых таблиц (`address`, `client`, `client_address`, `courier`, `courier_pay`, `order`, `order_structure`, `payment`, `product`, `product_category`, `restaurant`, `review`) + представление `how_much_money` (информационно 13 записей в `information_schema.tables`).
Вердикт: OK

### B.4. Все PK — `uuid`
Факт: запрос «`*_id` не типа uuid» вернул 0 строк.
Вердикт: OK

### B.5. Enum-типы
Факт: 8 типов — `restaurant_status`, `product_status`, `courier_status`, `order_status`, `order_pay_status`, `payment_status`, `payment_type`, `review_entity_type` (значения соответствуют `constraints.md`).
Вердикт: OK

### B.6. FK-ограничения
Факт: 16 FK.
Вердикт: OK

### B.7. Пароль — MD5
Факт: (проверено на данных после C.2) длина 32, hex-строка.
Вердикт: OK

---

## C. FOOD-102: `insert_test_data(value)`

### C.1. `CALL erase_test_data();` на чистой схеме
Факт: выполнилось без ошибок.
Вердикт: OK

### C.2. `CALL insert_test_data(10);`
Факт: выполнилось без ошибок.
Вердикт: OK

### C.3. Распределение строк (BR-11.7)
Факт: `client` 10, `courier` 10, `product_category` 10, `restaurant` 10, `address` 50, `product` 50, `order` 50, `review` 50, `payment` 50.
Вердикт: OK

### C.4. Адреса ресторанов vs клиентов
Факт: ресторанных адресов 10, всего адресов 50 (40 клиентских).
Вердикт: OK

### C.5. Нет пустых строк
Факт: 0.
Вердикт: OK

### C.6. Нет NULL там, где запрещено
Факт: 0.
Вердикт: OK

### C.7. Минимум один активный курьер
Факт: 6 (из 10).
Вердикт: OK

### C.8. `courier_pay` консистентен (BR-10.2)
Факт: расхождений `amount` с формулой `coefficient_used × SUM(commission)` — 0; заполнено 6 месяцев (2026-06 … 2026-11), по 10 записей на месяц.
Вердикт: OK

### C.9. Повторные вызовы
```sql
DO $$ BEGIN FOR i IN 1..10 LOOP CALL insert_test_data(10); END LOOP; END $$;
```
Факт: без ошибок и дублей; стало: `client` 110, `order` 550, `payment` 550, `review` 550, `courier_pay` 660, `order_structure` 1081, `client_address` 440.
Вердикт: OK

---

## D. Проверки бизнес-правил на сгенерированных данных

### D.1. Все FK валидны (нет orphans)
Факт: все 7 проверок — 0.
Вердикт: OK

### D.2–D.14 (и рейтинги обоих типов)
Факт: все проверки вернули 0:
- D.2 `total_amount < 1000` — 0
- D.3 комиссия ≠ 10% — 0
- D.4 `total_amount ≠ order_amount + commission` — 0
- D.5 `delivery_timestamp < order_timestamp` — 0
- D.6 адрес доставки не принадлежит клиенту — 0
- D.7 блюда из разных ресторанов в заказе — 0
- D.8 заказ с числом успешных оплат ≠ 1 — 0
- D.9 `payment.amount ≠ order.total_amount` — 0
- D.10 дубли `client_address` — 0
- D.11 дубли `order_structure` — 0
- D.12 `work_end <= work_start` — 0
- D.13 `dismissal_date < hire_date` — 0
- D.14 рейтинг блюда ≠ среднему по отзывам — 0
- D.14b рейтинг ресторана ≠ среднему по отзывам — 0

Вердикт: OK

---

## E. Функции и процедуры

### E.1. `add_product` — успешный вызов
Факт: продуктов было 550 → стало 551, запись создана с переданными атрибутами.
Вердикт: OK

### E.2. `add_product` — несуществующий ресторан
Факт: ошибка `Ресторан 00000000-… не существует (BR-5.1)`.
Вердикт: OK

### E.3. `rating_change` — вставка отзыва
Факт: рейтинг блюда до вставки `1.00`, после вставки отзыва с рейтингом `5` — `3.00` (пересчитан).
Вердикт: OK

### E.4. `rating_change` — удаление отзыва
Факт: после удаления — `1.00` (пересчитан по оставшимся отзывам).
Вердикт: OK

### E.5. `get_statistic()`
Факт: 110 строк (по одной на ресторан); колонки `restaurant_name`, `best_product_name`, `total_amount`, `avg_amount`, `best_user`; `best_user` = логин клиента, при наличии заказов не NULL.
Вердикт: OK

### E.6. `courier_salary()`
Факт: записей за текущий месяц стало 110 (по одной на курьера); коэффициенты работающих пересчитаны по BR-10.2, у уволенных не изменились; расхождения с формулой — 0.
Вердикт: OK

### E.7. `courier_salary()` — повторный вызов
Факт: количество записей — 110 (не изменилось), сумма — без изменений (98.69).
Вердикт: OK

---

## F. Представление `how_much_money`

### F.1. Колонки
Факт: `year_month` (text), `sum_no_commission`, `sum_with_commission`, `commission`, `prev_commission`, `commission_diff`, `courier_pay`, `net_profit` (numeric).
Вердикт: OK

### F.2. Месяцы покрыты
Факт: 2026-06 … 2026-12 — непрерывно, пропусков нет (рекурсивный CTE).
Вердикт: OK

### F.3. Месяцы без заказов
Факт: в текущем наборе пропусков нет; месяцы без заказов добавляются автоматически с нулями (`coalesce` + левое соединение к серии месяцев).
Вердикт: OK

### F.4. Корректность сумм
Факт: `commission = sum_with_commission − sum_no_commission` — 0 расхождений; `net_profit = commission − courier_pay` — 0; `commission_diff = commission − prev_commission` (у первого месяца `prev_commission` = NULL) — 0.
Вердикт: OK

---

## G. Права `inspector`

### G.1. Права на схему
Факт: `usage = true`, `create = true`.
Вердикт: OK

### G.2. Права на таблицы
Факт: `ALL`-набор прав (SELECT, INSERT, UPDATE, DELETE, TRIGGER, TRUNCATE, REFERENCES) по всем 13 объектам (12 таблиц + представление).
Вердикт: OK

### G.3. `information_schema` под `inspector`
Факт: 13 записей.
Вердикт: OK

### G.4. `pg_catalog` под `inspector`
Факт: 12 (представления в `pg_tables` не входят).
Вердикт: OK

### G.5. Все вызовы под `inspector`
Факт: `erase_test_data()`, `insert_test_data(10)`, `courier_salary()`, `get_statistic()`, `SELECT * FROM how_much_money` — без `permission denied`.
Вердикт: OK

---

## H. Оптимизация `get_statistic` (BR-11.8)

### H.1. Паттерн «избыточные подзапросы» (контроль)
Факт: два `SubPlan`, сканирующих `order` на каждого курьера; время ~10.3 мс (110 курьеров).
Вердикт: (это контрольный «плохой» пример)

### H.2. Паттерн «один JOIN» (контроль)
Факт: один `Hash Right Join`, один скан `order`; время ~0.14 мс — заметно быстрее.
Вердикт: (контрольный «хороший» пример)

### H.3. `get_statistic`
Факт: план без LATERAL, без подзапросов-коррелированных (`SubPlan` отсутствуют), без оконных функций; таблица `order` читается один раз (материализованный CTE далее переиспользуется); ~0.9 мс на 110 ресторанов.
Вердикт: OK

---

## I. Очистка и повторная генерация

### I.1. `erase_test_data` очищает всё
Факт: все 12 таблиц — 0.
Вердикт: OK

### I.2. Повторный `erase_test_data`
Факт: без ошибок.
Вердикт: OK

### I.3. После очистки `insert_test_data(10)` снова работает
Факт: `order` = 50.
Вердикт: OK

---

## Итог

Все проверки — OK. Схема восстанавливается из `db/foodexpress_ustimenko.backup`, `grants.sql` создаёт `inspector` с полными правами, весь функционал работает под этой ролью.
