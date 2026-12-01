/* Cegah pengajuan izin aktif yang tanggalnya bertumpuk untuk user yang sama.
   Form/API saat ini hanya mengirim DATE, bukan jam mulai/selesai. Karena itu
   batas akhir dihitung inklusif per tanggal, termasuk bila jenis izin berbeda.
   Tidak menghapus atau mengubah pengajuan lama yang sudah terduplikasi. */
USE [ABSENSI];
GO

DECLARE @definition NVARCHAR(MAX) =
    OBJECT_DEFINITION(OBJECT_ID(N'dbo.udp_timeoff_submit_with_policy'));
DECLARE @companyCheck INT, @companyCheckEnd INT, @createPosition INT;
DECLARE @guard NVARCHAR(MAX) = N'

        /* PREVENT_OVERLAPPING_TIMEOFF_SUBMIT: lock per user sampai COMMIT. */
        DECLARE @overlapLockResult INT,
                @overlapLockResource NVARCHAR(255) = N''timeoff-submit:'' + @userid;
        EXEC @overlapLockResult = sys.sp_getapplock
            @Resource = @overlapLockResource,
            @LockMode = ''Exclusive'',
            @LockOwner = ''Transaction'',
            @LockTimeout = 10000;
        IF @overlapLockResult < 0
            THROW 55700, ''Pengajuan sedang diproses. Coba lagi beberapa saat.'', 1;

        IF EXISTS (
            SELECT 1 FROM dbo.udt_timeoff t
            WHERE t.userid = @userid AND t.company_id = @companyId
              AND t.tanggal_mulai <= @tanggalSelesai
              AND t.tanggal_selesai >= @tanggalMulai
              AND ISNULL(t.status, N'''') NOT IN
                  (N''Rejected'', N''Cancelled'', N''Canceled'')
              AND t.jenis_timeoff = @jenisTimeoff
        ) THROW 55701, ''Pengajuan izin yang sama sudah ada pada rentang tanggal tersebut.'', 1;

        IF EXISTS (
            SELECT 1 FROM dbo.udt_timeoff t
            WHERE t.userid = @userid AND t.company_id = @companyId
              AND t.tanggal_mulai <= @tanggalSelesai
              AND t.tanggal_selesai >= @tanggalMulai
              AND ISNULL(t.status, N'''') NOT IN
                  (N''Rejected'', N''Cancelled'', N''Canceled'')
        ) THROW 55702, ''Sudah ada pengajuan izin lain yang aktif pada rentang tanggal tersebut.'', 1;';

IF @definition IS NULL
    THROW 55710, 'SP pengajuan izin tidak ditemukan.', 1;

IF @definition NOT LIKE N'%PREVENT_OVERLAPPING_TIMEOFF_SUBMIT%'
BEGIN
    SET @companyCheck = CHARINDEX(N'IF @companyId IS NULL', @definition);
    SET @companyCheckEnd = CHARINDEX(N';', @definition, @companyCheck);
    IF @companyCheck = 0 OR @companyCheckEnd = 0
       OR SUBSTRING(@definition, @companyCheck, @companyCheckEnd - @companyCheck)
          NOT LIKE N'%THROW 50401%'
        THROW 55711, 'Posisi validasi perusahaan pada SP tidak dikenali; SP tidak diubah.', 1;

    SET @definition = STUFF(@definition, @companyCheckEnd + 1, 0, @guard);

    /* OBJECT_DEFINITION bisa tetap berawalan CREATE PROCEDURE meskipun
       objeknya sudah ada. Ubah kata pembuka saja, bukan isi prosedurnya. */
    SET @createPosition = CHARINDEX(N'CREATE', UPPER(@definition));
    IF @createPosition = 0
        THROW 55713, 'Pembuka definisi SP tidak dikenali; SP tidak diubah.', 1;
    IF UPPER(SUBSTRING(@definition, @createPosition, 25)) NOT LIKE N'CREATE OR ALTER%'
    BEGIN
        IF UPPER(SUBSTRING(@definition, @createPosition, 60)) NOT LIKE N'CREATE%PROCEDURE%'
            THROW 55713, 'Pembuka definisi SP tidak dikenali; SP tidak diubah.', 1;
        SET @definition = STUFF(@definition, @createPosition, LEN(N'CREATE'), N'ALTER');
    END;
    EXEC sys.sp_executesql @definition;
END;

IF OBJECT_DEFINITION(OBJECT_ID(N'dbo.udp_timeoff_submit_with_policy'))
    NOT LIKE N'%PREVENT_OVERLAPPING_TIMEOFF_SUBMIT%'
    THROW 55712, 'Validasi aturan bentrok izin gagal.', 1;

SELECT N'BERHASIL - pengajuan izin baru dicegah bila tanggalnya bertumpuk' AS status;
GO
