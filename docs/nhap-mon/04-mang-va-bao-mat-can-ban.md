# Nhập môn 4 — Mạng và bảo mật căn bản

> Bài nhập môn cho người chưa học về mạng hay bảo mật. Viết 2026-11-30 · Ví dụ lấy từ bản cài kagent của repo. Nên đọc [nhập môn 2](02-kubernetes-tu-so-0.md) trước để biết Pod, Service, namespace.

**Đọc xong bài này bạn trả lời được**

1. Một chương trình gọi chương trình khác qua mạng thế nào: địa chỉ, cổng, DNS, request/response.
2. HTTP, HTTPS, gRPC khác nhau ra sao; mã trạng thái như 403, 404, 429, 503 nghĩa là gì.
3. TLS, chứng chỉ, mTLS là gì — vì sao một bên thứ ba có thể "mở thư" giữa đường.
4. Gateway, proxy, ingress, egress, "mặc định chặn" là gì.
5. Xác thực khác phân quyền thế nào; Secret, token, JWT là gì.

**Cần biết trước:** [nhập môn 2](02-kubernetes-tu-so-0.md) (Pod, Service, namespace).

---

<a id="goi-qua-mang"></a>

## 1. Gọi nhau qua mạng: địa chỉ, cổng, DNS

> **Nói đơn giản.** Gọi một chương trình qua mạng giống **gửi thư cho một phòng trong một toà nhà**: cần **địa chỉ toà nhà** (địa chỉ IP), **số phòng** (cổng — port), và thường bạn chỉ nhớ **tên** chứ không nhớ địa chỉ, nên phải tra **danh bạ** (DNS). Bạn gửi một lá thư (**request** — yêu cầu), bên kia gửi lại thư trả lời (**response** — phản hồi).

| Khái niệm | Hình dung | Ví dụ |
|---|---|---|
| **Địa chỉ IP** | địa chỉ toà nhà | `192.168.1.202` (một node homelab) |
| **Cổng (port)** | số phòng trong toà nhà | `8083` (controller kagent), `443` (HTTPS), `80` (HTTP) |
| **DNS** | danh bạ: tra tên ra địa chỉ | `kagent-controller.kagent.svc.cluster.local` → địa chỉ của Service |
| **Request / response** | thư gửi đi / thư trả lời | "cho tôi danh sách Session" / danh sách |

```mermaid
sequenceDiagram
    participant A as Chương trình A
    participant D as DNS (danh bạ)
    participant B as Chương trình B (cổng 8083)
    A->>D: kagent-controller.kagent.svc.cluster.local là ở đâu?
    D-->>A: 10.110.39.113
    A->>B: request gửi tới 10.110.39.113:8083
    B-->>A: response
```

Trong Kubernetes, mỗi Service có tên DNS dạng `<tên>.<namespace>.svc.cluster.local`. Chương trình trong cluster gọi nhau bằng tên này. **Tên đầy đủ** quan trọng: lab 21 thấy sandbox của agent không tra được tên viết tắt (`lab21-mcp.lab21`), làm agent mất dụng cụ mà không báo lỗi gì.

---

<a id="http"></a>

## 2. HTTP, HTTPS, gRPC và mã trạng thái

> **Nói đơn giản.** **HTTP** là "cách viết thư" phổ biến nhất trên mạng: mỗi lá thư có dòng đầu (muốn làm gì, ở đâu), vài dòng **header** (ghi chú trên phong bì: ai gửi, chìa khoá…) và phần thân. Phản hồi luôn kèm một **mã trạng thái** ba chữ số cho biết kết quả. **gRPC** là một cách khác, giống **gọi điện thoại hỏi một chức năng cụ thể** ("gọi hàm `GetSession` với mã X"), nhanh và chặt chẽ hơn — kagent dùng cả hai.

Mã trạng thái hay gặp trong tài liệu này:

| Mã | Nghĩa | Gặp ở đâu |
|---|---|---|
| `200` | thành công | mọi lời gọi bình thường |
| `401` | chưa xác thực — "anh là ai?" | MCP server cần token |
| `403` | bị cấm — "biết anh là ai, nhưng không được phép" | docs nói egress gateway trả 403 khi chặn |
| `404` | không tìm thấy | model không tồn tại, đường dẫn sai |
| `429` | gửi quá nhiều, vượt hạn mức | quota Gemini (nhập môn 3) |
| `503` | bên kia đang quá tải hoặc tạm hỏng | Gemini "high demand"; gateway lỗi cài đặt |

**Header** đáng nhớ:

- `Authorization: Bearer <token>` — kèm token xác thực (mục 5).
- `x-goog-api-key: <key>` — API key của Gemini.
- `X-User-Id: <tên>` — ở chế độ không an toàn của kagent, người gọi tự khai mình là ai bằng header này.

gRPC trong kagent: các "dịch vụ" như `SessionService`, `ScheduledRunService` có các "hàm" như `CreateSessionShare`, `TriggerScheduledRun`. Công cụ `grpcurl` gọi các hàm này từ dòng lệnh — các lab dùng nó thường xuyên.

---

<a id="tls"></a>

## 3. HTTPS, TLS và chứng chỉ

> **Nói đơn giản.** HTTP thường giống **bưu thiếp**: ai cầm được trên đường đều đọc được. **HTTPS** = HTTP bọc trong **TLS** — như **phong bì niêm phong**: chỉ người nhận mở được, và người gửi biết chắc mình đang gửi đúng người. Để biết "đúng người", bên nhận trình một **chứng chỉ** (certificate) — như **chứng minh thư** do một **nơi cấp đáng tin** (CA — Certificate Authority) đóng dấu.

- **Chứng chỉ** ghi: tên chủ (ví dụ `generativelanguage.googleapis.com`), hạn dùng, và chữ ký của CA.
- **CA** là "cơ quan cấp chứng minh thư". Máy tính tin một danh sách CA có sẵn; chứng chỉ do CA khác ký thì bị từ chối. Danh sách CA mà một chương trình tin gọi là **trust bundle** (bó tin cậy).
- **mTLS** (mutual TLS — TLS hai chiều): **cả hai bên** cùng trình chứng chỉ. Bên nhận biết chắc ai đang gọi mình. Trong kagent, router và Worker nói chuyện bằng mTLS; mỗi Actor có chứng chỉ riêng.

```mermaid
sequenceDiagram
    participant A as Agent (client)
    participant G as Egress gateway
    participant S as api.gemini (server)
    A->>G: mở TLS tới "generativelanguage.googleapis.com"
    G-->>A: trình chứng chỉ DO GATEWAY TỰ KÝ cho tên đó<br>(agent tin vì kagent cài CA của gateway vào sandbox)
    A->>G: request (gateway đọc được nội dung)
    G->>S: mở TLS mới tới server thật, chèn API key thật
    S-->>G: response
    G-->>A: response
```

Sơ đồ trên là kỹ thuật **giải mã giữa đường** (MITM — man in the middle). Bình thường đó là kiểu tấn công; ở kagent nó được dùng **có chủ đích**: egress gateway phải đọc được yêu cầu thì mới kiểm và chèn credential được. Đổi lại, nội dung yêu cầu tồn tại dạng đọc được ở gateway trong lúc kiểm — gateway là điểm nhạy cảm (chương 10). Vì thế mỗi phòng agent được cài sẵn CA của gateway qua các biến như `SSL_CERT_FILE`, và kagent cấm bạn ghi đè các biến này.

---

<a id="gateway"></a>

## 4. Gateway, proxy, vào và ra, mặc định chặn

> **Nói đơn giản.** **Gateway** (cổng) hay **proxy** (người chuyển hộ) là một **trạm kiểm soát** đứng giữa: mọi thư đi qua đó, trạm có thể kiểm, chặn, ghi sổ hoặc sửa phong bì. **Ingress** là chiều **vào** (từ ngoài vào trong), **egress** là chiều **ra** (từ trong ra ngoài). **Mặc định chặn** (default-deny) nghĩa là: không có trong danh sách cho phép thì không được đi — như toà nhà chỉ cho khách có tên trong danh sách lên lầu.

```mermaid
flowchart LR
    OUT1["Người gọi"] -->|"ingress — chiều vào"| R["Bộ định tuyến<br>(atenet-router)"]
    R --> W["Actor của agent"]
    W -->|"egress — chiều ra"| E["Egress gateway<br>(atenet-egress)"]
    E -->|"có trong danh sách"| OK["api Gemini,<br>MCP server được phép"]
    E -.->|"không có trong danh sách"| NO["bị chặn"]
```

- **Danh sách cho phép** (allowlist) của kagent ghi theo **origin** = giao thức + tên máy + cổng, ví dụ `https://pypi.org` (cổng 443 mặc định).
- **Wildcard** `*.github.com` khớp **đúng một** nhãn bên trái: `api.github.com` khớp; `github.com` và `a.b.github.com` thì không (lab 34 kiểm đúng như vậy).
- **NetworkPolicy** (nhập môn 2) là "hàng rào" của Kubernetes quyết định Pod nào được nói chuyện với Pod nào.
- Một cách chặn khác là chặn ngay ở **DNS**: tên không được phép thì tra DNS không ra địa chỉ (`Name or service not known`). Bản cài kagent của repo chặn kiểu này, nên lần bị chặn không để lại dòng nhật ký nào ở gateway (chương 08).

---

<a id="xac-thuc"></a>

## 5. Xác thực, phân quyền, bí mật, token

> **Nói đơn giản.** **Xác thực** (authentication) trả lời "**bạn là ai?**" — như kiểm chứng minh thư ở cổng. **Phân quyền** (authorization) trả lời "**bạn được làm gì?**" — như thẻ ghi rõ được vào tầng nào. Hai việc khác nhau: biết bạn là ai chưa có nghĩa là bạn được làm mọi thứ. **Bí mật** (secret) là những thứ như mật khẩu, chìa khoá API — phải cất kỹ. **Token** là **vé có đóng dấu**: chứng minh bạn đã được xác thực, thường có **hạn dùng**.

| Khái niệm | Hình dung | Trong kagent |
|---|---|---|
| **Xác thực** | kiểm chứng minh thư | chế độ `insecure` (mặc định): **không kiểm**, người gọi tự khai tên qua `X-User-Id`; chế độ `trusted-proxy`: đọc tên từ token do một proxy phía trước đã kiểm |
| **Phân quyền** | thẻ ghi được vào đâu | Kubernetes dùng RBAC; bản kagent mã nguồn mở **cho phép mọi thao tác** của người đã xác thực |
| **Secret** | két sắt | `kagent-gemini` giữ API key Gemini |
| **Token** | vé có đóng dấu | ServiceAccount token của Kubernetes; Actor JWT của kagent |
| **JWT** (JSON Web Token) | vé ghi sẵn thông tin + chữ ký + hạn dùng | Actor JWT sống 5 phút, chỉ dùng được cho Session của chính Actor đó |
| **Placeholder** (chìa giả) | thẻ giả chỉ có ý nghĩa với bảo vệ | agent cầm `kagent-credential-injected`; egress gateway đổi thành API key thật khi yêu cầu đi qua |

```mermaid
flowchart LR
    U["Ai đó gọi kagent"] --> AUTHN{"Xác thực:<br>bạn là ai?"}
    AUTHN -->|"insecure: tin lời tự khai"| AUTHZ{"Phân quyền:<br>bạn được làm gì?"}
    AUTHN -->|"trusted-proxy: đọc từ token"| AUTHZ
    AUTHZ -->|"bản mã nguồn mở: cho phép tất cả"| DO["thao tác được thực hiện"]
```

Ở bản cài mặc định, cả hai lớp đều mở: ai tới được cổng 8083 của controller là làm được mọi thứ — chỉ hợp với homelab. Chương 10 nói cách siết lại.

Nguyên tắc **quyền tối thiểu** (least privilege): mỗi người, mỗi chương trình chỉ được đúng quyền cần dùng. Tool server cài sẵn của kagent mặc định vi phạm nguyên tắc này (quyền quản trị cả cluster) — đó là điều đầu tiên nên sửa khi dùng thật.

---

<a id="nhat-ky"></a>

## 6. Nhật ký và kiểm tra lại (audit)

> **Nói đơn giản.** **Log** (nhật ký) là những dòng chương trình ghi lại việc nó làm. **Audit** (kiểm tra lại) là khả năng trả lời "ai đã làm gì, lúc nào" sau khi sự việc xảy ra. Hệ thống an toàn không chỉ chặn được việc xấu mà còn **để lại dấu vết** khi có người thử làm.

Lab 34 phát hiện một lỗ hổng quan sát của kagent: lần agent cố ra một địa chỉ bị cấm **không để lại dấu vết nào** — không ở gateway, không ở Worker. Chương 08 và 10 nói hệ quả.

---

<a id="noi-sang-kagent"></a>

## 7. Nối sang kagent

| Bạn vừa học | Trong kagent | Đọc ở |
|---|---|---|
| DNS, tên Service đầy đủ | URL của MCP server phải dùng `….svc.cluster.local` | chương 05 |
| cổng 8083, port-forward | mọi giao diện của kagent đi qua cổng 8083 | chương 02, 12 |
| HTTPS, chứng chỉ, mTLS | mỗi Actor có chứng chỉ; router ↔ Worker dùng mTLS | chương 02, 10 |
| gateway giải mã giữa đường | egress gateway đọc và kiểm mọi yêu cầu HTTPS, chèn credential | chương 02, 08 |
| egress, mặc định chặn, origin, wildcard | resource EgressPolicy cấp thêm đích được ra | chương 08 |
| xác thực, phân quyền | chế độ `insecure`, cho phép tất cả — cần siết | chương 10 |
| Secret, token, JWT, placeholder | API key không vào agent; Actor JWT | chương 04, 10 |

---

## Tóm tắt

- Gọi qua mạng cần **địa chỉ**, **cổng** và **DNS** để tra tên; trong Kubernetes luôn dùng tên Service đầy đủ.
- **HTTP** gửi thư có **header** và **mã trạng thái** (403 cấm, 404 không có, 429 quá hạn mức, 503 quá tải); **gRPC** là gọi hàm qua mạng.
- **TLS/HTTPS** là phong bì niêm phong; **chứng chỉ** do **CA** ký chứng minh danh tính; **mTLS** hai bên cùng trình chứng chỉ; gateway của kagent cố ý **giải mã giữa đường** để kiểm.
- **Egress** là chiều ra; **mặc định chặn** nghĩa là chỉ địa chỉ có trong danh sách mới được đi.
- **Xác thực** (bạn là ai) khác **phân quyền** (bạn được làm gì); **token/JWT** là vé có hạn; kagent mặc định mở cả hai lớp — cần siết khi dùng thật.

**Đọc tiếp:** [Nhập môn 5 — Lưu trữ căn bản](05-luu-tru-can-ban.md).
