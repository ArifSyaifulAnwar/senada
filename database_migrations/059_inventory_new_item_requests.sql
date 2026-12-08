-- Jalankan sebelum memasang API yang memakai request-new-item.
IF OBJECT_ID('dbo.udt_inventory_new_item_requests', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.udt_inventory_new_item_requests (
        id INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        company_id INT NOT NULL REFERENCES dbo.udt_companies(id),
        userid VARCHAR(50) NOT NULL,
        nama_barang NVARCHAR(200) NOT NULL,
        catatan NVARCHAR(1000) NULL,
        tanggal_pinjam DATE NOT NULL,
        tanggal_rencana_kembali DATE NOT NULL,
        status VARCHAR(20) NOT NULL CONSTRAINT DF_inventory_new_item_status DEFAULT 'Pending',
        reviewed_by VARCHAR(50) NULL,
        reviewed_at DATETIME NULL,
        rejection_reason NVARCHAR(500) NULL,
        created_at DATETIME NOT NULL CONSTRAINT DF_inventory_new_item_created DEFAULT GETDATE(),
        CONSTRAINT CK_inventory_new_item_dates CHECK (tanggal_rencana_kembali > tanggal_pinjam),
        CONSTRAINT CK_inventory_new_item_status CHECK (status IN ('Pending','Approved','Rejected'))
    );
    CREATE INDEX IX_inventory_new_item_company_status ON dbo.udt_inventory_new_item_requests(company_id, status, created_at);
    CREATE INDEX IX_inventory_new_item_user ON dbo.udt_inventory_new_item_requests(userid, created_at);
END;
GO
