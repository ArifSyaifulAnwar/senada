USE [ABSENSI];
GO
IF OBJECT_ID('dbo.udt_attendance_camera_exception', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.udt_attendance_camera_exception (
        company_id INT NOT NULL REFERENCES dbo.udt_companies(id),
        user_id VARCHAR(50) NOT NULL,
        enabled BIT NOT NULL,
        valid_until DATE NULL,
        reason NVARCHAR(500) NOT NULL,
        updated_by VARCHAR(50) NOT NULL,
        updated_at DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_attendance_camera_exception PRIMARY KEY (company_id, user_id)
    );
END;
GO
IF OBJECT_ID('dbo.udt_attendance_camera_exception_use', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.udt_attendance_camera_exception_use (
        id BIGINT IDENTITY(1,1) PRIMARY KEY,
        company_id INT NOT NULL,
        user_id VARCHAR(50) NOT NULL,
        attendance_id INT NOT NULL,
        attendance_type VARCHAR(20) NOT NULL,
        recorded_at DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        latitude DECIMAL(18,8) NOT NULL,
        longitude DECIMAL(18,8) NOT NULL,
        enabled_by VARCHAR(50) NOT NULL,
        reason NVARCHAR(500) NOT NULL
    );
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_attendance_camera_exception_set
    @hrd_user_id VARCHAR(50), @user_id VARCHAR(50),
    @enabled BIT, @valid_until DATE = NULL, @reason NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @company_id INT;
    SELECT TOP (1) @company_id = ci.company_id
    FROM dbo.udt_users u JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
    JOIN dbo.udt_companies c ON c.id = ci.company_id AND c.is_active = 1
    WHERE u.userid = @hrd_user_id AND u.active = 1 AND ISNULL(u.deleted, 0) = 0
      AND (UPPER(ISNULL(u.role, '')) = 'HRD'
        OR UPPER(ISNULL(ci.organization, '')) LIKE '%HRD%')
    ORDER BY ci.company_id;
    IF @company_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM dbo.udt_users u
        JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
        WHERE u.userid = @user_id AND u.active = 1 AND ISNULL(u.deleted, 0) = 0
          AND ci.company_id = @company_id
    ) THROW 56301, 'HRD dan karyawan harus aktif di perusahaan yang sama.', 1;
    IF NULLIF(LTRIM(RTRIM(@reason)), '') IS NULL
        THROW 56302, 'Alasan pengecualian wajib diisi.', 1;
    DECLARE @local_today DATE = CONVERT(DATE,
        SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
    IF @enabled = 1 AND (@valid_until < @local_today
        OR @valid_until > DATEADD(DAY, 30, @local_today)
        OR @valid_until IS NULL)
        THROW 56303, 'Masa pengecualian harus hari ini sampai maksimal 30 hari.', 1;

    UPDATE dbo.udt_attendance_camera_exception WITH (UPDLOCK, SERIALIZABLE)
    SET enabled = @enabled, valid_until = CASE WHEN @enabled = 1 THEN @valid_until ELSE NULL END,
        reason = @reason, updated_by = @hrd_user_id, updated_at = SYSUTCDATETIME()
    WHERE company_id = @company_id AND user_id = @user_id;
    IF @@ROWCOUNT = 0
        INSERT dbo.udt_attendance_camera_exception
            (company_id, user_id, enabled, valid_until, reason, updated_by)
        VALUES (@company_id, @user_id, @enabled,
                CASE WHEN @enabled = 1 THEN @valid_until ELSE NULL END,
                @reason, @hrd_user_id);
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_attendance_camera_exception_submit
    @user_id VARCHAR(50), @latitude DECIMAL(18,8), @longitude DECIMAL(18,8),
    @attendance_type VARCHAR(20), @accuracy_meters DECIMAL(10,2) = NULL,
    @request_received_utc DATETIME2(3),
    @result_code INT OUTPUT, @result_message NVARCHAR(1000) OUTPUT,
    @attendance_time DATETIME OUTPUT, @office_name NVARCHAR(200) OUTPUT,
    @status NVARCHAR(50) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @company_id INT, @enabled_by VARCHAR(50), @reason NVARCHAR(500);
    DECLARE @today DATE = CONVERT(DATE,
        @request_received_utc AT TIME ZONE 'UTC' AT TIME ZONE 'SE Asia Standard Time');
    SELECT TOP (1) @company_id = ci.company_id
    FROM dbo.udt_users u JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
    JOIN dbo.udt_companies c ON c.id = ci.company_id AND c.is_active = 1
    WHERE u.userid = @user_id AND u.active = 1 AND ISNULL(u.deleted, 0) = 0
    ORDER BY ci.company_id;
    SELECT @enabled_by = e.updated_by, @reason = e.reason
    FROM dbo.udt_attendance_camera_exception e
    WHERE e.company_id = @company_id AND e.user_id = @user_id
      AND e.enabled = 1 AND e.valid_until >= @today;
    IF @enabled_by IS NULL
    BEGIN
        SET @result_code = -40;
        SET @result_message = N'Pengecualian kamera tidak aktif atau sudah kedaluwarsa.';
        RETURN;
    END;
    IF @attendance_type NOT IN ('checkin', 'checkout')
    BEGIN
        SET @result_code = -6;
        SET @result_message = N'Tipe absensi tidak valid.';
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC dbo.udp_verify_face_attendance_python
            @user_id = @user_id, @latitude = @latitude, @longitude = @longitude,
            @attendance_type = @attendance_type,
            @best_distance = 0, @det_score = 0, @liveness_score = 0,
            @match_result = 1, @accuracy_meters = @accuracy_meters,
            @request_received_utc = @request_received_utc,
            @result_code = @result_code OUTPUT,
            @result_message = @result_message OUTPUT,
            @attendance_time = @attendance_time OUTPUT,
            @office_name = @office_name OUTPUT, @status = @status OUTPUT;
        IF @result_code <> 1
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            RETURN;
        END;

        DECLARE @attendance_id INT;
        SELECT TOP (1) @attendance_id = id FROM dbo.udt_attendance
        WHERE user_id = @user_id
          AND attendance_date = @today ORDER BY id DESC;
        IF @attendance_id IS NULL THROW 56304, 'Absensi tidak ditemukan setelah pencatatan.', 1;

        UPDATE dbo.udt_attendance
        SET check_in_face_confidence = CASE WHEN @attendance_type = 'checkin'
                THEN NULL ELSE check_in_face_confidence END,
            check_out_face_confidence = CASE WHEN @attendance_type = 'checkout'
                THEN NULL ELSE check_out_face_confidence END,
            attendance_mode = 'camera_exception'
        WHERE id = @attendance_id AND user_id = @user_id;
        INSERT dbo.udt_attendance_camera_exception_use
            (company_id, user_id, attendance_id, attendance_type,
             latitude, longitude, enabled_by, reason)
        VALUES (@company_id, @user_id, @attendance_id, @attendance_type,
                @latitude, @longitude, @enabled_by, @reason);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        IF @result_code IS NULL OR @result_code = 1
        BEGIN
            SET @result_code = -99;
            SET @result_message = ERROR_MESSAGE();
        END;
    END CATCH;
END;
GO
