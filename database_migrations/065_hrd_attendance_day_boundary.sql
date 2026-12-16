USE [ABSENSI];
GO
-- Batas Belum Absen -> Tidak Hadir mengikuti kartu jam Pulang perusahaan.
-- Tidak ada fallback 17:00: bila belum disetel, klien tidak boleh menuduh alpa.
CREATE OR ALTER PROCEDURE dbo.udp_hrd_attendance_day_boundary
    @request_user_id VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @company_id INT;
    SELECT TOP (1) @company_id = ci.company_id
    FROM dbo.udt_users u
    JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
    JOIN dbo.udt_companies c ON c.id = ci.company_id AND c.is_active = 1
    WHERE u.userid = @request_user_id AND u.active = 1
      AND ISNULL(u.deleted, 0) = 0
    ORDER BY ci.company_id;

    IF @company_id IS NULL
        THROW 56501, 'Pengguna tidak terhubung ke perusahaan aktif.', 1;

    SELECT TOP (1)
        TRY_CONVERT(TIME(0), LEFT(main_text,
            CHARINDEX(' ', main_text + ' ') - 1)) AS day_end_time,
        CONVERT(DATETIME2(3), SYSUTCDATETIME() AT TIME ZONE 'UTC'
            AT TIME ZONE 'SE Asia Standard Time') AS server_now
    FROM dbo.udt_attendance_summary_card
    WHERE company_id = @company_id AND user_id IS NULL AND title = 'Pulang'
    ORDER BY id DESC;

    IF @@ROWCOUNT = 0
        SELECT CAST(NULL AS TIME(0)) AS day_end_time,
            CONVERT(DATETIME2(3), SYSUTCDATETIME() AT TIME ZONE 'UTC'
                AT TIME ZONE 'SE Asia Standard Time') AS server_now;
END;
GO
