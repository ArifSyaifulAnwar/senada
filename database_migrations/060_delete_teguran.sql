-- Jalankan sebelum memasang API /api/teguran/delete.
-- Hanya penerbit teguran atau Head HRD aktif dalam perusahaan yang sama.
CREATE OR ALTER PROCEDURE dbo.udp_teguran_delete
    @id INT,
    @deleted_by NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @company_id INT, @is_hrd_head BIT = 0;
    SELECT TOP (1)
        @company_id = ci.company_id,
        @is_hrd_head = CASE WHEN UPPER(ISNULL(ci.organization, '')) LIKE '%HRD%'
                                AND UPPER(ISNULL(ci.job_position, '')) LIKE 'HEAD OF%'
                            THEN 1 ELSE 0 END
    FROM dbo.udt_users u
    INNER JOIN dbo.udt_company_info_user ci ON ci.userid = u.userid
    WHERE u.userid = @deleted_by AND u.active = 1 AND ISNULL(u.deleted, 0) = 0;

    DELETE FROM dbo.udt_teguran
    WHERE id = @id AND company_id = @company_id
      AND (issued_by = @deleted_by OR @is_hrd_head = 1);

    SELECT @@ROWCOUNT AS rows_affected;
END;
GO
