# Checkpoint VPN Auto Reconnect

Tự **xoá site → thêm lại site → login lại** Check Point Endpoint Security (dùng `trac.exe`),
tự chạy khi máy wake từ sleep, thoát Modern Standby, đăng nhập hoặc mở khoá.

## Tải về

**[Tải CheckpointVPN-Setup-1.0.1.exe](https://github.com/renoloty/CheckpointAutoVPN/releases/download/v1.0.1/CheckpointVPN-Setup-1.0.1.exe)** (Windows, khoảng 53 MB) · [Tất cả bản phát hành](https://github.com/renoloty/CheckpointAutoVPN/releases)

- Máy cần cài sẵn Check Point Endpoint Security (có `trac.exe`).
- Bộ cài chưa ký số nên Windows SmartScreen có thể cảnh báo.
- SHA-256: `197F08C3F9CF13C11AA29167BD2E3FBB187E5A47405402339DA405E47ACFEAEF`

Repo này chứa **bản script PowerShell**. Bộ cài 1.0.1 là ứng dụng Python/PySide6 riêng,
mã nguồn của nó chưa có trong repo. Phần hướng dẫn bên dưới dành cho bản script.

## Cách dùng nhanh (GUI)

Double-click **`Checkpoint VPN.vbs`** → nhập Site, ID, mật khẩu → **Lưu & Kết nối lại**.
Thông tin được nhớ cho lần sau. Tích **"Tự kết nối lại khi wake…"** để bật tự chạy.
Nút X / thu nhỏ = ẩn xuống khay hệ thống (icon khiên); thoát bằng chuột phải icon → Thoát.

## Cài bằng dòng lệnh (không cần nếu dùng GUI)

```powershell
cd "<thư mục chứa script>"
powershell -ExecutionPolicy Bypass -File .\Reconnect-CheckpointVPN.ps1 -Setup
powershell -ExecutionPolicy Bypass -File .\Install-AutoReconnect.ps1
```

`-Setup` hỏi: địa chỉ site, tên hiển thị, kiểu xác thực (mặc định `username-password`),
fingerprint (có thể bỏ trống), username, mật khẩu. Mật khẩu lưu trong `password.dat`,
mã hoá DPAPI — chỉ đúng tài khoản Windows của bạn trên máy này giải mã được.

## Dùng tay

| Lệnh | Tác dụng |
|---|---|
| `.\Reconnect-CheckpointVPN.ps1` | Reconnect nếu đang không Connected |
| `.\Reconnect-CheckpointVPN.ps1 -Force` | Ép xoá + thêm + login lại |
| `.\Reconnect-CheckpointVPN.ps1 -Setup` | Đổi site / user / mật khẩu (khi đổi pass công ty) |
| `.\Install-AutoReconnect.ps1 -Uninstall` | Gỡ task tự chạy |

Log ở `reconnect.log` (mật khẩu được che `******`).

## Lưu ý
- Nếu công ty dùng OTP / MFA / chứng chỉ thì không login tự động hoàn toàn được — script chỉ hợp với user + password.
- Trong lúc `trac connect` chạy (vài giây), mật khẩu nằm trên dòng lệnh của tiến trình `trac.exe` — đây là giới hạn của `trac`.
- Lần `-Setup` đầu nên để trống Fingerprint; nếu `create` báo lỗi chứng chỉ, lấy fingerprint từ GUI Check Point (Sites → Properties) rồi `-Setup` lại.
