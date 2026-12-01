# Nhập môn 5 — Lưu trữ căn bản

> Bài nhập môn cho người chưa biết về cơ sở dữ liệu hay kho lưu trữ. Viết 2026-11-30 · Ví dụ lấy từ bản cài kagent của repo. Nên đọc [nhập môn 1](01-may-tinh-va-container.md) và [nhập môn 2](02-kubernetes-tu-so-0.md) trước.

**Đọc xong bài này bạn trả lời được**

1. Dữ liệu "tạm" và dữ liệu "bền" khác nhau ra sao; vì sao file trong container mất khi container chạy lại.
2. Volume, PVC, StorageClass là gì.
3. Cơ sở dữ liệu (PostgreSQL) và kho đối tượng (S3) khác nhau thế nào, mỗi cái hợp với loại dữ liệu nào.
4. Snapshot, backup, restore là gì.
5. Trong kagent, dữ liệu nào nằm ở đâu.

**Cần biết trước:** [nhập môn 1](01-may-tinh-va-container.md) (container), [nhập môn 2](02-kubernetes-tu-so-0.md) (Pod, StatefulSet).

---

<a id="tam-va-ben"></a>

## 1. Dữ liệu tạm và dữ liệu bền

> **Nói đơn giản.** **RAM** là **mặt bàn làm việc**: nhanh, nhưng tắt máy là mọi thứ trên bàn biến mất. **Ổ đĩa** là **tủ đựng đồ**: chậm hơn, nhưng tắt máy vẫn còn. Container còn đặc biệt hơn: mỗi lần chạy lại, nó được lắp **mới tinh** từ thùng image — đồ bạn để trong container (ngoài những chỗ được dặn giữ lại) **mất sạch**.

| Nơi | Hình dung | Mất khi nào |
|---|---|---|
| RAM | mặt bàn | tiến trình dừng, máy tắt |
| Ổ đĩa bên trong container | đồ để trong cỗ máy | container được lắp lại từ image |
| **Volume** gắn vào container | **ngăn kéo** gắn thêm, giữ riêng | tuỳ loại volume — loại bền thì không mất |

Đây chính là chuyện của kagent: mỗi lần trả lời xong, **Actor** của agent được suspend; lần sau chạy container mới từ image và chỉ khôi phục thư mục **`/data`** (hình dung: ngăn kéo). File ở chỗ khác, chương trình đang chạy, dữ liệu trong RAM đều mất (chương 01, 07).

---

<a id="volume"></a>

## 2. Volume, PVC, StorageClass trong Kubernetes

> **Nói đơn giản.** Pod muốn có ổ đĩa bền thì **nộp đơn thuê kho** (**PersistentVolumeClaim** — PVC): "tôi cần 10 GB". Cluster có các **loại kho cho thuê** (**StorageClass**) và tự cấp một ổ (**PersistentVolume**) khớp đơn. Ổ đó gắn vào Pod như một **volume** — một thư mục; Pod chết, Pod mới gắn lại đúng ổ đó, dữ liệu còn nguyên.

```mermaid
flowchart LR
    P["Pod kagent-postgres-0"] -->|"cần ổ đĩa bền"| PVC["PVC data-kagent-postgres-0<br>đơn thuê kho 2Gi"]
    PVC -->|"StorageClass cấp"| PV[("PersistentVolume<br>ổ đĩa thật")]
    PV -->|"gắn vào Pod như một thư mục"| P
```

Cài kagent cần cluster **có StorageClass**: PostgreSQL và kho snapshot đều xin ổ đĩa bằng PVC — trên homelab là `data-kagent-postgres-0` (2Gi, namespace `kagent`) và `rustfs-data` (1Gi, namespace `ate-system`) (chương 03).

---

<a id="database"></a>

## 3. Cơ sở dữ liệu: PostgreSQL

> **Nói đơn giản.** **Cơ sở dữ liệu** (database) là **cuốn sổ sách có bảng biểu**: mỗi **bảng** có các cột cố định, mỗi **hàng** là một bản ghi; bạn hỏi "cho tôi mọi Session của người A" và nó trả lời nhanh, đúng, kể cả khi nhiều người cùng ghi. **PostgreSQL** là một hệ cơ sở dữ liệu mã nguồn mở rất phổ biến.

- **Bảng** (table): ví dụ bảng `session`, mỗi hàng là một Session.
- **Schema**: một "ngăn" chứa nhiều bảng. Bản cài kagent dùng một PostgreSQL với ba ngăn: `kagent` (25 bảng của kagent), `substrate` (23 bảng của Agent Substrate), `extensions` (phần mở rộng).
- **Extension** (phần mở rộng): tính năng cài thêm vào PostgreSQL. **pgvector** thêm kiểu dữ liệu **vector** — dãy số biểu diễn ý nghĩa của một đoạn chữ — để tìm "những câu có ý gần với câu này". Memory dài hạn của agent cần pgvector (chương 06).
- **Role** (vai trò): tài khoản đăng nhập vào database. kagent dùng hai role: một role **chủ** để tạo/sửa bảng khi nâng cấp, một role **đọc/ghi** để làm việc hằng ngày — nguyên tắc quyền tối thiểu.

Kubernetes cũng có "sổ cái" riêng tên **etcd**, nơi lưu mọi resource (Pod, Deployment, Agent…). Phân biệt: **resource** của kagent (Agent, Harness…) nằm trong etcd; **dữ liệu hằng ngày** (Session, lịch sử, scheduled run, memory) nằm trong PostgreSQL của kagent.

---

<a id="object-storage"></a>

## 4. Kho đối tượng: S3

> **Nói đơn giản.** **Kho đối tượng** (object storage) là **nhà kho chứa hàng**: mỗi món hàng (**object** — đối tượng, thường là một file) có một **mã vạch** (**key** — đường dẫn) và nằm trên một **dãy kệ** (**bucket**). Không có bảng, không có truy vấn phức tạp — chỉ cất vào và lấy ra theo mã. Đổi lại: chứa được rất nhiều, rẻ, và nhiều máy cùng lấy được. **S3** là kho kiểu này của Amazon; nhiều phần mềm khác nói cùng "ngôn ngữ S3".

- Địa chỉ một món hàng: `s3://<bucket>/<key>`, ví dụ `s3://ate-snapshots/kagent/atespaces/kagent/actors/<uid>/snapshots/<uid>`.
- Bản cài kagent dùng **rustfs** — một kho S3 chạy ngay trong cluster (namespace `ate-system`), bucket `ate-snapshots`. Production nên dùng kho ngoài (Amazon S3, Google Cloud Storage, kho tương thích S3).

| | Cơ sở dữ liệu (PostgreSQL) | Kho đối tượng (S3) |
|---|---|---|
| Hình dung | sổ sách có bảng biểu | nhà kho có kệ và mã vạch |
| Hợp với | bản ghi nhỏ, hay tra cứu, hay sửa | file lớn, ghi một lần đọc nhiều lần |
| Trong kagent | Session, lịch sử, scheduled run, memory | snapshot của các Actor |

---

<a id="snapshot"></a>

## 5. Snapshot, backup, restore

> **Nói đơn giản.** **Snapshot** là **ảnh chụp** trạng thái của một thứ tại một thời điểm — như chụp lại bàn làm việc trước khi dọn. **Restore** (khôi phục) là dựng lại từ ảnh chụp. **Backup** (sao lưu) là cất bản sao ở nơi khác để phòng khi mất bản chính.

```mermaid
flowchart LR
    S1["Trạng thái lúc 10:00"] -->|"chụp"| SN[("Snapshot<br>trong kho")]
    SN -->|"restore"| S2["Dựng lại trạng thái lúc 10:00<br>— ở máy cũ hoặc máy khác"]
    SN -->|"backup: sao sang nơi khác"| BK[("Bản sao dự phòng")]
```

kagent dùng snapshot liên tục: mỗi lần agent trả lời xong, thư mục `/data` của Actor được chụp vào object storage; lần sau khôi phục từ snapshot đó — có thể ở máy khác. Một snapshot đặc biệt gọi là **golden snapshot** (hình dung: phòng mẫu) được chụp một lần cho mỗi revision để mọi Actor mới khởi động nhanh (chương 01, 07).

Hai loại snapshot thường gặp:

- **Chụp cả bộ nhớ** (RAM + ổ đĩa): khôi phục là chạy tiếp ngay chỗ dừng. kagent **không** dùng kiểu này.
- **Chụp dữ liệu** (chỉ ổ đĩa được chọn): rẻ hơn, khôi phục là khởi động lại chương trình rồi bỏ dữ liệu vào. kagent dùng kiểu này, chỉ chụp `/data`.

---

<a id="trong-kagent"></a>

## 6. Trong kagent, dữ liệu nào ở đâu

```mermaid
flowchart LR
    subgraph ETCD["etcd — sổ cái của Kubernetes"]
        E1["Resource: Agent, Harness, AgentTemplate,<br>ModelConfig, EgressPolicy…"]
    end
    subgraph PG["PostgreSQL — sổ sách của kagent"]
        P1["Session, lịch sử câu hỏi, share,<br>scheduled run, memory (pgvector)"]
    end
    subgraph S3["Object storage (rustfs) — nhà kho"]
        O1["Snapshot /data của từng Actor<br>golden snapshot của từng revision"]
    end
    subgraph NODE["Ổ đĩa của từng máy — /var/lib/ate"]
        N1["Cache image, checkpoint cục bộ<br>của các snapshot gần đây"]
    end
```

| Dữ liệu | Nằm ở | Cần sao lưu? |
|---|---|---|
| Resource cấu hình (Agent, Harness…) | etcd | nên giữ trong git (file YAML) |
| Session, lịch sử, scheduled run, memory | PostgreSQL | **có** — sao lưu database |
| Thư mục `/data` của các Actor (gồm lịch sử hội thoại của harness, file làm việc, cả output của Sandbox) | kho S3 | **có**, và coi là dữ liệu nhạy cảm |
| Cache trên node | `/var/lib/ate` trên từng node | không — tự dựng lại được |

---

## Tóm tắt

- **RAM** là mặt bàn (mất khi tắt), **ổ đĩa** là tủ (còn); container lắp lại từ image thì mất đồ bên trong, trừ **volume** bền.
- Pod xin ổ đĩa bền bằng **PVC**, cluster cấp theo **StorageClass**.
- **PostgreSQL** là sổ sách có bảng — kagent lưu Session, lịch sử, scheduled run, memory ở đây; **pgvector** cho memory tìm theo ý nghĩa.
- **Object storage (S3)** là nhà kho có kệ và mã vạch — kagent lưu snapshot ở đây (bản cài dùng rustfs trong cluster).
- **Snapshot** là ảnh chụp để khôi phục; kagent chỉ chụp thư mục `/data` của mỗi Actor.

**Đọc tiếp:** [chương 00 — Tổng quan kagent](../00-tong-quan.md).
