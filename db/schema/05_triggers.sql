-- ============================================================================
-- Файл 05. Триггеры.
-- ============================================================================

SET search_path TO ustimenko_food, exts;

-- Пересчёт рейтинга блюда/ресторана при любом изменении отзывов (BR-9.6, BR-9.7)
CREATE TRIGGER review_rating_change
    AFTER INSERT OR UPDATE OR DELETE ON review
    FOR EACH ROW
    EXECUTE FUNCTION rating_change();

-- Все блюда заказа — из ресторана этого заказа (BR-7.3)
CREATE TRIGGER order_structure_same_restaurant
    BEFORE INSERT OR UPDATE ON order_structure
    FOR EACH ROW
    EXECUTE FUNCTION order_structure_restaurant_check();
