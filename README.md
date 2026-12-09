# Food Vision AI

Ứng dụng di động **Nhận diện thực phẩm thời gian thực & Theo dõi dinh dưỡng** sử dụng mô hình **RT-DETR + Food-101** chạy **100% Offline** trên thiết bị Android bằng **Flutter** và **ONNX Runtime**.

* **Trường:** Đại học Công nghệ TP.HCM (**HUTECH**)
* **Môn học:** Lập trình trên thiết bị di động — **Nhóm 9**

| Họ và tên | MSSV |
| :--- | :--- |
| Mai Hữu Nam | `2380601396` |
| Nguyễn Thị Kim Ngân | `2380601425` |
| Nguyễn Hoàng Nguyên | `2380601487` |

---

## Thành phần nộp bài trên Repository

1. **Slide thuyết trình:** [`docs/Slide_Thuyet_Trinh.pdf`](docs/Slide_Thuyet_Trinh.pdf)
2. **Tài liệu hướng dẫn chi tiết:** [`docs/TAI_LIEU_HUONG_DAN.md`](docs/TAI_LIEU_HUONG_DAN.md)
3. **Source code demo:** Toàn bộ mã nguồn Flutter trong [`lib/`](lib/), cấu hình [`pubspec.yaml`](pubspec.yaml) và dữ liệu dinh dưỡng [`assets/data/nutrition.json`](assets/data/nutrition.json)

---

## Tính năng nổi bật

* **Nhận diện 2 tầng 100% Offline:** **RT-DETR** định vị từng món ăn trong khung hình kết hợp **Food-101** phân loại chi tiết **101+ món ăn**, xử lý trên **Background Isolate** kèm tăng tốc **XNNPACK**.
* **Quét Camera Real-time & Ảnh tĩnh:** Vẽ Bounding Box, tên món, độ tin cậy, tổng hợp 4 chỉ số (`Calories, Protein, Carbs, Fat`) và thanh trượt tùy chỉnh ngưỡng (`25% – 85%`).
* **Gợi ý sức khỏe & Quy đổi vận động:** Phân loại mức lành mạnh (*Ít calo / Cân bằng / Giàu năng lượng*) và quy đổi ra phút đi bộ nhanh / chạy bộ.
* **Nhật ký dinh dưỡng BMI/TDEE & Biểu đồ 7 ngày:** Tính **BMI & TDEE** (Mifflin-St Jeor), cảnh báo đỏ khi ăn vượt mục tiêu, chuyển ngày và theo dõi biểu đồ cột 7 ngày lưu trên **SQLite**.

---

## Cài đặt & Chạy nhanh

1. **Clone repository:**
   ```powershell
   git clone https://github.com/KimNgan2050/DoAnThuyetTrinh.git
   cd DoAnThuyetTrinh
   ```
2. **Tải 2 file mô hình AI (`.onnx`)** và chép vào thư mục `assets/models/`:
   * `food_rtdetr.onnx` (~21 MB): [Tải trên Google Drive](https://drive.google.com/file/d/1H5vYmsmZBzQ1XQWUU4iig96ignD2Cmkv/view?usp=sharing)
   * `food101_classifier.onnx` (~89 MB): [Tải trên Google Drive](https://drive.google.com/file/d/1WWnJTo_tC7iB7Lpx2d2nZb6Nxd_kxhZg/view?usp=sharing)
3. **Cài đặt thư viện & Chạy bản Release trên Android:**
   ```powershell
   flutter pub get
   flutter run --release
   ```

> Xem hướng dẫn đầy đủ về kiến trúc hệ thống, yêu cầu môi trường, cách sử dụng và xử lý lỗi tại [`docs/TAI_LIEU_HUONG_DAN.md`](docs/TAI_LIEU_HUONG_DAN.md).
