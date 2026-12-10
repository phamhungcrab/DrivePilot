# DrivePilot V4.4 — Back/Navigation

- `0` trong **menu chính**: thoát ứng dụng; trong **menu con**: quay lại một bước, không thoát.
- Số `17` có điều hướng nhiều cấp: chọn cách sắp xếp → xem trước/upload/đối chiếu → xác nhận upload. Gõ `0` tại lựa chọn thao tác quay lại chọn cách sắp xếp; gõ `0` tại xác nhận upload quay lại thao tác, không upload. Sau dry-run, menu thao tác mở lại, có thể chọn `2` để upload. Sau upload, có thể chọn `0` để quay lại thao tác mà không kiểm tra.
- Số `5/6`: tại báo cáo `0` về menu chính; tại chọn cách dọn `0` về báo cáo; tại xác nhận xóa `0` quay lại chọn cách dọn. `ENTER` khi chọn cách dọn hoặc xác nhận vẫn là **hủy toàn bộ** để bảo vệ dữ liệu.
- Số `14/15`: `0` hoặc Enter hủy thay đổi và quay lại menu chính; không xóa cấu hình đã lưu.
- Các màn hình xem log/báo cáo: `0` quay lại menu chính; trình đơn chính chỉ cần hiển thị lại, không bắt nhấn Enter thêm sau khi đã gõ `0`.
- Thêm helper `Is-BackChoice`, kiểm tra đơn giản trong `-SelfTest`, thông báo phân biệt `BACK` và `HUY`.
- **Không thay đổi** lệnh Rclone copy/check, cơ chế MD5, lựa chọn Thùng rác/xóa vĩnh viễn hoặc cấu hình Google Drive đã lưu.

Không hỗ trợ phím `0` **trong lúc Rclone đang upload/quét** (không có câu hỏi nhập lựa chọn); theo màn hình dùng Ctrl+C để dừng nếu cần.
