USE [ABSENSI];
GO
-- Penanda khusus lock karena password salah. Akun yang dinonaktifkan HRD
-- tidak boleh otomatis diaktifkan hanya karena reset password.
IF OBJECT_ID('dbo.udt_account_login_lock', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.udt_account_login_lock (
        user_id VARCHAR(50) NOT NULL PRIMARY KEY,
        locked_at_utc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        otp_last_sent_utc DATETIME2(3) NULL,
        otp_window_start_utc DATETIME2(3) NULL,
        otp_send_count INT NOT NULL DEFAULT 0,
        otp_failed_count INT NOT NULL DEFAULT 0
    );
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_account_login_lock_status
    @user_id VARCHAR(50), @is_locked BIT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @is_locked = CASE WHEN EXISTS (
        SELECT 1 FROM dbo.udt_account_login_lock l
        JOIN dbo.udt_users u ON u.userid = l.user_id
        WHERE l.user_id = @user_id AND u.active = 0
          AND ISNULL(u.deleted, 0) = 0 AND u.wrong_login >= 3
    ) THEN 1 ELSE 0 END;
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_account_clear_login_lock_after_hrd_status
    @target_id INT, @active BIT
AS
BEGIN
    SET NOCOUNT ON;
    IF @active = 1
        UPDATE u SET wrong_login = 0
        FROM dbo.udt_users u
        JOIN dbo.udt_account_login_lock l ON l.user_id = u.userid
        WHERE u.id = @target_id;
    DELETE l FROM dbo.udt_account_login_lock l
    JOIN dbo.udt_users u ON u.userid = l.user_id
    WHERE u.id = @target_id;
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_account_otp_expiration_utc
    @minutes INT, @expiration_utc DATETIME2(3) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @minutes IS NULL OR @minutes < 1 OR @minutes > 60
        THROW 56401, 'Masa berlaku OTP tidak valid.', 1;
    SET @expiration_utc = DATEADD(MINUTE, @minutes, SYSUTCDATETIME());
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_account_mark_login_locked
    @user_id VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    IF EXISTS (SELECT 1 FROM dbo.udt_users WITH (UPDLOCK, HOLDLOCK)
               WHERE userid = @user_id AND active = 1
                 AND ISNULL(deleted, 0) = 0 AND wrong_login >= 3)
    BEGIN
        UPDATE dbo.udt_users SET active = 0, updated_at = SYSUTCDATETIME()
        WHERE userid = @user_id AND active = 1 AND ISNULL(deleted, 0) = 0;
        IF NOT EXISTS (SELECT 1 FROM dbo.udt_account_login_lock WITH (UPDLOCK, HOLDLOCK)
                       WHERE user_id = @user_id)
            INSERT dbo.udt_account_login_lock(user_id) VALUES (@user_id);
    END;
    COMMIT TRANSACTION;
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_account_locked_recovery_issue_otp
    @email VARCHAR(255), @otp VARCHAR(6), @otp_expiry_utc DATETIME2(3),
    @result_code INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @result_code = 0;
    IF @otp NOT LIKE '[0-9][0-9][0-9][0-9][0-9][0-9]'
       OR @otp_expiry_utc <= SYSUTCDATETIME()
        RETURN;

    BEGIN TRANSACTION;
    DECLARE @user_id VARCHAR(50), @last DATETIME2(3), @window DATETIME2(3),
            @count INT;
    SELECT TOP (1) @user_id = u.userid, @last = l.otp_last_sent_utc,
           @window = l.otp_window_start_utc, @count = l.otp_send_count
    FROM dbo.udt_users u WITH (UPDLOCK, HOLDLOCK)
    JOIN dbo.udt_account_login_lock l WITH (UPDLOCK, HOLDLOCK)
      ON l.user_id = u.userid
    WHERE u.mail = @email AND u.active = 0 AND ISNULL(u.deleted, 0) = 0
      AND u.wrong_login >= 3;

    IF @user_id IS NOT NULL
    BEGIN
        IF @last IS NOT NULL AND @last > DATEADD(MINUTE, -1, SYSUTCDATETIME())
            SET @result_code = -2;
        ELSE IF @window IS NOT NULL AND @window > DATEADD(HOUR, -1, SYSUTCDATETIME())
                AND @count >= 5
            SET @result_code = -2;
        ELSE
        BEGIN
            UPDATE dbo.udt_users
            SET otp = @otp, otp_expiry = @otp_expiry_utc,
                otp_verified = 0, updated_at = SYSUTCDATETIME()
            WHERE userid = @user_id;
            UPDATE dbo.udt_account_login_lock
            SET otp_last_sent_utc = SYSUTCDATETIME(),
                otp_window_start_utc = CASE
                    WHEN @window IS NULL OR @window <= DATEADD(HOUR, -1, SYSUTCDATETIME())
                    THEN SYSUTCDATETIME() ELSE @window END,
                otp_send_count = CASE
                    WHEN @window IS NULL OR @window <= DATEADD(HOUR, -1, SYSUTCDATETIME())
                    THEN 1 ELSE @count + 1 END,
                otp_failed_count = 0
            WHERE user_id = @user_id;
            SET @result_code = 1;
        END;
    END;
    COMMIT TRANSACTION;
END;
GO
CREATE OR ALTER PROCEDURE dbo.udp_account_locked_recovery_complete
    @email VARCHAR(255), @otp VARCHAR(6), @new_password VARCHAR(256),
    @result_code INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @result_code = -2;
    IF LEN(@new_password) < 10 OR LEN(@new_password) > 256 RETURN;

    BEGIN TRANSACTION;
    DECLARE @user_id VARCHAR(50), @stored_otp VARCHAR(6), @expiry DATETIME2(3),
            @failed INT;
    SELECT TOP (1) @user_id = u.userid, @stored_otp = u.otp,
           @expiry = u.otp_expiry, @failed = l.otp_failed_count
    FROM dbo.udt_users u WITH (UPDLOCK, HOLDLOCK)
    JOIN dbo.udt_account_login_lock l WITH (UPDLOCK, HOLDLOCK)
      ON l.user_id = u.userid
    WHERE u.mail = @email AND u.active = 0 AND ISNULL(u.deleted, 0) = 0
      AND u.wrong_login >= 3;

    IF @user_id IS NOT NULL AND @stored_otp IS NOT NULL
       AND @expiry > SYSUTCDATETIME() AND @failed < 5
       AND @stored_otp = @otp
    BEGIN
        UPDATE dbo.udt_users
        SET pw = HASHBYTES('SHA2_256', @new_password), active = 1,
            wrong_login = 0, otp = NULL, otp_expiry = NULL,
            otp_verified = 0, updated_at = SYSUTCDATETIME()
        WHERE userid = @user_id AND active = 0 AND ISNULL(deleted, 0) = 0;
        IF @@ROWCOUNT = 1
        BEGIN
            DELETE dbo.udt_account_login_lock WHERE user_id = @user_id;
            SET @result_code = 1;
        END;
    END
    ELSE IF @user_id IS NOT NULL
    BEGIN
        UPDATE dbo.udt_account_login_lock
        SET otp_failed_count = otp_failed_count + 1
        WHERE user_id = @user_id AND otp_failed_count < 5;
    END;
    COMMIT TRANSACTION;
END;
GO
