# DrivePilot V4.4 — kiểm tra điều hướng (không chạm dữ liệu thật)

1. Chạy `Run-Offline-Tests.cmd`. Phải **PASS** trình phân tích cú pháp PowerShell 5.1 và offline test.
2. Menu chính `0` phải thoát. Tại menu con `0` chỉ quay lại một cấp.
3. Vào `14`, nhập `0`: không đổi link đã lưu, về thẳng menu chính (không đòi bấm Enter thêm).
4. Vào `15`, nhập `0`: không đổi thư mục nguồn; test tiếp `B` → Cancel, giữ nguyên đường dẫn.
5. Với **thư mục mẫu nhỏ**, vào `17` → `0`: về menu chính, không upload.
6. Vào `17` → `1` → `0`: trở về chọn cách sắp xếp; thêm `0`: về menu chính.
7. Vào `17` → `1` → `2` → `0`: trở về chọn thao tác, chưa upload. Chọn `1` dry-run, kết thúc phải về chọn thao tác; `0` quay về chọn cách sắp xếp.
8. Vào `17` → `1` → `2` → Enter: không upload, trở về thao tác.
9. Với dữ liệu mẫu đã upload và xác minh MD5, vào `6`: tại màn hình báo cáo nhập `0` → về menu chính, không dọn.
10. Vào `6`: báo cáo Enter → chọn cách dọn `0` → quay lại báo cáo, không dọn.
11. Vào `6`: báo cáo Enter → chọn `1` (Thùng rác) → tại xác nhận nhập `0` → quay lại chọn cách dọn, không dọn.
12. Chọn Enter tại bước chọn cách dọn/xác nhận → hủy toàn bộ, không dọn.
13. Kiểm tra lại các chức năng 4, 5, 6, 17 với file vô hại nếu cần, không dùng ngay dataset nghiên cứu.

Giới hạn: các kiểm tra nội bộ trên môi trường tạo ZIP là kiểm tra tĩnh; hành vi `Read-Host`, Recycle Bin, Rclone và giao diện CMD cần được thử trên Windows.
