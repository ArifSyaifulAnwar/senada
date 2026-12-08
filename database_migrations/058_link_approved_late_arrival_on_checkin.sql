/* Lanjutan 056: check-in dapat tersimpan tanpa timeoff_id meskipun izin
   datang terlambat sudah final Approved. Kaitkan hanya izin milik user,
   tanggal, dan PT yang sama; jangan ganti izin lain yang sudah terhubung. */
USE [ABSENSI];
GO
SET XACT_ABORT ON;
GO

IF OBJECT_ID(N'dbo.trg_attendance_approved_late_arrival_cutoff', N'TR') IS NULL
    THROW 55800, 'Jalankan migrasi 056 lebih dahulu.', 1;
GO

CREATE OR ALTER TRIGGER dbo.trg_attendance_approved_late_arrival_cutoff
ON dbo.udt_attendance
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF TRIGGER_NESTLEVEL(
        OBJECT_ID(N'dbo.trg_attendance_approved_late_arrival_cutoff'),
        'AFTER', 'DML') > 1
        RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    UPDATE a
    SET timeoff_id = COALESCE(a.timeoff_id, t.id),
        check_in_status = CASE
            WHEN CONVERT(TIME(3), i.check_in_time) < '10:00:00'
                THEN N'Tepat Waktu'
            ELSE N'Sangat Terlambat'
        END,
        notes = CASE
            WHEN COALESCE(a.notes, N'') LIKE N'%Izin Datang Terlambat (disetujui)%'
                THEN a.notes
            WHEN NULLIF(LTRIM(RTRIM(a.notes)), N'') IS NULL
                THEN N'Izin Datang Terlambat (disetujui)'
            ELSE CONCAT(a.notes, N'; Izin Datang Terlambat (disetujui)')
        END
    FROM dbo.udt_attendance a
    JOIN inserted i ON i.id = a.id
    JOIN dbo.udt_company_info_user ci ON ci.userid = i.user_id
    OUTER APPLY (
        SELECT TOP (1) p.id
        FROM dbo.udt_timeoff p
        WHERE i.timeoff_id IS NULL
          AND p.userid = i.user_id
          AND p.company_id = ci.company_id
          AND i.attendance_date BETWEEN CONVERT(DATE, p.tanggal_mulai)
                                    AND CONVERT(DATE, p.tanggal_selesai)
          AND p.jenis_timeoff = N'Izin Datang Terlambat'
          AND p.status = N'Approved'
          AND p.hrd_approval_status = N'Approved'
        ORDER BY p.id DESC
    ) candidate
    JOIN dbo.udt_timeoff t ON t.id = COALESCE(i.timeoff_id, candidate.id)
        AND t.userid = i.user_id
        AND t.company_id = ci.company_id
    WHERE i.check_in_time IS NOT NULL
      AND CONVERT(DATE, i.check_in_time) = i.attendance_date
      AND i.attendance_date BETWEEN CONVERT(DATE, t.tanggal_mulai)
                                AND CONVERT(DATE, t.tanggal_selesai)
      AND t.jenis_timeoff = N'Izin Datang Terlambat'
      AND t.status = N'Approved'
      AND t.hrd_approval_status = N'Approved'
      AND (i.company_id IS NULL OR i.company_id = t.company_id)
      AND (a.timeoff_id IS NULL OR a.timeoff_id = t.id)
      AND (a.timeoff_id IS NULL
           OR ISNULL(a.check_in_status, N'') <> CASE
               WHEN CONVERT(TIME(3), i.check_in_time) < '10:00:00'
                   THEN N'Tepat Waktu'
               ELSE N'Sangat Terlambat' END
           OR COALESCE(a.notes, N'') NOT LIKE N'%Izin Datang Terlambat (disetujui)%');
END;
GO

/* Koreksi satu data Arif yang sudah diperiksa, tanpa mengubah jam absen. */
UPDATE a
SET timeoff_id = t.id,
    check_in_status = N'Tepat Waktu',
    notes = CASE
        WHEN COALESCE(a.notes, N'') LIKE N'%Izin Datang Terlambat (disetujui)%'
            THEN a.notes
        WHEN NULLIF(LTRIM(RTRIM(a.notes)), N'') IS NULL
            THEN N'Izin Datang Terlambat (disetujui)'
        ELSE CONCAT(a.notes, N'; Izin Datang Terlambat (disetujui)')
    END
FROM dbo.udt_attendance a
JOIN dbo.udt_timeoff t ON t.id = 9296
    AND t.userid = a.user_id AND t.company_id = a.company_id
WHERE a.id = 18595
  AND a.user_id = '24090029'
  AND a.company_id = 1
  AND a.attendance_date = '20261202'
  AND a.check_in_time >= '20261202'
  AND a.check_in_time < '2026-12-02T10:00:00'
  AND a.timeoff_id IS NULL
  AND t.jenis_timeoff = N'Izin Datang Terlambat'
  AND t.tanggal_mulai <= a.attendance_date
  AND t.tanggal_selesai >= a.attendance_date
  AND t.status = N'Approved'
  AND t.hrd_approval_status = N'Approved';
GO

SELECT id, user_id, attendance_date, check_in_time,
       check_in_status, timeoff_id, notes
FROM dbo.udt_attendance
WHERE id = 18595 AND user_id = '24090029'
  AND attendance_date = '20261202';
GO
