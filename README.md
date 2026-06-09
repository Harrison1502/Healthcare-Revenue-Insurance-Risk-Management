# Phân tích Doanh thu Viện phí và Dự báo Rủi ro Xuất toán BHYT

## Giới thiệu dự án

Đây là dự án được thực hiện trong quá trình thực tập tại bệnh viện, với mục tiêu xây dựng một hệ thống phân tích dữ liệu đầu cuối (End-to-End Analytics) nhằm hỗ trợ:

* Quản trị doanh thu viện phí.
* Giám sát dòng tiền BHYT.
* Phát hiện sớm các hồ sơ có nguy cơ bị xuất toán bảo hiểm.
* Hỗ trợ ra quyết định dựa trên dữ liệu (Data-Driven Decision Making).

Dự án kết hợp giữa các lĩnh vực:

* Data Engineering
* Data Warehousing
* Business Intelligence
* Machine Learning

---

# Bài toán kinh doanh

Trong thực tế, kết quả giám định BHYT thường được trả về sau từ vài tuần đến vài tháng kể từ thời điểm bệnh viện gửi hồ sơ.

Điều này dẫn đến một vấn đề lớn:

> Bệnh viện không thể biết ngay hồ sơ nào có nguy cơ bị xuất toán để kịp thời kiểm tra và điều chỉnh.

Nếu phát hiện quá muộn, doanh thu có thể bị ảnh hưởng đáng kể do các khoản chi phí không được cơ quan bảo hiểm chấp thuận thanh toán.

Dự án được xây dựng nhằm giải quyết bài toán:

* Chuẩn hóa dữ liệu từ nhiều phân hệ HIS.
* Xây dựng kho dữ liệu phục vụ quản trị.
* Tự động nhận diện hồ sơ có dấu hiệu rủi ro.
* Dự báo nguy cơ xuất toán BHYT bằng Machine Learning.

---

# Quy mô dữ liệu

Dữ liệu được thu thập từ các phân hệ nghiệp vụ của hệ thống HIS trong 4 tháng đầu năm 2026.

### Các nguồn dữ liệu chính

| Bảng dữ liệu |   Số dòng |
| ------------ | --------: |
| V_TTRVCT     | 3.293.222 |
| V_M38CT      | 2.326.029 |
| V_CHIDINH    | 1.451.986 |
| V_TTRVLL     |   201.160 |
| V_TTRVDS     |   201.160 |
| V_M38LL      |   111.162 |
| V_TAMUNG     |    56.395 |
| V_HOANTRACT  |    26.283 |
| V_HOANTRA    |     3.542 |

### Tổng quy mô

* 9 bảng nghiệp vụ
* Hơn 7 triệu bản ghi
* 36 file dữ liệu nguồn
* Hàng chục triệu giao dịch sau khi tích hợp và xử lý

---

# Kiến trúc dữ liệu

Dự án được triển khai theo mô hình ELT (Extract – Load – Transform).

```text
HIS (Oracle)
      │
      ▼
 CSV Extraction
      │
      ▼
 SQL Server
      │
      ├── Data Cleaning
      ├── Data Transformation
      ├── Data Warehouse
      └── Rule-based Labeling
      │
      ▼
 Fact_Train_AI
      │
      ▼
 XGBoost Model
      │
      ▼
 Risk Prediction
```

---

# Data Engineering

Các công việc đã thực hiện:

### Tích hợp dữ liệu

* Hợp nhất dữ liệu nhiều tháng.
* Chuẩn hóa khóa liên kết.
* Xử lý dữ liệu thiếu.
* Chuẩn hóa kiểu dữ liệu.
* Loại bỏ dữ liệu trùng lặp.

### Thiết kế Data Warehouse

Xây dựng mô hình Star Schema gồm:

#### Fact Tables

* Fact_TTRV_ChiTiet
* Fact_TTRV_LyLich
* Fact_Train_AI

#### Dimension Tables

* Dim_Date
* Dim_DichVu
* Dim_BacSi
* Dim_ICD
* Dim_KhoaPhong

#### Bridge Tables

* Bridge_ChiDinh_ICD

Kết quả giúp giảm độ phức tạp của truy vấn và tối ưu hiệu năng cho Power BI.

---

# Machine Learning

## Bài toán

Dự báo nguy cơ xuất toán BHYT.

Biến mục tiêu:

```text
IS_XUATTOAN
```

### Thách thức

Tại thời điểm nghiên cứu chưa có dữ liệu giám định chính thức từ BHYT.

Do đó, tập nhãn được xây dựng bằng phương pháp:

### Rule-Based Labeling

Một số quy tắc được sử dụng:

* Dịch vụ có số lượng bất thường.
* Chi phí phát sinh nhưng BHYT không thanh toán.
* Hồ sơ có phát sinh hoàn trả viện phí.
* Mâu thuẫn giữa ICD và dịch vụ chỉ định.

Qua đó tạo ra tập dữ liệu huấn luyện phục vụ Machine Learning.

---

## Mô hình sử dụng

### XGBoost Classifier

Lý do lựa chọn:

* Hiệu quả với dữ liệu dạng bảng.
* Xử lý tốt dữ liệu mất cân bằng.
* Khả năng mở rộng trên tập dữ liệu lớn.
* Hỗ trợ giải thích mô hình thông qua Feature Importance.

---

## Đặc trưng đầu vào

Các biến chính:

* Mã ICD
* Mã dịch vụ viện phí
* Khoa phòng
* Bác sĩ chỉ định
* Số lượng dịch vụ
* Đơn giá dịch vụ

---

# Kết quả mô hình

Tập kiểm tra được đánh giá theo phương pháp Out-of-Time Validation:

* Huấn luyện: Tháng 1 → Tháng 3/2026
* Kiểm tra: Tháng 4/2026

### Kết quả

| Chỉ số              | Giá trị |
| ------------------- | ------: |
| Precision (Class 1) |    0.82 |
| Recall (Class 1)    |    0.83 |
| F1-Score (Class 1)  |    0.83 |

Mô hình cho thấy khả năng nhận diện tương đối tốt các hồ sơ có nguy cơ xuất toán trong môi trường dữ liệu thực tế.

---

# Một số Insight nổi bật

### 1. Dữ liệu mất cân bằng nghiêm trọng

Tỷ lệ hồ sơ rủi ro chỉ chiếm khoảng:

**2.19%**

trong tổng dữ liệu huấn luyện.

Điều này phản ánh đúng thực tế vận hành khi phần lớn hồ sơ đều hợp lệ.

---

### 2. Một số nhóm dịch vụ có xu hướng rủi ro cao hơn

Thông qua Feature Importance của XGBoost, mô hình cho thấy:

* Mã dịch vụ viện phí.
* Mã chẩn đoán ICD.
* Đơn giá dịch vụ.

là các yếu tố ảnh hưởng lớn nhất đến xác suất xuất toán.

---

### 3. Có thể triển khai như hệ thống cảnh báo sớm

Thay vì chờ kết quả giám định từ BHYT, mô hình có thể:

* Chấm điểm rủi ro ngay khi hồ sơ phát sinh.
* Hỗ trợ kiểm tra trước khi gửi giám định.
* Giảm nguy cơ thất thoát doanh thu.

---

# Dashboard Power BI

Dashboard được xây dựng nhằm hỗ trợ:

### Phân tích doanh thu

* Tổng doanh thu
* Doanh thu theo khoa phòng
* Doanh thu theo dịch vụ
* Xu hướng doanh thu theo thời gian

### Phân tích rủi ro

* Tỷ lệ hồ sơ rủi ro
* Dịch vụ có nguy cơ cao
* Khoa phòng có nguy cơ cao
* Theo dõi hồ sơ cần kiểm tra

---

# Công nghệ sử dụng

* SQL Server
* Oracle SQL Developer
* Python
* Pandas
* NumPy
* Scikit-Learn
* XGBoost
* Power BI
* Jupyter Notebook

Contact me: https://www.linkedin.com/in/harrison1502/
