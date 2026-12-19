-- =====================================================================
-- CampusFix | Milestone 4 | queries.sql
-- Sxem: app   |   Cəmi 15 sorğu: 4 JOIN, 4 aqreqat, 4 alt sorğu, 3 CTE/pəncərə
-- Hər sorğunun məqsədi -- şərhi ilə yazılıb. Yalnız oxuma (SELECT) əməliyyatlarıdır.
-- =====================================================================
SET search_path TO app, public;
SET timezone TO 'Asia/Baku';

-- =====================================================================
-- 1. JOIN SORĞULARI
-- =====================================================================

-- Q1 (INNER JOIN): Hələ həll olunmamış müraciətlər və məsul şöbə (prioritet və son tarixə görə).
SELECT p.ticket_no, p.priority, p.status, d.dept_name, p.assignee,
       to_char(p.due_date, 'DD.MM.YYYY HH24:MI') AS due_date
FROM problems p
INNER JOIN departments d ON d.dept_name = p.assigned_dept
WHERE p.status NOT IN ('Həll edildi', 'Bağlandı')
ORDER BY p.priority_rank, p.due_date
LIMIT 10;

-- Q2 (LEFT JOIN): Hər şöbənin ümumi və açıq müraciət sayı (müraciəti olmayan şöbə də 0 ilə görünür).
SELECT d.dept_name,
       COUNT(p.problem_id) AS total_tickets,
       COUNT(p.problem_id) FILTER (WHERE p.status NOT IN ('Həll edildi','Bağlandı')) AS open_tickets
FROM departments d
LEFT JOIN problems p ON p.assigned_dept = d.dept_name
GROUP BY d.dept_name
ORDER BY open_tickets DESC, d.dept_name;

-- Q3 (4 cədvəlli JOIN): Bir müraciətin tam həyat dövrü - kim, hansı statusu nə vaxt dəyişib.
-- (CF-2611-0001 sizin bazanızda yoxdursa, mövcud istənilən ticket_no yazın.)
SELECT p.ticket_no, d.dept_name, h.status,
       to_char(h.changed_at, 'DD.MM.YYYY HH24:MI') AS changed_at,
       COALESCE(u.email, 'sistem (müraciət yaradılıb)') AS changed_by
FROM problems p
JOIN departments d ON d.dept_name = p.assigned_dept
JOIN status_history h ON h.problem_id = p.problem_id
LEFT JOIN users u ON u.user_id = h.changed_by
WHERE p.ticket_no = 'CF-2611-0001'
ORDER BY h.changed_at;

-- Q4 (ANTI-JOIN, LEFT JOIN ... IS NULL): Heç bir status dəyişdirməmiş admin hesabları (fəaliyyətsiz adminlər).
SELECT u.email, u.role, u.dept_name
FROM users u
LEFT JOIN status_history h ON h.changed_by = u.user_id
WHERE u.role IN ('admin','dept_admin') AND h.history_id IS NULL
ORDER BY u.email;

-- =====================================================================
-- 2. AQREQAT SORĞULARI (GROUP BY + HAVING)
-- =====================================================================

-- Q5: Şöbə üzrə müraciət sayı, orta həll müddəti (saat), orta qiymət (yalnız ≥5 müraciəti olan şöbələr).
SELECT p.assigned_dept,
       COUNT(*) AS tickets,
       ROUND(AVG(EXTRACT(EPOCH FROM (p.resolved_at - p.created_at)) / 3600)::numeric, 1) AS avg_resolution_hours,
       ROUND(AVG(NULLIF(p.rating, 0)), 2) AS avg_rating
FROM problems p
GROUP BY p.assigned_dept
HAVING COUNT(*) >= 5
ORDER BY avg_resolution_hours;

-- Q6: Prioritet üzrə: say, ilk/son müraciət tarixi (MIN/MAX), cəmi şikayət sayı (SUM).
SELECT p.priority,
       COUNT(*) AS tickets,
       SUM(p.reports_count) AS total_reports,
       MIN(p.created_at)::date AS first_ticket,
       MAX(p.created_at)::date AS last_ticket
FROM problems p
GROUP BY p.priority, p.priority_rank
HAVING SUM(p.reports_count) > 20
ORDER BY p.priority_rank;

-- Q7: Korpuslar üzrə müraciət sayı və orta təkrar (reports_count); ən azı 5 müraciəti olan korpuslar.
SELECT p.building,
       COUNT(*) AS tickets,
       ROUND(AVG(p.reports_count), 2) AS avg_reports,
       MAX(p.reports_count) AS max_reports
FROM problems p
GROUP BY p.building
HAVING COUNT(*) >= 5
ORDER BY tickets DESC;

-- Q8: Məsul işçilər üzrə yük və keyfiyyət: tapşırılan iş sayı, bağlananlar, orta qiymət.
SELECT p.assignee,
       COUNT(*) AS assigned_tickets,
       COUNT(*) FILTER (WHERE p.status = 'Bağlandı') AS closed_tickets,
       ROUND(AVG(NULLIF(p.rating, 0)), 2) AS avg_rating
FROM problems p
WHERE p.assignee IS NOT NULL
GROUP BY p.assignee
HAVING COUNT(*) >= 2
ORDER BY assigned_tickets DESC;

-- =====================================================================
-- 3. ALT SORĞULAR
-- =====================================================================

-- Q9 (skalyar alt sorğu, WHERE): Şikayət sayı orta göstəricidən yüksək olan müraciətlər.
SELECT ticket_no, building, room, reports_count, priority
FROM problems
WHERE reports_count > (SELECT AVG(reports_count) FROM problems)
ORDER BY reports_count DESC, ticket_no
LIMIT 8;

-- Q10 (IN alt sorğusu): 3-dən çox Kritik müraciəti olan binalardakı açıq Kritik müraciətlər.
SELECT ticket_no, building, floor, room, status
FROM problems
WHERE priority = 'Kritik'
  AND status NOT IN ('Həll edildi', 'Bağlandı')
  AND building IN (SELECT building FROM problems
                   WHERE priority = 'Kritik'
                   GROUP BY building HAVING COUNT(*) > 3)
ORDER BY building, ticket_no;

-- Q11 (EXISTS): Heç olmasa bir təhlükəli (hazard) müraciəti olan şöbələr.
SELECT d.dept_name
FROM departments d
WHERE EXISTS (SELECT 1 FROM problems p
              WHERE p.assigned_dept = d.dept_name AND p.hazard)
ORDER BY d.dept_name;

-- Q12 (FROM daxilində alt sorğu): Müraciət sayı korpusların orta göstəricisindən çox olan korpuslar.
SELECT x.building, x.cnt
FROM (SELECT building, COUNT(*) AS cnt FROM problems GROUP BY building) x
WHERE x.cnt > (SELECT AVG(c) FROM (SELECT COUNT(*) AS c FROM problems GROUP BY building) y)
ORDER BY x.cnt DESC;

-- =====================================================================
-- 4. CTE və PƏNCƏRƏ FUNKSİYALARI
-- =====================================================================

-- Q13 (WITH + RANK): Şöbələrin həll nisbətinə görə reytinqi (bərabər nisbət = eyni sıra).
WITH dept_stats AS (
    SELECT assigned_dept,
           COUNT(*) AS total,
           COUNT(*) FILTER (WHERE status IN ('Həll edildi','Bağlandı')) AS solved
    FROM problems
    GROUP BY assigned_dept
)
SELECT assigned_dept, total, solved,
       ROUND(100.0 * solved / total, 1) AS solved_pct,
       RANK() OVER (ORDER BY 1.0 * solved / total DESC) AS rank
FROM dept_stats
ORDER BY rank, assigned_dept;

-- Q14 (ROW_NUMBER): Hər korpus üçün ən son 2 müraciət.
SELECT building, ticket_no, priority, status, created_at
FROM (
    SELECT p.building, p.ticket_no, p.priority, p.status, p.created_at,
           ROW_NUMBER() OVER (PARTITION BY p.building ORDER BY p.created_at DESC) AS rn
    FROM problems p
) q
WHERE rn <= 2
ORDER BY building, rn;

-- Q15 (CTE + LAG): Hər mərhələdə orta gözləmə müddəti (saat) - ən yavaş mərhələ = "darboğaz".
WITH step AS (
    SELECT h.status,
           h.changed_at - LAG(h.changed_at) OVER (PARTITION BY h.problem_id ORDER BY h.changed_at) AS spent_in_prev
    FROM status_history h
)
SELECT status AS stage_reached,
       COUNT(spent_in_prev) AS samples,
       ROUND(AVG(EXTRACT(EPOCH FROM spent_in_prev) / 3600)::numeric, 1) AS avg_hours_in_previous_stage
FROM step
WHERE spent_in_prev IS NOT NULL
GROUP BY status
ORDER BY avg_hours_in_previous_stage DESC;

-- =====================================================================
-- 5. EXPLAIN ANALYZE (adi sorğu planı). İndeksin əvvəl/sonra müqayisəsi:
--    programmability_security.sql, 6-cı bölmə.
-- =====================================================================
EXPLAIN ANALYZE
SELECT p.ticket_no, p.priority, d.dept_name
FROM problems p JOIN departments d ON d.dept_name = p.assigned_dept
WHERE p.priority = 'Kritik';
