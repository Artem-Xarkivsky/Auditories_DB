--1.Индекс для облегчения поиска свободной аудитории в конкретный день и временной слот
--Поможет при составлении расписания, использует тип btree(потому что даты и время можно сравнивать, сортировать и т.д.)
CREATE INDEX idx_bookings_date_slot_room
    ON bookings (booking_date, time_slot_id, classroom_id);

--2.Связь между курсом и их подтвержденными бронями
--Использует тип btree(потому что он предпочтителен для связи с использованием внешних ключей)
CREATE INDEX idx_bookings_course_status
    ON bookings (course_id)
    WHERE status = 'confirmed';

--3. Индекс для упорядочивания брони конкретного пользователя
--Тип btree - для сортировки от новых данных к старым
CREATE INDEX idx_bookings_user_date_slot
    ON bookings (user_id, booking_date DESC, time_slot_id DESC);

-- 4. Индекс для облегчения подбора аудитории по её вместимости и работоспособности
--Тип btree - т.к. размер можно сравнивать сортировать и т.д.
CREATE INDEX idx_classrooms_building_capacity
    ON classrooms (building_id, capacity)
    WHERE status = 'active';