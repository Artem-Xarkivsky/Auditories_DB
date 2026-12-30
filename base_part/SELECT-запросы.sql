--1. Запрос обращается к таблице Бронирования(т.н. Расписание) и выводит таблицу занятых аудиторий в определенный день
--Вывод в формате: дата, номер слота, время(начало-конец), название корпуса, кабинет, кем занят,
--название предмета(если NULL - то это мероприятие), кол-во пришедших, вместимость, статус записи
SELECT
    b.booking_date,
    ts.slot_number,
    ts.start_time,
    ts.end_time,
    bl.name AS building_name,
    c.room_number,
    u.full_name AS booked_by,
    cr.title AS course_title,
    b.attendees_count,
    c.capacity,
    b.status
FROM bookings b
JOIN classrooms c ON c.classroom_id = b.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
JOIN time_slots ts ON ts.time_slot_id = b.time_slot_id
JOIN users u ON u.user_id = b.user_id
LEFT JOIN courses cr ON cr.course_id = b.course_id
WHERE b.booking_date = DATE '2026-12-14'
ORDER BY ts.slot_number, bl.code, c.room_number;

--2. Запрос выводит свободные аудитории на определенную дату, временной слот и вместимости аудитории
SELECT
    c.classroom_id,
    bl.name AS building_name,
    c.room_number,
    c.floor,
    ct.name AS room_type,
    c.capacity
FROM classrooms c
JOIN buildings bl ON bl.building_id = c.building_id
JOIN classroom_types ct ON ct.classroom_type_id = c.classroom_type_id
WHERE c.status = 'active'
  AND c.capacity >= 30
  AND NOT EXISTS (
      SELECT 1
      FROM bookings b
      WHERE b.classroom_id = c.classroom_id
        AND b.booking_date = DATE '2026-12-14'
        AND b.time_slot_id = 18
        AND b.status IN ('confirmed', 'requested')
  )
ORDER BY c.capacity ASC, bl.name, c.room_number;

--3. Выводит брони тех аудиторий где кол-во пришедших больше вместимости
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
WHERE b.attendees_count > c.capacity
ORDER BY overflow_people DESC, b.booking_date;

--4. Выводит статистику по каждому корпусу: сколько аудиторий, их вместимость, сколько на ремонте,
--их занятость и высчитывает процент заполненности
SELECT
    bl.building_id,
    bl.name AS building_name,
    COUNT(DISTINCT c.classroom_id) AS total_rooms,
    COUNT(DISTINCT CASE WHEN c.status = 'maintenance' THEN c.classroom_id END) AS rooms_in_maintenance,
    COUNT(b.booking_id) AS active_bookings,
    ROUND(AVG(b.attendees_count::NUMERIC / NULLIF(c.capacity, 0) * 100), 1) AS avg_fill_pct
FROM buildings bl
LEFT JOIN classrooms c ON c.building_id = bl.building_id
LEFT JOIN bookings b
    ON b.classroom_id = c.classroom_id
   AND b.status IN ('confirmed', 'requested')
GROUP BY bl.building_id, bl.name
HAVING COUNT(DISTINCT c.classroom_id) > 0
ORDER BY active_bookings DESC, avg_fill_pct DESC NULLS LAST;

--5. Выводит 10 самых используемых аудиторий и их процент по кол-ву броней во всем универе
WITH room_stats AS (
    SELECT
        c.classroom_id,
        bl.name AS building_name,
        c.room_number,
        COUNT(b.booking_id) AS confirmed_count,
        SUM(b.attendees_count) AS total_attendees
    FROM classrooms c
    JOIN buildings bl ON bl.building_id = c.building_id
    JOIN bookings b ON b.classroom_id = c.classroom_id
    WHERE b.status = 'confirmed'
    GROUP BY c.classroom_id, bl.name, c.room_number
)
SELECT
    RANK() OVER (ORDER BY confirmed_count DESC, total_attendees DESC) AS popularity_rank,
    building_name,
    room_number,
    confirmed_count,
    total_attendees,
    ROUND(confirmed_count * 100.0 / SUM(confirmed_count) OVER (), 2) AS share_pct
FROM room_stats
ORDER BY popularity_rank, building_name, room_number
LIMIT 10;

--6. Выводит аудитории с разными версиями и насколько изменилась вместимость по сравнению с прошлой версией, и дату действия версий
SELECT
    c.room_number,
    bl.name AS building_name,
    h.version_num,
    h.valid_from,
    h.valid_to,
    h.capacity AS current_version_capacity,
    LAG(h.capacity) OVER w AS prev_version_capacity,
    h.capacity - LAG(h.capacity) OVER w AS capacity_delta
FROM classroom_capacity_history h
JOIN classrooms c ON c.classroom_id = h.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
WINDOW w AS (PARTITION BY h.classroom_id ORDER BY h.version_num)
ORDER BY c.classroom_id, h.version_num;

--7. Выводит версию аудитории на конкретную дату
SELECT
    c.classroom_id,
    bl.name AS building_name,
    c.room_number,
    h.capacity AS capacity_on_date,
    h.valid_from,
    CASE
        WHEN h.valid_to IS NULL THEN 'По настоящее время'
        ELSE h.valid_to::TEXT
    END AS valid_to_label,
    h.version_num
FROM classrooms c
JOIN buildings bl ON bl.building_id = c.building_id
JOIN classroom_capacity_history h ON h.classroom_id = c.classroom_id
WHERE DATE '2025-10-01' >= h.valid_from
  AND (h.valid_to IS NULL OR DATE '2025-10-01' <= h.valid_to)
ORDER BY bl.name, c.room_number;

--8. Выводит аудитории где неисправно оборудование либо открыты заявки на ремонт с заявителем
SELECT DISTINCT
    bl.name AS building_name,
    c.room_number,
    c.status AS room_status,
    et.name AS equipment_name,
    ce.condition AS equipment_condition,
    mr.request_id,
    mr.severity,
    mr.status AS request_status,
    u.full_name AS reported_by
FROM classrooms c
JOIN buildings bl ON bl.building_id = c.building_id
LEFT JOIN classroom_equipment ce
    ON ce.classroom_id = c.classroom_id
   AND ce.condition = 'faulty'
LEFT JOIN maintenance_requests mr
    ON mr.classroom_id = c.classroom_id
   AND mr.status IN ('open', 'in_progress')
LEFT JOIN equipment_types et
    ON (mr.equipment_type_id IS NOT NULL AND et.equipment_type_id = mr.equipment_type_id)
    OR (mr.equipment_type_id IS NULL AND et.equipment_type_id = ce.equipment_type_id)
LEFT JOIN users u ON u.user_id = mr.reported_by_user_id
WHERE ce.classroom_id IS NOT NULL
   OR mr.request_id IS NOT NULL
ORDER BY mr.severity DESC NULLS LAST, bl.name, c.room_number;

--9. Выводит открытые заявки на ремонт с крит.статусом, которые ещё не обработаны, и кол-во дней с момента открытия
SELECT
    mr.request_id,
    bl.name AS building_name,
    c.room_number,
    CASE
        WHEN et.name IS NULL THEN ('Общее состояние помещения')
        ELSE et.name::TEXT
    END AS target_object,
    u.full_name AS reported_by,
    ur.name AS reporter_role,
    mr.created_at,
    (DATE '2026-12-29' - mr.created_at::DATE) AS days_open
FROM maintenance_requests mr
JOIN classrooms c ON c.classroom_id = mr.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
JOIN users u ON u.user_id = mr.reported_by_user_id
JOIN user_roles ur ON ur.role_id = u.role_id
LEFT JOIN equipment_types et ON et.equipment_type_id = mr.equipment_type_id
WHERE mr.status = 'open'
  AND mr.severity = 'critical'
ORDER BY days_open DESC, mr.created_at ASC;

--10. Выводит нагрузку по кол-во студентов с указанием кафедры и института
SELECT
    i.short_name AS institute_code,
    d.name AS department_name,
    COUNT(b.booking_id) AS confirmed_bookings,
    SUM(b.attendees_count) AS total_attendees,
    SUM(COUNT(b.booking_id)) OVER (PARTITION BY i.institute_id) AS institute_total_bookings
FROM institutes_faculties i
JOIN departments d ON d.institute_id = i.institute_id
LEFT JOIN courses cr ON cr.department_id = d.department_id
LEFT JOIN bookings b
    ON b.course_id = cr.course_id
   AND b.status = 'confirmed'
GROUP BY i.institute_id, i.short_name, d.department_id, d.name
HAVING COUNT(b.booking_id) > 0
ORDER BY institute_total_bookings DESC, confirmed_bookings DESC;

--11. Выводит аудитории, размер которых превышает средний размер по корпусу
SELECT
    bl.name AS building_name,
    c.room_number,
    c.capacity,
    (
        SELECT ROUND(AVG(c2.capacity), 1)
        FROM classrooms c2
        WHERE c2.building_id = c.building_id
    ) AS building_avg_capacity
FROM classrooms c
JOIN buildings bl ON bl.building_id = c.building_id
WHERE c.capacity > (
    SELECT AVG(c2.capacity)
    FROM classrooms c2
    WHERE c2.building_id = c.building_id
)
ORDER BY bl.name, c.capacity DESC;

--12. Выводит сотрудников, которые подавали заявки на ремонт но не бронировали аудитории, можно выделить обслуживающий персонал
SELECT
    u.user_id,
    u.full_name,
    ur.name AS role_name,
    u.email,
    COUNT(mr.request_id) AS requests_count
FROM users u
JOIN user_roles ur ON ur.role_id = u.role_id
JOIN maintenance_requests mr ON mr.reported_by_user_id = u.user_id
WHERE NOT EXISTS (
    SELECT 1
    FROM bookings b
    WHERE b.user_id = u.user_id
)
GROUP BY u.user_id, u.full_name, ur.name, u.email
ORDER BY requests_count DESC, u.full_name;

--13. Выводит последнюю бронь по каждому пользователю, кто хотя бы раз её делал
WITH ranked_bookings AS (
    SELECT
        u.user_id,
        u.full_name,
        b.booking_id,
        b.booking_date,
        ts.start_time,
        c.room_number,
        b.status,
        ROW_NUMBER() OVER (
            PARTITION BY u.user_id
            ORDER BY b.booking_date DESC, ts.slot_number DESC, b.booking_id DESC
        ) AS rn
    FROM users u
    JOIN bookings b ON b.user_id = u.user_id
    JOIN time_slots ts ON ts.time_slot_id = b.time_slot_id
    JOIN classrooms c ON c.classroom_id = b.classroom_id
)
SELECT
    user_id,
    full_name,
    booking_id,
    booking_date,
    start_time,
    room_number,
    status
FROM ranked_bookings
WHERE rn = 1
ORDER BY booking_date DESC, full_name;


--14. Выводит оснащённость аудиторий: где занесено, кол-во портативного/стационарного и общую сумму всех
SELECT
    bl.name AS building_name,
    c.room_number,
    SUM(CASE WHEN et.is_portable THEN ce.quantity ELSE 0 END) AS portable_units,
    SUM(CASE WHEN NOT et.is_portable THEN ce.quantity ELSE 0 END) AS stationary_units,
    SUM(ce.quantity) AS total_units,
    COUNT(DISTINCT et.category) AS categories_count
FROM classroom_equipment ce
JOIN classrooms c ON c.classroom_id = ce.classroom_id
JOIN buildings bl ON bl.building_id = c.building_id
JOIN equipment_types et ON et.equipment_type_id = ce.equipment_type_id
GROUP BY bl.name, c.room_number
ORDER BY total_units DESC, bl.name, c.room_number;

--15. Показывает динамику бронирований в день за определенные даты(здесь за месяц декабря)
WITH daily_stats AS (
    SELECT
        b.booking_date,
        COUNT(*) AS bookings_per_day,
        SUM(b.attendees_count) AS attendees_per_day
    FROM bookings b
    WHERE b.status = 'confirmed'
      AND b.booking_date BETWEEN DATE '2026-12-01' AND DATE '2026-12-31'
    GROUP BY b.booking_date
)
SELECT
    booking_date,
    bookings_per_day,
    attendees_per_day,
    SUM(bookings_per_day) OVER (ORDER BY booking_date) AS cumulative_bookings,
    SUM(attendees_per_day) OVER (ORDER BY booking_date) AS cumulative_attendees,
    ROUND(AVG(attendees_per_day) OVER (
        ORDER BY booking_date
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ), 1) AS moving_avg_3d_attendees
FROM daily_stats
ORDER BY booking_date;