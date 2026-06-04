# cloudflare-ufw

Đồng bộ rule **UFW** để chỉ cho phép truy cập đến từ dải IP của **Cloudflare**.
Dùng khi web server của bạn nằm sau Cloudflare và bạn muốn chặn mọi kết nối
trực tiếp không đi qua Cloudflare.

Script được thiết kế theo hướng **production-grade**:

- **Idempotent** — mỗi lần chạy sẽ thay thế đúng các rule do chính nó tạo ra,
  nên chạy lại định kỳ qua cron mà không bị tích tụ rule rác.
- **Fail-closed** — nếu không tải được danh sách IP, các rule hiện có được giữ
  nguyên (không xóa nhầm gây lockout, cũng không để firewall hở).
- **Validated** — mọi dải IP đều được kiểm tra định dạng CIDR trước khi đưa vào UFW.

---

## Yêu cầu

- `bash`, `curl`, `ufw`
- Quyền `root` (chạy qua `sudo`)

---

## Chuẩn bị UFW (chỉ làm một lần)

> ⚠️ **Quan trọng:** Allow SSH *trước khi* enable firewall để tránh tự khóa
> mình ra khỏi server.

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow from 192.168.1.0/24   # cho phép LAN nội bộ (đổi theo mạng của bạn)
sudo ufw allow ssh                   # cho phép SSH
sudo ufw enable
```

Kiểm tra trạng thái bất kỳ lúc nào:

```bash
sudo ufw status verbose
```

---

## Cài đặt

```bash
curl -sO https://raw.githubusercontent.com/kjvfghkrgs/cloudflare-ufw/master/cloudflare-ufw.sh
chmod +x cloudflare-ufw.sh
sudo ./cloudflare-ufw.sh
```

Script sẽ tải dải IPv4 + IPv6 hiện tại của Cloudflare, dọn các rule cũ do nó
quản lý, rồi cài rule mới và reload UFW.

---

## Cấu hình

Tùy chỉnh qua biến môi trường:

| Biến          | Mặc định           | Mô tả                                       |
| ------------- | ------------------ | ------------------------------------------- |
| `CF_PORTS`    | *(tất cả port)*    | Giới hạn theo port, ví dụ `80,443`          |
| `CF_PROTO`    | `tcp`              | Giao thức                                   |
| `CF_COMMENT`  | `cloudflare-ufw`   | Nhãn đánh dấu rule do script quản lý         |
| `CF_IPV4_URL` | URL Cloudflare v4  | Nguồn dải IPv4                               |
| `CF_IPV6_URL` | URL Cloudflare v6  | Nguồn dải IPv6                               |

Ví dụ — chỉ mở HTTP/HTTPS:

```bash
sudo CF_PORTS=80,443 ./cloudflare-ufw.sh
```

Xem trợ giúp:

```bash
./cloudflare-ufw.sh --help
```

---

## Tự động cập nhật (cron)

Dải IP Cloudflare thay đổi theo thời gian. Cập nhật hàng tuần:

```bash
sudo crontab -e
```

Thêm dòng (chạy 0h thứ Hai hằng tuần):

```cron
0 0 * * 1 CF_PORTS=80,443 /root/cloudflare-ufw.sh >/dev/null 2>&1
```

Vì script là idempotent, lần chạy sau sẽ thay thế gọn gàng rule của lần trước.

---

## Các lệnh UFW hữu ích

```bash
sudo ufw status numbered        # liệt kê rule kèm số thứ tự
sudo ufw delete 34              # xóa rule theo số
```

Xóa toàn bộ rule do script này tạo:

```bash
sudo ufw status numbered | grep '# cloudflare-ufw'
# rồi ufw delete theo số (từ lớn đến nhỏ)
```

---

## Ghi nhận

Concept gốc [được phát triển bởi Leow Kah Man](https://www.leowkahman.com/2016/05/02/automate-raspberry-pi-ufw-allow-cloudflare-inbound/).
Phát hành theo giấy phép [Apache 2.0](LICENSE).
