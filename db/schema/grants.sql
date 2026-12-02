-- ============================================================================
-- grants.sql — пользователь inspector и выдача прав (FOOD-109).
-- Применяется после восстановления схемы; может выполняться повторно.
-- ============================================================================

-- Пользователь-аудитор (пароль — NetoSQL2025)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'inspector') THEN
        CREATE ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    ELSE
        ALTER ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    END IF;
END
$$;

-- Полный доступ к схеме проекта
GRANT ALL PRIVILEGES ON SCHEMA ustimenko_food TO inspector;
GRANT ALL PRIVILEGES ON ALL TABLES     IN SCHEMA ustimenko_food TO inspector;  -- таблицы и представление
GRANT ALL PRIVILEGES ON ALL FUNCTIONS  IN SCHEMA ustimenko_food TO inspector;  -- функции
GRANT ALL PRIVILEGES ON ALL PROCEDURES IN SCHEMA ustimenko_food TO inspector;  -- процедуры

-- Схема расширений: нужна для exts.uuid_generate_v4() (BR-13.3)
GRANT USAGE ON SCHEMA exts TO inspector;

-- Системные схемы: по умолчанию доступны всем, фиксируем явно
GRANT USAGE ON SCHEMA information_schema TO inspector;
GRANT USAGE ON SCHEMA pg_catalog TO inspector;

-- Рабочий search_path аудитора по умолчанию
ALTER ROLE inspector SET search_path TO ustimenko_food, exts;
