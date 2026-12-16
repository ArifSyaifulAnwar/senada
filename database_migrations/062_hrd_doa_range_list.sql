-- Membaca doa satu rentang dalam satu request untuk riwayat absensi HRD.
USE [ABSENSI];
GO
CREATE OR ALTER PROCEDURE dbo.udp_doa_get_by_range
    @hrd_user_id VARCHAR(50),
    @start_date DATE,
    @end_date DATE
AS
BEGIN
    SET NOCOUNT ON;

    IF @start_date IS NULL OR @end_date IS NULL OR @end_date < @start_date
       OR DATEDIFF(DAY, @start_date, @end_date) > 370
        THROW 53510, 'Rentang tanggal doa tidak valid atau lebih dari 370 hari.', 1;

    DECLARE @company_id INT;
    SELECT TOP (1) @company_id = ci.company_id
    FROM dbo.udt_users u
    JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
    WHERE u.userid = @hrd_user_id AND u.active = 1 AND ISNULL(u.deleted, 0) = 0
      AND (UPPER(ISNULL(u.role, '')) = 'HRD'
        OR UPPER(ISNULL(ci.organization, '')) LIKE '%HRD%'
        OR UPPER(ISNULL(ci.job_position, '')) LIKE '%HRD%')
    ORDER BY ci.company_id;

    IF @company_id IS NULL
        THROW 53511, 'HRD tidak terhubung ke perusahaan aktif.', 1;

    SELECT d.id, d.tanggal, d.pemimpin_doa_id,
           pemimpin.name AS pemimpin_doa_name, d.catatan, d.created_at,
           (SELECT p.userid, u.name
            FROM dbo.udt_doa_peserta p
            JOIN dbo.udt_users u ON u.userid = p.userid
            WHERE p.doa_id = d.id FOR JSON PATH) AS peserta_json
    FROM dbo.udt_doa_karyawan d
    JOIN dbo.udt_users pemimpin ON pemimpin.userid = d.pemimpin_doa_id
    WHERE d.company_id = @company_id
      AND d.tanggal >= @start_date AND d.tanggal <= @end_date
    ORDER BY d.tanggal DESC, d.created_at DESC;
END;
GO
