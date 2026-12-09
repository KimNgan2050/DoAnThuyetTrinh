# Tài Liệu Hướng Dẫn — Food Vision AI

> **Đề tài:** Ứng dụng nhận diện thực phẩm thời gian thực & theo dõi dinh dưỡng bằng mô hình **RT-DETR** trên nền tảng **Flutter** (chạy **100% Offline** trên thiết bị di động).

---

## 1. Thông tin đồ án & Thành viên nhóm

| Thông tin | Chi tiết |
| :--- | :--- |
| **Tên ứng dụng** | **Food Vision AI** |
| **Trường** | Đại học Công nghệ TP.HCM (**HUTECH**) |
| **Môn học** | Lập trình trên thiết bị di động |
| **Nhóm thực hiện** | **Nhóm 9** |
| **Repository** | `https://github.com/KimNgan2050/DoAnThuyetTrinh` |

### Danh sách thành viên Nhóm 9

| STT | Họ và tên | MSSV |
| :---: | :--- | :--- |
| 1 | Mai Hữu Nam | `2380601396` |
| 2 | Nguyễn Thị Kim Ngân | `2380601425` |
| 3 | Nguyễn Hoàng Nguyên | `2380601487` |

---

## 2. Tổng quan & Cơ chế hoạt động

### 2.1. Bài toán & Giải pháp
**Food Vision AI** giúp người dùng nhận diện món ăn theo thời gian thực qua Camera hoặc từ ảnh tĩnh, tự động tra cứu năng lượng (**Calories, Protein, Carbs, Fat**), gợi ý sức khỏe & quy đổi vận động, đồng thời lưu nhật ký ăn uống cá nhân hóa theo **BMI / TDEE** — tất cả đều xử lý **trực tiếp trên điện thoại (On-device / Offline)** mà không cần kết nối Internet hay máy chủ API bên ngoài.

### 2.2. Kiến trúc nhận diện AI 2 tầng (Two-Stage Pipeline)

```text
Camera Live / Ảnh tĩnh
        │
        ▼
Tiền xử lý ảnh trên Dart Isolate
(Đổi hệ màu YUV/NV21/BGRA → RGB, tự xoay EXIF, co giãn kích thước)
        │
        ▼
Tầng 1: RT-DETR (food_rtdetr.onnx • 640×640)
→ Định vị chính xác khung chữ nhật (Bounding Box) cho từng món ăn / tô / đĩa
        │
        ▼
Tầng 2: Food-101 Classifier (food101_classifier.onnx • 224×224)
→ Cắt gọn từng vùng món ăn để phân loại chi tiết tới 101 món ăn
        │
        ▼
Hậu xử lý (Lọc ngưỡng + IoU) → Tra nutrition.json → Vẽ khung & Lưu SQLite
```

### 2.3. Điểm nổi bật về kỹ thuật
* **End-to-End Transformer (RT-DETR):** Kết hợp Backbone CNN với Transformer Attention giúp nhìn bao quát cả bàn ăn, định vị tốt khi nhiều món đặt sát nhau và không bị phụ thuộc thuật toán lọc NMS truyền thống.
* **Mở rộng lên 101+ món ăn:** Nhờ kiến trúc 2 tầng (**RT-DETR** định vị + **Food-101** phân loại chi tiết), ứng dụng nhận diện được đa dạng món ăn (*Phở, Ramen, Sushi, Pizza, Bibimbap, Burger, Donut, Táo, Chuối...*).
* **Center Fallback:** Khi chụp cận cảnh 1 món mà Tầng 1 chưa khoanh được khung, hệ thống tự động cắt vùng trung tâm đưa vào Tầng 2 để không bỏ sót kết quả.
* **Tối ưu hiệu năng trên di động:**
  * Chạy hoàn toàn trên **Background Isolate** (`compute` + `OrtSession.runAsync`) để giao diện không bị đơ/ANR.
  * Bật tăng tốc phần cứng **XNNPACK** và tối ưu hóa đồ thị `ortEnableAll` trên **ONNX Runtime Android**.
  * **Live Cache theo IoU (TTL 1.2 giây):** Khi quét trực tiếp và món ăn đứng yên (`IoU >= 0.72`), tái sử dụng kết quả Tầng 2 để tăng tốc độ phản hồi.
  * **Zero-Shutter-Lag (ZSL):** Bấm chụp ở chế độ Camera sẽ đóng băng khung hình tức thì rồi phân tích 2 tầng ở nền.

### 2.4. Công nghệ sử dụng (Tech Stack)

| Thành phần | Công nghệ / Thư viện |
| :--- | :--- |
| **Giao diện di động** | Flutter & Dart (`^3.14.0`), `material_ui: ^1.1.0` (Dark Theme), `CustomPainter` |
| **AI Inference (On-device)** | `onnxruntime: ^1.4.1`, `com.microsoft.onnxruntime:onnxruntime-android:1.15.1`, XNNPACK, Dart Isolate |
| **Mô hình AI** | RT-DETR (`food_rtdetr.onnx`) + Food-101 (`food101_classifier.onnx`) |
| **Camera & Xử lý ảnh** | `camera: ^0.12.2`, `image_picker: ^1.2.4`, `image: ^4.13.1` |
| **Lưu trữ cục bộ** | `sqflite: ^2.4.6` (SQLite), `path_provider: ^2.1.6`, từ điển JSON (`assets/data/nutrition.json`) |

---

## 3. Cấu trúc thư mục dự án

```text
food_vision_app/
├── docs/
│   ├── TAI_LIEU_HUONG_DAN.md              # Tài liệu hướng dẫn chi tiết
│   └── Slide_Thuyet_Trinh.pdf             # Slide thuyết trình (xuất từ Canva)
├── assets/
│   ├── data/
│   │   └── nutrition.json                 # Bảng tra cứu Calo, Protein, Carbs, Fat (110+ món)
│   └── models/
│       ├── labels.txt                     # Nhãn đối tượng Tầng 1 (COCO)
│       ├── food101_labels.txt             # Nhãn chi tiết 101 món ăn Tầng 2 (Food-101)
│       ├── food_rtdetr.onnx               # Model RT-DETR (tải ngoài và chép vào đây)
│       └── food101_classifier.onnx        # Model Food-101 (tải ngoài và chép vào đây)
├── lib/
│   ├── main.dart                          # Khởi tạo ứng dụng, theme tối & điều hướng 3 tab
│   ├── models/
│   │   ├── food_detection.dart            # Model DetectionResult, NutritionInfo, MealLogEntry
│   │   └── user_profile.dart              # Model UserNutritionProfile (BMI, BMR, TDEE) & DailyCalorieSummary
│   ├── services/
│   │   ├── rtdetr_detector_service.dart   # Pipeline chạy ONNX Runtime 2 tầng + Isolate + Cache
│   │   ├── rtdetr_postprocessor.dart      # Giải mã tensor đầu ra, lọc IoU, tiền xử lý YUV/NV21/BGRA
│   │   ├── nutrition_service.dart         # Nạp và tra cứu bảng dinh dưỡng JSON
│   │   ├── health_advisor.dart            # Phân loại mức lành mạnh & quy đổi phút đi bộ/chạy bộ
│   │   └── diary_database.dart            # SQLite lưu lịch sử bữa ăn & hồ sơ mục tiêu (version 2)
│   └── ui/
│       ├── theme/
│       │   └── app_theme.dart             # Bảng màu & ThemeData tối (Nutri AI Dark Theme)
│       ├── screens/
│       │   ├── camera_scan_screen.dart    # Tab Quét AI: Camera real-time, chụp ZSL, thanh ngưỡng
│       │   ├── gallery_detect_screen.dart # Tab Ảnh: Chọn thư viện / chụp ảnh, thống kê Macro
│       │   └── diary_screen.dart          # Tab Nhật ký: Đồng hồ Calo, BMI/TDEE, biểu đồ 7 ngày
│       └── widgets/
│           ├── bounding_box_painter.dart  # Vẽ khung Bounding Box, tên món, % & Calo
│           ├── health_advice_card.dart    # Thẻ gợi ý sức khỏe & quy đổi vận động
│           ├── save_meal_sheet.dart       # Bottom sheet chọn bữa ăn & khẩu phần (0.5x – 5.0x)
│           ├── goal_settings_sheet.dart   # Bottom sheet cài đặt thông số BMI / TDEE
│           └── weekly_calorie_chart.dart  # Biểu đồ cột thống kê 7 ngày bằng CustomPainter
└── android/
    └── app/build.gradle.kts               # minSdk = 24, onnxruntime-android:1.15.1
```

---

## 4. Yêu cầu môi trường (Prerequisites)

* **Flutter SDK:** 3.x trở lên (dự án phát triển với Dart SDK `^3.14.0`).
* **IDE:** Android Studio (cài sẵn plugin **Flutter** & **Dart**) hoặc VS Code.
* **Android Toolchain:**
  * Android SDK (`minSdk = 24`, hỗ trợ `compileSdk = 36`).
  * Java JDK 17.
  * Android NDK (cài qua *Tools → SDK Manager → SDK Tools → NDK (Side by side)*).
* **Thiết bị chạy thử:**
  * Khuyên dùng **điện thoại Android thật** (Android 7.0+) để test Camera Real-time mượt nhất.
  * Có thể dùng **Android Emulator** (`x86_64`) để test giao diện, ảnh tĩnh và nhật ký SQLite.
* **Lưu ý quan trọng trên Windows:**
  1. Bật **Developer Mode** trên Windows (`Win + R` → nhập `ms-settings:developers` → bật **On**) để hỗ trợ symlink khi Flutter build plugin.
  2. Đặt thư mục mã nguồn trong đường dẫn **không chứa dấu tiếng Việt** (ví dụ: `D:\LapTrinhDiDong\DoAnThuyetTrinh\food_vision_app`) để tránh lỗi biên dịch Gradle/Kotlin.

---

## 5. Hướng dẫn cài đặt & Chạy Demo

### Bước 1: Clone mã nguồn từ GitHub
```powershell
git clone https://github.com/KimNgan2050/DoAnThuyetTrinh.git
cd DoAnThuyetTrinh
```

### Bước 2: Tải 2 file mô hình AI (`.onnx`)
Do giới hạn dung lượng file của GitHub (< 100 MB), 2 file mô hình đã được cấu hình bỏ qua trong `.gitignore`. Bạn tải 2 file mô hình về từ Google Drive trước khi build:

* **Link tải 2 file mô hình (`.onnx`) trên Google Drive:**
  1. `food_rtdetr.onnx` (~21 MB — Model định vị RT-DETR `640×640`): [Tải food_rtdetr.onnx (Google Drive)](https://drive.google.com/file/d/1H5vYmsmZBzQ1XQWUU4iig96ignD2Cmkv/view?usp=sharing)
  2. `food101_classifier.onnx` (~89 MB — Model phân loại Food-101 `224×224`): [Tải food101_classifier.onnx (Google Drive)](https://drive.google.com/file/d/1WWnJTo_tC7iB7Lpx2d2nZb6Nxd_kxhZg/view?usp=sharing)

Sau khi tải xong, chép cả 2 file vào đúng thư mục:
```text
assets/models/
```

### Bước 3: Cài đặt các thư viện phụ thuộc
```powershell
flutter pub get
```

### Bước 4: Kết nối thiết bị Android
* **Cách A — Cắm dây USB:** Bật *Gỡ lỗi USB (USB Debugging)* trong *Tùy chọn nhà phát triển* trên điện thoại, cắm cáp và bấm **Cho phép**.
* **Cách B — Gỡ lỗi không dây qua Wi-Fi (Android 11+):**
  ```powershell
  adb pair <IP>:<PORT_GHEP_DOI>
  adb connect <IP>:<PORT_CHINH>
  ```
* Kiểm tra thiết bị đã sẵn sàng:
  ```powershell
  flutter devices
  ```

### Bước 5: Chạy ứng dụng (Khuyên dùng chế độ Release)
* Chạy trực tiếp trên điện thoại để đạt tốc độ AI tối ưu nhất (nhanh hơn bản Debug 5–10 lần):
  ```powershell
  flutter run --release
  ```
* Hoặc xuất file `.apk` cài đặt độc lập để mang đi demo:
  ```powershell
  flutter build apk --release
  ```
  File đầu ra nằm tại: `build/app/outputs/flutter-apk/app-release.apk`.

---

## 6. Hướng dẫn sử dụng các chức năng chính

### 6.1. Tab "Quét AI" — Nhận diện Camera Real-time & Chụp tức thì
1. Mở ứng dụng và cấp quyền **Camera** khi được hỏi.
2. Quan sát góc trên màn hình: khi hiện trạng thái xanh **`RT-DETR + Food101`** (hoặc **`RT-DETR ONNX`**), bộ não AI đã sẵn sàng.
3. Bạn có 2 chế độ thao tác:
   * **Quét liên tục (Real-time):** Bấm nút bật quét AI, hướng camera vào món ăn để app tự động vẽ khung, hiển thị tên món tiếng Việt, % độ tin cậy, Calo và chỉ số `FPS / ms`.
   * **Chụp phân tích tức thì (ZSL):** Bấm nút chụp tròn ở giữa để đóng băng khung hình và phân tích chính xác 2 tầng. Bấm **`Quét tiếp`** để quay lại camera live.
4. Dùng **thanh trượt Ngưỡng (`25% – 85%`)** để điều chỉnh độ nhạy nhận diện; bấm nút đổi camera để chuyển trước/sau.
5. Chạm nút **`+`** trên thẻ món ăn phía dưới để chọn khẩu phần và lưu vào nhật ký.

### 6.2. Tab "Ảnh" — Nhận diện từ ảnh tĩnh & Gợi ý sức khỏe
1. Chọn **`Chọn từ thư viện`** để lấy ảnh có sẵn trong máy hoặc **`Chụp ảnh`** mới.
2. App tự động khoanh vùng toàn bộ món ăn trong ảnh và hiển thị:
   * **4 thẻ tổng hợp dinh dưỡng:** `Calories (kcal)`, `Protein (g)`, `Carbs (g)`, `Fat (g)`.
   * **Thẻ Gợi ý sức khỏe & Vận động:** Phân loại mức độ (`Ít calo` • xanh mint / `Cân bằng` • vàng / `Giàu năng lượng` • đỏ), quy đổi sang **số phút đi bộ nhanh** & **chạy bộ**, kèm lời khuyên kết hợp thực phẩm lành mạnh.
   * **Danh sách từng món phát hiện:** Kèm nút **`+`** để lưu từng món vào nhật ký.

### 6.3. Tab "Nhật ký" — Cá nhân hóa BMI/TDEE & Biểu đồ 7 ngày
1. **Cài đặt mục tiêu cá nhân:**
   * Bấm nút **`Cài đặt mục tiêu`** ở góc trên phải.
   * Chọn Giới tính, điều chỉnh Chiều cao (`130–210 cm`), Cân nặng (`35–140 kg`), Độ tuổi, Mức vận động và Mục tiêu (*Giảm cân / Giữ dáng / Tăng cân*).
   * App tự tính **BMI** (kèm phân loại *Thiếu cân / Bình thường / Thừa cân / Béo phì*), **TDEE** theo công thức **Mifflin-St Jeor** và đề xuất lượng Calo mục tiêu mỗi ngày.
   * Khi tổng Calo nạp trong ngày vượt ngưỡng mục tiêu, cung tròn và nhãn trạng thái tự chuyển sang **màu đỏ cảnh báo `Vượt mục tiêu +... kcal`**.
2. **Xem lịch sử & Biểu đồ 7 ngày:**
   * Dùng nút **`<`** / **`>`** hoặc chạm vào ô ngày để mở lịch chọn ngày bất kỳ.
   * Quan sát **Biểu đồ cột thống kê 7 ngày** (có đường nét đứt `Mục tiêu` và giá trị trung bình `TB: ... kcal`), có thể **chạm trực tiếp vào từng cột ngày** để xem chi tiết các món đã ăn trong ngày đó.
   * Bấm biểu tượng thùng rác cạnh từng món để xóa bản ghi khỏi SQLite.

---

## 7. Xử lý một số lỗi thường gặp (Troubleshooting)

| Hiện tượng | Nguyên nhân | Cách khắc phục |
| :--- | :--- | :--- |
| Báo *"Chưa tìm thấy food_rtdetr.onnx"* hoặc không nhận diện được | Chưa chép đủ 2 file `.onnx` vào `assets/models/`, hoặc vừa chép file nhưng chỉ bấm Hot Restart | Kiểm tra đúng tên `food_rtdetr.onnx` và `food101_classifier.onnx` trong `assets/models/`, sau đó bấm **Stop** và chạy lại (`flutter run --release`). |
| Build Gradle báo lỗi đường dẫn / Kotlin incremental cache trên Windows | Thư mục cha có dấu tiếng Việt hoặc chưa bật Developer Mode | Đặt project trong đường dẫn không dấu (VD: `D:\LapTrinhDiDong\...`), bật Windows Developer Mode và chạy `flutter clean`. |
| Mở Emulator bị treo `unauthorized` | ADB chưa bắt tay được với máy ảo | Chạy `adb kill-server` rồi kiểm tra lại `adb devices` đến khi hiện `device`. |
| Tắt Wi-Fi trên điện thoại để test Offline nhưng app bị đứng | Đang chạy ở chế độ Debug qua Wi-Fi (cần kết nối máy tính), hoặc chọn nhầm ảnh trên mây Google Photos | Chạy cài đặt bằng bản `--release`, ngắt Terminal (`q`), mở app trực tiếp từ icon màn hình và chọn ảnh nằm sẵn trong bộ nhớ máy / chụp trực tiếp. |

---

## 8. Tài liệu đính kèm & Hướng phát triển

* **Slide thuyết trình:** [docs/Slide_Thuyet_Trinh.pdf](Slide_Thuyet_Trinh.pdf)
* **Hướng phát triển tương lai:**
  1. Lượng tử hóa mô hình sang **INT8** để giảm dung lượng file `.onnx` và tăng tốc FPS hơn nữa trên máy tầm trung.
  2. Huấn luyện bổ sung tập dữ liệu chuyên biệt cho các **món ăn thuần Việt** (*cơm tấm, bún bò, bánh cuốn, bún đậu...*).
  3. Ước lượng khối lượng thực phẩm theo kích thước thực (Depth Estimation) để quy đổi Calo sát với khẩu phần thực tế hơn mức chuẩn `100g`.
