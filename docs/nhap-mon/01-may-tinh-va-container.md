# Nhập môn 1 — Máy chủ, chương trình và container

> Bài nhập môn cho người chưa từng làm phần mềm hay vận hành hệ thống. Viết 2026-11-30 · Ví dụ là tên thật trong bản cài kagent của repo. Không cần đọc gì trước.

**Đọc xong bài này bạn trả lời được**

1. Chương trình, tiến trình, máy chủ là gì.
2. Vì sao người ta đóng gói phần mềm thành **image** và chạy nó thành **container**.
3. Registry, tag, digest là gì — và vì sao kagent đòi "ghim digest".
4. Đọc được một địa chỉ image như `ghcr.io/kagent-dev/kagent/controller:1.0.1`.

**Cần biết trước:** dùng được máy tính. Thế là đủ.

---

<a id="chuong-trinh"></a>

## 1. Chương trình, tiến trình, máy chủ

> **Nói đơn giản.** **Chương trình** là một bản hướng dẫn cho máy tính, nằm im trong ổ đĩa — như một cuốn công thức nấu ăn. Khi bạn bấm chạy, máy đọc công thức và bắt đầu làm: lúc đó nó thành một **tiến trình** (process) — như người đầu bếp đang nấu theo công thức. **Máy chủ** (server) là một máy tính chạy suốt ngày đêm để phục vụ người khác qua mạng, như một nhà bếp mở cửa 24 giờ.

- Một máy chạy cùng lúc rất nhiều tiến trình. Mỗi tiến trình dùng một phần **CPU** (bộ xử lý — "sức nấu") và **RAM** (bộ nhớ tạm — "mặt bàn làm việc"; tắt máy là mất).
- Dữ liệu cần giữ lâu thì ghi xuống **ổ đĩa** (disk — "tủ đựng đồ"; tắt máy vẫn còn).
- Phần lõi của hệ điều hành gọi là **kernel** (nhân): nó chia CPU, RAM, ổ đĩa, mạng cho các tiến trình. Mọi tiến trình muốn đọc file hay mở kết nối mạng đều phải **xin kernel** — lời xin đó gọi là **system call** (lời gọi hệ thống). Nhớ hai từ này: chúng quan trọng khi nói về sandbox của kagent.

```mermaid
flowchart TB
    subgraph M["Một máy chủ"]
        P1["Tiến trình A"]
        P2["Tiến trình B"]
        P3["Tiến trình C"]
        K["Kernel — phần lõi hệ điều hành<br>chia CPU, RAM, ổ đĩa, mạng"]
        P1 -->|"system call: cho tôi đọc file"| K
        P2 -->|"system call: cho tôi mở kết nối"| K
        P3 --> K
        K --> HW["Phần cứng: CPU, RAM, ổ đĩa, card mạng"]
    end
```

---

<a id="van-de"></a>

## 2. Vấn đề "trên máy tôi chạy được mà"

> **Nói đơn giản.** Một chương trình hiếm khi chạy một mình: nó cần đúng phiên bản thư viện, đúng cấu hình, đúng công cụ đi kèm. Mang sang máy khác thiếu một món là hỏng — câu than kinh điển "trên máy tôi chạy được mà". Giải pháp: **đóng gói chương trình cùng mọi thứ nó cần vào một thùng**, mang thùng đi đâu cũng mở ra chạy được y hệt.

Thùng đóng gói đó gọi là **image**, và chương trình đang chạy từ image gọi là **container**:

| Khái niệm | Hình dung | Nghĩa kỹ thuật |
|---|---|---|
| **Image** | **thùng hàng đóng gói sẵn** một cỗ máy cùng mọi phụ tùng | một gói chỉ-đọc chứa chương trình, thư viện, cấu hình mặc định |
| **Container** | **cỗ máy được lắp ra từ thùng đó và đang chạy** | một (hay vài) tiến trình chạy từ image, tách biệt với container khác |
| **Registry** | **kho hàng** cất các thùng | nơi lưu và phát image qua mạng: `ghcr.io`, `docker.io`… |

Từ một image có thể chạy nhiều container — giống một mẫu thùng đem lắp được nhiều cỗ máy giống hệt nhau.

```mermaid
flowchart LR
    B["Lập trình viên<br>đóng gói chương trình"] -->|"build"| I["Image<br>thùng hàng đóng sẵn"]
    I -->|"push: gửi lên kho"| R[("Registry<br>ghcr.io, docker.io")]
    R -->|"pull: tải về"| S1["Máy chủ 1"]
    R -->|"pull"| S2["Máy chủ 2"]
    S1 -->|"run"| C1["Container<br>cỗ máy đang chạy"]
    S2 -->|"run"| C2["Container<br>giống hệt"]
```

---

<a id="cach-ly"></a>

## 3. Container tách biệt tới mức nào

> **Nói đơn giản.** Container giống các **căn hộ trong cùng một toà chung cư**: mỗi căn có cửa riêng, đồ đạc riêng, nhìn không thấy nhà bên — nhưng **chung móng, chung đường điện nước**. Với container, "móng" chung đó là **kernel** của máy chủ. Nếu một chương trình độc tìm được lỗ hổng trong kernel, nó có thể "đục tường" sang căn khác hoặc chiếm cả toà.

- Container tách riêng: danh sách tiến trình, ổ đĩa nhìn thấy, mạng, tên máy.
- Container **dùng chung kernel** với máy chủ — mọi system call của container đi thẳng vào kernel thật.
- Vì vậy với chương trình **không tin được** — như lệnh do một AI tự nghĩ ra — người ta thêm một lớp cách ly nữa gọi là **sandbox**. kagent dùng **gVisor**: một "kernel giả" chạy trong không gian người dùng, nhận system call thay cho kernel thật, nên chương trình trong sandbox không chạm thẳng được vào lõi máy chủ. Cách mạnh hơn nữa là **microVM**: mỗi sandbox một máy ảo nhỏ có kernel riêng.

```mermaid
flowchart TB
    subgraph C["Container thường"]
        A1["Chương trình"] -->|"system call"| K1["Kernel THẬT của máy chủ"]
    end
    subgraph G["Container trong sandbox gVisor"]
        A2["Chương trình"] -->|"system call"| GV["gVisor — kernel giả<br>xử lý thay"]
        GV -->|"chỉ vài lời gọi đã lọc"| K2["Kernel THẬT"]
    end
```

gVisor cần máy chủ bật một tính năng của Linux tên **user namespace**. Talos Linux (hệ điều hành của homelab) tắt sẵn tính năng này, nên phải bật trước khi agent của kagent chạy được — chương 03 nói cách bật.

---

<a id="dia-chi-image"></a>

## 4. Đọc địa chỉ một image: tag và digest

Một image được gọi bằng địa chỉ gồm ba phần: **kho**, **tên**, và **phiên bản**.

```text
ghcr.io / kagent-dev/kagent/controller : 1.0.1
└─kho─┘   └───────── tên ──────────┘   └tag┘
```

Phần phiên bản có hai cách ghi:

| Cách ghi | Ví dụ | Hình dung | Đặc điểm |
|---|---|---|---|
| **Tag** (nhãn) | `controller:1.0.1`, `python:3.13-slim` | **nhãn dán** trên thùng | người đăng có thể dán lại nhãn đó sang thùng khác — hôm nay và tuần sau có thể là hai thứ khác nhau |
| **Digest** (dấu vân tay) | `golang-adk@sha256:d3b1151d…` | **dấu vân tay** của chính nội dung thùng | tính bằng SHA-256 từ nội dung: đổi một byte là dấu vân tay khác hẳn, không ai "dán lại" được |

**SHA-256** là một phép tính biến nội dung bất kỳ thành một chuỗi 64 ký tự hệ 16 (0–9, a–f). Hai nội dung khác nhau gần như chắc chắn cho hai chuỗi khác nhau — nên chuỗi đó dùng như dấu vân tay. kagent dùng đúng ý này ở nhiều chỗ:

- Image của agent, của skill, của sandbox **bắt buộc ghim digest** (`…@sha256:<64 ký tự>`): ghi tag thôi là Kubernetes từ chối resource. Lý do: bảo đảm thứ chạy hôm nay và thứ chạy tuần sau là một (chương 05, 08).
- **Revision** của một agent cũng là dấu vân tay SHA-256 của cấu hình agent (chương 01).

Ví dụ image thật trong bản cài kagent:

```text
ghcr.io/kagent-dev/kagent/controller:1.0.1                     # controller — ghi bằng tag
ghcr.io/kagent-dev/kagent/ui:1.0.1                             # giao diện web — ghi bằng tag
ghcr.io/kagent-dev/kagent/golang-adk@sha256:d3b1151d39c5…       # harness chạy agent — ghim digest
docker.io/library/python:3.13-slim@sha256:168d3a5d10f2…         # image Python cho sandbox — tag + digest
```

Khi có cả tag lẫn digest, digest quyết định — tag chỉ để người đọc dễ hiểu.

---

<a id="noi-sang-kubernetes"></a>

## 5. Từ container tới Kubernetes

> **Nói đơn giản.** Chạy một container trên một máy thì dễ. Chạy hàng trăm container trên hàng chục máy — biết container nào chết để bật lại, máy nào còn chỗ để đặt thêm, cập nhật mà không gián đoạn — thì cần một **ban quản lý**. Đó là Kubernetes.

Bài tiếp theo, [Nhập môn 2 — Kubernetes từ số 0](02-kubernetes-tu-so-0.md), dùng hình ảnh **khu công nghiệp**: mỗi máy là một nhà xưởng, mỗi nhóm container chạy chung là một phòng máy (Pod), và Kubernetes là ban quản lý cả khu.

| Bài này | Sẽ gặp lại ở |
|---|---|
| image, registry, digest | image của agent và skill phải ghim digest — chương 05, 08, 09 |
| container | mọi thành phần của kagent chạy thành container trong Pod — nhập môn 2, chương 02 |
| kernel, system call, sandbox, gVisor | mỗi Session với agent chạy trong một sandbox gVisor — chương 01, 07 |
| user namespace | yêu cầu cài đặt docs không nhắc — chương 03 |
| SHA-256 | revision của agent — chương 01 |

---

## Tóm tắt

- **Chương trình** nằm im trên ổ đĩa; chạy lên thành **tiến trình**; **kernel** chia tài nguyên và nhận **system call** của mọi tiến trình.
- **Image** là thùng đóng gói chương trình cùng mọi thứ nó cần; **container** là chương trình đang chạy từ image; **registry** là kho chứa image.
- Container tách biệt nhưng **dùng chung kernel**; với mã không tin được, kagent thêm **sandbox gVisor** (kernel giả) hoặc **microVM**.
- **Tag** là nhãn dán lại được; **digest** (SHA-256) là dấu vân tay của nội dung — kagent bắt ghim digest để thứ chạy luôn đúng là thứ bạn chọn.

**Tham khảo thêm (tiếng Anh):** [What is a container](https://www.docker.com/resources/what-container/) · [gVisor](https://gvisor.dev/docs/).

**Đọc tiếp:** [Nhập môn 2 — Kubernetes từ số 0](02-kubernetes-tu-so-0.md).
