-- =====================================================================
-- CampusFix | Milestone 4 | programmability_security.sql
-- 3. VIEW   4. FUNCTION/PROCEDURE/TRIGGER   5. TRANSACTION   6. INDEX   7. ROLE/GRANT/REVOKE/RLS
-- Bonus: MATERIALIZED VIEW + Row-Level Security
-- İcra: superuser (postgres) ilə, Milestone 3 bazasında (sxem: app).
-- Qeyd: psql-də xətadan sonra skript davam edir; pgAdmin-də xəta olduqda icra dayanır -
--       bu halda tranzaksiya daxilindəki "ROLLBACK;" sətrini ayrıca seçib icra edin.
-- =====================================================================
SET search_path TO app, public;
SET timezone TO 'Asia/Baku';

-- =====================================================================
-- 3. VIEW-LAR
-- =====================================================================

-- 3.1 İctimai izləmə view-u (təhlükəsizlik): sender_name, description, assignee GİZLƏDİLİB.
CREATE OR REPLACE VIEW v_ticket_tracking WITH (security_barrier = true) AS
SELECT p.ticket_no, p.status, p.priority, p.category, p.created_at
FROM problems p;

-- 3.2 Analitik view: şöbə üzrə say, açıq/gecikən, həll %, orta həll müddəti, orta qiymət.
CREATE OR REPLACE VIEW v_dept_performance AS
SELECT d.dept_name,
       COUNT(p.problem_id)                                                          AS total_tickets,
       COUNT(p.problem_id) FILTER (WHERE p.status NOT IN ('Həll edildi','Bağlandı')) AS open_tickets,
       COUNT(p.problem_id) FILTER (WHERE p.status IN ('Həll edildi','Bağlandı'))     AS solved_tickets,
       COUNT(p.problem_id) FILTER (WHERE p.status NOT IN ('Həll edildi','Bağlandı')
                                     AND p.due_date < now())                        AS overdue_tickets,
       ROUND(100.0 * COUNT(p.problem_id) FILTER (WHERE p.status IN ('Həll edildi','Bağlandı'))
             / NULLIF(COUNT(p.problem_id), 0), 1)                                   AS solved_pct,
       ROUND(AVG(EXTRACT(EPOCH FROM (p.resolved_at - p.created_at)) / 3600)::numeric, 1) AS avg_resolution_hours,
       ROUND(AVG(NULLIF(p.rating, 0)), 2)                                           AS avg_rating
FROM departments d
LEFT JOIN problems p ON p.assigned_dept = d.dept_name
GROUP BY d.dept_name;

-- 3.3 [BONUS] MATERIALIZED VIEW: korpus üzrə problemli zonalar (ağır hesabat əvvəlcədən hesablanır).
DROP MATERIALIZED VIEW IF EXISTS mv_building_hotspots;
CREATE MATERIALIZED VIEW mv_building_hotspots AS
SELECT p.building,
       COUNT(*)                                                              AS tickets,
       COUNT(*) FILTER (WHERE p.status NOT IN ('Həll edildi','Bağlandı'))     AS open_tickets,
       COUNT(*) FILTER (WHERE p.priority = 'Kritik')                         AS critical_tickets,
       SUM(p.reports_count)                                                  AS total_reports
FROM problems p
GROUP BY p.building;
CREATE UNIQUE INDEX uq_mv_building_hotspots ON mv_building_hotspots (building);  -- CONCURRENTLY üçün

-- View-lar üzərindən SELECT
SELECT * FROM v_ticket_tracking ORDER BY created_at DESC LIMIT 5;
SELECT * FROM v_dept_performance ORDER BY solved_pct DESC, dept_name;
SELECT building, tickets FROM mv_building_hotspots ORDER BY building;

-- =====================================================================
-- 4. FUNKSİYA, PROSEDURLAR VƏ TRİGGERLƏR
-- =====================================================================

-- 4.0 Köməkçi: status mərhələsinin nömrəsi
CREATE OR REPLACE FUNCTION fn_status_rank(p_status TEXT) RETURNS INT
LANGUAGE sql IMMUTABLE AS $$
    SELECT array_position(ARRAY['Yeni müraciət','Qəbul edildi','Baxılır',
                                'Həll prosesi gedir','Həll edildi','Bağlandı'], p_status);
$$;

-- ---------------------------------------------------------------------
-- TRİGGERLƏR (hamısı SECURITY DEFINER: jurnal və tarixçə yazılışı rolun öz hüququndan asılı deyil)
-- ---------------------------------------------------------------------

-- 4.1 trg_problems_bi (BEFORE INSERT): mətni təmizləyir; təhlükə sözü -> Kritik + son tarix 1 gün;
--     priority_rank, assigned_dept və due_date təyin edir.
CREATE OR REPLACE FUNCTION fn_problems_bi() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = app, public AS $$
BEGIN
    NEW.description := btrim(regexp_replace(NEW.description, '\s+', ' ', 'g'));
    NEW.building    := btrim(NEW.building);
    NEW.room        := btrim(NEW.room);
    NEW.sender_name := NULLIF(btrim(NEW.sender_name), '');

    IF NEW.description ILIKE ANY (ARRAY['%qığılcım%','%tüstü%','%su damır%','%su sızır%',
                                        '%yanğın%','%qaz iyi%','%elektrik cərəyan%']) THEN
        NEW.hazard   := TRUE;
        NEW.priority := 'Kritik';
        NEW.due_date := NEW.created_at + INTERVAL '1 day';
    END IF;

    NEW.priority_rank := CASE NEW.priority WHEN 'Kritik' THEN 1 WHEN 'Yüksək' THEN 2
                                           WHEN 'Orta'   THEN 3 ELSE 4 END;
    IF NEW.assigned_dept IS NULL THEN NEW.assigned_dept := NEW.category; END IF;
    IF NEW.due_date IS NULL THEN
        NEW.due_date := NEW.created_at + CASE NEW.priority
            WHEN 'Kritik' THEN INTERVAL '1 day'  WHEN 'Yüksək' THEN INTERVAL '3 days'
            WHEN 'Orta'   THEN INTERVAL '7 days' ELSE INTERVAL '14 days' END;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_problems_bi ON problems;
CREATE TRIGGER trg_problems_bi BEFORE INSERT ON problems
    FOR EACH ROW EXECUTE FUNCTION fn_problems_bi();

-- 4.2 trg_problems_bu (BEFORE UPDATE): status axını qaydası, resolved_at/approval avtomatik, updated_at.
--     Yalnız ardıcıl keçid (+1) icazəlidir; yeganə geri qayıdış: "Həll edildi" -> "Həll prosesi gedir"
--     (admin həlli geri qaytarır). Bağlanmış müraciət dəyişdirilə bilməz.
CREATE OR REPLACE FUNCTION fn_problems_bu() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = app, public AS $$
BEGIN
    NEW.updated_at    := now();
    NEW.priority_rank := CASE NEW.priority WHEN 'Kritik' THEN 1 WHEN 'Yüksək' THEN 2
                                           WHEN 'Orta'   THEN 3 ELSE 4 END;
    IF NEW.status IS DISTINCT FROM OLD.status THEN
        IF OLD.status = 'Bağlandı' THEN
            RAISE EXCEPTION 'Bağlanmış müraciət (%) dəyişdirilə bilməz', OLD.ticket_no USING ERRCODE = 'P0001';
        END IF;
        IF NOT (fn_status_rank(NEW.status) = fn_status_rank(OLD.status) + 1
                OR (OLD.status = 'Həll edildi' AND NEW.status = 'Həll prosesi gedir')) THEN
            RAISE EXCEPTION 'Yanlış status keçidi (%): "%" -> "%". Mərhələlər ardıcıl keçilməlidir',
                OLD.ticket_no, OLD.status, NEW.status USING ERRCODE = 'P0001';
        END IF;

        IF NEW.status = 'Həll edildi' THEN
            NEW.resolved_at     := now();
            NEW.approval        := 'pending';
            NEW.approval_due_at := now() + INTERVAL '2 hours';
        ELSIF NEW.status = 'Bağlandı' THEN
            NEW.approval        := 'approved';
            NEW.approval_due_at := NULL;
        ELSIF OLD.status = 'Həll edildi' THEN           -- geri qaytarılıb
            NEW.approval        := 'returned';
            NEW.resolved_at     := NULL;
            NEW.approval_due_at := NULL;
        END IF;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_problems_bu ON problems;
CREATE TRIGGER trg_problems_bu BEFORE UPDATE ON problems
    FOR EACH ROW EXECUTE FUNCTION fn_problems_bu();

-- 4.3 trg_problems_history (AFTER INSERT / UPDATE OF status): status_history-yə sətir əlavə edir.
--     Statusu dəyişən admin sessiya dəyişəni app.user_id ilə ötürülür (sp_change_status təyin edir).
CREATE OR REPLACE FUNCTION fn_problems_history() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = app, public AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO status_history(problem_id, status, changed_at, changed_by)
        VALUES (NEW.problem_id, NEW.status, NEW.created_at, NULL);
    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
        INSERT INTO status_history(problem_id, status, changed_at, changed_by)
        VALUES (NEW.problem_id, NEW.status, now(), NULLIF(current_setting('app.user_id', TRUE), '')::INT);
    END IF;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_problems_history ON problems;
CREATE TRIGGER trg_problems_history AFTER INSERT OR UPDATE OF status ON problems
    FOR EACH ROW EXECUTE FUNCTION fn_problems_history();

-- 4.4 trg_problems_audit (AFTER INSERT/UPDATE/DELETE): audit_log-a köhnə və yeni dəyəri JSONB yazır.
CREATE OR REPLACE FUNCTION fn_problems_audit() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = app, public AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log(table_name, record_id, action, new_data, changed_by)
        VALUES (TG_TABLE_NAME, NEW.problem_id, 'INSERT', to_jsonb(NEW), session_user);
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_log(table_name, record_id, action, old_data, new_data, changed_by)
        VALUES (TG_TABLE_NAME, NEW.problem_id, 'UPDATE', to_jsonb(OLD), to_jsonb(NEW), session_user);
    ELSE
        INSERT INTO audit_log(table_name, record_id, action, old_data, changed_by)
        VALUES (TG_TABLE_NAME, OLD.problem_id, 'DELETE', to_jsonb(OLD), session_user);
    END IF;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_problems_audit ON problems;
CREATE TRIGGER trg_problems_audit AFTER INSERT OR UPDATE OR DELETE ON problems
    FOR EACH ROW EXECUTE FUNCTION fn_problems_audit();

-- ---------------------------------------------------------------------
-- FUNKSİYA / PROSEDURLAR
-- ---------------------------------------------------------------------

-- 4.5 fn_create_problem() (SECURITY DEFINER): CF-YYAA-XXXX nömrəsini serverdə yaradır (advisory lock ilə
--     eyni anda iki sorğu eyni nömrə almır) və repeat_count hesablayır (eyni bina+otaq+kateqoriya).
CREATE OR REPLACE FUNCTION fn_create_problem(
    p_building VARCHAR, p_floor INT, p_room VARCHAR, p_sender_name VARCHAR,
    p_description TEXT, p_category VARCHAR, p_priority VARCHAR DEFAULT 'Orta')
RETURNS VARCHAR
LANGUAGE plpgsql SECURITY DEFINER SET search_path = app, public AS $$
DECLARE
    v_prefix TEXT := 'CF-' || to_char(now(), 'YYMM') || '-';
    v_n INT; v_no VARCHAR; v_repeat INT;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM departments WHERE dept_name = p_category) THEN
        RAISE EXCEPTION 'Naməlum kateqoriya: %', p_category;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtext('campusfix_ticket_no'));
    SELECT COALESCE(MAX(substr(ticket_no, length(v_prefix) + 1)::INT), 0) + 1 INTO v_n
      FROM problems WHERE ticket_no LIKE v_prefix || '%';
    v_no := v_prefix || lpad(v_n::TEXT, 4, '0');

    SELECT COUNT(*) INTO v_repeat FROM problems
     WHERE building = btrim(p_building) AND room = btrim(p_room) AND category = p_category;

    INSERT INTO problems(ticket_no, building, floor, room, sender_name, description,
                         category, priority, repeat_count)
    VALUES (v_no, p_building, p_floor, p_room, p_sender_name, p_description,
            p_category, COALESCE(p_priority, 'Orta'), v_repeat);
    RETURN v_no;
END $$;

-- 4.6 sp_change_status() (SECURITY INVOKER - RLS qüvvədə qalır): bir və ya bir neçə ardıcıl keçidi icra edir,
--     admini tarixçəyə ötürür. Xəta olarsa trigger-in mesajı qaytarılır və bütün çağırış geri alınır.
CREATE OR REPLACE PROCEDURE sp_change_status(
    p_ticket_no VARCHAR, p_admin_email VARCHAR, VARIADIC p_path TEXT[])
LANGUAGE plpgsql AS $$
DECLARE v_uid INT; v_id INT; v_st TEXT; v_n INT := 0;
BEGIN
    SELECT user_id INTO v_uid FROM users WHERE email = p_admin_email;
    IF v_uid IS NULL THEN RAISE EXCEPTION 'İstifadəçi tapılmadı: %', p_admin_email; END IF;
    PERFORM set_config('app.user_id', v_uid::TEXT, TRUE);

    SELECT problem_id INTO v_id FROM problems WHERE ticket_no = p_ticket_no;   -- RLS yalnız öz şöbəsini göstərir
    IF v_id IS NULL THEN
        RAISE EXCEPTION 'Müraciət tapılmadı və ya icazə yoxdur: %', p_ticket_no;
    END IF;
    FOREACH v_st IN ARRAY p_path LOOP
        UPDATE problems SET status = v_st WHERE problem_id = v_id;
        v_n := v_n + 1;
    END LOOP;
    RAISE NOTICE '% -> % (% keçid uğurla icra olundu)', p_ticket_no, p_path[array_upper(p_path, 1)], v_n;
END $$;

-- 4.7 sp_auto_approve() (INOUT): p_hours saatdan çox təsdiq gözləyən "Həll edildi" müraciətləri avtomatik
--     bağlayır və sayını qaytarır (admin.html-dəki autoApproveSweep-in baza analoqu).
CREATE OR REPLACE PROCEDURE sp_auto_approve(INOUT p_hours INT DEFAULT 2, INOUT p_closed INT DEFAULT 0)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE problems
       SET status = 'Bağlandı', approval = 'approved', auto_approved = TRUE
     WHERE status = 'Həll edildi' AND approval = 'pending'
       AND resolved_at <= now() - make_interval(hours => p_hours);
    GET DIAGNOSTICS p_closed = ROW_COUNT;
END $$;

-- ---------------------------------------------------------------------
-- 4.8 DEMONSTRASİYA
-- ---------------------------------------------------------------------
-- (a) Yeni müraciət (nömrə serverdə yaranır)
SELECT fn_create_problem('A Korpus', 2, '202', 'Test İstifadəçi', 'Demo: printer çap etmir', 'İT Problemi', 'Orta') AS new_ticket;

-- (b) "qığılcım" sözü -> seçilən "Aşağı" prioriteti trigger "Kritik" edir və son tarix 1 gün olur
SELECT fn_create_problem('B Korpus', 1, '110', 'Test İstifadəçi', 'Rozetkadan qığılcım çıxır', 'Texniki Nasazlıq', 'Aşağı') AS hazard_ticket;
SELECT ticket_no, priority, status, hazard, due_date - created_at AS sla
FROM problems ORDER BY problem_id DESC LIMIT 2;

-- (c) Prosedur ilə iki ardıcıl keçid uğurlu olur; mərhələ atlamaq cəhdi (Baxılır -> Bağlandı) bloklanır
DO $$
DECLARE v_no VARCHAR;
BEGIN
    SELECT ticket_no INTO v_no FROM problems WHERE description = 'Demo: printer çap etmir';
    CALL sp_change_status(v_no, 'it@campusfix.com', 'Qəbul edildi', 'Baxılır');   -- 2 ardıcıl keçid: uğurlu
END $$;
DO $$
DECLARE v_no VARCHAR;
BEGIN
    SELECT ticket_no INTO v_no FROM problems WHERE description = 'Demo: printer çap etmir';
    CALL sp_change_status(v_no, 'it@campusfix.com', 'Bağlandı');                  -- mərhələ atlama: trigger BLOKLAYIR
END $$;

-- (d) Trigger-lərin avtomatik yazdığı tarixçə və audit (heç bir əl ilə INSERT edilməyib)
SELECT p.ticket_no, h.status, to_char(h.changed_at, 'DD.MM HH24:MI:SS') AS at,
       COALESCE(u.email, '-') AS changed_by
FROM status_history h JOIN problems p USING (problem_id) LEFT JOIN users u ON u.user_id = h.changed_by
WHERE p.description = 'Demo: printer çap etmir' ORDER BY h.history_id;

SELECT audit_id, record_id, action, changed_by,
       new_data->>'status' AS new_status, old_data->>'status' AS old_status
FROM audit_log ORDER BY audit_id DESC LIMIT 6;

-- (e) MATERIALIZED VIEW yeni müraciətlərdən sonra köhnəlir; REFRESH ilə yenilənir
SELECT building, tickets FROM mv_building_hotspots WHERE building = 'A Korpus';     -- köhnə
REFRESH MATERIALIZED VIEW CONCURRENTLY mv_building_hotspots;
SELECT building, tickets FROM mv_building_hotspots WHERE building = 'A Korpus';     -- yeni

-- (f) sp_auto_approve: gözləyən təsdiqləri bağlayır (nümayiş ROLLBACK ilə - məlumat dəyişmir)
SELECT COUNT(*) AS pending_before FROM problems WHERE approval = 'pending';
BEGIN;
    CALL sp_auto_approve(2, 0);
    SELECT COUNT(*) AS pending_inside_tx FROM problems WHERE approval = 'pending';
ROLLBACK;
SELECT COUNT(*) AS pending_after_rollback FROM problems WHERE approval = 'pending';

-- =====================================================================
-- 5. TRANZAKSİYA İDARƏETMƏSİ (ACID)
-- =====================================================================
-- Ssenari A (COMMIT + SAVEPOINT): kitabxana admini müraciəti həll edib təsdiqləyir. Ortada qəsdən
-- xətalı addım (Yeni -> Bağlandı) icra olunur; ROLLBACK TO SAVEPOINT yalnız onu geri alır, qalan işlər COMMIT olunur.
-- (CF-2611-0003 / CF-2611-0021 sizin bazanızda fərqlidirsə: biri "Həll prosesi gedir", digəri "Yeni müraciət" olan
--  Kitabxana müraciətləri ilə əvəz edin.)
SELECT ticket_no, status, rating FROM problems WHERE ticket_no IN ('CF-2611-0003','CF-2611-0021') ORDER BY ticket_no;   -- ƏVVƏL
BEGIN;
    CALL sp_change_status('CF-2611-0003', 'kitabxana@campusfix.com', 'Həll edildi');       -- addım 1 uğurlu
    SAVEPOINT sp_bad_step;
    CALL sp_change_status('CF-2611-0021', 'kitabxana@campusfix.com', 'Bağlandı');          -- addım 2 XƏTA (Yeni -> Bağlandı)
    ROLLBACK TO SAVEPOINT sp_bad_step;                                                     -- yalnız addım 2 geri alınır
    CALL sp_change_status('CF-2611-0003', 'kitabxana@campusfix.com', 'Bağlandı');          -- addım 3: təsdiq
    UPDATE problems SET rating = 5 WHERE ticket_no = 'CF-2611-0003';
COMMIT;
SELECT ticket_no, status, rating FROM problems WHERE ticket_no IN ('CF-2611-0003','CF-2611-0021') ORDER BY ticket_no;   -- SONRA

-- Ssenari B (atomiklik): 7 müraciət "Digər" şöbəsinə köçürülür; sonra mövcud olmayan şöbəyə köçürmə FK xətası
-- verir -> ROLLBACK. Trigger-lərin audit_log-a yazdığı sətirlər də geri qayıdır.
SELECT (SELECT COUNT(*) FROM problems WHERE assigned_dept = 'Digər') AS diger_before,
       (SELECT COUNT(*) FROM audit_log) AS audit_before;
BEGIN;
    UPDATE problems SET assigned_dept = 'Digər'
     WHERE problem_id IN (SELECT problem_id FROM problems WHERE assigned_dept = 'İT Problemi'
                          ORDER BY problem_id LIMIT 7);                                    -- addım 1
    SELECT (SELECT COUNT(*) FROM problems WHERE assigned_dept = 'Digər') AS diger_inside_tx,
           (SELECT COUNT(*) FROM audit_log) AS audit_inside_tx;
    UPDATE problems SET assigned_dept = 'Mövcud olmayan şöbə' WHERE ticket_no = 'CF-2611-0004';   -- addım 2: FK XƏTASI
ROLLBACK;
SELECT (SELECT COUNT(*) FROM problems WHERE assigned_dept = 'Digər') AS diger_after,
       (SELECT COUNT(*) FROM audit_log) AS audit_after;                                    -- əvvəlki sabit vəziyyət

-- =====================================================================
-- 6. İNDEKSLƏŞDİRMƏ və EXPLAIN ANALYZE
-- =====================================================================
-- Əsl cədvəl kiçikdir (planlayıcı həmişə Seq Scan seçir), ona görə eyni strukturlu 300 000 sətirlik test cədvəli.
DROP TABLE IF EXISTS problems_perf;
CREATE TABLE problems_perf (LIKE problems);
INSERT INTO problems_perf(problem_id, ticket_no, building, floor, room, sender_name, description, category,
                          priority, priority_rank, status, assigned_dept, hazard, repeat_count, reports_count,
                          auto_approved, rating, created_at, updated_at)
SELECT g,
       'CF-' || lpad((g / 10000)::TEXT, 4, '0') || '-' || lpad((g % 10000)::TEXT, 6, '0'),
       (ARRAY['A Korpus','B Korpus','Kitabxana binası'])[1 + g % 3], 1 + g % 4, (100 + g % 300)::TEXT,
       'Test', 'Test müraciəti', (ARRAY['Texniki Nasazlıq','İT Problemi','Kitabxana','İnsan Resursları','Digər'])[1 + g % 5],
       'Orta', 3,
       (ARRAY['Yeni müraciət','Qəbul edildi','Baxılır','Həll prosesi gedir','Həll edildi','Bağlandı'])[1 + (g / 5) % 6],
       (ARRAY['Texniki Nasazlıq','İT Problemi','Kitabxana','İnsan Resursları','Digər'])[1 + g % 5],
       FALSE, 0, 1, FALSE, 0,
       TIMESTAMPTZ '2025-01-01' + (g % 700) * INTERVAL '1 hour' * 24 + (g % 1440) * INTERVAL '1 minute',
       now()
FROM generate_series(1, 300000) g;
ANALYZE problems_perf;

-- Test 1: izləmə nömrəsi ilə axtarış (ictimai səhifənin əsas sorğusu)
-- 6.1 İNDEKSDƏN ƏVVƏL
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM problems_perf WHERE ticket_no = 'CF-0021-005555';
CREATE INDEX idx_perf_ticket_no ON problems_perf (ticket_no);
ANALYZE problems_perf;
-- 6.2 İNDEKSDƏN SONRA
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM problems_perf WHERE ticket_no = 'CF-0021-005555';

-- Test 2: şöbənin açıq müraciətləri, ən yenilər əvvəl (admin paneli)
-- 6.3 İNDEKSDƏN ƏVVƏL
EXPLAIN (ANALYZE, BUFFERS)
SELECT ticket_no, status, created_at FROM problems_perf
WHERE assigned_dept = 'İT Problemi' AND status = 'Baxılır' ORDER BY created_at DESC LIMIT 20;
CREATE INDEX idx_perf_dept_status_created ON problems_perf (assigned_dept, status, created_at DESC);
ANALYZE problems_perf;
-- 6.4 İNDEKSDƏN SONRA (Sort addımı yox olur)
EXPLAIN (ANALYZE, BUFFERS)
SELECT ticket_no, status, created_at FROM problems_perf
WHERE assigned_dept = 'İT Problemi' AND status = 'Baxılır' ORDER BY created_at DESC LIMIT 20;

-- Əsl cədvəl üçün eyni məntiqlə indekslər (FK/JOIN və filtr sütunları)
CREATE INDEX IF NOT EXISTS idx_problems_dept_status_created ON problems (assigned_dept, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_status_history_problem       ON status_history (problem_id, changed_at);
DROP TABLE problems_perf;   -- təmizlik

-- =====================================================================
-- 7. TƏHLÜKƏSİZLİK: ROLLAR, GRANT/REVOKE (ən az səlahiyyət) + [BONUS] ROW-LEVEL SECURITY
-- =====================================================================
DO $$
DECLARE r TEXT;
BEGIN
    FOREACH r IN ARRAY ARRAY['report_viewer','app_user','cf_admin'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('DROP OWNED BY %I', r);
            EXECUTE format('DROP ROLE %I', r);
        END IF;
    END LOOP;
END $$;

CREATE ROLE report_viewer LOGIN PASSWORD 'Report#2026';   -- yalnız hesabat view-larını oxuyur
CREATE ROLE app_user      LOGIN PASSWORD 'App#2026';      -- ictimai tətbiq: izləmə + müraciət yaratma
CREATE ROLE cf_admin      LOGIN PASSWORD 'Admin#2026';    -- şöbə admini (RLS ilə yalnız öz şöbəsi)
ALTER ROLE report_viewer SET search_path = app, public;
ALTER ROLE app_user      SET search_path = app, public;
ALTER ROLE cf_admin      SET search_path = app, public;

-- Əvvəlcə PUBLIC-dən hər şeyi geri al (funksiyaların EXECUTE hüququ daxil)
REVOKE ALL ON ALL TABLES    IN SCHEMA app FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA app FROM PUBLIC;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA app FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA app REVOKE EXECUTE ON ROUTINES FROM PUBLIC;
GRANT USAGE ON SCHEMA app TO report_viewer, app_user, cf_admin;

-- report_viewer: yalnız hesabat obyektləri
GRANT SELECT ON v_dept_performance, mv_building_hotspots, v_ticket_tracking TO report_viewer;

-- app_user: yalnız izləmə view-u və müraciət yaradan funksiya
GRANT SELECT ON v_ticket_tracking TO app_user;
GRANT EXECUTE ON FUNCTION fn_create_problem(VARCHAR, INT, VARCHAR, VARCHAR, TEXT, VARCHAR, VARCHAR) TO app_user;

-- cf_admin: oxuma + yalnız 7 sütunun yenilənməsi + users-in 4 sütunu (password_hash YOX) + prosedurlar
GRANT SELECT ON problems, status_history TO cf_admin;
GRANT UPDATE (status, assignee, priority, assigned_dept, approval, auto_approved, resolution_note) ON problems TO cf_admin;
GRANT SELECT (user_id, email, role, dept_name) ON users TO cf_admin;
GRANT EXECUTE ON PROCEDURE sp_change_status(VARCHAR, VARCHAR, TEXT[]) TO cf_admin;
GRANT EXECUTE ON PROCEDURE sp_auto_approve(INT, INT) TO cf_admin;
-- DELETE/TRUNCATE, description/sender_name dəyişmək və audit_log üçün heç kimə hüquq verilmir.

-- [BONUS] ROW-LEVEL SECURITY: cf_admin yalnız sessiyada təyin olunmuş şöbənin (app.dept) müraciətlərini görür
ALTER TABLE problems ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS p_cf_admin_dept ON problems;
CREATE POLICY p_cf_admin_dept ON problems TO cf_admin
    USING      (assigned_dept = NULLIF(current_setting('app.dept', TRUE), ''))
    WITH CHECK (assigned_dept = NULLIF(current_setting('app.dept', TRUE), ''));

-- ---------------- İcazəsiz əməliyyat testləri ----------------
-- report_viewer
SET ROLE report_viewer;
SELECT dept_name, total_tickets, open_tickets FROM v_dept_performance ORDER BY dept_name;     -- icazəli (5 sətir)
SELECT * FROM app.users;                                  -- ERROR: permission denied for table users
SELECT * FROM app.problems;                               -- ERROR: permission denied for table problems
DELETE FROM app.v_ticket_tracking;                        -- ERROR: permission denied for view v_ticket_tracking
RESET ROLE;

-- app_user
SET ROLE app_user;
SELECT ticket_no, status, priority FROM v_ticket_tracking WHERE ticket_no = 'CF-2611-0001';  -- icazəli (1 sətir)
SELECT sender_name FROM v_ticket_tracking;                -- ERROR: column "sender_name" does not exist
INSERT INTO app.problems(ticket_no, building, room, description, category, assigned_dept)
VALUES ('CF-HACK-0001', 'A Korpus', '1', 'hack', 'Digər', 'Digər');     -- ERROR: permission denied for table problems
SELECT * FROM app.audit_log;                              -- ERROR: permission denied for table audit_log
SELECT fn_create_problem('C Korpus', 1, '105', 'Real App', 'Lampa yanmır', 'Texniki Nasazlıq', 'Orta');  -- icazəli (funksiya vasitəsilə)
RESET ROLE;

-- cf_admin (RLS)
SET ROLE cf_admin;
SELECT COUNT(*) AS problems_without_dept FROM problems;                   -- 0 (app.dept təyin olunmayıb)
SET app.dept = 'İT Problemi';
SELECT assigned_dept, COUNT(*) FROM problems GROUP BY assigned_dept;      -- yalnız "İT Problemi"
SELECT password_hash FROM users;                                          -- ERROR: permission denied for table users
DELETE FROM problems WHERE ticket_no = 'CF-2611-0023';                    -- ERROR: permission denied for table problems
UPDATE problems SET description = 'dəyişdirildi';                         -- ERROR: permission denied for table problems (sütun hüququ yoxdur)
CALL sp_change_status('CF-2611-0004', 'it@campusfix.com', 'Baxılır');     -- ERROR: Müraciət tapılmadı və ya icazə yoxdur (RLS gizlədir)
RESET app.dept;
RESET ROLE;
