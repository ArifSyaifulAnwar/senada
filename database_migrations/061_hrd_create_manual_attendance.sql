-- Jalankan sebelum memasang API create-manual. Tidak mengubah absensi yang sudah ada.
CREATE OR ALTER PROCEDURE dbo.udp_hrd_attendance_create_manual
    @hrd_userid VARCHAR(50),
    @user_id VARCHAR(50),
    @attendance_date DATE,
    @edit_reason NVARCHAR(500),
    @check_in_time DATETIME = NULL,
    @check_out_time DATETIME = NULL,
    @check_in_status NVARCHAR(100) = NULL,
    @check_out_status NVARCHAR(100) = NULL,
    @notes NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @company_id INT;
    SELECT TOP (1) @company_id = ci.company_id
    FROM dbo.udt_users u
    JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
    WHERE u.userid = @hrd_userid AND u.active = 1 AND ISNULL(u.deleted, 0) = 0
      AND UPPER(ISNULL(ci.organization, '')) LIKE '%HRD%';

    IF @company_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM dbo.udt_users u
        JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
        WHERE u.userid = @user_id AND ci.company_id = @company_id
          AND u.active = 1 AND ISNULL(u.deleted, 0) = 0
    )
    BEGIN
        SELECT 0 AS success, N'Karyawan tidak ditemukan atau bukan perusahaan HRD ini.' AS message;
        RETURN;
    END;

    IF @attendance_date > CONVERT(DATE, GETDATE()) OR
       (@check_in_time IS NULL AND @check_out_time IS NULL) OR
       (@check_in_time IS NOT NULL AND CONVERT(DATE, @check_in_time) <> @attendance_date) OR
       (@check_out_time IS NOT NULL AND CONVERT(DATE, @check_out_time) <> @attendance_date) OR
       (@check_in_time IS NOT NULL AND @check_out_time IS NOT NULL AND @check_out_time < @check_in_time) OR
       NULLIF(LTRIM(RTRIM(@edit_reason)), '') IS NULL
    BEGIN
        SELECT 0 AS success, N'Tanggal, jam, atau alasan pencatatan tidak valid.' AS message;
        RETURN;
    END;

    BEGIN TRANSACTION;
    IF EXISTS (
        SELECT 1 FROM dbo.udt_attendance WITH (UPDLOCK, HOLDLOCK)
        WHERE user_id = @user_id AND attendance_date = @attendance_date
          AND company_id = @company_id
    )
    BEGIN
        ROLLBACK TRANSACTION;
        SELECT 0 AS success, N'Absensi pada tanggal ini sudah ada. Muat ulang lalu gunakan Edit.' AS message;
        RETURN;
    END;

    INSERT dbo.udt_attendance
        (user_id, company_id, attendance_date, check_in_time, check_out_time,
         check_in_status, check_out_status, attendance_mode, notes,
         created_at, updated_at)
    VALUES
        (@user_id, @company_id, @attendance_date, @check_in_time, @check_out_time,
         @check_in_status, @check_out_status, 'hrd_manual',
         CONCAT(N'[Input HRD ', @hrd_userid, N': ', @edit_reason, N'] ', ISNULL(@notes, N'')),
         GETDATE(), GETDATE());
    COMMIT TRANSACTION;
    SELECT 1 AS success, N'Absensi berhasil dicatat oleh HRD.' AS message;
END;
GO
