# DrivePilot v4.4

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![PowerShell 5.1+](https://img.shields.io/badge/Windows_PowerShell-5.1%2B-blue.svg)](#1-quick-setup-on-a-new-windows-pc)
[![Rclone](https://img.shields.io/badge/Rclone-v1.75.2%2B-blueviolet.svg)](https://rclone.org/)

[🇺🇸 English](#-english) | [🇻🇳 Tiếng Việt](#-tiếng-việt)

---

## 🇺🇸 English

**DrivePilot v4.4** is a safe, interactive Windows PowerShell 5.1+ & Rclone tool for automating **Google Drive uploads → dual MD5 integrity audits → safe local cleanup**. It never runs destructive remote commands (`sync`, `move`, `delete`, or `dedupe`) on your Google Drive and defaults local cleanup to the **Windows Recycle Bin**.

### 1. Quick Setup on a New Windows PC

Open **PowerShell** on any Windows 10/11 PC and paste:

```powershell
git clone https://github.com/phamhungcrab/DrivePilot.git
cd DrivePilot
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-DrivePilot.ps1
```

What `Setup-DrivePilot.ps1` automatically does:
1. **Installs Rclone (portable)**: Auto-downloads `rclone.exe` (`v1.75.2`) from official `downloads.rclone.org` into the project folder if `rclone` is not installed yet (or install globally anytime with `winget install Rclone.Rclone`).
2. **Connects Google Drive**: Opens `rclone config` if remote `gdrive:` is missing — just press `n` → name it **`gdrive`** → choose **`drive`** → sign in via your browser.
3. **Verifies readiness**: Runs offline PowerShell AST syntax checks and 18 built-in self-tests so you are ready to launch.

Optional non-interactive folder setup in a single command:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-DrivePilot.ps1 -Source "D:\MyData" -DriveFolderUrl "https://drive.google.com/drive/folders/<FOLDER_ID>"
```

### 2. How to Use

Double-click `Start-DrivePilot.cmd` in File Explorer, or launch from PowerShell:

```powershell
.\Start-DrivePilot.cmd
# or:
powershell -NoProfile -ExecutionPolicy Bypass -File .\DrivePilot.ps1
```

#### Core 3-Step Safe Workflow (DrivePilot v4.4)
1. **Configure & Preflight**: Choose `15` to set your local Source folder (paste a path or type `B` to browse), `14` to paste your Google Drive Folder URL (saved automatically to `DrivePilot.settings.json`), and `7` (or `2`) to check Drive connectivity and folder sizes.
2. **Upload Safely**: Choose `1` for a dry-run preview, `4` to upload top-level files (`--checksum --immutable`), or `17` for the recursive folder-tree upload wizard (preserves subfolders, never deletes local files, and prompts OAuth reconnect automatically if expired).
3. **Verify MD5 & Safe Local Cleanup**: Choose `3` (one-way checksum compare) or `10` (standalone `.html` / `.csv` MD5 audit report), then `6` (audit & clean) or `5` (upload + audit + clean) to remove **only** 100% MD5-matched local files — defaulting to **Windows Recycle Bin** (`16` opens Recycle Bin to restore) or explicit Permanent Delete. Press `0` at any submenu to go back safely one step (`0` at Main Menu exits).

#### CLI Flags & Offline Tests

| Script | Flag | Description |
| :--- | :--- | :--- |
| `DrivePilot.ps1` | `-Source "<path>"` | Override the local source directory for the current session. |
| `DrivePilot.ps1` | `-RclonePath "<path>"` | Specify a custom path to `rclone.exe`. |
| `DrivePilot.ps1` | `-SelfTest` | Run 18 offline unit/self-tests without calling Rclone or touching user files. |
| `Setup-DrivePilot.ps1` | `-RcloneVersion "v1.75.2"` / `-SkipConfig` | Pin portable Rclone version or skip interactive `rclone config` during CI/offline setup. |

Run all offline syntax & self-tests anytime:

```powershell
.\Run-Offline-Tests.cmd
```

### 3. Repository Structure

```text
DrivePilot/
├── DrivePilot.ps1                # Main interactive app (MD5 audit, HTML/CSV reports, Recycle Bin cleanup)
├── Start-DrivePilot.cmd          # UTF-8 double-click & CLI launcher for DrivePilot.ps1
├── Setup-DrivePilot.ps1          # One-command bootstrapper (portable Rclone + gdrive config + tests)
├── Check-DrivePilot-Syntax.ps1   # Static PowerShell 5.1 AST syntax validator
├── Run-Offline-Tests.cmd         # Runs syntax check + 18 offline self-tests
├── CHANGELOG.md                  # Release history & v4.4 navigation notes
├── TEST_PLAN.md                  # Manual QA & submenu back-navigation test plan
├── SHA256SUMS.txt                # SHA-256 integrity checksums for release files
├── LICENSE                       # MIT License
├── .gitignore                    # Excludes OAuth configs, local settings, logs, and binaries
├── README.md                     # Bilingual documentation (EN / VI)
│
├── DrivePilot.settings.json      # [gitignored] Saved local SourcePath & DriveFolderUrl
├── DrivePilot_Reports/           # [gitignored] Local HTML/CSV MD5 audit reports & upload logs
└── rclone-v1.75.2-windows-amd64/ # [gitignored] Auto-downloaded portable rclone.exe folder
```

### 4. Security & License

- **Zero Credential Leaks**: OAuth credentials in `%APPDATA%\rclone\rclone.conf`, local folder paths in `DrivePilot.settings.json`, audit logs in `DrivePilot_Reports/`, and `rclone.exe` binaries are excluded via `.gitignore` and never tracked by Git.
- **License**: Distributed under the **MIT License**. See [`LICENSE`](LICENSE) for details.

---

## 🇻🇳 Tiếng Việt

**DrivePilot v4.4** là bộ công cụ giao diện menu tương tác trên **Windows PowerShell 5.1+** kết hợp **Rclone**, giúp tự động hóa quy trình **tải dữ liệu lên Google Drive → kiểm toán toàn vẹn MD5 hai chiều → dọn dẹp an toàn file nguồn đã khớp**. Công cụ tuyệt đối không gọi lệnh xóa/đồng bộ ngược (`sync`, `move`, `delete`, `dedupe`) làm mất dữ liệu trên Google Drive và mặc định ưu tiên đưa file nguồn vào **Thùng rác Windows (Recycle Bin)**.

### 1. Cài đặt nhanh trên máy Windows mới

Mở **PowerShell** trên máy Windows 10/11 mới và dán cụm lệnh sau:

```powershell
git clone https://github.com/phamhungcrab/DrivePilot.git
cd DrivePilot
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-DrivePilot.ps1
```

Script `Setup-DrivePilot.ps1` sẽ tự động thực hiện 3 bước:
1. **Tải Rclone tự động**: Tự tải bản portable `rclone.exe` (`v1.75.2`) chính thức từ `downloads.rclone.org` nếu máy chưa cài `rclone` (hoặc bạn có thể cài toàn cục qua `winget install Rclone.Rclone`).
2. **Kết nối Google Drive**: Tự mở `rclone config` nếu chưa có remote `gdrive:` — bạn chỉ cần nhập `n` → đặt tên **`gdrive`** → chọn **`drive`** → đăng nhập tài khoản Google trên trình duyệt.
3. **Kiểm tra sẵn sàng**: Chạy kiểm tra cú pháp AST và 18 bài tự kiểm thử offline trước khi bắt đầu sử dụng.

Tùy chọn cấu hình sẵn thư mục nguồn và link Google Drive bằng 1 dòng lệnh không cần tương tác:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-DrivePilot.ps1 -Source "D:\MyData" -DriveFolderUrl "https://drive.google.com/drive/folders/<FOLDER_ID>"
```

### 2. Hướng dẫn sử dụng

Nhấp đúp vào `Start-DrivePilot.cmd` hoặc chạy từ PowerShell:

```powershell
.\Start-DrivePilot.cmd
# hoặc:
powershell -NoProfile -ExecutionPolicy Bypass -File .\DrivePilot.ps1
```

#### Quy trình 3 bước an toàn trong DrivePilot v4.4
1. **Cấu hình & Kiểm tra kết nối**: Chọn `15` để đặt thư mục nguồn trên máy (dán đường dẫn hoặc gõ `B` để duyệt thư mục), `14` để dán link thư mục Google Drive (tự động lưu vào `DrivePilot.settings.json`), và `7` (hoặc `2`) để kiểm tra kết nối cùng dung lượng.
2. **Upload an toàn**: Chọn `1` để chạy thử (`dry-run`), `4` để tải lên các file cấp gốc (`--checksum --immutable`), hoặc `17` để mở thuật sĩ tải lên đệ quy nguyên cây thư mục (giữ nguyên 100% file trên máy, tự nhắc đăng nhập lại nếu OAuth hết hạn).
3. **Đối chiếu MD5 & Dọn file nguồn an toàn**: Chọn `3` (đối chiếu checksum) hoặc `10` (xuất báo cáo kiểm toán MD5 `.html` / `.csv` độc lập), sau đó dùng `6` (kiểm toán & dọn file) hoặc `5` (upload + kiểm toán + dọn file) để chỉ dọn những file trên máy đã khớp 100% mã băm MD5 trên Drive — mặc định chọn **Thùng rác Windows** (`16` mở nhanh Thùng rác để khôi phục) hoặc Xóa vĩnh viễn có xác nhận. Nhập `0` ở bất kỳ menu con nào để quay lại an toàn 1 bước trước đó (`0` tại Menu chính để thoát).

#### Tham số CLI & Kiểm thử Offline

| Script | Tham số | Công dụng |
| :--- | :--- | :--- |
| `DrivePilot.ps1` | `-Source "<đường_dẫn>"` | Ghi đè thư mục nguồn trên máy cho phiên chạy hiện tại. |
| `DrivePilot.ps1` | `-RclonePath "<đường_dẫn>"` | Chỉ định đường dẫn tùy chỉnh tới `rclone.exe`. |
| `DrivePilot.ps1` | `-SelfTest` | Chạy 18 bài tự kiểm thử offline (không gọi Rclone, không chạm dữ liệu thật). |
| `Setup-DrivePilot.ps1` | `-RcloneVersion "v1.75.2"` / `-SkipConfig` | Chọn phiên bản Rclone portable hoặc bỏ qua bước mở `rclone config`. |

Chạy trọn bộ kiểm tra cú pháp và kiểm thử offline bất cứ lúc nào:

```powershell
.\Run-Offline-Tests.cmd
```

### 3. Cấu trúc thư mục

```text
DrivePilot/
├── DrivePilot.ps1                # Ứng dụng chính (Kiểm toán MD5, báo cáo HTML/CSV, dọn vào Recycle Bin)
├── Start-DrivePilot.cmd          # Launcher khởi chạy nhanh giao diện UTF-8 (nhấp đúp hoặc CLI)
├── Setup-DrivePilot.ps1          # Script cài đặt tự động 1 lệnh trên máy mới
├── Check-DrivePilot-Syntax.ps1   # Công cụ kiểm tra cú pháp tĩnh PowerShell 5.1 AST
├── Run-Offline-Tests.cmd         # Chạy kiểm tra cú pháp + 18 bài Self-Test offline
├── CHANGELOG.md                  # Lịch sử phiên bản & cải tiến điều hướng v4.4
├── TEST_PLAN.md                  # Kịch bản kiểm thử điều hướng và an toàn dữ liệu
├── SHA256SUMS.txt                # Bảng mã băm SHA-256 kiểm tra tính toàn vẹn bộ mã nguồn
├── LICENSE                       # Giấy phép nguồn mở MIT
├── .gitignore                    # Loại trừ cấu hình cá nhân, khóa OAuth, báo cáo và file thực thi
├── README.md                     # Tài liệu hướng dẫn song ngữ Anh - Việt
│
├── DrivePilot.settings.json      # [gitignored] File lưu cấu hình thư mục nguồn & link Drive cục bộ
├── DrivePilot_Reports/           # [gitignored] Thư mục chứa báo cáo kiểm toán HTML/CSV & nhật ký chạy
└── rclone-v1.75.2-windows-amd64/ # [gitignored] Thư mục chứa rclone.exe bản portable tải tự động
```

### 4. Bảo mật & Giấy phép

- **Bảo vệ thông tin nhạy cảm**: Tệp cấu hình OAuth của Rclone tại `%APPDATA%\rclone\rclone.conf`, đường dẫn cá nhân trong `DrivePilot.settings.json`, nhật ký/báo cáo trong `DrivePilot_Reports/` và bộ chạy `rclone.exe` đều được chặn bởi `.gitignore`, đảm bảo không bao giờ lộ thông tin xác thực lên GitHub.
- **Giấy phép**: Phát hành theo giấy phép **MIT License** (xem chi tiết tại [`LICENSE`](LICENSE)).
