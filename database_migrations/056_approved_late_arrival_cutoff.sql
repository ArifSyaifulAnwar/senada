/* Izin Datang Terlambat final Approved: check-in sebelum 10:00 WIB
   dihitung Tepat Waktu dengan catatan izin; pukul 10:00 atau sesudahnya
   Sangat Terlambat. Histori lain tidak diubah; contoh kasus Aziz
   (absensi 18566) dikoreksi hanya bila semua identitas cocok.
   Jalankan setelah 023; deploy API yang membaca status akhir setelah SP. */
USE [ABSENSI];
GO
SET XACT_ABORT ON;
GO

IF OBJECT_ID(N'dbo.udt_attendance', N'U') IS NULL
   OR OBJECT_ID(N'dbo.udt_timeoff', N'U') IS NULL
    THROW 55601, 'Tabel absensi atau izin tidak ditemukan.', 1;
IF COL_LENGTH(N'dbo.udt_attendance', N'timeoff_id') IS NULL
   OR COL_LENGTH(N'dbo.udt_attendance', N'company_id') IS NULL
   OR COL_LENGTH(N'dbo.udt_timeoff', N'company_id') IS NULL
    THROW 55602, 'Kolom relasi izin/perusahaan belum tersedia.', 1;
GO

CREATE OR ALTER TRIGGER dbo.trg_attendance_approved_late_arrival_cutoff
ON dbo.udt_attendance
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    /* UPDATE di bawah memicu trigger tabel ini lagi, termasuk melalui
       trigger penjaga company_id. Jangan proses pemanggilan ulangnya. */
    IF TRIGGER_NESTLEVEL(
        OBJECT_ID(N'dbo.trg_attendance_approved_late_arrival_cutoff'),
        'AFTER', 'DML') > 1
        RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    /* Hanya check-in yang benar-benar terhubung ke izin final pada PT sama.
       Status izin datang terlambat tidak menggantikan waktu check-in asli. */
    UPDATE a
    SET check_in_status = CASE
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
    JOIN dbo.udt_timeoff t ON t.id = i.timeoff_id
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
      AND (ISNULL(a.check_in_status, N'') <> CASE
               WHEN CONVERT(TIME(3), i.check_in_time) < '10:00:00'
                   THEN N'Tepat Waktu'
               ELSE N'Sangat Terlambat' END
           OR COALESCE(a.notes, N'') NOT LIKE N'%Izin Datang Terlambat (disetujui)%');
END;
GO

/* Koreksi terarah untuk data yang dilaporkan; tidak mengubah jam check-in. */
UPDATE a
SET check_in_status = N'Tepat Waktu',
    notes = CASE
        WHEN COALESCE(a.notes, N'') LIKE N'%Izin Datang Terlambat (disetujui)%'
            THEN a.notes
        WHEN NULLIF(LTRIM(RTRIM(a.notes)), N'') IS NULL
            THEN N'Izin Datang Terlambat (disetujui)'
        ELSE CONCAT(a.notes, N'; Izin Datang Terlambat (disetujui)')
    END
FROM dbo.udt_attendance a
JOIN dbo.udt_timeoff t ON t.id = a.timeoff_id
    AND t.userid = a.user_id AND t.company_id = a.company_id
WHERE a.id = 18566
  AND a.user_id = '23120026'
  AND a.attendance_date = '20261201'
  AND a.timeoff_id = 9295
  AND a.check_in_time >= '20261201'
  AND a.check_in_time < '2026-12-01T10:00:00'
  AND t.jenis_timeoff = N'Izin Datang Terlambat'
  AND t.status = N'Approved'
  AND t.hrd_approval_status = N'Approved';
GO

SELECT name, is_disabled
FROM sys.triggers
WHERE object_id = OBJECT_ID(N'dbo.trg_attendance_approved_late_arrival_cutoff');
GO

SELECT id, user_id, attendance_date, check_in_time,
       check_in_status, timeoff_id, notes
FROM dbo.udt_attendance
WHERE id = 18566 AND user_id = '23120026'
  AND attendance_date = '20261201';
GO
