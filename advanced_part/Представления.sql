--1.Расписание занятости аудиторий
--Обычное представление, т.к. нам нужны актуальные данные и облегчить часто используемый запрос
CREATE OR REPLACE VIEW v_daily_schedule AS
SELECT
    b.booking_date,
    ts.slot_number,
    ts.start_time,
    ts.end_time,
    bl.name AS building_name,
    c.room_number,
    u.full_name AS booked_by,
    CASE
        WHEN cr.title IS NULL THEN 'Мероприятие'
        ELSE cr.title
    END AS event_or_course,
    b.attendees_count,
    c.capacity,
    b.status
FROM bookings b
JOIN classrooms c ON c.classroom_id = b.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
JOIN time_slots ts ON ts.time_slot_id = b.time_slot_id
JOIN users u ON u.user_id = b.user_id
LEFT JOIN courses cr ON cr.course_id = b.course_id;

--2.Выводит брони где кол-во людей превышает вместимость аудитории
--Обычное представление, т.к. нужна актуальность данных
CREATE OR REPLACE VIEW v_overflow_bookings AS
SELECT
    b.booking_id,
    b.booking_date,
    ts.start_time,
    bl.code AS building_code,
    c.room_number,
    u.full_name AS initiator,
    b.attendees_count,
    c.capacity,
    (b.attendees_count - c.capacity) AS overflow_people,
    b.status
FROM bookings b
JOIN classrooms c ON c.classroom_id = b.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
JOIN time_slots ts ON ts.time_slot_id = b.time_slot_id
JOIN users u ON u.user_id = b.user_id
WHERE b.attendees_count > c.capacity;

--3.Версии вместимости аудиторий и разница между текущей и предыдущей
--Обычное представление, т.к. нам нужны актуальные данные
CREATE OR REPLACE VIEW v_classroom_capacity_versions AS
SELECT
    h.classroom_id,
    bl.name AS building_name,
    c.room_number,
    h.version_num,
    h.valid_from,
    h.valid_to,
    h.capacity AS current_version_capacity,
    LAG(h.capacity) OVER w AS prev_version_capacity,
    h.capacity - LAG(h.capacity) OVER w AS capacity_delta
FROM classroom_capacity_history h
JOIN classrooms c ON c.classroom_id = h.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
WINDOW w AS (PARTITION BY h.classroom_id ORDER BY h.version_num);

--4.Открытые критические заявки на ремонт
--Обычное представление т.к. важная актуальность данных, а фильтрация по статусу и критичности не сильно сжирает производительность
CREATE OR REPLACE VIEW v_open_critical_maintenance AS
SELECT
    mr.request_id,
    bl.name AS building_name,
    c.room_number,
    CASE
        WHEN et.name IS NULL THEN 'Состояние аудитории'
        ELSE et.name::TEXT
    END AS target_object,
    u.full_name AS reported_by,
    ur.name AS reporter_role,
    mr.created_at,
    (CURRENT_DATE - mr.created_at::DATE) AS days_open
FROM maintenance_requests mr
JOIN classrooms c ON c.classroom_id = mr.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
JOIN users u ON u.user_id = mr.reported_by_user_id
JOIN user_roles ur ON ur.role_id = u.role_id
LEFT JOIN equipment_types et ON et.equipment_type_id = mr.equipment_type_id
WHERE mr.status = 'open'
  AND mr.severity = 'critical';