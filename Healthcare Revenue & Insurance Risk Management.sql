-- ============================================================
-- Project  : Phân tích rủi ro xuất toán BHYT
-- Author   : Võ Hiếu Nghĩa
-- Database : BDGH_BCTT (SQL Server)
-- Mô tả    : Script EDA, ETL và xây dựng Star Schema phục vụ
--            mô hình dự báo rủi ro xuất toán BHYT bằng XGBoost.
--
-- Thứ tự thực thi:
--   PHẦN 1  — Khám phá dữ liệu (EDA)
--   PHẦN 2  — Xây dựng Star Schema (Dim + Fact)
--   PHẦN 3  — Tạo bảng huấn luyện AI (Fact_Train_AI)
--   PHẦN 4  — Kiểm tra dữ liệu cuối (Verification)
-- ============================================================

-- DO TÍNH BẢO MẬT DỮ LIỆU NÊN MỘT SỐ THÔNG TIN TRONG DỰ ÁN SẼ KHÔNG ĐƯỢC PUBLIC ĐẦY ĐỦ

-- ============================================================
-- PHẦN 1: KHÁM PHÁ DỮ LIỆU (EDA)
-- Mục đích: Hiểu tổng quan phân bổ doanh thu, tỷ lệ xuất toán
--           và chất lượng dữ liệu trước khi mô hình hóa.
-- ============================================================

-- 4.1 Thống kê tổng quan doanh thu và tỷ lệ xuất toán theo tháng
SELECT      MONTH(NGAY)                                                         AS Thang,
            COUNT(DISTINCT ID)                                                  AS SoLuongDichVu,
            SUM(SOTIEN)                                                         AS TongDoanhThuDeNghi,
            SUM(BHYTTRA)                                                        AS TongBHYTDuyet,
            SUM(CHENHLECH)                                                      AS TongTienXuatToan,
            ROUND((SUM(CHENHLECH) / NULLIF(SUM(SOTIEN), 0)) * 100, 2)           AS TyLeXuatToan_Pct
FROM        V_TTRVCT
WHERE       NGAY IS NOT NULL
GROUP BY    MONTH(NGAY)
ORDER BY    Thang;

-- 4.2 Kiểm tra tỷ lệ NULL của cột NGAYTRAKQ2 (cột có nhiều giá trị NULL)
SELECT      COUNT(*)                                                                            AS TongSoDong,
            SUM(CASE WHEN NGAYTRAKQ2 IS NULL THEN 1 ELSE 0 END)                                AS SoNull,
            CAST(100.0 * SUM(CASE WHEN NGAYTRAKQ2 IS NULL THEN 1 ELSE 0 END)
                 / COUNT(*) AS DECIMAL(5,2))                                                    AS TyLeNull_Pct
FROM        V_TTRVCT;

-- 4.3 Xóa các cột có quá nhiều NULL sau khi kiểm tra
ALTER TABLE V_CHIDINH
DROP COLUMN NGAYDOCKQ, NGAYTRAKQ1, NGAYTRAKQ2;
GO


-- ============================================================
-- PHẦN 2: XÂY DỰNG STAR SCHEMA
-- Mục đích: Tạo các bảng Dimension và Fact phục vụ Power BI
--           và mô hình học máy.
-- ============================================================

-- -------------------------------------------------------
-- 5.1 Bảng Dimension
-- -------------------------------------------------------

-- Dim_BacSi: Danh sách mã bác sĩ duy nhất
SELECT DISTINCT ISNULL(CAST(MABS AS VARCHAR(50)), 'UNKNOWN') AS MABS
INTO Dim_BacSi
FROM V_CHIDINH;

ALTER TABLE Dim_BacSi ALTER COLUMN MABS VARCHAR(50) NOT NULL;
ALTER TABLE Dim_BacSi ADD CONSTRAINT PK_Dim_BacSi PRIMARY KEY (MABS);
GO

-- Dim_BenhNhan: Danh sách mã bệnh nhân duy nhất
SELECT DISTINCT MABN
INTO Dim_BenhNhan
FROM V_CHIDINH
WHERE MABN IS NOT NULL;

ALTER TABLE Dim_BenhNhan ALTER COLUMN MABN VARCHAR(50) NOT NULL;
ALTER TABLE Dim_BenhNhan ADD CONSTRAINT PK_Dim_BenhNhan PRIMARY KEY (MABN);
GO

-- Dim_KhoaPhong: Danh sách khoa phòng từ bảng lý lịch thanh toán
SELECT DISTINCT
    CAST(ISNULL(MAKP, 'UNKNOWN') AS VARCHAR(50))  AS MAKP,
    CASE
        WHEN MAKP IS NULL THEN N'Khoa chưa xác định'
        ELSE N'Khoa ' + CAST(MAKP AS NVARCHAR(100))
    END                                            AS TenKhoa
INTO Dim_KhoaPhong
FROM Fact_TTRV_LyLich;
GO

-- Dim_DichVu: Danh sách dịch vụ kèm đơn giá tham khảo
SELECT DISTINCT
    CAST(ISNULL(MAVP, 'UNKNOWN') AS VARCHAR(50))            AS MAVP,
    CAST(AVG(DONGIA) AS DECIMAL(18,2))                      AS DonGiaThamKhao
INTO Dim_DichVu
FROM Fact_TTRV_ChiTiet
GROUP BY MAVP;
GO

-- Dim_ICD: Danh sách mã chẩn đoán ICD
SELECT DISTINCT
    CAST(ISNULL(MAICD, 'UNKNOWN') AS VARCHAR(50))           AS MAICD,
    N'Chẩn đoán mã ' + CAST(MAICD AS NVARCHAR(100))        AS TenBenh
INTO Dim_ICD
FROM Fact_Train_AI;
GO

-- Dim_Date: Bảng ngày (01/01/2026 – 31/12/2026)
WITH DateRange AS (
    SELECT CAST('2026-01-01' AS DATE) AS [Date]
    UNION ALL
    SELECT DATEADD(DAY, 1, [Date])
    FROM DateRange
    WHERE [Date] < '2026-12-31'
)
SELECT
    [Date],
    YEAR([Date])                                            AS Nam,
    MONTH([Date])                                           AS Thang,
    N'Tháng ' + CAST(MONTH([Date]) AS NVARCHAR(2))         AS TenThang,
    DATEPART(QUARTER, [Date])                               AS Quy,
    DATEPART(WEEKDAY, [Date])                               AS Thu
INTO Dim_Date
FROM DateRange
OPTION (MAXRECURSION 366);
GO

-- -------------------------------------------------------
-- 5.2 Bảng Fact
-- -------------------------------------------------------

-- Fact_ChiDinh: Bảng chỉ định dịch vụ đã khử trùng lặp
-- Dùng ROW_NUMBER() để giữ lại 1 dòng đại diện trên mỗi (ID, MAVP),
-- ưu tiên bản ghi có ngày mới nhất và có ngày kết quả.
WITH CTE_ChiDinh_Deduplicate AS (
    SELECT  ID,
            MABN,
            MAVAOVIEN,
            CAST(NGAY AS DATE)                          AS NGAY,
            MAKP,
            MAVP,
            CAST(SOLUONG AS DECIMAL(18,2))              AS SOLUONG,
            CAST(DONGIA AS DECIMAL(18,2))               AS DONGIA,
            MAICD,
            ISNULL(CAST(MABS AS VARCHAR(50)), 'UNKNOWN') AS MABS,
            ROW_NUMBER() OVER (
                PARTITION BY ID, MAVP
                ORDER BY NGAY DESC, NGAYKQ DESC
            )                                           AS RowNum
    FROM V_CHIDINH
)
SELECT ID, MABN, MAVAOVIEN, NGAY, MAKP, MAVP, SOLUONG, DONGIA, MAICD, MABS
INTO Fact_ChiDinh_Cleaned
FROM CTE_ChiDinh_Deduplicate
WHERE RowNum = 1;
GO

-- Gắn khóa ngoại về Dim_BacSi và Dim_BenhNhan
ALTER TABLE Fact_ChiDinh_Cleaned
ADD CONSTRAINT FK_FactChiDinh_BacSi
    FOREIGN KEY (MABS) REFERENCES Dim_BacSi(MABS);

ALTER TABLE Fact_ChiDinh_Cleaned
ADD CONSTRAINT FK_FactChiDinh_BenhNhan
    FOREIGN KEY (MABN) REFERENCES Dim_BenhNhan(MABN);
GO

-- Bridge_ChiDinh_ICD: Bảng cầu nối vì 1 chỉ định có thể có nhiều mã ICD
-- (chuỗi MAICD được bẻ theo dấu chấm phẩy)
CREATE TABLE Bridge_ChiDinh_ICD (
    ID       VARCHAR(100)   NOT NULL,
    MAICD_DON NVARCHAR(500) NOT NULL,
    CONSTRAINT PK_Bridge_ChiDinh_ICD PRIMARY KEY (ID, MAICD_DON)
);
GO

INSERT INTO Bridge_ChiDinh_ICD (ID, MAICD_DON)
SELECT DISTINCT
    ID,
    TRIM(value) AS MAICD_DON
FROM Fact_ChiDinh_Cleaned
    CROSS APPLY STRING_SPLIT(MAICD, ';')
WHERE ID IS NOT NULL
  AND value IS NOT NULL
  AND TRIM(value) <> '';
GO

-- Fact_TTRV_ChiTiet: Chi tiết từng dịch vụ trong đợt thanh toán ra viện
CREATE TABLE Fact_TTRV_ChiTiet (
    Fact_CT_Key  BIGINT IDENTITY(1,1) PRIMARY KEY,
    ID           VARCHAR(100)    NOT NULL,   -- Khóa liên kết với bảng Lý lịch
    NGAY         DATE,
    MAKP         VARCHAR(50),
    MAVP         VARCHAR(50),
    SOLUONG      DECIMAL(18,2),
    DONGIA       DECIMAL(18,2),
    SOTIEN       DECIMAL(18,2),              -- Tổng tiền dịch vụ (SOLUONG × DONGIA)
    BHYTTRA      DECIMAL(18,2),              -- Quỹ BHYT chi trả
    MABS         VARCHAR(50),
    CHENHLECH    DECIMAL(18,2),              -- Chênh lệch / phụ thu dịch vụ
    STMIEN       DECIMAL(18,2)               -- Số tiền miễn giảm
);
GO

INSERT INTO Fact_TTRV_ChiTiet (ID, NGAY, MAKP, MAVP, SOLUONG, DONGIA, SOTIEN, BHYTTRA, MABS, CHENHLECH, STMIEN)
SELECT
    ID,
    CAST(NGAY AS DATE),
    ISNULL(CAST(MAKP AS VARCHAR(50)), 'UNKNOWN'),
    ISNULL(CAST(MAVP AS VARCHAR(50)), 'UNKNOWN'),
    CAST(ISNULL(SOLUONG,   0) AS DECIMAL(18,2)),
    CAST(ISNULL(DONGIA,    0) AS DECIMAL(18,2)),
    CAST(ISNULL(SOTIEN,    0) AS DECIMAL(18,2)),
    CAST(ISNULL(BHYTTRA,   0) AS DECIMAL(18,2)),
    ISNULL(CAST(MABS AS VARCHAR(50)), 'UNKNOWN'),
    CAST(ISNULL(CHENHLECH, 0) AS DECIMAL(18,2)),
    CAST(ISNULL(STMIEN,    0) AS DECIMAL(18,2))
FROM V_TTRVCT
WHERE ID IS NOT NULL;
GO

-- Fact_TTRV_LyLich: Header tổng hợp mỗi đợt thanh toán ra viện
CREATE TABLE Fact_TTRV_LyLich (
    ID       VARCHAR(100)    PRIMARY KEY,    -- Duy nhất cho mỗi đợt điều trị
    LYDO     NVARCHAR(255),
    NGAY     DATE,
    MAKP     VARCHAR(50),
    SOTIEN   DECIMAL(18,2),                  -- Tổng tiền đợt điều trị
    TAMUNG   DECIMAL(18,2),                  -- Tiền bệnh nhân tạm ứng trước
    MIEN     DECIMAL(18,2),                  -- Tiền miễn giảm
    BHYT     DECIMAL(18,2),                  -- BHYT chi trả
    NOPTHEM  DECIMAL(18,2),                  -- Thu thêm lúc ra viện
    THIEU    DECIMAL(18,2),                  -- Còn thiếu
    THUA     DECIMAL(18,2)                   -- Thối lại cho bệnh nhân
);
GO

INSERT INTO Fact_TTRV_LyLich (ID, LYDO, NGAY, MAKP, SOTIEN, TAMUNG, MIEN, BHYT, NOPTHEM, THIEU, THUA)
SELECT
    ID,
    LYDO,
    CAST(NGAY AS DATE),
    ISNULL(CAST(MAKP AS VARCHAR(50)), 'UNKNOWN'),
    CAST(ISNULL(SOTIEN,  0) AS DECIMAL(18,2)),
    CAST(ISNULL(TAMUNG,  0) AS DECIMAL(18,2)),
    CAST(ISNULL(MIEN,    0) AS DECIMAL(18,2)),
    CAST(ISNULL(BHYT,    0) AS DECIMAL(18,2)),
    CAST(ISNULL(NOPTHEM, 0) AS DECIMAL(18,2)),
    CAST(ISNULL(THIEU,   0) AS DECIMAL(18,2)),
    CAST(ISNULL(THUA,    0) AS DECIMAL(18,2))
FROM V_TTRVLL
WHERE ID IS NOT NULL;
GO


-- ============================================================
-- PHẦN 3: TẠO BẢNG HUẤN LUYỆN AI (Fact_Train_AI)
-- Mục đích: Xây dựng tập dữ liệu có nhãn IS_XUATTOAN phục vụ
--           mô hình XGBoost dự báo rủi ro xuất toán BHYT.
--
-- Ghi chú về nhãn IS_XUATTOAN (Rule-Based Labeling):
--   Dữ liệu giám định BHYT chính thức có độ trễ 1–3 tháng nên
--   chưa có sẵn tại thời điểm nghiên cứu. Nhãn được gán tự động
--   dựa trên 3 quy tắc nghiệp vụ được hệ thống hóa từ chuyên gia:
--     Luật 1 — BHYT không chi trả dù dịch vụ có phát sinh chi phí.
--     Luật 2 — Số lượng dịch vụ cùng loại vượt ngưỡng hợp lý (> 2).
--     Luật 3 — Đợt điều trị phát sinh hoàn trả (STHOANTRA > 0).
--   Kết quả mô hình phản ánh khả năng học lại các quy tắc này,
--   chưa phải kết quả xuất toán được BHXH xác nhận chính thức.
-- ============================================================

-- Xóa phiên bản cũ nếu tồn tại để tạo lại hoàn chỉnh
IF OBJECT_ID('Fact_Train_AI', 'U') IS NOT NULL
    DROP TABLE Fact_Train_AI;
GO

SELECT
    F.ID,
    F.NGAY,
    F.MABN,
    F.MAKP,
    F.MAVP,
    F.SOLUONG,
    F.DONGIA,
    F.MABS,
    F.MAICD,
    CASE
        -- Luật 1: BHYT không chi trả dù dịch vụ có phát sinh chi phí
        WHEN M38.SOTIEN > 0 AND ISNULL(M38.BHYTTRA, 0) = 0 THEN 1

        -- Luật 2: Số lượng dịch vụ cùng loại vượt ngưỡng hợp lý
        --         (ví dụ: xét nghiệm / siêu âm cùng loại > 2 lần trong 1 ngày)
        WHEN F.SOLUONG > 2 THEN 1

        -- Luật 3: Đợt điều trị phát sinh hoàn trả từ phía BHYT
        WHEN ISNULL(L.STHOANTRA, 0) > 0 THEN 1

        ELSE 0
    END AS IS_XUATTOAN
INTO Fact_Train_AI
FROM Fact_ChiDinh_Cleaned F
LEFT JOIN V_M38CT M38
    ON  CAST(F.ID   AS VARCHAR(100)) = CAST(M38.ID   AS VARCHAR(100))
    AND CAST(F.MAVP AS VARCHAR(50))  = CAST(M38.MAVP AS VARCHAR(50))
LEFT JOIN V_M38LL L
    ON  CAST(F.ID   AS VARCHAR(100)) = CAST(L.ID AS VARCHAR(100))
WHERE F.ID IS NOT NULL;
GO


-- ============================================================
-- PHẦN 4: KIỂM TRA DỮ LIỆU CUỐI (VERIFICATION)
-- Mục đích: Xác nhận kết quả sau mỗi bước xử lý.
--           Chạy từng câu riêng lẻ, không chạy toàn bộ cùng lúc.
-- ============================================================

-- 7.1 Phân bổ nhãn IS_XUATTOAN (kiểm tra tỷ lệ class imbalance)
SELECT
    IS_XUATTOAN,
    COUNT(*)                                                    AS SoLuong,
    CAST(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER() AS DECIMAL(5,2)) AS TyLe_Pct
FROM Fact_Train_AI
GROUP BY IS_XUATTOAN;

-- 7.2 Xem thử dữ liệu huấn luyện
SELECT TOP 5 * FROM Fact_Train_AI;

-- 7.3 Xem thử bảng chi tiết thanh toán
SELECT TOP 5 * FROM Fact_TTRV_ChiTiet;

-- 7.4 Tra cứu đơn giá và loại dịch vụ (tham chiếu)
SELECT DISTINCT
    A.ID,
    B.TEN
FROM V_GIAVP A
JOIN V_LOAIVP B ON A.ID_LOAI = B.ID;
